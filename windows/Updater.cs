using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Reflection;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Win32;

/// Checks GitHub Releases for newer Windows builds and performs one-click in-place self-updates.
sealed class Updater
{
    public static readonly Updater Shared = new Updater();
    public const string Repo = "Max-Reisinger/cat-cursor";
    public static readonly Uri LatestAPI = new Uri("https://api.github.com/repos/" + Repo + "/releases/latest");
    public static readonly Uri FallbackDownload = new Uri("https://github.com/" + Repo + "/releases/latest/download/Cat-Cursor-Windows.exe");
    public static readonly Uri ReleasesPage = new Uri("https://github.com/" + Repo + "/releases");
    static readonly HashSet<string> AllowedHosts = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com", "codeload.github.com" };

    public sealed class Release
    {
        public string Tag, Version, Notes;
        public Uri DownloadURL, PageURL;
    }

    public enum Kind { Idle, Checking, UpToDate, Available, Downloading, Installing, Failed }

    public Kind State { get; private set; } = Kind.Idle;
    public Release Available { get; private set; }
    public double Progress { get; private set; }
    public string Error { get; private set; }
    public event Action Changed;

    System.Threading.Timer timer;
    System.Windows.Application app;
    readonly HashSet<string> prompted = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    const string RegPath = @"Software\CatCursor";

    public static string CurrentVersion
    {
        get
        {
            var v = Assembly.GetExecutingAssembly().GetName().Version;
            if (v == null) return "2.0";
            return v.Build > 0 ? $"{v.Major}.{v.Minor}.{v.Build}" : $"{v.Major}.{v.Minor}";
        }
    }

    /// Compares semantic versions like "v2.0" vs "1.9.1".
    public static bool IsNewer(string remote, string current)
    {
        int[] Parts(string s)
        {
            if (string.IsNullOrWhiteSpace(s)) return new int[0];
            s = s.Trim();
            if (s.StartsWith("v", StringComparison.OrdinalIgnoreCase)) s = s.Substring(1);
            int dash = s.IndexOf('-');
            if (dash >= 0) s = s.Substring(0, dash);
            return s.Split('.').Select(p => int.TryParse(p, out int n) ? n : 0).ToArray();
        }
        int[] a = Parts(remote), b = Parts(current);
        if (a.Length == 0) return false;
        int n = Math.Max(a.Length, b.Length);
        for (int i = 0; i < n; i++)
        {
            int av = i < a.Length ? a[i] : 0, bv = i < b.Length ? b[i] : 0;
            if (av != bv) return av > bv;
        }
        return false;
    }

    public static bool IsTrustedURL(Uri u)
    {
        if (u == null || !string.Equals(u.Scheme, "https", StringComparison.OrdinalIgnoreCase)) return false;
        var host = (u.Host ?? "").ToLowerInvariant();
        return AllowedHosts.Contains(host) || host.EndsWith(".githubusercontent.com", StringComparison.Ordinal);
    }

    static string SkippedTag
    {
        get { try { using (var k = Registry.CurrentUser.OpenSubKey(RegPath)) return k?.GetValue("SkippedTag") as string; } catch { return null; } }
        set { try { using (var k = Registry.CurrentUser.CreateSubKey(RegPath)) k?.SetValue("SkippedTag", value ?? ""); } catch { } }
    }

    void Notify()
    {
        var d = app?.Dispatcher;
        if (d != null && !d.CheckAccess()) d.BeginInvoke(new Action(() => Changed?.Invoke()));
        else Changed?.Invoke();
    }

    public void StartBackgroundChecks(System.Windows.Application wpfApp)
    {
        app = wpfApp;
        if (Environment.GetEnvironmentVariable("CATCURSOR_DIR") != null) return;
        timer?.Dispose();
        timer = new System.Threading.Timer(_ => Check(false), null, TimeSpan.FromSeconds(4), TimeSpan.FromHours(6));
    }

    public void Check(bool manual)
    {
        if (State == Kind.Downloading || State == Kind.Installing) return;
        if (manual) { State = Kind.Checking; Error = null; Notify(); }

        ThreadPool.QueueUserWorkItem(_ =>
        {
            try
            {
                ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
                var req = (HttpWebRequest)WebRequest.Create(LatestAPI);
                req.Accept = "application/vnd.github+json";
                req.UserAgent = "CatCursor/" + CurrentVersion;
                req.Timeout = 10000;
                req.CachePolicy = new System.Net.Cache.RequestCachePolicy(System.Net.Cache.RequestCacheLevel.Reload);
                string body;
                using (var resp = (HttpWebResponse)req.GetResponse())
                using (var sr = new StreamReader(resp.GetResponseStream()))
                    body = sr.ReadToEnd();

                var js = new JavaScriptSerializer();
                var json = js.Deserialize<Dictionary<string, object>>(body);
                if (json == null || !json.TryGetValue("tag_name", out var tagObj) || !(tagObj is string tag) || string.IsNullOrEmpty(tag))
                {
                    if (manual) { State = Kind.Failed; Error = Lang.L("update.failed"); Notify(); }
                    return;
                }
                string version = tag.StartsWith("v", StringComparison.OrdinalIgnoreCase) ? tag.Substring(1) : tag;
                string notes = json.TryGetValue("body", out var bodyObj) ? (bodyObj as string ?? "").Trim() : "";
                Uri pageURL = ReleasesPage;
                if (json.TryGetValue("html_url", out var htmlObj) && htmlObj is string hs && Uri.TryCreate(hs, UriKind.Absolute, out var pu) && IsTrustedURL(pu))
                    pageURL = pu;

                Uri dlURL = FallbackDownload;
                if (json.TryGetValue("assets", out var assetsObj) && assetsObj is System.Collections.ArrayList assets)
                {
                    foreach (var item in assets)
                    {
                        if (!(item is Dictionary<string, object> a)) continue;
                        string name = a.TryGetValue("name", out var no) ? (no as string ?? "") : "";
                        string url = a.TryGetValue("browser_download_url", out var uo) ? (uo as string ?? "") : "";
                        if (name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) && Uri.TryCreate(url, UriKind.Absolute, out var du) && IsTrustedURL(du))
                        { dlURL = du; break; }
                    }
                }

                if (!IsNewer(tag, CurrentVersion))
                {
                    if (manual) { State = Kind.UpToDate; Notify(); }
                    return;
                }
                if (!manual && string.Equals(SkippedTag, tag, StringComparison.OrdinalIgnoreCase)) return;

                var rel = new Release { Tag = tag, Version = version, Notes = notes, DownloadURL = dlURL, PageURL = pageURL };
                Available = rel;
                State = Kind.Available;
                Notify();

                bool shouldPrompt;
                lock (prompted) { shouldPrompt = manual || prompted.Add(tag); }
                if (shouldPrompt)
                {
                    var d = app?.Dispatcher;
                    if (d != null) d.BeginInvoke(new Action(() => Prompt(rel)));
                }
            }
            catch (Exception ex)
            {
                if (manual) { State = Kind.Failed; Error = ex.Message; Notify(); }
            }
        });
    }

    void Prompt(Release rel)
    {
        string title = Lang.L("update.alertTitle", "version", "v" + rel.Version);
        string msg = Lang.L("update.alertBody", "current", "v" + CurrentVersion);
        if (!string.IsNullOrEmpty(rel.Notes))
        {
            var lines = rel.Notes.Split(new[] { "\r\n", "\n" }, StringSplitOptions.None).Take(6);
            msg += "\n\n" + string.Join("\n", lines);
        }
        msg += "\n\n" + Lang.L("update.now") + " (Yes) / " + Lang.L("update.later") + " (No) / " + Lang.L("update.skip") + " (Cancel)";
        var res = MessageBox.Show(msg, title, MessageBoxButtons.YesNoCancel, MessageBoxIcon.Information);
        if (res == DialogResult.Yes) Install(rel);
        else if (res == DialogResult.Cancel) { SkippedTag = rel.Tag; Available = null; State = Kind.Idle; Notify(); }
    }

    static bool CanWriteDir(string dir)
    {
        try
        {
            string probe = Path.Combine(dir, ".catcursor-write-test-" + Guid.NewGuid().ToString("N"));
            File.WriteAllText(probe, "ok");
            File.Delete(probe);
            return true;
        }
        catch { return false; }
    }

    public void Install(Release rel)
    {
        if (rel == null) return;
        if (!IsTrustedURL(rel.DownloadURL)) { Process.Start(new ProcessStartInfo(rel.PageURL.AbsoluteUri) { UseShellExecute = true }); return; }
        string targetExe = Program.Exe, dir = Path.GetDirectoryName(targetExe) ?? "";
        if (!targetExe.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) || !CanWriteDir(dir))
        {
            Process.Start(new ProcessStartInfo(rel.DownloadURL.AbsoluteUri) { UseShellExecute = true });
            return;
        }

        State = Kind.Downloading; Progress = 0; Error = null; Notify();
        ThreadPool.QueueUserWorkItem(_ =>
        {
            string tmpDir = Path.Combine(Path.GetTempPath(), "catcursor-update-" + Guid.NewGuid().ToString("N"));
            try
            {
                Directory.CreateDirectory(tmpDir);
                string newExe = Path.Combine(tmpDir, "Cat-Cursor-New.exe");
                ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
                var req = (HttpWebRequest)WebRequest.Create(rel.DownloadURL);
                req.UserAgent = "CatCursor/" + CurrentVersion;
                req.Timeout = 30000;
                using (var resp = (HttpWebResponse)req.GetResponse())
                using (var src = resp.GetResponseStream())
                using (var dst = File.Create(newExe))
                {
                    long total = resp.ContentLength, read = 0;
                    var buf = new byte[32768];
                    int n;
                    while ((n = src.Read(buf, 0, buf.Length)) > 0)
                    {
                        dst.Write(buf, 0, n);
                        read += n;
                        double p = total > 0 ? Math.Min(1.0, Math.Max(0.0, (double)read / total)) : 0.2;
                        if (Math.Abs(p - Progress) > 0.03) { Progress = p; Notify(); }
                    }
                }

                // Verify PE header ("MZ") and reasonable binary size before swapping.
                var fi = new FileInfo(newExe);
                byte[] magic = new byte[2];
                using (var fs = File.OpenRead(newExe)) fs.Read(magic, 0, 2);
                if (fi.Length < 100000 || magic[0] != 0x4D || magic[1] != 0x5A)
                {
                    State = Kind.Failed; Error = Lang.L("update.failed"); Notify();
                    Process.Start(new ProcessStartInfo(rel.PageURL.AbsoluteUri) { UseShellExecute = true });
                    return;
                }

                State = Kind.Installing; Notify();
                int pid = Process.GetCurrentProcess().Id;
                string scriptPath = Path.Combine(tmpDir, "apply_update.cmd");
                string script = "@echo off\r\n"
                    + "setlocal\r\n"
                    + "set PID=" + pid + "\r\n"
                    + "set SRC=" + newExe + "\r\n"
                    + "set DST=" + targetExe + "\r\n"
                    + ":wait\r\n"
                    + "tasklist /FI \"PID eq %PID%\" 2>NUL | find \"%PID%\" >NUL\r\n"
                    + "if not errorlevel 1 (\r\n"
                    + "  ping 127.0.0.1 -n 2 >NUL\r\n"
                    + "  goto wait\r\n"
                    + ")\r\n"
                    + "for /L %%i in (1,1,15) do (\r\n"
                    + "  copy /Y \"%SRC%\" \"%DST%\" >NUL 2>&1 && goto launch\r\n"
                    + "  ping 127.0.0.1 -n 2 >NUL\r\n"
                    + ")\r\n"
                    + "goto end\r\n"
                    + ":launch\r\n"
                    + "start \"\" \"%DST%\"\r\n"
                    + ":end\r\n"
                    + "rmdir /S /Q \"" + tmpDir + "\" >NUL 2>&1\r\n";
                File.WriteAllText(scriptPath, script, System.Text.Encoding.Default);

                Process.Start(new ProcessStartInfo("cmd.exe", "/c \"" + scriptPath + "\"") { UseShellExecute = false, CreateNoWindow = true, WindowStyle = ProcessWindowStyle.Hidden });
                var d = app?.Dispatcher;
                if (d != null) d.BeginInvoke(new Action(() => app.Shutdown()));
                else Environment.Exit(0);
            }
            catch (Exception ex)
            {
                State = Kind.Failed; Error = ex.Message; Notify();
            }
        });
    }
}
