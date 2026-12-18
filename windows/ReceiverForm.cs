using System.Globalization;
using System.Net;
using System.Net.NetworkInformation;
using QRCoder;

namespace PenPad;

internal sealed class ReceiverForm : Form
{
    private readonly PairingStore pairing;
    private readonly Icon? appIcon;
    private readonly ComboBox monitors = new() { DropDownStyle = ComboBoxStyle.DropDownList };
    private readonly ComboBox addresses = new() { DropDownStyle = ComboBoxStyle.DropDownList };
    private readonly Button start = new() { Text = "연결 열기", AutoSize = true };
    private readonly Button stop = new() { Text = "중지", AutoSize = true };
    private readonly Button refresh = new() { Text = "새로 고침", AutoSize = true };
    private readonly Button copy = new() { Text = "연결 코드 복사", AutoSize = true };
    private readonly Button reset = new() { Text = "탭 등록 해제", AutoSize = true };
    private readonly Label status = new() { Text = "연결 닫힘", AutoSize = true };
    private readonly Label registration = new() { AutoSize = true };
    private readonly Label usbStatus = new() { AutoSize = true, ForeColor = SystemColors.GrayText,
        Margin = new Padding(0, 0, 0, 8) };
    private readonly Label instructions = new() { AutoSize = true, Margin = new Padding(0, 12, 0, 4) };
    private readonly PictureBox qr = new() { SizeMode = PictureBoxSizeMode.Zoom, Dock = DockStyle.Fill };
    private PenInputServer? receiver;
    private UsbRouteMonitor? usbRoute;
    private string code = "";
    private bool busy;
    private bool allowClose;
    private int receiverGeneration;

    public ReceiverForm(PairingStore pairing)
    {
        this.pairing = pairing;
        string version = Application.ProductVersion.Split('+', 2)[0];
        Text = $"개인용 펜 입력판 · v{version}";
        using (Stream? icon = typeof(ReceiverForm).Assembly.GetManifestResourceStream("PenPad.AppIcon.ico"))
        {
            if (icon is not null)
                Icon = appIcon = new Icon(icon);
        }
        AutoScaleMode = AutoScaleMode.Dpi;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(520, 530);
        MinimumSize = new Size(480, 510);
        Font = new Font("맑은 고딕", 10f);

        var settings = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 2,
            RowCount = 2,
            AutoSize = true,
            Margin = new Padding(0, 0, 0, 8),
        };
        settings.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 86));
        settings.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        settings.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        settings.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        settings.Controls.Add(new Label { Text = "PC 모니터", AutoSize = true, Anchor = AnchorStyles.Left }, 0, 0);
        settings.Controls.Add(new Label { Text = "연결 주소", AutoSize = true, Anchor = AnchorStyles.Left }, 0, 1);
        monitors.Dock = DockStyle.Fill;
        addresses.Dock = DockStyle.Fill;
        settings.Controls.Add(monitors, 1, 0);
        settings.Controls.Add(addresses, 1, 1);

        var layout = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 7,
            Padding = new Padding(20, 17, 20, 17),
        };
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        var statusRow = Buttons(status, registration);
        status.Margin = new Padding(0, 4, 16, 8);
        registration.ForeColor = SystemColors.GrayText;
        registration.Margin = new Padding(0, 4, 0, 8);
        layout.Controls.Add(statusRow, 0, 0);
        layout.Controls.Add(settings, 0, 1);
        layout.Controls.Add(Buttons(start, stop, refresh), 0, 2);
        layout.Controls.Add(instructions, 0, 3);
        layout.Controls.Add(usbStatus, 0, 4);

        qr.AccessibleName = "QR 연결 코드";
        qr.Size = new Size(220, 220);
        qr.Margin = new Padding(8);
        layout.Controls.Add(qr, 0, 5);
        layout.Controls.Add(Buttons(copy, reset), 0, 6);
        Controls.Add(layout);

        start.Click += async (_, _) => await StartListening();
        stop.Click += async (_, _) => await StopListening();
        refresh.Click += (_, _) => RefreshChoices();
        reset.Click += async (_, _) => await ResetPairing();
        copy.Click += (_, _) => CopyCode();
        FormClosing += CloseAfterStopping;
        FormClosed += (_, _) =>
        {
            qr.Image?.Dispose();
            appIcon?.Dispose();
        };
        RefreshChoices();
    }

    private static FlowLayoutPanel Buttons(params Control[] controls)
    {
        var row = new FlowLayoutPanel
        {
            AutoSize = true,
            WrapContents = false,
            Dock = DockStyle.Fill,
            Margin = new Padding(0),
        };
        row.Controls.AddRange(controls);
        return row;
    }

    private void RefreshChoices()
    {
        string? previousMonitor = (monitors.SelectedItem as MonitorChoice)?.Screen.DeviceName;
        IPAddress? previousAddress = (addresses.SelectedItem as AddressChoice)?.Address;
        var screens = Screen.AllScreens.Select((screen, index) => new MonitorChoice(screen, index + 1)).ToArray();
        monitors.Items.Clear();
        monitors.Items.AddRange(screens);
        MonitorChoice? selectedMonitor = screens.FirstOrDefault(m => m.Screen.DeviceName == previousMonitor)
            ?? screens.FirstOrDefault(m => m.Screen.Primary);
        if (selectedMonitor is not null)
            monitors.SelectedItem = selectedMonitor;

        var candidates = ListAddresses();
        addresses.Items.Clear();
        addresses.Items.AddRange(candidates);
        addresses.SelectedItem = candidates.FirstOrDefault(a => Equals(a.Address, previousAddress)) ?? candidates[0];
        UpdateControls();
    }

    private static AddressChoice[] ListAddresses()
    {
        var candidates = new List<(AddressChoice Choice, int Priority)>();
        try
        {
            foreach (var adapter in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (adapter.OperationalStatus != OperationalStatus.Up)
                    continue;

                var ip = adapter.GetIPProperties();
                int priority = adapter.NetworkInterfaceType == NetworkInterfaceType.Wireless80211 ? 2 : 0;
                if (ip.GatewayAddresses.Count > 0)
                    priority++;
                foreach (var address in ip.UnicastAddresses)
                {
                    if (PenInputServer.IsPrivateIPv4(address.Address))
                        candidates.Add((new AddressChoice(address.Address, adapter.Name), priority));
                }
            }
        }
        catch (NetworkInformationException)
        {
            // USB can still bind to loopback while network adapters are being reconfigured.
        }

        return candidates.OrderByDescending(item => item.Priority)
            .Select(item => item.Choice)
            .DistinctBy(item => item.Address)
            .Append(new AddressChoice(IPAddress.Loopback, "USB만 사용"))
            .ToArray();
    }

    private void RefreshCode(IPAddress address, int port)
    {
        code = pairing.PairingCode(address, port);
        using var generator = new QRCodeGenerator();
        using var data = generator.CreateQrCode(code, QRCodeGenerator.ECCLevel.M);
        using var imageCode = new PngByteQRCode(data);
        using var stream = new MemoryStream(imageCode.GetGraphic(5));
        using var image = Image.FromStream(stream);
        Image? previous = qr.Image;
        qr.Image = new Bitmap(image);
        previous?.Dispose();
        instructions.Text = port == PenInputServer.DefaultPort
            ? "탭에서 QR을 스캔하거나 연결 코드를 붙여넣으세요."
            : $"대체 포트 {port} 사용 중 · 포트가 바뀌면 QR을 다시 스캔하세요.";
    }

    private void CopyCode()
    {
        try
        {
            Clipboard.SetText(code);
        }
        catch (System.Runtime.InteropServices.ExternalException)
        {
            MessageBox.Show(this, "클립보드를 사용할 수 없습니다. QR을 스캔하세요.", Text);
        }
    }

    private async Task StartListening()
    {
        if (receiver is not null || monitors.SelectedItem is not MonitorChoice target ||
            addresses.SelectedItem is not AddressChoice adapter)
            return;

        try
        {
            int generation = ++receiverGeneration;
            receiver = new PenInputServer(pairing, adapter.Address, target.Screen.Bounds,
                SystemInformation.VirtualScreen.Location, value => PostStatus(generation, value));
            RefreshCode(adapter.Address, receiver.Port);
            status.Text = PenInputServer.Waiting;
            if (adapter.Address.Equals(IPAddress.Loopback))
            {
                usbStatus.Text = "USB 통로 확인 중";
                usbRoute = new UsbRouteMonitor(receiver.Port,
                    value => PostStatus(generation, value, usb: true));
            }
            UpdateControls();
        }
        catch (Exception error)
        {
            await StopListening();
            MessageBox.Show(this, error.Message, "연결을 열지 못했습니다", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    private void PostStatus(int generation, string text, bool usb = false)
    {
        if (!IsHandleCreated || IsDisposed)
            return;
        try
        {
            BeginInvoke((Action)(() =>
            {
                if (receiver is null || generation != receiverGeneration)
                    return;
                if (usb)
                    usbStatus.Text = text;
                else
                {
                    status.Text = text;
                    registration.Text = pairing.HasTablet ? "탭 1대 등록됨" : "등록된 탭 없음";
                }
            }));
        }
        catch (InvalidOperationException) when (!IsHandleCreated || IsDisposed)
        {
        }
    }

    private async Task StopListening()
    {
        if (busy || receiver is null)
            return;

        busy = true;
        UpdateControls();
        try
        {
            await StopReceiver();
            status.Text = "연결 닫힘";
        }
        catch (Exception error)
        {
            status.Text = error.Message;
        }
        finally
        {
            busy = false;
            UpdateControls();
        }
    }

    private async Task StopReceiver()
    {
        if (receiver is not { } running)
            return;

        receiver = null;
        receiverGeneration++;
        var route = usbRoute;
        usbRoute = null;
        try
        {
            if (route is not null)
                await route.StopAsync();
        }
        finally
        {
            await running.StopAsync();
        }
    }

    private async Task ResetPairing()
    {
        if (busy || MessageBox.Show(this, "기존 탭 등록을 지우고 새 연결 코드를 만들까요?", Text,
                MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes)
            return;

        busy = true;
        UpdateControls();
        try
        {
            await StopReceiver();
            status.Text = "연결 닫힘";
            pairing.Reset();
        }
        catch (Exception error)
        {
            MessageBox.Show(this, error.Message, "탭 등록을 해제하지 못했습니다", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        finally
        {
            busy = false;
            UpdateControls();
        }
    }

    private async void CloseAfterStopping(object? sender, FormClosingEventArgs args)
    {
        if (allowClose || (receiver is null && !busy))
            return;

        args.Cancel = true;
        if (busy)
            return;

        await StopListening();
        allowClose = true;
        Close();
    }

    private void UpdateControls()
    {
        bool running = receiver is not null;
        registration.Text = pairing.HasTablet ? "탭 1대 등록됨" : "등록된 탭 없음";
        if (!running)
        {
            code = "";
            var previous = qr.Image;
            qr.Image = null;
            previous?.Dispose();
            instructions.Text = "연결 열기를 누르면 QR과 연결 코드가 표시됩니다.";
            usbStatus.Text = "USB만 사용을 선택하면 연결 통로를 자동으로 복구합니다.";
        }
        start.Enabled = !busy && !running && monitors.Items.Count > 0 && addresses.Items.Count > 0;
        stop.Enabled = !busy && running;
        monitors.Enabled = !busy && !running;
        addresses.Enabled = !busy && !running;
        refresh.Enabled = !busy && !running;
        copy.Enabled = !busy && code.Length > 0;
        reset.Enabled = !busy;
    }

    private sealed record AddressChoice(IPAddress Address, string Name)
    {
        public override string ToString() => $"{Name}  ·  {Address}";
    }

    private sealed record MonitorChoice(Screen Screen, int Index)
    {
        public override string ToString()
        {
            var bounds = Screen.Bounds;
            string primary = Screen.Primary ? "  ·  주 모니터" : "";
            return $"모니터 {Index.ToString(CultureInfo.InvariantCulture)}  ·  {bounds.Width} × {bounds.Height}{primary}";
        }
    }
}
