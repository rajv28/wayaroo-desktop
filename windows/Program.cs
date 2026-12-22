using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows.Forms;

namespace WayarooDesktop;

internal static class Program
{
    public const string AppVersion = "1.11.0";

    [STAThread]
    private static int Main(string[] args)
    {
        if (args.Any(a => string.Equals(a, "--self-test", StringComparison.OrdinalIgnoreCase)))
        {
            var ok = AutoUpdater.CompareVersions("1.10.0", AppVersion) < 0
                && AutoUpdater.CompareVersions(AppVersion, AppVersion) == 0;
            var msg = ok ? $"WAYAROO_WINDOWS_DESKTOP_OK {AppVersion}" : "WAYAROO_WINDOWS_DESKTOP_FAIL";
            var outFile = Environment.GetEnvironmentVariable("WAYAROO_SELFTEST_OUT");
            if (!string.IsNullOrWhiteSpace(outFile)) File.WriteAllText(outFile, msg);
            Console.WriteLine(msg);
            return ok ? 0 : 1;
        }

        using var mutex = new Mutex(true, "Local\\WayarooDesktopSingleInstance", out _);
        ApplicationConfiguration.Initialize();
        var startUri = args.FirstOrDefault(a => a.StartsWith("wayaroo://", StringComparison.OrdinalIgnoreCase));
        Application.Run(new MainForm(startUri));
        return 0;
    }
}
