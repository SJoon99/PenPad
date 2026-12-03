using System.Buffers.Binary;
using System.ComponentModel;
using System.Drawing;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;

namespace PenPad;

internal enum PenEventKind : byte
{
    Heartbeat,
    Hover,
    Down,
    Drag,
    Up,
    Leave,
}

internal interface IPenInput : IDisposable
{
    void Apply(PenEventKind kind, ushort x, ushort y, ushort pressure);
}

internal sealed class PenInputServer
{
    public const int DefaultPort = 47123;
    public const string Waiting = "탭 연결 대기 중";

    private static readonly TimeSpan IdleTimeout = TimeSpan.FromSeconds(5);
    private readonly CancellationTokenSource shutdown = new();
    private readonly List<TcpListener> listeners = [];
    private readonly Task serving;
    private readonly PairingStore pairing;
    private readonly Rectangle monitorBounds;
    private readonly Point virtualOrigin;
    private readonly Action<string> onStatus;
    private readonly Func<Rectangle, Point, IPenInput> createPen;
    private int active;

    public PenInputServer(
        PairingStore pairing, IPAddress address, Rectangle monitorBounds, Point virtualOrigin,
        Action<string> onStatus, Func<Rectangle, Point, IPenInput>? createPen = null,
        int port = DefaultPort)
    {
        if (!address.Equals(IPAddress.Loopback) && !IsPrivateIPv4(address))
            throw new ArgumentException("사설 IPv4 주소를 선택하세요.", nameof(address));
        if (monitorBounds.Width <= 0 || monitorBounds.Height <= 0)
            throw new ArgumentOutOfRangeException(nameof(monitorBounds));

        this.pairing = pairing;
        this.monitorBounds = monitorBounds;
        this.virtualOrigin = virtualOrigin;
        this.onStatus = onStatus;
        this.createPen = createPen ?? ((bounds, origin) => new NativePenInput(bounds, origin));

        try
        {
            StartListening(IPAddress.Loopback, port);
            if (!address.Equals(IPAddress.Loopback))
                StartListening(address, port);
        }
        catch
        {
            foreach (var listener in listeners)
                listener.Stop();
            shutdown.Dispose();
            throw;
        }

        serving = Task.WhenAll(listeners.Select(AcceptClientsAsync));
    }

    public static bool IsPrivateIPv4(IPAddress address)
    {
        if (address.AddressFamily != AddressFamily.InterNetwork)
            return false;

        byte[] octets = address.GetAddressBytes();
        return octets[0] == 10
            || (octets[0] == 172 && octets[1] is >= 16 and <= 31)
            || (octets[0] == 192 && octets[1] == 168)
            || (octets[0] == 169 && octets[1] == 254);
    }

    private void StartListening(IPAddress address, int port)
    {
        var listener = new TcpListener(address, port) { ExclusiveAddressUse = true };
        listener.Start(backlog: 4);
        listeners.Add(listener);
    }

    private async Task AcceptClientsAsync(TcpListener listener)
    {
        try
        {
            while (!shutdown.IsCancellationRequested)
            {
                using var client = await listener.AcceptTcpClientAsync(shutdown.Token).ConfigureAwait(false);
                client.NoDelay = true;
                await HandleClientAsync(client).ConfigureAwait(false);
            }
        }
        catch (OperationCanceledException) when (shutdown.IsCancellationRequested)
        {
        }
        catch (SocketException) when (shutdown.IsCancellationRequested)
        {
        }
        catch (ObjectDisposedException) when (shutdown.IsCancellationRequested)
        {
        }
    }

    private async Task HandleClientAsync(TcpClient client)
    {
        bool ownsInput = false;
        string finalStatus = Waiting;

        try
        {
            using var idle = CancellationTokenSource.CreateLinkedTokenSource(shutdown.Token);
            idle.CancelAfter(IdleTimeout);
            using var stream = new SslStream(client.GetStream());
            await stream.AuthenticateAsServerAsync(new SslServerAuthenticationOptions
            {
                ServerCertificate = pairing.Certificate,
                EnabledSslProtocols = SslProtocols.Tls12 | SslProtocols.Tls13,
            }, idle.Token).ConfigureAwait(false);

            byte[] hello = new byte[36];
            await stream.ReadExactlyAsync(hello, idle.Token).ConfigureAwait(false);
            if (!hello.AsSpan(0, 4).SequenceEqual("SPP1"u8))
                return;

            ownsInput = Interlocked.CompareExchange(ref active, 1, 0) == 0;
            if (!ownsInput || !pairing.Authorize(hello.AsSpan(4, 16), hello.AsSpan(20, 16)))
            {
                var rejection = new byte[9];
                rejection[0] = 1;
                await stream.WriteAsync(rejection, idle.Token).ConfigureAwait(false);
                return;
            }

            using var pen = createPen(monitorBounds, virtualOrigin);
            byte[] response = new byte[9];
            BinaryPrimitives.WriteInt32BigEndian(response.AsSpan(1, 4), monitorBounds.Width);
            BinaryPrimitives.WriteInt32BigEndian(response.AsSpan(5, 4), monitorBounds.Height);
            await stream.WriteAsync(response, idle.Token).ConfigureAwait(false);
            onStatus("내 탭 연결됨");

            byte[] packet = new byte[7];
            while (!shutdown.IsCancellationRequested)
            {
                idle.CancelAfter(IdleTimeout);
                await stream.ReadExactlyAsync(packet, idle.Token).ConfigureAwait(false);
                var kind = (PenEventKind)packet[0];
                if (kind == PenEventKind.Heartbeat)
                    continue;

                ushort x = BinaryPrimitives.ReadUInt16BigEndian(packet.AsSpan(1, 2));
                ushort y = BinaryPrimitives.ReadUInt16BigEndian(packet.AsSpan(3, 2));
                ushort pressure = BinaryPrimitives.ReadUInt16BigEndian(packet.AsSpan(5, 2));
                if (kind > PenEventKind.Leave || pressure > 1024)
                    return;
                pen.Apply(kind, x, y, pressure);
            }
        }
        catch (Exception error) when (error is EndOfStreamException or AuthenticationException
            or OperationCanceledException or SocketException)
        {
        }
        catch (IOException error)
        {
            if (ownsInput && !shutdown.IsCancellationRequested)
                finalStatus = $"연결을 닫았습니다. {error.Message}";
        }
        catch (Win32Exception error)
        {
            finalStatus = $"Windows 펜 입력을 전송할 수 없습니다. ({error.NativeErrorCode})";
        }
        finally
        {
            if (ownsInput)
            {
                if (!shutdown.IsCancellationRequested)
                    onStatus(finalStatus);
                Interlocked.Exchange(ref active, 0);
            }
        }
    }

    public async Task StopAsync()
    {
        shutdown.Cancel();
        foreach (var listener in listeners)
            listener.Stop();
        try
        {
            await serving.ConfigureAwait(false);
        }
        finally
        {
            shutdown.Dispose();
        }
    }
}
