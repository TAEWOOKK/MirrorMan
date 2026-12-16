using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text.RegularExpressions;

namespace MirrorMan.Windows;

internal sealed record AndroidDevice(string Id, string Model, string? Serial = null)
{
    public bool Wireless => Id.Contains(':') || Id.EndsWith("._adb-tls-connect._tcp", StringComparison.Ordinal);
    public string Name => Model.StartsWith("SM-F766", StringComparison.Ordinal) ? "Galaxy Z Flip7" : Model;
    public string Label => $"{Name} · {(Wireless ? "Wi-Fi" : "USB")}";
}

internal sealed class AndroidBridge
{
    private const string Version = "5.1";
    private const string Digest = "C605B06A5875F54DCCEECC499DCEE0ECA0E3102ECFACF738660C12DBCBDC78D4";
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromMinutes(3) };
    private static readonly string PackagedEngine = Path.Combine(AppContext.BaseDirectory, "Engine", "scrcpy.exe");
    private static readonly string Runtime = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "MirrorMan", "engine", $"scrcpy-{Version}-{typeof(AndroidBridge).Assembly.GetName().Version}");
    private string? transportSnapshot;
    private IReadOnlyList<AndroidDevice> knownDevices = [];

    public string Engine => Path.Combine(Runtime, "scrcpy.exe");
    public string AdbPath => Path.Combine(Runtime, "adb.exe");
    public bool Patched => File.Exists(PackagedEngine);
    public bool Installed => File.Exists(Engine) && File.Exists(AdbPath) && File.Exists(Path.Combine(Runtime, "scrcpy-server"));

    public async Task Prepare(CancellationToken cancellation)
    {
        if (Installed) return;

        Directory.CreateDirectory(Path.GetDirectoryName(Runtime)!);
        var work = Runtime + "." + Guid.NewGuid().ToString("N");
        Directory.CreateDirectory(work);
        try
        {
            var archive = Path.Combine(work, "engine.zip");
            using var response = await Http.GetAsync(
                $"https://github.com/Genymobile/scrcpy/releases/download/v{Version}/scrcpy-win64-v{Version}.zip",
                HttpCompletionOption.ResponseHeadersRead, cancellation);
            response.EnsureSuccessStatusCode();
            await using (var output = File.Create(archive))
                await response.Content.CopyToAsync(output, cancellation);
            await using (var input = File.OpenRead(archive))
            {
                var hash = Convert.ToHexString(await SHA256.HashDataAsync(input, cancellation));
                if (hash != Digest) throw new IOException("연결 도구의 체크섬이 일치하지 않아요.");
            }
            await Task.Run(() => ZipFile.ExtractToDirectory(archive, work), cancellation);
            var extracted = Path.Combine(work, $"scrcpy-win64-v{Version}");
            if (Patched) File.Copy(PackagedEngine, Path.Combine(extracted, "scrcpy.exe"), overwrite: true);
            try { Directory.Move(extracted, Runtime); }
            catch (IOException) when (Installed) { }
            if (!Installed) throw new IOException("Android 연결 도구를 준비하지 못했어요.");
        }
        finally
        {
            try { Directory.Delete(work, recursive: true); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }

    public static ProcessStartInfo Tool(string path, IReadOnlyList<string> args, bool input = false) =>
        Configure(new ProcessStartInfo(path) {
            WorkingDirectory = Path.GetDirectoryName(path)!,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            RedirectStandardInput = input
        }, args);

    private static ProcessStartInfo Configure(ProcessStartInfo info, IReadOnlyList<string> args)
    {
        foreach (var key in new[] { "ADB_SERVER_SOCKET", "ANDROID_ADB_SERVER_ADDRESS", "ANDROID_ADB_SERVER_PORT", "ANDROID_SERIAL" })
            info.Environment.Remove(key);
        foreach (var arg in args) info.ArgumentList.Add(arg);
        return info;
    }

    public async Task<string> Adb(IReadOnlyList<string> arguments, CancellationToken cancellation, string? input = null, int seconds = 5)
    {
        using var process = Process.Start(Tool(AdbPath, arguments, input != null)) ?? throw new IOException("ADB를 시작할 수 없어요.");
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(cancellation);
        deadline.CancelAfter(TimeSpan.FromSeconds(seconds));
        var output = process.StandardOutput.ReadToEndAsync(deadline.Token);
        var error = process.StandardError.ReadToEndAsync(deadline.Token);
        try
        {
            if (input != null)
            {
                await process.StandardInput.WriteLineAsync(input.AsMemory(), deadline.Token);
                process.StandardInput.Close();
            }
            await process.WaitForExitAsync(deadline.Token);
            var result = await output;
            var errors = await error;
            return string.IsNullOrWhiteSpace(result) ? errors.Trim() : result.Trim();
        }
        catch (OperationCanceledException) when (!cancellation.IsCancellationRequested) { return ""; }
        finally
        {
            if (!process.HasExited)
            {
                try { process.Kill(entireProcessTree: true); }
                catch (InvalidOperationException) { }
            }
        }
    }

    public async Task<IReadOnlyList<AndroidDevice>> Devices(CancellationToken cancellation)
    {
        var output = await Adb(["devices", "-l"], cancellation, seconds: 3);
        if (!output.Contains("List of devices attached", StringComparison.Ordinal)) return knownDevices;
        var transports = ParseDevices(output);
        var snapshot = string.Join('\n', transports.Select(d => $"{d.Id}\t{d.Model}"));
        if (snapshot == transportSnapshot) return knownDevices;

        var resolved = await Task.WhenAll(transports.Select(async d =>
        {
            var serial = await Adb(["-s", d.Id, "shell", "getprop", "ro.serialno"], cancellation, seconds: 2);
            return Regex.IsMatch(serial, "^[a-zA-Z0-9_-]+$") ? d with { Serial = serial } : d;
        }));
        knownDevices = resolved.DistinctBy(d => d.Serial ?? d.Id).ToArray();
        transportSnapshot = snapshot;
        return knownDevices;
    }

    internal static AndroidDevice[] ParseDevices(string output) =>
        output.Split('\n').Select(line => line.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries))
            .Where(fields => fields.Length >= 2 && fields[1] == "device")
            .Select(fields => new AndroidDevice(fields[0],
                (fields.FirstOrDefault(x => x.StartsWith("model:", StringComparison.Ordinal))?[6..] ?? "Android").Replace('_', '-')))
            .OrderBy(d => d.Wireless).ThenBy(d => d.Id, StringComparer.Ordinal).ToArray();

    internal static bool ValidEndpoint(string value)
    {
        var parts = value.Split(':');
        return parts.Length == 2 && parts[0].Split('.').Length == 4 &&
            IPAddress.TryParse(parts[0], out var ip) && ip.AddressFamily == AddressFamily.InterNetwork &&
            ushort.TryParse(parts[1], out var port) && port > 0;
    }

    internal static string[] ParseServices(string output, string service, Func<string, bool> names) =>
        output.Split('\n').Select(line => line.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries))
            .Where(fields => fields.Length == 3 && fields[1].TrimEnd('.') == service &&
                names(fields[0].TrimEnd('.')) && ValidEndpoint(fields[2]))
            .Select(fields => fields[2]).Distinct().ToArray();

    public Task<string> Services(CancellationToken cancellation) => Adb(["mdns", "services"], cancellation, seconds: 2);

    public async Task<string> Pair(string address, string code, CancellationToken cancellation)
    {
        if (!ValidEndpoint(address)) throw new IOException("폰에 표시된 페어링 주소를 확인하세요.");
        var response = await Adb(["pair", address], cancellation, code, seconds: 8);
        if (!response.Contains("Successfully paired", StringComparison.Ordinal))
            throw new IOException("페어링에 실패했어요. 폰의 페어링 화면을 열고 다시 시도하세요.");

        var host = address.Split(':')[0] + ":";
        var id = Regex.Match(response, @"\[guid=([^\]\s]+)\]").Groups[1].Value;
        var deadline = Stopwatch.StartNew();
        var attempted = new HashSet<string>();
        while (deadline.Elapsed < TimeSpan.FromSeconds(3))
        {
            var devices = ParseDevices(await Adb(["devices", "-l"], cancellation, seconds: 2));
            if (devices.Any(d => d.Id.StartsWith(host, StringComparison.Ordinal) ||
                id.Length > 0 && d.Id == id + "._adb-tls-connect._tcp")) break;
            var services = await Services(cancellation);
            var endpoints = ParseServices(services, "_adb-tls-connect._tcp", name => id.Length == 0 || name == id);
            foreach (var endpoint in endpoints.Where(e => e.StartsWith(host, StringComparison.Ordinal) && attempted.Add(e)))
                await Adb(["connect", endpoint], cancellation, seconds: 2);
            await Task.Delay(250, cancellation);
        }
        return "페어링을 완료했어요. 연결되면 기기 목록에 표시됩니다.";
    }
}
