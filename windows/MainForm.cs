using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace WayarooDesktop;

internal sealed class WindowState
{
    public int X { get; set; } = 100;
    public int Y { get; set; } = 80;
    public int Width { get; set; } = 1280;
    public int Height { get; set; } = 820;
    public bool Maximized { get; set; }
}

public sealed class MainForm : Form
{
    private const string PrimaryUrl = "https://app.wayaroo.com/";
    private static readonly HashSet<string> AllowedHosts = new(StringComparer.OrdinalIgnoreCase)
    {
        "app.wayaroo.com", "wayaroo.com", "wayaroo.com.au", "127.0.0.1", "localhost"
    };

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    private readonly WebView2 _web = new() { Dock = DockStyle.Fill };
    private readonly NotifyIcon _tray = new() { Text = "Wayaroo", Visible = true };
    private readonly string _statePath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Wayaroo", "window-state.json");
    private readonly string? _startUri;

    public MainForm(string? startUri = null)
    {
        _startUri = startUri;
        Text = "Wayaroo — 3D Earth, Transit & Solar System";
        MinimumSize = new Size(420, 560);
        BackColor = Color.FromArgb(2, 6, 23);
        ForeColor = Color.FromArgb(248, 250, 252);
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        _tray.Icon = Icon;

        RestoreWindowState();
        ApplyDarkTitleBar();
        BuildMenusAndToolbar();
        Controls.Add(_web);

        FormClosing += (_, _) =>
        {
            SaveWindowState();
            _tray.Visible = false;
            _tray.Dispose();
        };
        Load += async (_, _) => await InitWebViewAsync();
    }

    private void ApplyDarkTitleBar()
    {
        try
        {
            var on = 1;
            DwmSetWindowAttribute(Handle, 20, ref on, sizeof(int));
        }
        catch { }
    }

    private void BuildMenusAndToolbar()
    {
        var menu = new MenuStrip { BackColor = Color.FromArgb(15, 23, 42), ForeColor = Color.FromArgb(248, 250, 252) };

        var file = new ToolStripMenuItem("&File");
        file.DropDownItems.Add("Search Places…", null, (_, _) => RunBridge("focusSearch()")).ShortcutKeys = Keys.Control | Keys.K;
        file.DropDownItems.Add("Reload", null, (_, _) => _web.CoreWebView2?.Navigate(PrimaryUrl)).ShortcutKeys = Keys.Control | Keys.R;
        file.DropDownItems.Add(new ToolStripSeparator());
        file.DropDownItems.Add("Check for Updates…", null, async (_, _) => await AutoUpdater.CheckAndPromptAsync(this));
        file.DropDownItems.Add("Exit", null, (_, _) => Close());

        var nav = new ToolStripMenuItem("&Navigate");
        nav.DropDownItems.Add("My Location", null, (_, _) => RunBridge("goToMyLocation()")).ShortcutKeys = Keys.Control | Keys.L;
        nav.DropDownItems.Add("Back to Earth", null, (_, _) => RunBridge("backToEarth()")).ShortcutKeys = Keys.Control | Keys.Shift | Keys.E;
        nav.DropDownItems.Add("Solar System", null, (_, _) => RunBridge("openSpace()")).ShortcutKeys = Keys.Control | Keys.Shift | Keys.U;
        nav.DropDownItems.Add("Toggle Satellites & Orbits", null, (_, _) => RunBridge("toggleSatellites()")).ShortcutKeys = Keys.Control | Keys.Shift | Keys.O;
        nav.DropDownItems.Add("Face North", null, (_, _) => RunBridge("resetNorth()")).ShortcutKeys = Keys.Control | Keys.Shift | Keys.N;

        var view = new ToolStripMenuItem("&View");
        view.DropDownItems.Add("Toggle 3D Globe / Terrain", null, (_, _) => RunBridge("toggle3D()")).ShortcutKeys = Keys.Control | Keys.Shift | Keys.D3;
        view.DropDownItems.Add("Zoom In", null, (_, _) => RunBridge("zoomIn()")).ShortcutKeys = Keys.Control | Keys.Oemplus;
        view.DropDownItems.Add("Zoom Out", null, (_, _) => RunBridge("zoomOut()")).ShortcutKeys = Keys.Control | Keys.OemMinus;
        view.DropDownItems.Add("Full Screen", null, (_, _) => ToggleFullscreen()).ShortcutKeys = Keys.F11;

        var help = new ToolStripMenuItem("&Help");
        help.DropDownItems.Add("Wayaroo Website", null, (_, _) => OpenExternal("https://wayaroo.com/"));
        help.DropDownItems.Add("Desktop Releases", null, (_, _) => OpenExternal("https://github.com/rajv28/wayaroo-desktop/releases/latest"));
        help.DropDownItems.Add($"About Wayaroo Desktop {Program.AppVersion}", null, (_, _) =>
            MessageBox.Show(this, $"Wayaroo Desktop {Program.AppVersion}\nOzrsym Pty Ltd\nHardware-accelerated Direct3D11 WebView2 client.", "About Wayaroo", MessageBoxButtons.OK, MessageBoxIcon.Information));

        menu.Items.AddRange(new ToolStripItem[] { file, nav, view, help });
        MainMenuStrip = menu;

        var strip = new ToolStrip
        {
            BackColor = Color.FromArgb(11, 18, 36),
            ForeColor = Color.FromArgb(226, 232, 240),
            GripStyle = ToolStripGripStyle.Hidden,
            Padding = new Padding(6, 2, 6, 2),
        };
        strip.Items.Add(MakeBtn("Back to Earth", (_, _) => RunBridge("backToEarth()")));
        strip.Items.Add(MakeBtn("My Location", (_, _) => RunBridge("goToMyLocation()")));
        strip.Items.Add(new ToolStripSeparator());
        strip.Items.Add(MakeBtn("Solar System", (_, _) => RunBridge("openSpace()")));
        strip.Items.Add(MakeBtn("Satellites", (_, _) => RunBridge("toggleSatellites()")));
        strip.Items.Add(MakeBtn("3D View", (_, _) => RunBridge("toggle3D()")));

        Controls.Add(strip);
        Controls.Add(menu);
    }

    private static ToolStripButton MakeBtn(string text, EventHandler click)
    {
        var b = new ToolStripButton(text) { ForeColor = Color.FromArgb(241, 245, 249), Margin = new Padding(4, 1, 4, 1) };
        b.Click += click;
        return b;
    }

    private void ToggleFullscreen()
    {
        if (FormBorderStyle == FormBorderStyle.None)
        {
            FormBorderStyle = FormBorderStyle.Sizable;
            WindowState = FormWindowState.Normal;
        }
        else
        {
            FormBorderStyle = FormBorderStyle.None;
            WindowState = FormWindowState.Maximized;
        }
    }

    private async Task InitWebViewAsync()
    {
        try
        {
            var dataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Wayaroo", "WebView2");
            var opts = new CoreWebView2EnvironmentOptions("--enable-gpu-rasterization --ignore-gpu-blocklist");
            var env = await CoreWebView2Environment.CreateAsync(null, dataDir, opts);
            await _web.EnsureCoreWebView2Async(env);
        }
        catch (WebView2RuntimeNotFoundException)
        {
            var r = MessageBox.Show(this, "Microsoft Edge WebView2 Runtime is required. Open the official Microsoft download page?", "WebView2 Required", MessageBoxButtons.YesNo, MessageBoxIcon.Warning);
            if (r == DialogResult.Yes) OpenExternal("https://developer.microsoft.com/en-us/microsoft-edge/webview2/");
            Close();
            return;
        }

        var core = _web.CoreWebView2;
        core.Settings.UserAgent += $" WayarooDesktop/{Program.AppVersion} (Windows)";
        core.Settings.IsStatusBarEnabled = false;
        core.PermissionRequested += (_, e) =>
        {
            if (e.PermissionKind == CoreWebView2PermissionKind.Geolocation && Uri.TryCreate(e.Uri, UriKind.Absolute, out var u) && AllowedHosts.Contains(u.Host))
            {
                e.State = CoreWebView2PermissionState.Allow;
            }
        };
        core.NavigationStarting += (_, e) =>
        {
            if (!Uri.TryCreate(e.Uri, UriKind.Absolute, out var u)) return;
            if (u.Scheme is "data" or "about" or "blob") return;
            if (!AllowedHosts.Contains(u.Host) && u.Scheme is "http" or "https" or "mailto")
            {
                e.Cancel = true;
                OpenExternal(e.Uri);
            }
        };
        core.NavigationCompleted += (_, e) =>
        {
            if (!e.IsSuccess && e.WebErrorStatus != CoreWebView2WebErrorStatus.OperationCanceled)
            {
                core.NavigateToString("""
                    <!doctype html><html><body style="margin:0;height:100vh;display:grid;place-content:center;gap:14px;text-align:center;background:#020617;color:#f8fafc;font-family:system-ui,sans-serif;">
                    <div style="font-size:46px;">🌍</div>
                    <h2 style="margin:0;">Wayaroo cannot reach app.wayaroo.com</h2>
                    <p style="margin:0;color:#94a3b8;">Check your internet connection and retry.</p>
                    <div><button onclick="location.href='https://app.wayaroo.com/'" style="padding:10px 22px;border-radius:999px;border:0;background:#14b8a6;color:#042f2e;font-weight:700;cursor:pointer;">Retry</button></div>
                    </body></html>
                """);
            }
        };
        core.WebMessageReceived += (_, e) =>
        {
            try
            {
                using var doc = JsonDocument.Parse(e.WebMessageAsJson);
                var root = doc.RootElement;
                if (root.TryGetProperty("type", out var tp) && tp.GetString() == "notify")
                {
                    var title = root.TryGetProperty("title", out var tt) ? tt.GetString() ?? "Wayaroo" : "Wayaroo";
                    var body = root.TryGetProperty("body", out var tb) ? tb.GetString() ?? "" : "";
                    if (!string.IsNullOrEmpty(body)) _tray.ShowBalloonTip(4500, title, body, ToolTipIcon.Info);
                }
            }
            catch { }
        };

        var startUrl = PrimaryUrl;
        if (!string.IsNullOrEmpty(_startUri) && Uri.TryCreate(_startUri, UriKind.Absolute, out var deep) && !string.IsNullOrEmpty(deep.Query))
        {
            startUrl = PrimaryUrl + deep.Query;
        }
        core.Navigate(startUrl);
    }

    private void RunBridge(string call)
    {
        if (_web.CoreWebView2 != null) _ = _web.CoreWebView2.ExecuteScriptAsync($"window.__wayarooDesktop?.{call}");
    }

    private static void OpenExternal(string url) => Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });

    private void RestoreWindowState()
    {
        try
        {
            if (File.Exists(_statePath))
            {
                var st = JsonSerializer.Deserialize<WindowState>(File.ReadAllText(_statePath));
                if (st != null && st.Width >= 420 && st.Height >= 560)
                {
                    StartPosition = FormStartPosition.Manual;
                    Bounds = new Rectangle(st.X, st.Y, st.Width, st.Height);
                    if (st.Maximized) WindowState = FormWindowState.Maximized;
                    return;
                }
            }
        }
        catch { }
        StartPosition = FormStartPosition.CenterScreen;
        Size = new Size(1280, 820);
    }

    private void SaveWindowState()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(_statePath)!);
            var b = WindowState == FormWindowState.Normal ? Bounds : RestoreBounds;
            var st = new WindowState
            {
                X = b.X,
                Y = b.Y,
                Width = b.Width,
                Height = b.Height,
                Maximized = WindowState == FormWindowState.Maximized
            };
            File.WriteAllText(_statePath, JsonSerializer.Serialize(st));
        }
        catch { }
    }
}
