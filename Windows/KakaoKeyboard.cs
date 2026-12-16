using System.Diagnostics;
using System.IO;

namespace MirrorMan.Windows;

internal sealed class KakaoKeyboard : IDisposable
{
    private readonly Process process;
    private readonly CancellationTokenSource lifetime = new();
    private readonly Task heartbeat;

    public KakaoKeyboard(string adb, string device)
    {
        using var script = typeof(KakaoKeyboard).Assembly.GetManifestResourceStream("MirrorMan.KakaoKeyboardScript")
            ?? throw new IOException("카톡 키패드 설정 도구를 찾지 못했어요.");
        using var reader = new StreamReader(script);
        var info = AndroidBridge.Tool(adb, ["-s", device, "shell", "-T", reader.ReadToEnd()], input: true);
        process = Process.Start(info) ?? throw new IOException("카톡 키패드 설정을 시작하지 못했어요.");
        _ = process.StandardOutput.ReadToEndAsync();
        _ = process.StandardError.ReadToEndAsync();
        heartbeat = SendHeartbeat();
    }

    private async Task SendHeartbeat()
    {
        try
        {
            while (!lifetime.IsCancellationRequested)
            {
                await process.StandardInput.WriteAsync("\n".AsMemory(), lifetime.Token);
                await process.StandardInput.FlushAsync(lifetime.Token);
                await Task.Delay(800, lifetime.Token);
            }
        }
        catch (OperationCanceledException) { }
        catch (IOException) { }
        finally
        {
            // End input so the remote shell can restore the previous setting.
            try { process.StandardInput.Close(); }
            catch (IOException) { }
        }
    }

    public void Dispose()
    {
        lifetime.Cancel();
        _ = Finish();
    }

    private async Task Finish()
    {
        await heartbeat;
        using var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(6));
        try { await process.WaitForExitAsync(deadline.Token); }
        catch (OperationCanceledException) { }
        finally { process.Dispose(); }
    }
}
