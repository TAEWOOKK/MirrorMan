using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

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
    private bool screenOff, guideVisible, automaticGuide, waitingForUnlock, turnScreenOff;
    private bool powerUpdatedByUser;
    private bool? isPatternCredential;
    private bool patternDismissed;
    private bool wasFocused;
    private PatternGrid patternGrid;
    private Task? monitor;
    private KakaoKeyboard? kakaoKeyboard;
    private bool ready;

    public event Action<string>? Status;
    public event Action? Ended;
    public bool CanWakePhone => screenOff || waitingForUnlock;
    public bool GuideVisible => guideVisible;
    public PatternGrid GuideGrid => patternGrid;

    public MirrorSession(AndroidBridge bridge, AndroidDevice device, Preferences options)
    {
        this.bridge = bridge;
        this.device = device;
        this.options = options;
        patternGrid = PatternGrid.For(device);
        turnScreenOff = !options.KeepPhoneScreen;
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
            ready = true;
            Status?.Invoke("미러링 중");
            if (bridge.Patched)
            {
                _ = Perform(() => { UpdateKakaoKeyboard(); return Task.CompletedTask; });
                _ = WatchPhone();
            }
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
        UpdateKakaoKeyboard();
        if (automaticGuide && !updated.AutoPatternGuide)
        {
            automaticGuide = false;
            WritePattern(false);
        }
        else if (guideVisible) WritePattern(true);
    }

    private void UpdateKakaoKeyboard()
    {
        if (ready && options.KakaoKeyboard)
        {
            kakaoKeyboard ??= new(bridge.AdbPath, device.Id);
        }
        else
        {
            kakaoKeyboard?.Dispose();
            kakaoKeyboard = null;
        }
    }

    public void SetOpacity(double value)
    {
        if (bridge.Patched && Directory.Exists(exchange)) Write("opacity", Number(Math.Clamp(value, .35, 1)));
    }

    public Task SetPower() => Perform(async () =>
    {
        if (CanWakePhone) await Wake();
        else
        {
            powerUpdatedByUser = true;
            if (await Locked() == false) WritePower(false);
            else
            {
                turnScreenOff = true;
                waitingForUnlock = true;
                Status?.Invoke("폰에서 잠금을 풀면 폰 화면을 끌게요.");
            }
        }
    });

    private async Task Wake()
    {
        powerUpdatedByUser = true;
        waitingForUnlock = false;
        turnScreenOff = false;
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
            automaticGuide = false;
            WritePattern(false);
            return;
        }
        patternDismissed = false;
        if (await Locked() != true)
        {
            Status?.Invoke("휴대전화가 잠겨 있을 때 패턴 가이드를 사용할 수 있어요.");
            return;
        }
        patternGrid = await MeasurePattern() ?? PatternGrid.For(device);
        automaticGuide = false;
        WritePattern(true);
        Status?.Invoke("미러링 창의 점을 따라 드래그하세요.");
    });

    private void WritePattern(bool visible)
    {
        var grid = patternGrid.Adjusted(options.PatternCenter, options.PatternGap);
        guideVisible = visible;
        Write("guide", $"{++guideRevision} {(visible ? 1 : 0)} {Number(grid.X)} {Number(grid.Y)} {Number(grid.StepX)} {Number(grid.StepY)} {(options.ShowPatternTrace ? 1 : 0)}");
    }

    private async Task<bool> PatternPrompt() => (await Shell(
        "dumpsys activity service com.android.systemui/.SystemUIService KeyguardSecUpdateMonitorImpl | grep -m 1 'mPrimaryBouncerFullyShown=true'",
        lifetime.Token)).Length > 0;

    private async Task TrackPattern()
    {
        if (!options.AutoPatternGuide) return;
        if (!await PatternPrompt())
        {
            if (automaticGuide && guideVisible) WritePattern(false);
            automaticGuide = false;
            patternDismissed = false;
            isPatternCredential = null;
            return;
        }
        if (guideVisible || patternDismissed) return;
        isPatternCredential ??= (await Shell("""
            user=$(am get-current-user) &&
            dumpsys lock_settings 2>/dev/null | awk -v user="$user" '
            $1 == "User" && $2 ~ /^[0-9]+$/ && NF == 2 { current = ($2 == user) }
            current && $1 == "CredentialType:" { print $2; exit }'
            """, lifetime.Token)) == "PATTERN";
        if (isPatternCredential != true) return;
        var measured = await MeasurePattern();
        if (!options.AutoPatternGuide || guideVisible || patternDismissed || !await PatternPrompt()) return;
        patternGrid = measured ?? PatternGrid.For(device);
        automaticGuide = true;
        WritePattern(true);
        Status?.Invoke("패턴 입력 화면을 감지했어요.");
    }

    private async Task WatchPhone()
    {
        try
        {
            while (!lifetime.IsCancellationRequested)
            {
                var locked = await Locked();
                if (locked is bool actual) Write("lock", actual ? "1" : "0");
                if (locked == false)
                {
                    patternDismissed = false;
                    automaticGuide = false;
                    isPatternCredential = null;
                    waitingForUnlock = false;
                    if (guideVisible) WritePattern(false);
                    if (turnScreenOff) { WritePower(false); turnScreenOff = false; }
                }
                else if (locked == true)
                {
                    if (turnScreenOff && !powerUpdatedByUser && !waitingForUnlock)
                    {
                        waitingForUnlock = true;
                        Status?.Invoke("폰에서 잠금을 풀면 폰 화면을 끌게요.");
                    }
                    await TrackPattern();
                }

                var focused = OwnWindowFocused();
                if (options.KakaoAway && wasFocused && !focused && locked == false &&
                    ForegroundIs(await Foreground(), "com.kakao.talk") && !OwnWindowFocused())
                {
                    await Shell("input keyevent KEYCODE_HOME", lifetime.Token);
                }
                wasFocused = focused;
                await Task.Delay(locked == true ? 750 : 1500, lifetime.Token);
            }
        }
        catch (OperationCanceledException) { }
        catch (IOException error) { Status?.Invoke(error.Message); }
    }

    private bool OwnWindowFocused()
    {
        GetWindowThreadProcessId(GetForegroundWindow(), out var pid);
        return pid == Environment.ProcessId || pid == process?.Id;
    }

    [LibraryImport("user32.dll")] private static partial IntPtr GetForegroundWindow();
    [LibraryImport("user32.dll")] private static partial uint GetWindowThreadProcessId(IntPtr hwnd, out uint id);

    private async Task<bool?> Locked()
    {
        var line = await Shell("dumpsys trust | grep -m 1 '(current):'", lifetime.Token);
        var check = Regex.Match(line, @"\bdeviceLocked=([01])\b");
        return check.Success ? check.Groups[1].Value == "1" : null;
    }

    private async Task<PatternGrid?> MeasurePattern()
    {
        const string command = """
            file=$(mktemp /data/local/tmp/mirrorman-pattern.XXXXXXXX) || exit 1
            trap 'rm -f "$file"' 0
            uiautomator dump "$file" >/dev/null 2>&1 || exit 1
            awk '{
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
            }' "$file"
            """;
        return PatternGrid.Parse(await Shell(command, lifetime.Token));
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
        var dump = await bridge.Adb(["-s", device.Id, "exec-out", "uiautomator", "dump", "/dev/tty"],
            lifetime.Token, seconds: 4);
        if (sendRevision != revision) return;
        if (InstagramComposer.SendPoint(dump) is not { } point ||
            !ForegroundIs(await Foreground(), "com.instagram.android") || sendRevision != revision)
        {
            if (sendRevision == revision) Status?.Invoke("인스타 DM 전송 버튼을 확인하지 못했어요. 화면에서 직접 눌러주세요.");
            return;
        }
        sendRevision = null;
        await Shell($"input tap {point.X} {point.Y}", lifetime.Token);
    }

    private async Task DropFile(string path)
    {
        var file = await AndroidFileDrop.Copy(bridge, device.Id, path, lifetime.Token);
        if (!options.KakaoFileShare) Status?.Invoke("폰의 다운로드 → MirrorMan에 파일을 복사했어요.");
        else if (await file.OpenKakao(bridge, device.Id, lifetime.Token)) Status?.Invoke("카톡 공유 화면에서 채팅방을 선택하세요.");
        else Status?.Invoke("파일은 복사했어요. 카톡에서 다운로드 → MirrorMan의 파일을 첨부하세요.");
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
        kakaoKeyboard?.Dispose();
        kakaoKeyboard = null;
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
