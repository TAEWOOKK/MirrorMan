using System.IO;
using System.Text.Json;

namespace MirrorMan.Windows;

internal record Preferences
{
    public int Width { get; init; } = 328;
    public int Placement { get; init; }
    public double Opacity { get; init; } = 1;
    public bool AlwaysOnTop { get; init; }
    public bool KeepPhoneScreen { get; init; }
    public int WakeKey { get; init; }
    public bool AutoPatternGuide { get; init; } = true;
    public double? PatternCenter { get; init; }
    public double? PatternGap { get; init; }
    public bool HasSeenSetupGuide { get; init; }
    public string? LastPromptedRelease { get; init; }
    public string? DeviceSerial { get; init; }
    public bool ShowPatternTrace { get; init; } = true;
    public int VideoQuality { get; init; }
    public bool Audio { get; init; } = true;
    public bool MouseBack { get; init; } = true;
    public bool MouseForward { get; init; } = true;
    public bool Hangul { get; init; } = true;
    public bool StableTyping { get; init; } = true;
    public bool EscapeBack { get; init; } = true;
    public bool KakaoEnter { get; init; }
    public bool KakaoKeyboard { get; init; }
    public bool KakaoFileShare { get; init; } = true;
    public bool KakaoAway { get; init; }
    public bool InstagramEnter { get; init; }
    public string? Device { get; init; }

    private static string DataDirectory => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MirrorMan");
    private static string ConfigFile => Path.Combine(DataDirectory, "settings.json");

    public static Preferences Load()
    {
        try { return JsonSerializer.Deserialize<Preferences>(File.ReadAllText(ConfigFile)) ?? new(); }
        catch (IOException) { return new(); }
        catch (JsonException) { return new(); }
        catch (UnauthorizedAccessException) { return new(); }
    }

    public void Save()
    {
        Directory.CreateDirectory(DataDirectory);
        var staging = ConfigFile + "." + Guid.NewGuid().ToString("N");
        File.WriteAllText(staging, JsonSerializer.Serialize(this));
        File.Move(staging, ConfigFile, overwrite: true);
    }
}
