using System.IO;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace MirrorMan.Windows;

internal sealed record AndroidFileDrop(string Uri, string ContentType)
{
    private const string Downloads = "content://media/external_primary/downloads";

    public static async Task<AndroidFileDrop> Copy(AndroidBridge bridge, string device, string path, CancellationToken token)
    {
        using var contents = File.OpenRead(path);
        var type = MimeType(path);
        var directory = $"Download/MirrorMan/{Guid.NewGuid():N}/";
        var name = Path.GetFileName(path);
        var insert = await Shell(bridge, device, token, "content", "insert", "--uri", Downloads,
            "--bind", "_display_name:s:" + name, "--bind", "mime_type:s:" + type,
            "--bind", "relative_path:s:" + directory, "--bind", "is_pending:i:1");
        if (Failed(insert)) throw new IOException("폰에 파일을 준비하지 못했어요.");
        var row = await Shell(bridge, device, token, "content", "query", "--uri", Downloads + "?includePending=1",
            "--projection", "_id", "--where", $"relative_path='{directory}'");
        var match = Regex.Match(row, @"^Row: 0 _id=(\d+)\s*$");
        if (!match.Success) throw new IOException("폰에 파일을 준비하지 못했어요.");
        var uri = Downloads + "/" + match.Groups[1].Value;
        var published = false;
        try
        {
            await AndroidShell.Upload(bridge.AdbPath, device, uri, contents, token);
            var update = await Shell(bridge, device, token, "content", "update", "--uri", uri, "--bind", "is_pending:i:0");
            var query = await Shell(bridge, device, token, "content", "query", "--uri", uri, "--projection", "_size");
            var size = Regex.Match(query, @"^Row: 0 _size=(\d+)\s*$");
            if (Failed(update) || !size.Success || !long.TryParse(size.Groups[1].Value, out long copied) || copied != contents.Length)
                throw new IOException("폰에 복사한 파일의 크기를 확인하지 못했어요.");
            published = true;
            return new(uri, type);
        }
        finally
        {
            if (!published) await Shell(bridge, device, CancellationToken.None, "content", "delete", "--uri", uri);
        }
    }

    public async Task<bool> OpenKakao(AndroidBridge bridge, string device, CancellationToken token)
    {
        var type = ContentType.StartsWith("text/", StringComparison.Ordinal) ? "application/octet-stream" : ContentType;
        var result = await Shell(bridge, device, token, "am", "start", "-W", "-a", "android.intent.action.SEND",
            "-d", Uri, "-t", type, "--eu", "android.intent.extra.STREAM", Uri, "--grant-read-uri-permission", "-p", "com.kakao.talk");
        return result.Split('\n', StringSplitOptions.TrimEntries).Contains("Status: ok");
    }

    internal static Task<string> Shell(AndroidBridge bridge, string device, CancellationToken token, params string[] args) =>
        bridge.Adb(["-s", device, "shell", string.Join(" ", args.Select(AndroidShell.Quote))], token, seconds: 8);

    private static bool Failed(string output) =>
        output.Contains("Error", StringComparison.OrdinalIgnoreCase) || output.Contains("Exception", StringComparison.Ordinal);

    private static string MimeType(string path)
    {
        var extension = Path.GetExtension(path);
        using var key = extension.Length > 0 ? Registry.ClassesRoot.OpenSubKey(extension) : null;
        var value = key?.GetValue("Content Type") as string;
        return value != null && Regex.IsMatch(value, @"^[a-zA-Z0-9.+_-]+/[a-zA-Z0-9.+_-]+$") ? value : "application/octet-stream";
    }
}
