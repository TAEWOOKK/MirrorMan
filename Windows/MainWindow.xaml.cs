using System.IO;
using System.Windows;
using System.Windows.Controls;

namespace MirrorMan.Windows;

public partial class MainWindow : Window
{
    private readonly AndroidBridge bridge = new();
    private readonly CancellationTokenSource lifetime = new();
    private MirrorSession? mirror;
    private bool busy;
    private bool refreshing;
    private bool initialised;
    private string? selectedId;
    private string? selectedSerial;
    private bool hasSeenSetupGuide;
    private bool syncingCalibration;
    private double? patternCenter;
    private double? patternGap;
    private IReadOnlyList<AndroidDevice> lastDevices = [];

    public MainWindow()
    {
        InitializeComponent();
        var saved = Preferences.Load();
        WidthSlider.Value = saved.Width;
        Placement.SelectedIndex = Math.Clamp(saved.Placement, 0, 1);
        OpacitySlider.Value = saved.Opacity;
        AlwaysOnTop.IsChecked = saved.AlwaysOnTop;
        KeepPhoneScreen.IsChecked = saved.KeepPhoneScreen;
        WakeKey.SelectedIndex = Math.Clamp(saved.WakeKey, 0, 3);
        ShowPatternTrace.IsChecked = saved.ShowPatternTrace;
        VideoQuality.SelectedIndex = Math.Clamp(saved.VideoQuality, 0, 4);
        Audio.IsChecked = saved.Audio;
        MouseBack.IsChecked = saved.MouseBack;
        MouseForward.IsChecked = saved.MouseForward;
        Hangul.IsChecked = saved.Hangul;
        StableTyping.IsChecked = saved.StableTyping;
        EscapeBack.IsChecked = saved.EscapeBack;
        KakaoEnter.IsChecked = saved.KakaoEnter;
        KakaoKeyboard.IsChecked = saved.KakaoKeyboard;
        KakaoFileShare.IsChecked = saved.KakaoFileShare;
        KakaoAway.IsChecked = saved.KakaoAway;
        InstagramEnter.IsChecked = saved.InstagramEnter;
        selectedId = saved.Device;
        selectedSerial = saved.DeviceSerial;
        hasSeenSetupGuide = saved.HasSeenSetupGuide;
        shownUpdate = Version.TryParse(saved.LastPromptedRelease, out var seen) ? seen : null;
        AutoPatternGuide.IsChecked = saved.AutoPatternGuide;
        patternCenter = saved.PatternCenter;
        patternGap = saved.PatternGap;
        SetCalibrationSliders();
        initialised = true;
        Loaded += OnLoaded;
        Closing += (_, _) =>
        {
            lifetime.Cancel();
            mirror?.Dispose();
            SaveSettings();
        };
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        Loaded -= OnLoaded;
        if (!hasSeenSetupGuide)
        {
            hasSeenSetupGuide = true;
            SaveSettings();
            ShowHelp();
        }
        await Execute(async () =>
        {
            StatusText.Text = "Android 연결 도구를 준비하는 중…";
            await bridge.Prepare(lifetime.Token);
        });
        await Refresh(manual: true);
        _ = CheckUpdates(manual: false);
        Activated += ShowPendingUpdate;
        try
        {
            using var clock = new PeriodicTimer(TimeSpan.FromSeconds(2));
            var nextReleaseCheck = DateTimeOffset.UtcNow.AddHours(6);
            while (await clock.WaitForNextTickAsync(lifetime.Token))
            {
                await Refresh(manual: false);
                if (DateTimeOffset.UtcNow >= nextReleaseCheck)
                {
                    nextReleaseCheck = DateTimeOffset.UtcNow.AddHours(6);
                    _ = CheckUpdates(manual: false);
                }
            }
        }
        catch (OperationCanceledException) { }
    }

    internal Preferences CurrentSettings() => new()
    {
        Width = (int)WidthSlider.Value, Placement = Placement.SelectedIndex, Opacity = OpacitySlider.Value,
        AlwaysOnTop = AlwaysOnTop.IsChecked == true, KeepPhoneScreen = KeepPhoneScreen.IsChecked == true,
        WakeKey = WakeKey.SelectedIndex, ShowPatternTrace = ShowPatternTrace.IsChecked == true,
        VideoQuality = VideoQuality.SelectedIndex, Audio = Audio.IsChecked == true,
        MouseBack = MouseBack.IsChecked == true, MouseForward = MouseForward.IsChecked == true,
        Hangul = Hangul.IsChecked == true, StableTyping = StableTyping.IsChecked == true,
        EscapeBack = EscapeBack.IsChecked == true, KakaoEnter = KakaoEnter.IsChecked == true,
        KakaoKeyboard = KakaoKeyboard.IsChecked == true, KakaoFileShare = KakaoFileShare.IsChecked == true,
        KakaoAway = KakaoAway.IsChecked == true, InstagramEnter = InstagramEnter.IsChecked == true, Device = selectedId,
        DeviceSerial = selectedSerial, LastPromptedRelease = shownUpdate?.ToString(),
        HasSeenSetupGuide = hasSeenSetupGuide, AutoPatternGuide = AutoPatternGuide.IsChecked == true,
        PatternCenter = patternCenter, PatternGap = patternGap
    };

    private void SaveSettings()
    {
        try { CurrentSettings().Save(); }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    private async Task Execute(Func<Task> action)
    {
        if (busy) return;
        busy = true;
        UpdateButtons();
        try { await action(); }
        catch (OperationCanceledException) { }
        catch (Exception error) { StatusText.Text = error.Message; }
        finally { busy = false; UpdateButtons(); }
    }

    private async Task Refresh(bool manual)
    {
        if (busy || refreshing || mirror != null || lifetime.IsCancellationRequested) return;
        if (!bridge.Installed)
        {
            if (!manual) return;
            await Execute(() => bridge.Prepare(lifetime.Token));
            if (!bridge.Installed) return;
        }
        refreshing = true;
        try
        {
            var available = await bridge.Devices(lifetime.Token);
            if (mirror != null || busy || lifetime.IsCancellationRequested) return;
            if (!ReferenceEquals(available, lastDevices))
            {
                var preferred = selectedId;
                var physical = (Devices.SelectedItem as AndroidDevice)?.Serial ?? selectedSerial;
                lastDevices = available;
                Devices.ItemsSource = available;
                Devices.SelectedItem = available.FirstOrDefault(d => d.Id == preferred || (physical != null && d.Serial == physical))
                    ?? (available.Count == 1 ? available[0] : null);
            }
            if (available.Count > 0 || manual || string.IsNullOrEmpty(StatusText.Text))
                StatusText.Text = available.Count == 0 ? "기기를 찾지 못했어요. USB 연결을 확인하거나 Wi-Fi로 기기를 추가하세요."
                    : $"연결된 기기 {available.Count}대";
            UpdateButtons();
        }
        catch (OperationCanceledException) { }
        catch (Exception error) when (manual) { StatusText.Text = error.Message; }
        catch (IOException) { }
        finally { refreshing = false; }
    }

    private void UpdateButtons()
    {
        var running = mirror != null;
        Devices.IsEnabled = !running && !busy;
        PairButton.IsEnabled = !running && !busy;
        RefreshButton.IsEnabled = !running && !busy;
        StartButton.IsEnabled = !running && !busy && Devices.SelectedItem is AndroidDevice;
        StartButton.Visibility = running ? Visibility.Collapsed : Visibility.Visible;
        StopButton.Visibility = running ? Visibility.Visible : Visibility.Collapsed;
        PowerButton.Visibility = running && bridge.Patched ? Visibility.Visible : Visibility.Collapsed;
        GuideButton.Visibility = PowerButton.Visibility;
        PowerButton.Content = mirror?.CanWakePhone == true ? "폰 화면 켜기" : "폰 화면 끄기";
        PatternButton.Content = mirror?.GuideVisible == true ? "패턴 가이드 닫기" : "패턴 가이드 표시";
        if (!running) UnlockHelp.Visibility = Visibility.Collapsed;
    }

    private void Selection_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (!initialised) return;
        if (Devices.SelectedItem is AndroidDevice phone)
        {
            selectedId = phone.Id;
            selectedSerial = phone.Serial;
        }
        ConnectionTitle.Text = (Devices.SelectedItem as AndroidDevice)?.Name ?? "휴대전화 연결";
        UpdateButtons();
    }

    private async void Refresh_Click(object sender, RoutedEventArgs e) => await Refresh(manual: true);

    private async void Pair_Click(object sender, RoutedEventArgs e)
    {
        string? result = null;
        await Execute(async () =>
        {
            await bridge.Prepare(lifetime.Token);
            var picker = new PairingWindow(bridge) { Owner = this };
            if (picker.ShowDialog() == true) result = picker.Result;
        });
        if (result != null)
        {
            await Refresh(manual: true);
            StatusText.Text = result;
        }
    }

    private async void Start_Click(object sender, RoutedEventArgs e)
    {
        if (mirror != null || Devices.SelectedItem is not AndroidDevice phone) return;
        await Execute(async () =>
        {
            var session = new MirrorSession(bridge, phone, CurrentSettings());
            session.Status += note => Dispatcher.InvokeAsync(() =>
            {
                if (mirror != session) return;
                StatusText.Text = note;
                SetCalibrationSliders();
                UpdateButtons();
            });
            session.Ended += () => Dispatcher.InvokeAsync(() =>
            {
                if (mirror != session) return;
                mirror = null;
                session.Dispose();
                UpdateButtons();
                ShowPendingUpdate(this, EventArgs.Empty);
            });
            mirror = session;
            UpdateButtons();
            try { await session.Start(lifetime.Token); }
            catch
            {
                session.Dispose();
                mirror = null;
                throw;
            }
        });
    }

    private void Stop_Click(object sender, RoutedEventArgs e)
    {
        var active = mirror;
        mirror = null;
        active?.Dispose();
        StatusText.Text = "미러링이 종료됐어요.";
        UpdateButtons();
        ShowPendingUpdate(this, EventArgs.Empty);
    }

    private async void Power_Click(object sender, RoutedEventArgs e) { if (mirror != null) await mirror.SetPower(); }
    private void Guide_Click(object sender, RoutedEventArgs e) =>
        UnlockHelp.Visibility = UnlockHelp.Visibility == Visibility.Visible ? Visibility.Collapsed : Visibility.Visible;

    private async void Pattern_Click(object sender, RoutedEventArgs e)
    {
        if (mirror == null) return;
        await mirror.TogglePattern();
        SetCalibrationSliders();
        UpdateButtons();
    }

    private void SetCalibrationSliders()
    {
        syncingCalibration = true;
        var grid = mirror?.GuideGrid ?? PatternGrid.Fallback;
        PatternCenter.Value = patternCenter ?? grid.Y;
        PatternGap.Value = patternGap ?? grid.StepX;
        syncingCalibration = false;
    }

    private void Calibration_Changed(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (!initialised || syncingCalibration) return;
        if (sender == PatternCenter) patternCenter = e.NewValue;
        else if (sender == PatternGap) patternGap = e.NewValue;
        AppOptions_Changed(sender, e);
    }

    private void PatternReset_Click(object sender, RoutedEventArgs e)
    {
        patternCenter = patternGap = null;
        SetCalibrationSliders();
        AppOptions_Changed(sender, e);
    }

    private void Opacity_Changed(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        try { mirror?.SetOpacity(e.NewValue); } catch (IOException) { StatusText.Text = "불투명도를 적용하지 못했어요."; }
    }

    private void PatternTrace_Changed(object sender, RoutedEventArgs e) => AppOptions_Changed(sender, e);
    private void AppOptions_Changed(object sender, RoutedEventArgs e)
    {
        try { mirror?.Update(CurrentSettings()); } catch (IOException) { StatusText.Text = "설정을 적용하지 못했어요."; }
    }

    private async void Kakao_Click(object sender, RoutedEventArgs e) => await OpenAndroidApp("com.kakao.talk");
    private async void Instagram_Click(object sender, RoutedEventArgs e) => await OpenAndroidApp("com.instagram.android");
    private async Task OpenAndroidApp(string package)
    {
        if (Devices.SelectedItem is not AndroidDevice phone)
        {
            StatusText.Text = "먼저 휴대전화를 연결하고 목록에서 선택하세요.";
            return;
        }
        await Execute(async () =>
        {
            var result = await bridge.Adb(["-s", phone.Id, "shell", "monkey", "-p", package,
                "-c", "android.intent.category.LAUNCHER", "1"], lifetime.Token);
            if (!result.Contains("Events injected: 1", StringComparison.Ordinal))
                StatusText.Text = "휴대전화에서 앱을 열 수 없어요.";
        });
    }


    private Version? pendingUpdate;
    private Version? shownUpdate;
    private bool checkingUpdates;

    private async void Updates_Click(object sender, RoutedEventArgs e) => await CheckUpdates(manual: true);

    private async Task CheckUpdates(bool manual)
    {
        if (checkingUpdates) return;
        checkingUpdates = true;
        try
        {
            var version = await WindowsUpdates.Latest(lifetime.Token);
            if (version > WindowsUpdates.Installed)
            {
                if (manual) shownUpdate = null;
                pendingUpdate = version;
                if (mirror != null && manual) StatusText.Text = "새 버전이 있어요. 미러링을 종료하면 다운로드를 안내합니다.";
                ShowPendingUpdate(this, EventArgs.Empty);
            }
            else if (manual) MessageBox.Show(this, "최신 버전을 사용 중이에요.", "MirrorMan 업데이트");
        }
        catch (OperationCanceledException) { }
        catch (Exception error) when (error is System.Net.Http.HttpRequestException or System.Text.Json.JsonException or IOException)
        {
            if (manual) MessageBox.Show(this, "업데이트를 확인하지 못했어요. 인터넷 연결을 확인하세요.", "MirrorMan 업데이트");
        }
        finally { checkingUpdates = false; }
    }

    private void ShowPendingUpdate(object? sender, EventArgs e)
    {
        if (!IsActive || mirror != null || busy || pendingUpdate == null || pendingUpdate == shownUpdate) return;
        var version = pendingUpdate;
        pendingUpdate = null;
        shownUpdate = version;
        SaveSettings();
        if (MessageBox.Show(this, $"Windows용 MirrorMan {version}을 다운로드할까요?",
                "MirrorMan 업데이트", MessageBoxButton.YesNo, MessageBoxImage.Information, MessageBoxResult.No) == MessageBoxResult.Yes)
        {
            WindowsUpdates.OpenDownload(version);
        }
    }

    private void Help_Click(object sender, RoutedEventArgs e) => ShowHelp();

    private void ShowHelp()
    {
        var help = new SetupHelp { Owner = this };
        help.ShowDialog();
    }
}
