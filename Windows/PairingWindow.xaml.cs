using System.IO;
using System.Security.Cryptography;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media.Imaging;
using QRCoder;

namespace MirrorMan.Windows;

public partial class PairingWindow : Window
{
    private readonly AndroidBridge bridge;
    private readonly CancellationTokenSource lifetime = new();
    private CancellationTokenSource? discovery;
    private bool pairing;
    internal string? Result { get; private set; }

    internal PairingWindow(AndroidBridge bridge)
    {
        this.bridge = bridge;
        InitializeComponent();
        Loaded += (_, _) => ShowMode();
        Closed += (_, _) => lifetime.Cancel();
    }

    private void Mode_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (e.Source == Methods && IsLoaded) ShowMode();
    }

    private void ShowMode()
    {
        discovery?.Cancel();
        if (Methods.SelectedIndex == 0)
        {
            discovery = CancellationTokenSource.CreateLinkedTokenSource(lifetime.Token);
            _ = WaitForQr(discovery.Token);
        }
        else Status.Text = "";
    }

    private void NewQr_Click(object sender, RoutedEventArgs e) => ShowMode();

    private async Task WaitForQr(CancellationToken token)
    {
        var name = "studio-" + Convert.ToHexString(RandomNumberGenerator.GetBytes(5)).ToLowerInvariant();
        var password = Convert.ToHexString(RandomNumberGenerator.GetBytes(8)).ToLowerInvariant();
        using var data = QRCodeGenerator.GenerateQrCode($"WIFI:T:ADB;S:{name};P:{password};;", QRCodeGenerator.ECCLevel.M);
        using var qr = new PngByteQRCode(data);
        using var stream = new MemoryStream(qr.GetGraphic(5));
        var image = new BitmapImage();
        image.BeginInit();
        image.StreamSource = stream;
        image.CacheOption = BitmapCacheOption.OnLoad;
        image.EndInit();
        QrImage.Source = image;
        Status.Text = "스캔을 기다리는 중…";
        try
        {
            using var deadline = CancellationTokenSource.CreateLinkedTokenSource(token);
            deadline.CancelAfter(TimeSpan.FromSeconds(90));
            while (!deadline.IsCancellationRequested)
            {
                var endpoints = AndroidBridge.ParseServices(await bridge.Services(deadline.Token),
                    "_adb-tls-pairing._tcp", found => found == name);
                if (endpoints.Length == 1)
                {
                    await DoPair(endpoints[0], password, token);
                    return;
                }
                await Task.Delay(300, deadline.Token);
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (OperationCanceledException) { Status.Text = "QR이 만료됐어요. ‘새 QR 코드’를 눌러 다시 시도하세요."; }
        catch (Exception error) { Status.Text = error.Message; }
    }

    private async void Code_Click(object sender, RoutedEventArgs e)
    {
        if (pairing) return;
        var code = Code.Text.Trim();
        if (code.Length != 6 || code.Any(c => c is < '0' or > '9'))
        {
            Status.Text = "폰에 표시된 6자리 숫자를 입력하세요.";
            return;
        }
        var address = Address.Text.Trim();
        if (ManualAddress.IsExpanded)
        {
            await DoPair(address, code, lifetime.Token);
            return;
        }

        try
        {
            var endpoints = AndroidBridge.ParseServices(await bridge.Services(lifetime.Token), "_adb-tls-pairing._tcp",
                name => name.StartsWith("adb-", StringComparison.Ordinal));
            if (endpoints.Length == 1) await DoPair(endpoints[0], code, lifetime.Token);
            else
            {
                ManualAddress.IsExpanded = true;
                Status.Text = "페어링할 폰을 하나로 구분하지 못했어요. 코드와 함께 표시된 주소를 입력하세요.";
                Address.Focus();
            }
        }
        catch (OperationCanceledException) { }
        catch (Exception error) { Status.Text = error.Message; }
    }

    private async Task DoPair(string address, string code, CancellationToken token)
    {
        if (pairing) return;
        pairing = true;
        Methods.IsEnabled = false;
        Status.Text = "휴대전화와 페어링하는 중…";
        try
        {
            Result = await bridge.Pair(address, code, token);
            if (!token.IsCancellationRequested) DialogResult = true;
        }
        catch (OperationCanceledException) { }
        catch (Exception error) { Status.Text = error.Message; }
        finally
        {
            pairing = false;
            Methods.IsEnabled = true;
        }
    }

    private async void Connect_Click(object sender, RoutedEventArgs e)
    {
        if (pairing) return;
        var address = ConnectAddress.Text.Trim();
        if (!AndroidBridge.ValidEndpoint(address))
        {
            Status.Text = "무선 디버깅의 연결 IP 주소와 포트를 입력하세요.";
            return;
        }
        pairing = true;
        Methods.IsEnabled = false;
        Status.Text = "휴대전화에 연결하는 중…";
        try
        {
            var response = await bridge.Adb(["connect", address], lifetime.Token);
            if (!response.Contains("connected to ", StringComparison.Ordinal))
            {
                Status.Text = "연결하지 못했어요. 같은 Wi-Fi에 연결돼 있고 무선 디버깅이 허용됐는지 확인하세요.";
                return;
            }
            Result = "Wi-Fi 연결 완료. 미러링을 시작할 수 있어요.";
            DialogResult = true;
        }
        catch (OperationCanceledException) { }
        catch (Exception error) { Status.Text = error.Message; }
        finally
        {
            pairing = false;
            Methods.IsEnabled = true;
        }
    }
}
