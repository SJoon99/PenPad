namespace PenPad;

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);

        using var instance = new Mutex(true, @"Local\PersonalPenPad", out var ownsInstance);
        if (!ownsInstance)
        {
            MessageBox.Show("펜 입력판 수신기가 이미 실행 중입니다.", "펜 입력판");
            return;
        }

        try
        {
            using var pairing = new PairingStore(Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "PersonalPenPad"));
            Application.Run(new ReceiverForm(pairing));
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "펜 입력판을 시작하지 못했습니다", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }
}
