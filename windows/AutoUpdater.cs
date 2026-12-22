using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text.Json;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace WayarooDesktop;

internal static class AutoUpdater
{
    private const string LatestApi = "https://api.github.com/repos/rajv28/wayaroo-desktop/releases/latest";
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(45) };

    static AutoUpdater()
    {
        Http.DefaultRequestHeaders.UserAgent.ParseAdd($"WayarooDesktop/{Program.AppVersion}");
    }

    public static int CompareVersions(string a, string b)
    {
        var pa = a.Trim().TrimStart('v', 'V').Split('.').Select(s => int.TryParse(s, out var v) ? v : 0).ToArray();
        var pb = b.Trim().TrimStart('v', 'V').Split('.').Select(s => int.TryParse(s, out var v) ? v : 0).ToArray();
        var n = Math.Max(pa.Length, pb.Length);
        for (var i = 0; i < n; i++)
        {
            var va = i < pa.Length ? pa[i] : 0;
            var vb = i < pb.Length ? pb[i] : 0;
            if (va != vb) return va < vb ? -1 : 1;
        }
        return 0;
    }

    public static async Task CheckAndPromptAsync(IWin32Window owner)
    {
        try
        {
            var json = await Http.GetStringAsync(LatestApi);
            using var doc = JsonDocument.Parse(json);
            var root = doc.RootElement;
            var tag = root.GetProperty("tag_name").GetString() ?? "";
            var latest = tag.Trim().TrimStart('v', 'V');
            if (CompareVersions(Program.AppVersion, latest) >= 0)
            {
                MessageBox.Show(owner, $"Wayaroo Desktop {Program.AppVersion} is the latest version.", "You're Up to Date", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            if (!root.TryGetProperty("assets", out var assets)) return;
            string? exeUrl = null, exeName = null, sumsUrl = null;
            foreach (var asset in assets.EnumerateArray())
            {
                var name = asset.GetProperty("name").GetString() ?? "";
                var url = asset.GetProperty("browser_download_url").GetString() ?? "";
                if (name.EndsWith("-win-x64.exe", StringComparison.OrdinalIgnoreCase)) { exeName = name; exeUrl = url; }
                else if (string.Equals(name, "SHA256SUMS.txt", StringComparison.OrdinalIgnoreCase)) { sumsUrl = url; }
            }
            if (string.IsNullOrEmpty(exeUrl) || string.IsNullOrEmpty(exeName))
            {
                Process.Start(new ProcessStartInfo("https://github.com/rajv28/wayaroo-desktop/releases/latest") { UseShellExecute = true });
                return;
            }
            var confirm = MessageBox.Show(owner, $"Wayaroo Desktop {latest} is available (current {Program.AppVersion}). Download and verify SHA-256 now?", "Update Available", MessageBoxButtons.YesNo, MessageBoxIcon.Question);
            if (confirm != DialogResult.Yes) return;

            var bytes = await Http.GetByteArrayAsync(exeUrl);
            if (!string.IsNullOrEmpty(sumsUrl))
            {
                var sumsText = await Http.GetStringAsync(sumsUrl);
                var expected = sumsText.Split('\n')
                    .FirstOrDefault(l => l.Contains(exeName, StringComparison.OrdinalIgnoreCase))?
                    .Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault()?.ToLowerInvariant();
                var actual = Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant();
                if (!string.IsNullOrEmpty(expected) && expected != actual)
                {
                    MessageBox.Show(owner, "SHA-256 verification failed. The update was discarded.", "Verification Failed", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    return;
                }
            }
            var target = Path.Combine(Path.GetTempPath(), exeName);
            await File.WriteAllBytesAsync(target, bytes);
            Process.Start(new ProcessStartInfo(target) { UseShellExecute = true });
        }
        catch (Exception ex)
        {
            MessageBox.Show(owner, $"Could not check for updates: {ex.Message}", "Update Check", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
    }
}
