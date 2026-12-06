using System.ComponentModel;
using System.Diagnostics;

namespace PenPad;

internal sealed class UsbRouteMonitor
{
    private readonly CancellationTokenSource stop = new();
    private readonly Task monitoring;

    public UsbRouteMonitor(int port, Action<string> onStatus)
    {
        monitoring = MonitorAsync($"tcp:{port}", onStatus, stop.Token);
    }

    public async Task StopAsync()
    {
        stop.Cancel();
        try { await monitoring.ConfigureAwait(false); }
        finally { stop.Dispose(); }
    }

    private static async Task MonitorAsync(string port, Action<string> onStatus, CancellationToken cancellation)
    {
        string? previous = null;
        try
        {
            while (true)
            {
                cancellation.ThrowIfCancellationRequested();
                string? adb = FindAdb();
                string status = adb is null
                    ? "USB 자동 복구 · Android Platform-Tools 필요"
                    : await EnsureRouteAsync(adb, port, cancellation).ConfigureAwait(false);
                if (status != previous)
                {
                    previous = status;
                    onStatus(status);
                }
                await Task.Delay(TimeSpan.FromSeconds(2), cancellation).ConfigureAwait(false);
            }
        }
        catch (OperationCanceledException) when (cancellation.IsCancellationRequested)
        {
        }
    }

    private static async Task<string> EnsureRouteAsync(string adb, string port, CancellationToken cancellation)
    {
        const string ready = "USB 통로 준비됨 · 자동 복구 켜짐";
        const string waiting = "USB 탭 대기 중 · 케이블과 디버깅 승인 확인";
        string? routes = await RunAsync(adb, cancellation, "reverse", "--list").ConfigureAwait(false);
        if (routes is null)
            return waiting;

        foreach (string line in routes.Split('\n'))
        {
            string[] fields = line.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
            if (fields.Length == 3 && fields[1] == port)
                return fields[2] == port ? ready : "USB 통로 충돌 · 47123번 포트 확인";
        }

        string? result = await RunAsync(adb, cancellation, "reverse", "--no-rebind", port, port)
            .ConfigureAwait(false);
        return result is null ? waiting : ready;
    }

    private static async Task<string?> RunAsync(string adb, CancellationToken cancellation, params string[] args)
    {
        using var process = new Process
        {
            StartInfo = new ProcessStartInfo(adb)
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                ArgumentList = { "-d" },
            },
        };
        foreach (string arg in args)
            process.StartInfo.ArgumentList.Add(arg);

        try
        {
            if (!process.Start())
                return null;
        }
        catch (Win32Exception)
        {
            return null;
        }

        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellation);
        timeout.CancelAfter(TimeSpan.FromSeconds(4));
        Task<string> stdout = process.StandardOutput.ReadToEndAsync(timeout.Token);
        Task<string> stderr = process.StandardError.ReadToEndAsync(timeout.Token);
        try
        {
            await Task.WhenAll(stdout, stderr, process.WaitForExitAsync(timeout.Token)).ConfigureAwait(false);
            return process.ExitCode == 0 ? stdout.Result : null;
        }
        catch (OperationCanceledException)
        {
            try { process.Kill(); }
            catch (InvalidOperationException) { }
            catch (Win32Exception) { }
            cancellation.ThrowIfCancellationRequested();
            return null;
        }
    }

    private static string? FindAdb()
    {
        var directories = new List<string> { Path.Combine(AppContext.BaseDirectory, "platform-tools") };
        foreach (string variable in new[] { "ANDROID_HOME", "ANDROID_SDK_ROOT" })
        {
            if (Environment.GetEnvironmentVariable(variable) is { Length: > 0 } root)
                directories.Add(Path.Combine(root, "platform-tools"));
        }

        directories.Add(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Android", "Sdk", "platform-tools"));
        directories.AddRange((Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator)
            .Select(directory => directory.Trim().Trim('"')));

        return directories.Where(Path.IsPathFullyQualified)
            .Select(directory => Path.Combine(directory, "adb.exe"))
            .FirstOrDefault(File.Exists);
    }
}
