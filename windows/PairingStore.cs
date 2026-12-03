using System.Net;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text.Json;

namespace PenPad;

internal sealed class PairingStore : IDisposable
{
    private readonly object gate = new();
    private readonly string statePath;
    private PairingState state;

    public PairingStore(string directory)
    {
        Directory.CreateDirectory(directory);
        var certificatePath = Path.Combine(directory, "receiver.pfx");
        statePath = Path.Combine(directory, "pairing.json");

        if (!File.Exists(certificatePath))
        {
            using var key = RSA.Create(2048);
            var request = new CertificateRequest(
                "CN=Personal Pen Pad", key, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
            request.CertificateExtensions.Add(new X509BasicConstraintsExtension(false, false, 0, true));
            request.CertificateExtensions.Add(new X509KeyUsageExtension(
                X509KeyUsageFlags.DigitalSignature | X509KeyUsageFlags.KeyEncipherment, true));
            using var temporary = request.CreateSelfSigned(
                DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddYears(5));
            WriteAtomically(certificatePath, temporary.Export(X509ContentType.Pkcs12));
        }

        Certificate = new X509Certificate2(File.ReadAllBytes(certificatePath), (string?)null,
            X509KeyStorageFlags.UserKeySet);
        Fingerprint = Convert.ToHexString(Certificate.GetCertHash(HashAlgorithmName.SHA256)).ToLowerInvariant();

        if (File.Exists(statePath))
        {
            state = JsonSerializer.Deserialize<PairingState>(File.ReadAllBytes(statePath))
                ?? throw new IOException("등록 정보를 읽을 수 없습니다.");
            if (state.Secret is not { Length: 16 } || state.Device is { Length: not 16 })
                throw new IOException("등록 정보 형식을 읽을 수 없습니다.");
        }
        else
        {
            state = NewState();
            Save(state);
        }
    }

    public X509Certificate2 Certificate { get; }
    public string Fingerprint { get; }

    public bool HasTablet
    {
        get { lock (gate) return state.Device != null; }
    }

    public string PairingCode(IPAddress address, int port)
    {
        lock (gate)
        {
            return $"penpad1:{address}:{port}:{Fingerprint}:{Convert.ToHexString(state.Secret).ToLowerInvariant()}";
        }
    }

    public bool Authorize(ReadOnlySpan<byte> secret, ReadOnlySpan<byte> device)
    {
        lock (gate)
        {
            if (!CryptographicOperations.FixedTimeEquals(secret, state.Secret))
                return false;

            if (state.Device is not null)
                return CryptographicOperations.FixedTimeEquals(device, state.Device);

            var registered = state with { Device = device.ToArray() };
            Save(registered);
            state = registered;
            return true;
        }
    }

    public void Reset()
    {
        lock (gate)
        {
            var replacement = NewState();
            Save(replacement);
            state = replacement;
        }
    }

    private static PairingState NewState() => new(RandomNumberGenerator.GetBytes(16), null);

    private void Save(PairingState next) =>
        WriteAtomically(statePath, JsonSerializer.SerializeToUtf8Bytes(next));

    private static void WriteAtomically(string path, byte[] contents)
    {
        string temporary = path + ".tmp";
        try
        {
            File.WriteAllBytes(temporary, contents);
            File.Move(temporary, path, overwrite: true);
        }
        finally
        {
            File.Delete(temporary);
        }
    }

    public void Dispose() => Certificate.Dispose();

    private sealed record PairingState(byte[] Secret, byte[]? Device);
}
