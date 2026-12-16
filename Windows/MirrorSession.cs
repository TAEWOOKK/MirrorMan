using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml.Linq;

namespace MirrorMan.Windows;

internal sealed partial class MirrorSession : IDisposable
{
    private readonly AndroidBridge bridge;
    private readonly AndroidDevice device;
    private readonly CancellationTokenSource lifetime = new();
    private readonly string exchange = Path.Combine(Path.GetTempPath(), "MirrorMan", Guid.NewGuid().ToString("N"));
    private Process? process;
    private Preferences options;
    private string? sendRevision;
    private ulong powerRevision, guideRevision;
    private bool screenOff, guideVisible;
    private bool patternDismissed;
    private bool wasFocused;
    private readonly (double X, double Y, double StepX, double StepY) flipGrid =
        (539.5 / 1080, 1859.5 / 2520, 223.0 / 1080, 223.0 / 2520);
    private (double X, double Y, double StepX, double StepY)? patternGrid;
    private Task? monitor;

    public event Action<string>? Status;
    public event Action? Ended;
    public bool ScreenOff => screenOff;

    public MirrorSession(AndroidBridge bridge, AndroidDevice device, Preferences options)
    {
        this.bridge = bridge;
        this.device = device;
        this.options = options;
    }

    public async Task Start(CancellationToken token)
    {
        if (await bridge.Adb(["-s", device.Id, "get-state"], token, seconds: 3) != "device")
            throw new IOException("선택한 휴대전화가 연결되어 있지 않아요.");
        Directory.CreateDirectory(exchange);
        var args = Arguments(device, options, bridge.Patched);
        if (options.Placement == 0)
        {
            var display = await Shell("wm size", token);
            var bounds = Regex.Matches(display, @"(\d+)x(\d+)").LastOrDefault();
            var ratio = bounds != null && int.TryParse(bounds.Groups[1].Value, out var width) && width > 0 &&
                int.TryParse(bounds.Groups[2].Value, out var height) ? (double)height / width : 2.33;
            var area = System.Windows.SystemParameters.WorkArea;
            var dpi = System.Windows.Media.VisualTreeHelper.GetDpi(System.Windows.Application.Current.MainWindow);
            var usableHeight = (int)(area.Height * dpi.DpiScaleY);
            var widthPx = Math.Min(Math.Clamp(options.Width, 200, 600), Math.Max(100, (int)((usableHeight - 55) / ratio)));
            args.AddRange([$"--window-width={widthPx}", $"--window-x={(int)(area.Left * dpi.DpiScaleX) + 12}",
                $"--window-y={(int)(area.Bottom * dpi.DpiScaleY) - (int)(widthPx * ratio) - 45}"]);
        }
        else args.Add($"--window-width={Math.Clamp(options.Width, 200, 600)}");

        if (options.Audio && int.TryParse(await Shell("getprop ro.build.version.sdk", token), out var sdk) && sdk >= 33)
            args.Add("--audio-dup");

        var info = AndroidBridge.Tool(bridge.Engine, args);
        info.Environment["ADB"] = bridge.AdbPath;
        info.Environment["SCRCPY_SERVER_PATH"] = Path.Combine(Path.GetDirectoryName(bridge.Engine)!, "scrcpy-server");
        if (bridge.Patched)
        {
            info.Environment["SIDEFLIP_OPACITY_FILE"] = Channel("opacity");
            info.Environment["SIDEFLIP_OPACITY"] = Number(options.Opacity);
            info.Environment["SIDEFLIP_POWER_FILE"] = Channel("power");
            info.Environment["SIDEFLIP_GUIDE_FILE"] = Channel("guide");
            info.Environment["SIDEFLIP_ENTER_FILE"] = Channel("enter");
            info.Environment["SIDEFLIP_ENTER_ENABLED_FILE"] = Channel("enter-enabled");
            info.Environment["SIDEFLIP_WAKE_LOCK_FILE"] = Channel("lock");
            if (options.WakeKey < 3) info.Environment["SIDEFLIP_WAKE_KEY"] = options.WakeKey switch { 1 => "f6", 2 => "f8", _ => "space" };
            if (options.Hangul) info.Environment["SIDEFLIP_HANGUL"] = "1";
            if (options.StableTyping) info.Environment["SIDEFLIP_STABLE_TYPING"] = "1";
            if (options.EscapeBack) info.Environment["SIDEFLIP_ESCAPE"] = "1";
            info.Environment["SIDEFLIP_FILE_DROP"] = "1";
            SetOpacity(options.Opacity);
            Update(options);
        }
        Status?.Invoke("미러링 화면을 여는 중…");
        process = Process.Start(info) ?? throw new IOException("미러링 엔진을 시작하지 못했어요.");
        monitor = Observe(process);
    }

    internal static List<string> Arguments(AndroidDevice phone, Preferences prefs, bool patched)
    {
        var args = new List<string> { "--serial", phone.Id, "--window-title=MirrorMan · Android",
            "--window-borderless", "--keyboard=uhid", "--shortcut-mod=ralt" };
        var quality = prefs.VideoQuality == 0 ? phone.Wireless ? 2 : 1 : prefs.VideoQuality;
        var (size, fps, rate) = quality switch
        {
            1 => (1152, 60, "3M"),
            3 => (768, 30, "1M"),
            4 => (1920, 60, "6M"),
            _ => (768, 60, "1M")
        };
        args.AddRange([$"--max-size={size}", $"--max-fps={fps}", $"--video-bit-rate={rate}"]);
        if (!prefs.Audio) args.Add("--no-audio");
        if (prefs.AlwaysOnTop) args.Add("--always-on-top");
        if (!prefs.KeepPhoneScreen)
        {
            args.Add("--no-power-on");
            args.Add(patched ? "--no-cleanup" : "--turn-screen-off");
        }
        var forward = patched && prefs.MouseForward ? 'f' : 'n';
        args.Add($"--mouse-bind=+h{(prefs.MouseBack ? 'b' : '-')}{forward}:++++");
        return args;
    }

    private async Task Observe(Process engine)
    {
        try
        {
            var errors = Drain(engine.StandardError);
            while (await engine.StandardOutput.ReadLineAsync(lifetime.Token) is { } line)
                Handle(line);
            await errors;
            await engine.WaitForExitAsync(lifetime.Token);
            Status?.Invoke(engine.ExitCode == 0 ? "미러링이 종료됐어요." : "미러링 연결이 끊겼어요.");
        }
        catch (OperationCanceledException) { }
        finally
        {
            if (!engine.HasExited)
            {
                try { engine.Kill(entireProcessTree: true); } catch (InvalidOperationException) { }
            }
            Ended?.Invoke();
        }
    }

    private async Task Drain(StreamReader output)
    {
        while (await output.ReadLineAsync(lifetime.Token) is { } line)
            if (line.StartsWith("ERROR:", StringComparison.Ordinal)) Status?.Invoke(line[6..].Trim());
    }

    private void Handle(string line)
    {
        if (line == "SIDEFLIP_READY" || !bridge.Patched && line.StartsWith("INFO: Renderer", StringComparison.Ordinal))
        {
            Status?.Invoke("미러링 중");
            if (bridge.Patched) _ = WatchPhone();
        }
        else if (line == "SIDEFLIP_WAKE") _ = Perform(Wake);
        else if (line == "SIDEFLIP_ENTER_CANCEL") sendRevision = null;
        else if (line.StartsWith("SIDEFLIP_ENTER ", StringComparison.Ordinal))
        {
            sendRevision = line[15..];
            var revision = sendRevision;
            _ = Perform(() => ResolveEnter(revision));
        }
        else if (line.StartsWith("SIDEFLIP_SEND_ACCEPTED ", StringComparison.Ordinal))
        {
            var revision = line[23..];
            _ = Perform(() => SendInstagram(revision));
        }
        else if (line.StartsWith("SIDEFLIP_DROP ", StringComparison.Ordinal))
        {
            var path = Encoding.UTF8.GetString(Convert.FromHexString(line[14..]));
            if (Path.IsPathFullyQualified(path) && File.Exists(path))
                _ = Perform(() => DropFile(path));
        }
    }

    private async Task Perform(Func<Task> action)
    {
        try { await action(); }
        catch (OperationCanceledException) { }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidOperationException)
        {
            Status?.Invoke(error.Message);
        }
    }

    public void Update(Preferences updated)
    {
        options = updated;
        if (!bridge.Patched || !Directory.Exists(exchange)) return;
        var enabled = Channel("enter-enabled");
        if (updated.KakaoEnter || updated.InstagramEnter) Write("enter-enabled", "");
        else File.Delete(enabled);
        if (guideVisible) WritePattern(true);
    }

    public void SetOpacity(double value)
    {
        if (bridge.Patched && Directory.Exists(exchange)) Write("opacity", Number(Math.Clamp(value, .35, 1)));
    }

    public Task SetPower() => Perform(async () =>
    {
        if (screenOff) await Wake();
        else if (await Locked() == false) WritePower(false);
        else Status?.Invoke("폰에서 잠금을 푼 뒤 화면 끄기를 다시 눌러주세요.");
    });

    private async Task Wake()
    {
        await Shell("input keyevent KEYCODE_WAKEUP", lifetime.Token);
        WritePower(true);
    }

    private void WritePower(bool on)
    {
        if (!bridge.Patched) return;
        Write("power", $"{++powerRevision} {(on ? 1 : 0)}");
        screenOff = !on;
        Status?.Invoke(on ? "폰 화면을 켰어요." : "폰 화면을 껐어요.");
    }

    public Task TogglePattern() => Perform(async () =>
    {
        if (guideVisible)
        {
            patternDismissed = true;
            WritePattern(false);
            return;
        }
        patternDismissed = false;
        if (await Locked() != true)
        {
            Status?.Invoke("휴대전화가 잠겨 있을 때 패턴 가이드를 사용할 수 있어요.");
            return;
        }
        patternGrid = await MeasurePattern();
        if (patternGrid == null && device.Name != "Galaxy Z Flip7")
        {
            Status?.Invoke("패턴 점 위치를 확인하지 못했어요. 휴대전화에서 직접 입력하세요.");
            return;
        }
        patternGrid ??= flipGrid;
        WritePattern(true);
        Status?.Invoke("미러링 창의 점을 따라 드래그하세요.");
    });

    private void WritePattern(bool visible)
    {
        if (patternGrid is not { } grid) return;
        guideVisible = visible;
        Write("guide", $"{++guideRevision} {(visible ? 1 : 0)} {Number(grid.X)} {Number(grid.Y)} {Number(grid.StepX)} {Number(grid.StepY)} {(options.ShowPatternTrace ? 1 : 0)}");
    }

    private async Task WatchPhone()
    {
        var turnScreenOff = !options.KeepPhoneScreen;
        string? imeSetting = null;
        try
        {
            while (!lifetime.IsCancellationRequested)
            {
                var locked = await Locked();
                if (locked is bool actual) Write("lock", actual ? "1" : "0");
                if (locked == false)
                {
                    patternDismissed = false;
                    if (guideVisible) WritePattern(false);
                    if (turnScreenOff) { WritePower(false); turnScreenOff = false; }
                }
                else if (locked == true && !guideVisible && !patternDismissed && device.Name == "Galaxy Z Flip7")
                {
                    var prompt = await Shell("dumpsys activity service com.android.systemui/.SystemUIService KeyguardSecUpdateMonitorImpl | grep -m 1 'mPrimaryBouncerFullyShown=true'", lifetime.Token);
                    if (prompt.Length > 0 && await MeasurePattern() is { } measured)
                    {
                        patternGrid = measured;
                        WritePattern(true);
                    }
                }

                var focused = OwnWindowFocused();
                if (options.KakaoKeyboard || imeSetting != null || (options.KakaoAway && wasFocused && !focused))
                {
                    var activity = await Foreground();
                    if (ForegroundIs(activity, "com.kakao.talk"))
                    {
                        if (options.KakaoAway && wasFocused && !focused && locked == false)
                        {
                            await Shell("input keyevent KEYCODE_HOME", lifetime.Token);
                        }
                        if (options.KakaoKeyboard && locked == false && imeSetting == null)
                        {
                            var original = await Shell("settings get secure show_ime_with_hard_keyboard", lifetime.Token);
                            if (original is "1" or "null")
                            {
                                imeSetting = original;
                                await Shell("settings put secure show_ime_with_hard_keyboard 0", lifetime.Token);
                            }
                        }
                    }
                    else if (imeSetting != null)
                    {
                        await RestoreIme(imeSetting, lifetime.Token);
                        imeSetting = null;
                    }
                    if ((!options.KakaoKeyboard || locked != false) && imeSetting != null)
                    {
                        await RestoreIme(imeSetting, lifetime.Token);
                        imeSetting = null;
                    }
                }
                wasFocused = focused;
                await Task.Delay(locked == true ? 750 : 1500, lifetime.Token);
            }
        }
        catch (OperationCanceledException) { }
        catch (IOException error) { Status?.Invoke(error.Message); }
        finally
        {
            if (imeSetting != null)
                try { await RestoreIme(imeSetting, CancellationToken.None); } catch (IOException) { }
        }
    }

    private bool OwnWindowFocused()
    {
        GetWindowThreadProcessId(GetForegroundWindow(), out var pid);
        return pid == Environment.ProcessId || pid == process?.Id;
    }

    [LibraryImport("user32.dll")] private static partial IntPtr GetForegroundWindow();
    [LibraryImport("user32.dll")] private static partial uint GetWindowThreadProcessId(IntPtr hwnd, out uint id);

    private async Task RestoreIme(string previous, CancellationToken token)
    {
        var value = await Shell("settings get secure show_ime_with_hard_keyboard", token);
        if (value == "0") await Shell(previous == "null" ? "settings delete secure show_ime_with_hard_keyboard" :
            "settings put secure show_ime_with_hard_keyboard 1", token);
    }

    private async Task<bool?> Locked()
    {
        var line = await Shell("dumpsys trust | grep -m 1 '(current):'", lifetime.Token);
        var check = Regex.Match(line, @"\bdeviceLocked=([01])\b");
        return check.Success ? check.Groups[1].Value == "1" : null;
    }

    private async Task<(double, double, double, double)?> MeasurePattern()
    {
        const string command = """
            uiautomator dump /dev/tty 2>/dev/null | awk '{
              gsub(/<node /, "\n<node "); n = split($0, a, "\n")
              for (i=1; i<=n; i++) {
                if (a[i] !~ /^<node /) continue
                if (!root) root=b(a[i])
                if (a[i] ~ /resource-id="com.android.systemui:id\/(lockPatternView|lock_pattern_view)"/) {
                  print root; print b(a[i]); exit
                }
              }
            } function b(node, v) {
              if (!match(node, /bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"/)) return ""
              v=substr(node,RSTART,RLENGTH); gsub(/[^0-9]+/," ",v); return v
            }'
            """;
        var values = Regex.Matches(await Shell(command, lifetime.Token), @"\d+").Select(x => double.Parse(x.Value, CultureInfo.InvariantCulture)).ToArray();
        if (values.Length != 8) return null;
        var width = values[2] - values[0];
        var height = values[3] - values[1];
        if (width <= 0 || height <= width || values[4] < values[0] || values[5] < values[1] ||
            values[6] > values[2] || values[7] > values[3]) return null;
        var stepX = (values[6] - values[4]) / (3 * width);
        var stepY = (values[7] - values[5]) / (3 * height);
        return stepX is >= .05 and <= .40 && stepY is >= .02 and <= .30
            ? (((values[4] + values[6]) / 2 - values[0]) / width, ((values[5] + values[7]) / 2 - values[1]) / height, stepX, stepY) : null;
    }

    private Task<string> Foreground() => Shell(
        "dumpsys activity activities | grep -m 1 'topResumedActivity=' || dumpsys activity activities | grep 'mResumedActivity:'",
        lifetime.Token, 2);
    private static bool ForegroundIs(string activity, string package) => activity.Split('\n').Length == 1 && activity.Contains($" {package}/", StringComparison.Ordinal);

    private async Task ResolveEnter(string revision)
    {
        var current = await Foreground();
        if (revision != sendRevision) return;
        var mode = options.InstagramEnter && ForegroundIs(current, "com.instagram.android") ? 2 :
            options.KakaoEnter && ForegroundIs(current, "com.kakao.talk") ? 1 : 0;
        Write("enter", $"{revision} {mode}");
    }

    private async Task SendInstagram(string revision)
    {
        if (sendRevision != revision || !options.InstagramEnter) return;
        var dump = await Shell("uiautomator dump /dev/tty", lifetime.Token, 3);
        if (sendRevision != revision) return;
        var rangeStart = dump.IndexOf("<hierarchy", StringComparison.Ordinal);
        var rangeEnd = dump.LastIndexOf("</hierarchy>", StringComparison.Ordinal);
        if (rangeStart < 0 || rangeEnd < rangeStart) return;
        var xml = XDocument.Parse(dump[rangeStart..(rangeEnd + 12)]);
        var nodes = xml.Descendants("node").Where(node => (string?)node.Attribute("package") == "com.instagram.android").ToArray();
        if (!nodes.Any(node => (string?)node.Attribute("focused") == "true" &&
            ((string?)node.Attribute("class"))?.EndsWith("EditText", StringComparison.Ordinal) == true)) return;
        var targets = nodes.Where(node => (string?)node.Attribute("clickable") == "true" &&
            (string?)node.Attribute("enabled") == "true" &&
            new[] { (string?)node.Attribute("content-desc"), (string?)node.Attribute("text") }
                .Any(label => label is "Send" or "보내기" or "전송")).Take(2).ToArray();
        if (targets.Length != 1) return;
        var bounds = Regex.Matches((string?)targets[0].Attribute("bounds") ?? "", @"\d+").Select(m => int.Parse(m.Value)).ToArray();
        if (bounds.Length != 4 || !ForegroundIs(await Foreground(), "com.instagram.android") || sendRevision != revision) return;
        sendRevision = null;
        await Shell($"input tap {(bounds[0] + bounds[2]) / 2} {(bounds[1] + bounds[3]) / 2}", lifetime.Token);
    }

    private async Task DropFile(string path)
    {
        const string download = "content://media/external_primary/downloads";
        var name = Path.GetFileName(path);
        var directory = $"Download/MirrorMan/{Guid.NewGuid():N}/";
        Func<string, string> quote = AndroidShell.Quote;
        var type = "application/octet-stream";
        var insert = await Shell($"content insert --uri {download} --bind {quote("_display_name:s:" + name)} --bind mime_type:s:{type} --bind {quote("relative_path:s:" + directory)} --bind is_pending:i:1", lifetime.Token);
        if (insert.Contains("Error", StringComparison.OrdinalIgnoreCase)) throw new IOException("폰에 파일을 준비하지 못했어요.");
        var row = await Shell($"content query --uri '{download}?includePending=1' --projection _id --where {quote($"relative_path='{directory}'")}", lifetime.Token);
        var match = Regex.Match(row, @"\b_id=(\d+)\b");
        if (!match.Success) throw new IOException("폰에 파일을 준비하지 못했어요.");
        var uri = download + "/" + match.Groups[1].Value;
        bool published = false;
        try
        {
            await using var contents = File.OpenRead(path);
            await AndroidShell.Upload(bridge.AdbPath, device.Id, uri, contents, lifetime.Token);
            var result = await Shell($"content update --uri {uri} --bind is_pending:i:0", lifetime.Token);
            if (result.Contains("Error", StringComparison.OrdinalIgnoreCase)) throw new IOException("파일의 게시를 완료하지 못했어요.");
            published = true;
            if (options.KakaoFileShare)
                await Shell($"am start -a android.intent.action.SEND -d {uri} -t {type} --eu android.intent.extra.STREAM {uri} --grant-read-uri-permission -p com.kakao.talk", lifetime.Token);
            Status?.Invoke("폰의 다운로드 → MirrorMan에 파일을 복사했어요.");
        }
        finally
        {
            if (!published) await Shell($"content delete --uri {uri}", CancellationToken.None);
        }
    }

    private Task<string> Shell(string command, CancellationToken token, int seconds = 4) =>
        bridge.Adb(["-s", device.Id, "shell", command], token, seconds: seconds);

    private string Channel(string name) => Path.Combine(exchange, name);
    private static string Number(double value) => value.ToString("0.####", CultureInfo.InvariantCulture);

    private void Write(string name, string value)
    {
        var destination = Channel(name);
        var staging = destination + "." + Guid.NewGuid().ToString("N");
        File.WriteAllText(staging, value);
        try
        {
            for (var retries = 0; ; retries++)
            {
                try { File.Move(staging, destination, overwrite: true); break; }
                catch (IOException) when (retries < 3) { Thread.Sleep(3); }
            }
        }
        finally { File.Delete(staging); }
    }

    public void Dispose()
    {
        if (lifetime.IsCancellationRequested) return;
        if (process is { } active && !active.HasExited)
        {
            try
            {
                if (!active.CloseMainWindow()) active.Kill(entireProcessTree: true);
            }
            catch (InvalidOperationException) { }
        }
        lifetime.Cancel();
        _ = Cleanup();
    }

    private async Task Cleanup()
    {
        if (monitor != null) await monitor;
        process?.Dispose();
        try { Directory.Delete(exchange, recursive: true); }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }
}
