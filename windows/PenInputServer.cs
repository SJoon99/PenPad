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

internal interface IMouseInput : IDisposable
{
    void Move(short dx, short dy);
    void Click();
    void Scroll(short delta);
    void SetLeftButton(bool pressed);
}

internal sealed class PenInputServer
{
    public const int DefaultPort = 47123;
    public int Port { get; }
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
    private readonly Func<IMouseInput> createMouse;
    private int active;

    public PenInputServer(
        PairingStore pairing, IPAddress address, Rectangle monitorBounds, Point virtualOrigin,
        Action<string> onStatus, Func<Rectangle, Point, IPenInput>? createPen = null,
        int port = DefaultPort, Func<IMouseInput>? createMouse = null)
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
        this.createMouse = createMouse ?? (() => new NativeMouseInput());

        try
        {
            Port = BindListeners(address, port);
        }
        catch
        {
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

    private int BindListeners(IPAddress address, int requested)
    {
        // Prefer a stable alternative so saved tablet codes survive receiver restarts.
        // Zero lets Windows allocate a port. The second address must use that same port.
        int[] candidates = requested == DefaultPort ? [DefaultPort, 37123, 27123, 0, 0, 0] : [requested];
        for (int i = 0; ; i++)
        {
            try
            {
                int port = StartListening(IPAddress.Loopback, candidates[i]);
                if (!address.Equals(IPAddress.Loopback))
                    StartListening(address, port);
                return port;
            }
            catch (Exception error)
            {
                foreach (var listener in listeners)
                    listener.Stop();
                listeners.Clear();
                if (i + 1 >= candidates.Length ||
                    error is not SocketException { SocketErrorCode: SocketError.AccessDenied or SocketError.AddressAlreadyInUse })
                    throw;
            }
        }
    }

    private int StartListening(IPAddress address, int port)
    {
        var listener = new TcpListener(address, port) { ExclusiveAddressUse = true };
        listeners.Add(listener);
        listener.Start(backlog: 4);
        return ((IPEndPoint)listener.LocalEndpoint).Port;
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
        bool mouseMode = false;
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
            bool supportsDrag = hello.AsSpan(0, 4).SequenceEqual("SPM3"u8);
            bool supportsScroll = supportsDrag || hello.AsSpan(0, 4).SequenceEqual("SPM2"u8);
            mouseMode = supportsScroll || hello.AsSpan(0, 4).SequenceEqual("SPM1"u8);
            if (!mouseMode && !hello.AsSpan(0, 4).SequenceEqual("SPP1"u8))
                return;

            ownsInput = Interlocked.CompareExchange(ref active, 1, 0) == 0;
            if (!ownsInput || !pairing.Authorize(hello.AsSpan(4, 16), hello.AsSpan(20, 16)))
            {
                var rejection = new byte[9];
                rejection[0] = 1;
                await stream.WriteAsync(rejection, idle.Token).ConfigureAwait(false);
                return;
            }

            using var pen = mouseMode ? null : createPen(monitorBounds, virtualOrigin);
            using var mouse = mouseMode ? createMouse() : null;
            byte[] response = new byte[9];
            BinaryPrimitives.WriteInt32BigEndian(response.AsSpan(1, 4), monitorBounds.Width);
            BinaryPrimitives.WriteInt32BigEndian(response.AsSpan(5, 4), monitorBounds.Height);
            await stream.WriteAsync(response, idle.Token).ConfigureAwait(false);
            onStatus(mouseMode ? "내 탭 연결됨 · 마우스 모드" : "내 탭 연결됨");

            byte[] packet = new byte[7];
            while (!shutdown.IsCancellationRequested)
            {
                idle.CancelAfter(IdleTimeout);
                await stream.ReadExactlyAsync(packet, idle.Token).ConfigureAwait(false);
                bool valid = mouseMode
                    ? ApplyMousePacket(mouse!, packet, supportsScroll, supportsDrag)
                    : ApplyPenPacket(pen!, packet);
                if (!valid)
                    return;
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
            string input = mouseMode ? "마우스" : "펜";
            finalStatus = $"Windows {input} 입력을 전송할 수 없습니다. ({error.NativeErrorCode})";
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

    private static bool ApplyPenPacket(IPenInput pen, ReadOnlySpan<byte> packet)
    {
        var kind = (PenEventKind)packet[0];
        if (kind == PenEventKind.Heartbeat)
            return true;

        ushort x = BinaryPrimitives.ReadUInt16BigEndian(packet[1..]);
        ushort y = BinaryPrimitives.ReadUInt16BigEndian(packet[3..]);
        ushort pressure = BinaryPrimitives.ReadUInt16BigEndian(packet[5..]);
        if (kind > PenEventKind.Leave || pressure > 1024)
            return false;

        pen.Apply(kind, x, y, pressure);
        return true;
    }

    private static bool ApplyMousePacket(
        IMouseInput mouse, ReadOnlySpan<byte> packet, bool supportsScroll, bool supportsDrag)
    {
        short x = BinaryPrimitives.ReadInt16BigEndian(packet[1..]);
        short y = BinaryPrimitives.ReadInt16BigEndian(packet[3..]);
        if (BinaryPrimitives.ReadUInt16BigEndian(packet[5..]) != 0)
            return false;

        switch (packet[0])
        {
            case 0 when x == 0 && y == 0:
                return true;
            case 6:
                mouse.Move(x, y);
                return true;
            case 7 when x == 0 && y == 0:
                mouse.Click();
                return true;
            case 8 when supportsScroll && x == 0 && y != 0:
                mouse.Scroll(y);
                return true;
            case 9 or 10 when supportsDrag && x == 0 && y == 0:
                mouse.SetLeftButton(packet[0] == 9);
                return true;
            default:
                return false;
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
