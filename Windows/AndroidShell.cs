using System.Diagnostics;
using System.IO;

namespace MirrorMan.Windows;

internal static class AndroidShell
{
    internal static string Quote(string value) => "'" + value.Replace("'", "'\\''", StringComparison.Ordinal) + "'";

    internal static async Task Upload(string adb, string device, string uri, Stream contents, CancellationToken token)
    {
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(token);
        deadline.CancelAfter(TimeSpan.FromMinutes(5));
        using var process = Process.Start(AndroidBridge.Tool(adb, ["-s", device, "shell", "-T", $"content write --uri {uri}"], input: true))
            ?? throw new IOException("파일을 복사할 수 없어요.");
        var output = process.StandardOutput.ReadToEndAsync(deadline.Token);
        var error = process.StandardError.ReadToEndAsync(deadline.Token);
        try
        {
            await contents.CopyToAsync(process.StandardInput.BaseStream, deadline.Token);
            process.StandardInput.Close();
            await process.WaitForExitAsync(deadline.Token);
            if (process.ExitCode != 0 || ((await output) + (await error)).Contains("Error", StringComparison.OrdinalIgnoreCase))
                throw new IOException("파일을 복사하지 못했어요.");
        }
        finally
        {
            if (!process.HasExited)
            {
                try { process.Kill(); } catch (InvalidOperationException) { }
            }
        }
    }
}
