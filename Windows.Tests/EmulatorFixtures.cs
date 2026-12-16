using System.IO;
using System.Reflection;
using MirrorMan.Windows;
using static Program;

internal static class EmulatorFixtures
{
    public static async Task Verify(AndroidBridge bridge, AndroidDevice device, CancellationToken token)
    {
        async Task<string> Shell(params string[] args) =>
            await AndroidFileDrop.Shell(bridge, device.Id, token, args);

        Require(await Shell("getprop", "ro.kernel.qemu") == "1", "fixture tests require an emulator");
        const string kakao = "com.kakao.talk";
        const string instagram = "com.instagram.android";
        foreach (var package in new[] { kakao, instagram })
        {
            var dump = await Shell("dumpsys", "package", package);
            Require(dump.Contains(package + "/lab.Fixture", StringComparison.Ordinal), $"test fixture installed for {package}");
        }

        using var session = new MirrorSession(bridge, device, new() { KakaoEnter = true, InstagramEnter = true });
        var folder = (string)typeof(MirrorSession).GetField("exchange", BindingFlags.Instance | BindingFlags.NonPublic)!.GetValue(session)!;
        Directory.CreateDirectory(folder);
        string Read(string name) => File.ReadAllText(Path.Combine(folder, name));
        session.SetOpacity(.53);
        Require(Read("opacity") == "0.53", "opacity update");
        session.SetOpacity(.1);
        Require(Read("opacity") == "0.35", "opacity lower bound");
        Passed("W02", "Live opacity IPC and clamping");

        await session.SetPower();
        Require(Read("power") == "1 0" && session.CanWakePhone, "request phone display off");
        await session.SetPower();
        Require(Read("power") == "2 1" && !session.CanWakePhone, "ADB wake and request phone display on");
        Passed("P01", "Android lock-state check and live display power request sequence");

        session.Update(new() { KakaoEnter = true, InstagramEnter = true });
        Require(File.Exists(Path.Combine(folder, "enter-enabled")), "enable live Enter binding");
        session.Update(new());
        Require(!File.Exists(Path.Combine(folder, "enter-enabled")), "disable live Enter binding");
        session.Update(new() { KakaoEnter = true, InstagramEnter = true });
        Passed("T01", "App-specific Enter settings take effect in the live control channel");

        var revision = typeof(MirrorSession).GetField("sendRevision", BindingFlags.Instance | BindingFlags.NonPublic)!;
        Task Dispatch(string name, string value) => (Task)typeof(MirrorSession)
            .GetMethod(name, BindingFlags.Instance | BindingFlags.NonPublic)!.Invoke(session, [value])!;
        async Task Start(string package)
        {
            var launched = await Shell("am", "start", "-W", "-n", package + "/lab.Fixture");
            Require(launched.Contains("Status: ok", StringComparison.Ordinal), $"{package} test activity launch");
        }

        await Start(kakao);
        revision.SetValue(session, "12");
        await Dispatch("ResolveEnter", "12");
        Require(Read("enter") == "12 1", "select KakaoTalk Shift+Enter mode");
        Passed("T02", "Windows resolves KakaoTalk's foreground package to Shift+Enter mode");

        var originalIme = await Shell("settings", "get", "secure", "show_ime_with_hard_keyboard");
        try
        {
            await Shell("settings", "put", "secure", "show_ime_with_hard_keyboard", "1");
            using (new KakaoKeyboard(bridge.AdbPath, device.Id))
            {
                await WaitFor(async () => await Shell("settings", "get", "secure", "show_ime_with_hard_keyboard") == "0",
                    "hide KakaoTalk soft keyboard", token);
                await Start(instagram);
                await WaitFor(async () => await Shell("settings", "get", "secure", "show_ime_with_hard_keyboard") == "1",
                    "restore keyboard after leaving KakaoTalk", token);
                await Start(kakao);
                await WaitFor(async () => await Shell("settings", "get", "secure", "show_ime_with_hard_keyboard") == "0",
                    "hide keyboard after returning to KakaoTalk", token);
            }
            await WaitFor(async () => await Shell("settings", "get", "secure", "show_ime_with_hard_keyboard") == "1",
                "restore keyboard when helper exits", token);
            Passed("T03", "Android IME settings change and restore on app switching and helper shutdown");
        }
        finally
        {
            if (originalIme == "null") await Shell("settings", "delete", "secure", "show_ime_with_hard_keyboard");
            else await Shell("settings", "put", "secure", "show_ime_with_hard_keyboard", originalIme);
        }

        await Start(instagram);
        revision.SetValue(session, "13");
        await Dispatch("ResolveEnter", "13");
        Require(Read("enter") == "13 2", "select Instagram composer mode");
        async Task<bool> Logged(string marker) => (await Shell("logcat", "-d", "-s", "MirrorManQA:I"))
            .Contains(marker, StringComparison.Ordinal);
        await Shell("am", "force-stop", instagram);
        await Shell("logcat", "-c");
        await Start(instagram);
        await Dispatch("SendInstagram", "13");
        await WaitFor(() => Logged("MIRRORMAN_QA_SEND_BUTTON"), "Android receives Instagram button click", token);
        Passed("T04", "Windows locates and taps the Android Instagram test composer");

        var local = Path.Combine(Path.GetTempPath(), "MirrorMan-QA-" + Guid.NewGuid().ToString("N") + ".txt");
        try
        {
            await File.WriteAllTextAsync(local, "MirrorMan test payload", token);
            var file = await AndroidFileDrop.Copy(bridge, device.Id, local, token);
            try
            {
                Require(await file.OpenKakao(bridge, device.Id, token), "open KakaoTalk ACTION_SEND");
                await WaitFor(() => Logged("MIRRORMAN_QA_SHARE_BYTES"), "test app can read the shared attachment", token);
                Passed("F02", "Android KakaoTalk test receiver opened the granted content URI and read the attachment");
            }
            finally { await Shell("content", "delete", "--uri", file.Uri); }
        }
        finally { File.Delete(local); }
    }

    private static async Task WaitFor(Func<Task<bool>> condition, string description, CancellationToken token)
    {
        for (var attempt = 0; attempt < 10; ++attempt)
        {
            if (await condition()) return;
            await Task.Delay(400, token);
        }
        Require(false, description);
    }
}
