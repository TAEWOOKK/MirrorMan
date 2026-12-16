using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Net.Http.Json;

namespace MirrorMan.Windows;

internal static class WindowsUpdates
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(10) };
    public static Version Installed
    {
        get
        {
            var version = typeof(WindowsUpdates).Assembly.GetName().Version!;
            return new(version.Major, version.Minor, version.Build);
        }
    }

    public static async Task<Version> Latest(CancellationToken token)
    {
        const string url = "https://taewookk.github.io/MirrorMan/windows-release.json";
        var feed = await Http.GetFromJsonAsync<Release>(url, token);
        return Version.TryParse(feed?.Version, out var version) && version.Build >= 0 && version.Revision < 0
            ? version : throw new IOException("Invalid Windows release version.");
    }

    public static void OpenDownload(Version version) => Process.Start(new ProcessStartInfo(
        $"https://github.com/TAEWOOKK/MirrorMan/releases/download/windows-v{version}/MirrorMan-Windows-x64.zip")
        { UseShellExecute = true });

    private record Release(string Version);
}
