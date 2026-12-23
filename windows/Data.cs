// Claude Quota pour Windows : petite barre au bord de l'écran.
// Portage de https://github.com/noelejeune1/Claude-quotas (licence MIT).
// Quotas : commande « /usage » de Claude Code (ne consomme pas de quota).
// Tokens et sessions : journaux locaux ~/.claude/projects. Aucun identifiant n'est lu.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Runtime.InteropServices;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

class Window5 { public double Percent; public string Reset = ""; public DateTime? At; }

class Entry
{
    public DateTime Time; public string Model, Session, Project, Key;
    public long Input, Output, CacheW, CacheR;
    public string Cwd;
    public long Total { get { return Input + Output + CacheW + CacheR; } }
}

static class Data
{
    static readonly Dictionary<string, Tuple<DateTime, long, List<Entry>>> cache = new Dictionary<string, Tuple<DateTime, long, List<Entry>>>();
    static readonly string Home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);

    public static List<Entry> Scan(DateTime since, string root = null)
    {
        var latest = new Dictionary<string, Entry>();
        root = root ?? System.IO.Path.Combine(Home, ".claude", "projects");
        if (!Directory.Exists(root)) return new List<Entry>();
        foreach (var path in Directory.EnumerateFiles(root, "*.jsonl", SearchOption.AllDirectories))
        {
            try
            {
                var info = new FileInfo(path);
                if (info.LastWriteTime < since) continue;
                Tuple<DateTime, long, List<Entry>> c;
                if (!cache.TryGetValue(path, out c) || c.Item1 != info.LastWriteTime || c.Item2 != info.Length)
                    cache[path] = c = Tuple.Create(info.LastWriteTime, info.Length, Parse(path));
                foreach (var e in c.Item3) if (e.Time >= since) latest[e.Key] = e; // dernière version = tokens finaux
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
        return latest.Values.Where(e => e.Total > 0).ToList();
    }

    static object Get(IDictionary<string, object> d, string k) { object v; return d != null && d.TryGetValue(k, out v) ? v : null; }
    static long Num(IDictionary<string, object> d, string k) { var v = Get(d, k); return v == null ? 0 : Convert.ToInt64(v); }

    static List<Entry> Parse(string path)
    {
        var list = new List<Entry>();
        var json = new JavaScriptSerializer { MaxJsonLength = int.MaxValue, RecursionLimit = 1000 };
        using (var reader = new StreamReader(new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite), Encoding.UTF8))
        {
            string line;
            while ((line = reader.ReadLine()) != null)
            {
                if (line.IndexOf("\"usage\"", StringComparison.Ordinal) < 0) continue;
                try
                {
                    var o = json.DeserializeObject(line) as IDictionary<string, object>;
                    var msg = Get(o, "message") as IDictionary<string, object>;
                    var u = Get(msg, "usage") as IDictionary<string, object>;
                    var ts = Get(o, "timestamp") as string;
                    var model = Get(msg, "model") as string;
                    if (u == null || ts == null || model == null) continue;
                    var cwd = Get(o, "cwd") as string;
                    list.Add(new Entry
                    {
                        Time = DateTime.Parse(ts, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind).ToLocalTime(),
                        Model = Family(model),
                        Session = (Get(o, "sessionId") as string) ?? System.IO.Path.GetFileNameWithoutExtension(path),
                        Project = cwd == null ? "?" : cwd.TrimEnd('\\', '/').Split('\\', '/').Last(),
                        Cwd = cwd ?? "?",
                        Key = ((Get(msg, "id") as string) ?? Guid.NewGuid().ToString()) + "|" + (Get(o, "requestId") as string),
                        Input = Num(u, "input_tokens"), Output = Num(u, "output_tokens"),
                        CacheW = Num(u, "cache_creation_input_tokens"), CacheR = Num(u, "cache_read_input_tokens")
                    });
                }
                catch (ArgumentException) { }
                catch (FormatException) { }
                catch (InvalidOperationException) { }
            }
        }
        return list;
    }

    static string Family(string model)
    {
        var m = model.ToLowerInvariant();
        foreach (var f in new[] { "Fable", "Opus", "Sonnet", "Haiku" }) if (m.Contains(f.ToLowerInvariant())) return f;
        return "Autre";
    }

    // Le Claude Code le plus récent : celui de l'app de bureau ou celui installé à part.
    static string FindClaude()
    {
        var found = new List<string> { System.IO.Path.Combine(Home, ".local", "bin", "claude.exe") };
        var desktop = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Claude", "claude-code");
        if (Directory.Exists(desktop)) found.AddRange(Directory.GetFiles(desktop, "claude.exe", SearchOption.AllDirectories));
        return found.Where(File.Exists).OrderByDescending(p =>
        {
            var v = FileVersionInfo.GetVersionInfo(p);
            return new Version(v.FileMajorPart, v.FileMinorPart, v.FileBuildPart);
        }).FirstOrDefault();
    }

    public static Window5[] Usage(out string error)
    {
        error = null;
        var exe = FindClaude();
        if (exe == null) { error = "Claude Code introuvable."; return null; }
        var work = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ClaudeQuota");
        Directory.CreateDirectory(work);
        var psi = new ProcessStartInfo(exe, "-p /usage --output-format json --safe-mode --no-session-persistence --strict-mcp-config --no-chrome")
        {
            UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = work,
            RedirectStandardOutput = true, RedirectStandardInput = true, StandardOutputEncoding = Encoding.UTF8
        };
        // Lancée depuis une session Claude, l'app ne doit pas hériter de son contexte.
        foreach (var k in psi.EnvironmentVariables.Keys.Cast<string>().ToList())
            if (k.StartsWith("CLAUDE", StringComparison.OrdinalIgnoreCase) && !k.Equals("CLAUDE_CONFIG_DIR", StringComparison.OrdinalIgnoreCase))
                psi.EnvironmentVariables.Remove(k);
        try
        {
            using (var p = Process.Start(psi))
            {
                p.StandardInput.Close();
                var read = p.StandardOutput.ReadToEndAsync();
                if (!p.WaitForExit(40000)) { p.Kill(); error = "Claude Code ne répond pas."; return null; }
                var o = new JavaScriptSerializer().DeserializeObject(read.Result) as IDictionary<string, object>;
                // Sans ce marqueur, « /usage » n'a pas été traitée comme une commande.
                if (Get(o, "local_command") as string != "usage") { error = "Réponse inattendue de Claude Code."; return null; }
                var text = Get(o, "result") as string ?? "";
                var w = ParseUsage(text);
                if (w[0] == null && w[1] == null) { error = "Aucune limite renvoyée (abonnement requis)."; return null; }
                return w;
            }
        }
        catch (Exception e) { error = "Lecture impossible : " + e.Message; return null; }
    }

    public static Window5[] ParseUsage(string text)
    {
        return new[] { Line(text, "Current session:"), Line(text, @"Current week \(all models\):") };
    }

    static Window5 Line(string text, string label)
    {
        var m = Regex.Match(text, "^" + label + @" ([0-9.]+)% used(?:.*resets ([^(\r\n]+))?", RegexOptions.Multiline);
        if (!m.Success) return null;
        var w = new Window5 { Percent = double.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture) };
        var raw = m.Groups[2].Value.Replace(" at ", ", ").Trim();
        DateTime d;
        if (DateTime.TryParseExact(raw, new[] { "MMM d, h:mmtt", "MMM d, htt", "h:mmtt", "htt" }, CultureInfo.InvariantCulture, DateTimeStyles.AllowWhiteSpaces, out d))
        {
            if (!raw.Contains(",") && d < DateTime.Now) d = d.AddDays(1);
            if (d < DateTime.Now.AddDays(-1)) d = d.AddYears(1);
            w.At = d;
        }
        else w.Reset = raw;
        return w;
    }
}

