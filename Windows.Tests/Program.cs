using System.Diagnostics;
using System.IO;
using MirrorMan.Windows;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        Require(AndroidBridge.ValidEndpoint("127.0.0.1:15577"));
        Require(!AndroidBridge.ValidEndpoint("192.0.2.3:65536"));
        Require(!AndroidBridge.ValidEndpoint("example.test:5555"));
        var devices = AndroidBridge.ParseDevices("""
            List of devices attached
            copy._adb-tls-connect._tcp device model:SM_F766N
            unauthorized-device unauthorized model:Another
            physical device usb:1 model:SM_F766N
            """);
        Require(devices.Length == 2 && !devices[0].Wireless && devices[1].Wireless);
        Require(devices[0].Name == "Galaxy Z Flip7");
        var services = AndroidBridge.ParseServices("""
            studio-test _adb-tls-pairing._tcp. 192.0.2.8:30123
            unrelated _adb-tls-pairing._tcp 192.0.2.9:30124
            studio-test _adb-tls-connect._tcp 192.0.2.8:30000
            """, "_adb-tls-pairing._tcp", name => name == "studio-test");
        Require(services.SequenceEqual(["192.0.2.8:30123"]));
        var wifi = MirrorSession.Arguments(devices[1], new(), patched: true);
        Require(wifi.Contains("--max-fps=60") && wifi.Contains("--mouse-bind=+hbf:++++"));
        Require(MirrorSession.Arguments(devices[1], new() { VideoQuality = 3 }, patched: true).Contains("--max-fps=30"));
        Require(AndroidShell.Quote("a'b") == "'a'\\''b'");
        if (args.Length == 1) VerifyEmulator(args[0]).GetAwaiter().GetResult();
        var app = new App();
        app.InitializeComponent();
        // StartupUri is bypassed in this test so the real XAML is created explicitly.
        var window = new MainWindow();
        Require(window.Title == "MirrorMan" && window.CurrentSettings().Width is >= 200 and <= 600);
        Console.WriteLine("Passed WPF initialization, transport parsing, pairing service filtering, and engine profiles.");
        return 0;
    }

    private static async Task VerifyEmulator(string endpoint)
    {
        Require(AndroidBridge.ValidEndpoint(endpoint));
        using var timeout = new CancellationTokenSource(TimeSpan.FromMinutes(4));
        var bridge = new AndroidBridge();
        await bridge.Prepare(timeout.Token);
        var connected = false;
        for (var attempt = 0; attempt < 3 && !connected; attempt++)
        {
            await bridge.Adb(["connect", endpoint], timeout.Token);
            connected = await bridge.Adb(["-s", endpoint, "get-state"], timeout.Token) == "device";
            if (!connected) await Task.Delay(400, timeout.Token);
        }
        Require(connected);
        var device = (await bridge.Devices(timeout.Token)).Single(d => d.Id == endpoint);
        Require(device.Wireless);
        Require(int.TryParse(await bridge.Adb(["-s", endpoint, "shell", "getprop", "ro.build.version.sdk"], timeout.Token), out _));

        var path = Path.Combine(Path.GetTempPath(), "MirrorMan-Emulator-" + Guid.NewGuid().ToString("N") + ".mkv");
        var info = AndroidBridge.Tool(bridge.Engine, ["--serial", endpoint, "--no-window", "--no-audio", "--no-control",
            "--time-limit=3", "--record", path, "--max-size=768", "--max-fps=30"]);
        info.Environment["ADB"] = bridge.AdbPath;
        info.Environment["SCRCPY_SERVER_PATH"] = Path.Combine(Path.GetDirectoryName(bridge.Engine)!, "scrcpy-server");
        using var engine = Process.Start(info)!;
        var stdout = engine.StandardOutput.ReadToEndAsync(timeout.Token);
        var stderr = engine.StandardError.ReadToEndAsync(timeout.Token);
        try
        {
            await engine.WaitForExitAsync(timeout.Token);
            Console.WriteLine(await stdout);
            var diagnostics = await stderr;
            if (diagnostics.Length > 0) Console.WriteLine(diagnostics);
            Require(engine.ExitCode == 0 && new FileInfo(path).Length > 1024);
            Require((await File.ReadAllBytesAsync(path, timeout.Token)).Take(4).SequenceEqual(new byte[] { 0x1A, 0x45, 0xDF, 0xA3 }));
            Console.WriteLine("Windows ADB detected the virtual Android device and scrcpy recorded verified video frames.");
        }
        finally
        {
            if (!engine.HasExited) engine.Kill();
            File.Delete(path);
        }
    }

    private static void Require(bool condition)
    {
        if (!condition) throw new InvalidOperationException("MirrorMan verification failed.");
    }
}
