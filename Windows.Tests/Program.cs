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
        Passed("C01", "Manual IPv4 endpoint validation");
        var devices = AndroidBridge.ParseDevices("""
            List of devices attached
            copy._adb-tls-connect._tcp device model:SM_F766N
            unauthorized-device unauthorized model:Another
            physical device usb:1 model:SM_F766N
            """);
        Require(devices.Length == 2 && !devices[0].Wireless && devices[1].Wireless);
        Require(devices[0].Name == "Galaxy Z Flip7");
        Passed("C02", "USB/Wi-Fi classification, unauthorized-device filtering, and Flip7 display name");
        var services = AndroidBridge.ParseServices("""
            studio-test _adb-tls-pairing._tcp. 192.0.2.8:30123
            unrelated _adb-tls-pairing._tcp 192.0.2.9:30124
            studio-test _adb-tls-connect._tcp 192.0.2.8:30000
            """, "_adb-tls-pairing._tcp", name => name == "studio-test");
        Require(services.SequenceEqual(["192.0.2.8:30123"]));
        Passed("C04", "Pairing service filtering");
        var wifi = MirrorSession.Arguments(devices[1], new(), patched: true);
        Require(wifi.Contains("--max-fps=60") && wifi.Contains("--mouse-bind=+hbf:++++"));
        Require(MirrorSession.Arguments(devices[1], new() { VideoQuality = 3 }, patched: true).Contains("--max-fps=30"));
        var usb = MirrorSession.Arguments(devices[0], new() { AlwaysOnTop = true, Audio = false, MouseBack = false, MouseForward = false }, patched: true);
        Require(usb.Contains("--max-size=1152") && usb.Contains("--video-bit-rate=3M"));
        Require(usb.Contains("--window-borderless") && usb.Contains("--always-on-top"));
        Require(usb.Contains("--no-audio") && usb.Contains("--mouse-bind=+h-n:++++"));
        Require(usb.Contains("--no-power-on") && usb.Contains("--no-cleanup"));
        var enabled = MirrorSession.Arguments(devices[0], new() { VideoQuality = 4, KeepPhoneScreen = true }, patched: true);
        Require(enabled.Contains("--max-size=1920") && enabled.Contains("--video-bit-rate=6M"));
        Require(!enabled.Contains("--no-audio") && !enabled.Contains("--no-power-on"));
        Passed("V02", "USB/Wi-Fi automatic, high-resolution and weak-network video profiles");
        Passed("W01", "Borderless and always-on-top window arguments");
        Passed("A01", "Audio enabled/disabled arguments");
        Passed("P01", "Keep-screen-on and defer-power-on arguments");
        Passed("I01", "Mouse side buttons enabled and disabled arguments");
        Require(AndroidShell.Quote("a'b") == "'a'\\''b'");
        var grid = PatternGrid.Parse("0 0 1080 2520\n200 1500 800 2100");
        Require(grid.HasValue && grid.Value.Adjusted(.66, .25).Y == .66 &&
            Math.Abs(grid.Value.Adjusted(.66, .25).StepY / grid.Value.Adjusted(.66, .25).StepX - 1080.0 / 2520) < .0001);
        Require(PatternGrid.Parse("0 0 1080 2520\n200 1500 800 3000") == null);
        Passed("P03", "Measured pattern bounds, aspect ratio, and rejection of invalid geometry");
        const string dm = """
            <hierarchy>
              <node package="com.instagram.android" class="android.widget.EditText" resource-id="com.instagram.android:id/row_thread_composer_edittext" enabled="true" focused="true" bounds="[0,850][420,950]"/>
              <node package="com.instagram.android" enabled="true" clickable="true" text="메시지 보내기" bounds="[440,870][540,930]"/>
              <node package="com.instagram.android" enabled="true" clickable="true" text="Send" bounds="[440,100][540,160]"/>
            </hierarchy>
            """;
        Require(InstagramComposer.SendPoint(dm) == (490, 900));
        Require(InstagramComposer.SendPoint(dm.Replace("row_thread_composer_edittext", "search_edittext")) == null);
        Require(InstagramComposer.SendPoint(dm.Replace("[440,100][540,160]", "[445,870][545,930]")) == null);
        Passed("T04", "Instagram composer target selection and rejection of ambiguous controls");
        bool fixtures = args.Length == 2 && args[1] == "--qa-fixtures";
        if (args.Length == 1 || fixtures) VerifyEmulator(args[0], fixtures).GetAwaiter().GetResult();
        var app = new App();
        app.InitializeComponent();
        // StartupUri is bypassed in this test so the real XAML is created explicitly.
        var window = new MainWindow();
        Require(window.Title == "MirrorMan" && window.CurrentSettings().Width is >= 200 and <= 600);
        Require(new SetupHelp().Title == "처음 사용 도움말");
        var pairing = new PairingWindow(new AndroidBridge());
        VerifyQrImage(pairing);
        Passed("H01", "WPF main, onboarding help and pairing window initialization");
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(15));
        if (Environment.GetEnvironmentVariable("MIRRORMAN_TEST_RELEASE_FEED") == "1")
        {
            var latest = WindowsUpdates.Latest(timeout.Token).GetAwaiter().GetResult();
            Require(latest >= WindowsUpdates.Installed);
            Passed("U01", $"Live Windows release feed reports {latest}");
        }
        return 0;
    }

    private static void VerifyQrImage(PairingWindow pairing)
    {
        using var cancel = new CancellationTokenSource();
        cancel.Cancel();
        var generate = typeof(PairingWindow).GetMethod("WaitForQr",
            System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.NonPublic)!;
        var image = (System.Windows.Controls.Image)pairing.FindName("QrImage");
        (generate.Invoke(pairing, [cancel.Token]) as Task)!.GetAwaiter().GetResult();
        var first = image.Source as System.Windows.Media.Imaging.BitmapSource;
        (generate.Invoke(pairing, [cancel.Token]) as Task)!.GetAwaiter().GetResult();
        var second = image.Source as System.Windows.Media.Imaging.BitmapSource;
        Require(first is { PixelWidth: > 0 } && second is { PixelWidth: > 0 } && !SamePixels(first, second),
            "generate and replace QR image");
        Passed("C05", "QR image generation and renewal");
    }

    private static bool SamePixels(System.Windows.Media.Imaging.BitmapSource first, System.Windows.Media.Imaging.BitmapSource second)
    {
        var stride = (first.PixelWidth * first.Format.BitsPerPixel + 7) / 8;
        var a = new byte[first.PixelHeight * stride];
        first.CopyPixels(a, stride, 0);
        if (first.PixelWidth != second.PixelWidth || first.PixelHeight != second.PixelHeight ||
            first.Format != second.Format) return false;
        var b = new byte[a.Length];
        second.CopyPixels(b, stride, 0);
        return a.AsSpan().SequenceEqual(b);
    }

    private static async Task VerifyEmulator(string endpoint, bool fixtures)
    {
        Require(AndroidBridge.ValidEndpoint(endpoint));
        using var timeout = new CancellationTokenSource(TimeSpan.FromMinutes(4));
        var bridge = new AndroidBridge();
        await bridge.Prepare(timeout.Token);
        Require(bridge.Patched);
        Passed("R01", "The prepared scrcpy runtime and packaged patched client are present");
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

        Passed("C03", "Windows ADB connected and listed the virtual Android device");
        if (fixtures)
        {
            var alias = Environment.GetEnvironmentVariable("MIRRORMAN_TEST_ADB_ALIAS");
            if (!string.IsNullOrEmpty(alias)) await VerifyAlias(bridge, device, alias, timeout.Token);
            await EmulatorFixtures.Verify(bridge, device, timeout.Token);
        }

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
            Passed("V01", "Windows scrcpy received and recorded Android video");
        }
        finally
        {
            if (!engine.HasExited) engine.Kill();
            File.Delete(path);
        }

        var testFile = Path.Combine(Path.GetTempPath(), "MirrorMan-" + Guid.NewGuid().ToString("N") + ".txt");
        try
        {
            await File.WriteAllTextAsync(testFile, "MirrorMan test payload", timeout.Token);
            var file = await AndroidFileDrop.Copy(bridge, endpoint, testFile, timeout.Token);
            await AndroidFileDrop.Shell(bridge, endpoint, timeout.Token, "content", "delete", "--uri", file.Uri);
            Passed("F01", "File copied to Android Downloads and byte count verified");
        }
        finally { File.Delete(testFile); }
    }

    private static async Task VerifyAlias(AndroidBridge bridge, AndroidDevice device, string alias, CancellationToken token)
    {
        Require(AndroidBridge.ValidEndpoint(alias) && alias != device.Id, "distinct ADB alias endpoint");
        Require(!string.IsNullOrEmpty(device.Serial), "Android reports a stable device serial");
        await bridge.Adb(["connect", alias], token);
        try
        {
            var aliasSerial = await bridge.Adb(["-s", alias, "shell", "getprop", "ro.serialno"], token);
            Require(aliasSerial == device.Serial, "both endpoints point at the same test device");
            var combined = await bridge.Devices(token);
            Require(combined.Count(candidate => candidate.Serial == device.Serial) == 1, "one device for two ADB transports");
            Passed("C07", "Live duplicate ADB aliases are consolidated using their phone serial");
        }
        finally { await bridge.Adb(["disconnect", alias], token); }
    }

    internal static void Passed(string id, string description) => Console.WriteLine($"PASS {id}  {description}");

    internal static void Require(bool condition, string step = "assertion")
    {
        if (!condition) throw new InvalidOperationException($"MirrorMan verification failed: {step}.");
    }
}
