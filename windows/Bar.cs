// La fenêtre : point, anneaux, bulle et panneau détaillé. États et délais repris de Sources/Store.swift.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using Path = System.Windows.Shapes.Path;
using System.Windows.Threading;

class Spring
{
    public double X, V, Target;
    readonly double k, c;
    public Spring(double response, double damping) { double w = 2 * Math.PI / response; k = w * w; c = 2 * damping * w; }
    public bool Step(double dt)
    {
        if (Math.Abs(Target - X) < 0.0005 && Math.Abs(V) < 0.005) { if (X == Target) return false; X = Target; V = 0; return true; }
        for (double t = 0; t < dt; t += 0.004) { V += (k * (Target - X) - c * V) * 0.004; X += V * 0.004; }
        return true;
    }
}

class Prefs
{
    public bool Left; public bool Celebrate = true;
    public int Period = 2;
}

class Kept { public string id; public string path; public long start; public long end; public Dictionary<string, long[]> models; }

partial class Bar : Window
{
    const double W = 540, H = 500, RowH = 70, PillH = 3 * (RowH + 10) + 34 + 24, Edge = W;
    static readonly double PillTop = (H - PillH) / 2;
    static readonly string Folder = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ClaudeQuota");

    public Prefs Prefs = new Prefs();
    public bool SnapshotMode;
    Window5[] quota; string error; DateTime measured; bool loaded;
    List<Entry> entries = new List<Entry>();
    List<Kept> history = new List<Kept>();
    Dictionary<string, double> days = new Dictionary<string, double>();
    bool busy; DateTime lastUsage = DateTime.MinValue;

    bool barHover, detailOpen; int hovered = -1, pinned = -1, lastCard, tab; string historyProject;
    DateTime leftAt = DateTime.MaxValue, rowSince = DateTime.MaxValue, openedAt, forceOpenUntil; int rowCandidate = -1;

    readonly Spring grow = new Spring(0.75, 0.72), cardY = new Spring(0.55, 0.62), cardOpen = new Spring(0.6, 0.78);
    readonly Canvas canvas = new Canvas { Width = W, Height = H };
    readonly Path shape = new Path { Fill = Ui.B(Ui.Ink), Stroke = Ui.B(Ui.Rim), StrokeThickness = 1.4 };
    readonly Ellipse dot = new Ellipse { Width = 8, Height = 8 };
    readonly Canvas items = new Canvas(), cardLayer = new Canvas(), partyLayer = new Canvas();
    Border detail;
    string lastState = ""; DateTime settleUntil;

    public Bar()
    {
        Title = "Claude Quota"; WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent;
        Topmost = true; ShowInTaskbar = false; ShowActivated = false; Width = W; Height = H; ResizeMode = ResizeMode.NoResize;
        Load();
        foreach (var e in new UIElement[] { shape, items, cardLayer, dot, partyLayer }) canvas.Children.Add(e);
        Content = canvas;
        shape.MouseLeftButtonUp += (s, e) => Toggle();
        dot.MouseLeftButtonUp += (s, e) => Toggle();
        // Pas de CompositionTarget.Rendering : il ferait redessiner en continu, même au repos.
        var clock = Stopwatch.StartNew();
        var anim = new DispatcherTimer(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(15) };
        anim.Tick += (s, e) =>
        {
            double dt = Math.Min(0.05, clock.Elapsed.TotalSeconds);
            clock.Restart();
            bool open = barHover || detailOpen || pinned >= 0;
            string state = open + "/" + detailOpen + "/" + hovered + "/" + pinned;
            if (state != lastState) { lastState = state; settleUntil = DateTime.Now.AddSeconds(2); }
            if (party != null || DateTime.Now < settleUntil) Frame(dt);
        };
        anim.Start();
        var poll = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(40) };
        poll.Tick += (s, e) => Track();
        poll.Start();
        Rebuild();
    }

    void Toggle() { detailOpen = !detailOpen; tab = 0; Rebuild(); }

    public void Place()
    {
        var area = SystemParameters.WorkArea;
        Left = Prefs.Left ? area.Left : area.Right - W;
        Top = area.Top + Math.Max(0, (area.Height - H) / 2);
    }

    // ---------- Souris : mêmes délais que la version Mac ----------

    [StructLayout(LayoutKind.Sequential)] struct Pt { public int X, Y; }
    [DllImport("user32.dll")] static extern bool GetCursorPos(out Pt p);

    // Coordonnées « bord à droite » : à gauche, on les retourne.
    bool Over(Point p, double x, double y, double w, double h)
    {
        if (Prefs.Left) x = W - x - w;
        return p.X >= x && p.X <= x + w && p.Y >= y && p.Y <= y + h;
    }

    static double RowTop(int i) { return PillTop + 12 + i * (RowH + 10); }

    void Track()
    {
        Pt c;
        if (!IsVisible || PresentationSource.FromVisual(this) == null || !GetCursorPos(out c)) return;
        var p = PointFromScreen(new Point(c.X, c.Y));
        bool open = barHover || detailOpen || pinned >= 0;
        bool card = open && !detailOpen && (hovered >= 0 || pinned >= 0);
        int shown = hovered >= 0 ? hovered : pinned;
        bool overCard = card && Over(p, Edge - 46 - 208, RowTop(shown) + RowH / 2 - 42, 208, 84);
        bool inside = open
            ? Over(p, Edge - 92, PillTop - 4, 96, PillH + 8) || overCard || (detailOpen && Over(p, Edge - 92 - 402, (H - 450) / 2, 404, 450))
            : Over(p, Edge - 20, H / 2 - 28, 22, 56);

        var now = DateTime.Now;
        if (inside)
        {
            leftAt = DateTime.MaxValue; forceOpenUntil = DateTime.MinValue;
            if (!barHover) { barHover = true; openedAt = now; party = null; Refresh(now - lastUsage > TimeSpan.FromSeconds(30)); }
        }
        else if (barHover || detailOpen)
        {
            if (leftAt == DateTime.MaxValue) leftAt = now;
            double wait = detailOpen ? 0.9 : 0.3;
            if (now > forceOpenUntil && (now - leftAt).TotalSeconds > wait && !(detailOpen && Mouse.LeftButton == MouseButtonState.Pressed))
            {
                barHover = false; hovered = -1;
                if (detailOpen) { detailOpen = false; Rebuild(); }
                leftAt = DateTime.MaxValue;
            }
        }

        int row = -1;
        if (open && !detailOpen) for (int i = 0; i < 3; i++) if (Over(p, Edge - 86, RowTop(i), 86, RowH)) row = i;
        if (row < 0 && overCard) row = shown;
        if (row != rowCandidate) { rowCandidate = row; rowSince = now; }
        double settle = row < 0 ? 0.18 : (hovered >= 0 || pinned >= 0) ? 0 : Math.Max(0.35, 0.9 - (now - openedAt).TotalSeconds);
        if (row != hovered && (now - rowSince).TotalSeconds >= settle) { hovered = row; rowSince = now; RebuildCard(); }
    }

    public void ShowDetail() { detailOpen = true; barHover = true; tab = 0; forceOpenUntil = DateTime.Now.AddSeconds(6); Rebuild(); Refresh(false); }

    // ---------- Données ----------

    public void Refresh(bool usage)
    {
        if (busy || SnapshotMode) return;
        busy = true;
        usage = usage || DateTime.Now - lastUsage > TimeSpan.FromSeconds(115);
        ThreadPool.QueueUserWorkItem(_ =>
        {
            string err = null; Window5[] q = null; List<Entry> list = null;
            try { list = Data.Scan(DateTime.Now.AddDays(-30)); if (usage) q = Data.Usage(out err); }
            catch (Exception e) { err = e.Message; }
            Dispatcher.BeginInvoke(new Action(() => { busy = false; Apply(list, usage, q, err); }));
        });
    }

    public void Apply(List<Entry> list, bool usage, Window5[] q, string err)
    {
        loaded = true;
        if (list != null) { entries = list; Remember(list); }
        if (usage)
        {
            lastUsage = DateTime.Now; error = err;
            if (q != null)
            {
                Watch(quota, q);
                quota = q; measured = DateTime.Now;
            }
        }
        Rebuild();
    }

    // Part de la semaine consommée par jour, et fête quand une limite repart à zéro.
    void Watch(Window5[] old, Window5[] now)
    {
        if (old == null || SnapshotMode) return;
        if (old[1] != null && now[1] != null)
        {
            string day = DateTime.Today.ToString("yyyy-MM-dd");
            double added = now[1].Percent >= old[1].Percent ? now[1].Percent - old[1].Percent : now[1].Percent, sum;
            days.TryGetValue(day, out sum);
            days[day] = sum + added;
            Save("jours.json", days);
        }
        for (int i = 1; i >= 0; i--)
            if (old[i] != null && now[i] != null && old[i].Percent >= 1 && now[i].Percent < old[i].Percent
                && old[i].At != null && (now[i].At == null || (now[i].At.Value - old[i].At.Value).TotalMinutes > 10))
            { if (Prefs.Celebrate) Celebrate(i == 1, old[i].Percent); return; }
    }

    static JavaScriptSerializer Json() { return new JavaScriptSerializer { MaxJsonLength = int.MaxValue }; }

    static T Read<T>(string name, T fallback)
    {
        try { var v = Json().Deserialize<T>(File.ReadAllText(System.IO.Path.Combine(Folder, name))); return v == null ? fallback : v; }
        catch (IOException) { return fallback; }
        catch (ArgumentException) { return fallback; }
        catch (InvalidOperationException) { return fallback; }
    }

    void Save(string name, object value)
    {
        if (SnapshotMode) return;
        try { Directory.CreateDirectory(Folder); File.WriteAllText(System.IO.Path.Combine(Folder, name), Json().Serialize(value)); }
        catch (IOException) { }
    }

    void Load()
    {
        Prefs = Read("reglages.json", new Prefs());
        history = Read("historique.json", new List<Kept>());
        days = Read("jours.json", new Dictionary<string, double>());
    }

    public void SavePrefs() { Save("reglages.json", Prefs); Place(); Rebuild(); }

    // L'historique garde les totaux même quand Claude Code efface ses journaux : un total ne recule jamais.
    void Remember(List<Entry> list)
    {
        var all = history.ToDictionary(k => k.id);
        foreach (var g in list.GroupBy(e => e.Session))
        {
            var first = g.OrderBy(e => e.Time).First();
            var path = first.Cwd.Split(new[] { "\\.claude\\worktrees\\", "/.claude/worktrees/" }, StringSplitOptions.None)[0];
            var s = new Kept { id = g.Key, path = path, start = first.Time.Ticks, end = g.Max(e => e.Time).Ticks,
                models = g.GroupBy(e => e.Model).ToDictionary(m => m.Key, m => new[] { m.Sum(e => e.Input), m.Sum(e => e.Output), m.Sum(e => e.CacheW), m.Sum(e => e.CacheR) }) };
            Kept old;
            if (all.TryGetValue(s.id, out old))
            {
                if (Total(old) > Total(s)) { s.models = old.models; s.path = old.path; }
                s.start = Math.Min(s.start, old.start); s.end = Math.Max(s.end, old.end);
            }
            all[s.id] = s;
        }
        history = all.Values.OrderByDescending(k => k.end).ToList();
        Save("historique.json", history);
    }

    static long Total(Kept k) { return k.models.Values.Sum(v => v.Sum()); }

    // Contexte de la dernière réponse. La taille de fenêtre n'est pas dans les journaux : 200k pour Haiku, 1M sinon.
    Entry Latest { get { return entries.OrderByDescending(e => e.Time).FirstOrDefault(); } }
    static long ContextTokens(Entry e) { return e.Input + e.CacheW + e.CacheR + e.Output; }
    static long ContextSize(Entry e) { return e.Model == "Haiku" ? 200000 : 1000000; }

    double? Percent(int i)
    {
        if (i < 2) return quota == null || quota[i] == null ? (double?)null : quota[i].Percent;
        var e = Latest;
        return e == null ? (double?)null : Math.Min(100, 100.0 * ContextTokens(e) / ContextSize(e));
    }

    static readonly string[] Names = { "Session 5 h", "Semaine 7 j", "Contexte" };
    static readonly string[] Colors = { Ui.Purple, Ui.Red, Ui.Teal };

    static string Until(Window5 w)
    {
        if (w == null) return "";
        if (w.At == null) return w.Reset;
        var t = w.At.Value - DateTime.Now;
        int min = Math.Max(1, (int)t.TotalMinutes);
        if (min < 60) return min + " min";
        if (min < 1440) return (min / 60) + " h " + (min % 60).ToString("00");
        return (min / 1440) + " j " + (min % 1440 / 60) + " h";
    }

    static string Tok(long n)
    {
        var f = CultureInfo.InvariantCulture;
        if (n >= 1000000000) return (n / 1e9).ToString("0.00", f) + " Md";
        if (n >= 1000000) return (n / 1e6).ToString("0.0", f) + "M";
        return n >= 1000 ? (n / 1e3).ToString("0", f) + "k" : n.ToString();
    }

    static string Pc(double? p) { return p == null ? "–" : Math.Round(p.Value) + "%"; }

    string Note(int i)
    {
        if (i == 2) { var e = Latest; return e == null ? "" : Tok(ContextTokens(e)) + " tok"; }
        var u = Until(quota == null ? null : quota[i]);
        return u == "" ? "" : "↻ " + u;
    }

    // ---------- Dessin ----------

    static void Put(Canvas c, UIElement e, double x, double y) { Canvas.SetLeft(e, x); Canvas.SetTop(e, y); c.Children.Add(e); }

    double Mx(double x, double width) { return Prefs.Left ? W - x - width : x; }

    readonly List<FrameworkElement> pops = new List<FrameworkElement>();

    public void Rebuild()
    {
        items.Children.Clear(); pops.Clear();
        for (int i = 0; i < 3; i++)
        {
            var label = Ui.T(Pc(Percent(i)), 12, null, true); label.HorizontalAlignment = HorizontalAlignment.Center; label.Margin = new Thickness(0, 4, 0, 0);
            var box = Ui.Pressable(Ui.Column(Ui.Ring(Colors[i], Percent(i)), label), () => { detailOpen = true; tab = 0; Rebuild(); });
            box.Width = 62; box.Height = RowH;
            pops.Add(box);
            Put(items, box, Mx(Edge - 74, 62), RowTop(i));
        }
        var gear = Ui.IconButton("\uE713", 34, 14, OpenSettings);
        pops.Add(gear);
        Put(items, gear, Mx(Edge - 60, 34), RowTop(3));

        if (detail != null) canvas.Children.Remove(detail);
        detail = null;
        if (detailOpen)
        {
            detail = Detail();
            Canvas.SetLeft(detail, Mx(Edge - 92 - 390, 390)); Canvas.SetTop(detail, (H - 450) / 2);
            canvas.Children.Add(detail);
        }
        double worst = Math.Max(Percent(0) ?? 0, Percent(1) ?? 0);
        dot.Fill = Ui.B(!loaded || quota == null ? (error != null ? Ui.Orange : "#8C8C8C") : worst >= 100 ? Ui.Red : worst >= 80 ? Ui.Orange : Ui.Teal);
        Canvas.SetLeft(dot, Mx(Edge - 11, 8)); Canvas.SetTop(dot, H / 2 - 4);
        if (!(barHover || detailOpen || pinned >= 0)) foreach (var e in pops) { e.Opacity = 0; e.Visibility = Visibility.Hidden; }
        RebuildCard();
        Frame(0);
    }

    void RebuildCard()
    {
        cardLayer.Children.Clear();
        int i = detailOpen ? -1 : hovered >= 0 ? hovered : pinned;
        if (i < 0) return;
        lastCard = i;
        var head = Ui.Split(Ui.T(Names[i], 13, null, true),
            Ui.Row(Ui.T(Note(i), 10, Ui.White(0.6)), Ui.IconButton(pinned == i ? "\uE840" : "\uE718", 22, 11, () => { pinned = pinned == i ? -1 : i; RebuildCard(); }, 0)));
        double? p = Percent(i);
        FrameworkElement body;
        if (p == null) body = Ui.T(loaded ? (error ?? "Pas de données") : "Chargement…", 12, Ui.White(0.75));
        else
        {
            var used = Ui.Column(Ui.T(Pc(p), 20, null, true), Ui.T("Utilisé", 10, Ui.White(0.55)));
            used.Margin = new Thickness(0, 0, 20, 0);
            body = Ui.Row(used, Ui.Column(Ui.T(Pc(100 - p), 20, null, true), Ui.T("Restant", 10, Ui.White(0.55))));
        }
        var card = Ui.Pressable(Ui.Column(head, body), () => { detailOpen = true; tab = 0; Rebuild(); });
        card.Width = 162;
        Put(cardLayer, card, Mx(Edge - 46 - 208 + 16, 162), RowTop(i) + RowH / 2 - 36);
    }

    void Frame(double dt)
    {
        bool open = barHover || detailOpen || pinned >= 0;
        int i = hovered >= 0 ? hovered : pinned;
        grow.Target = open ? 1 : 0;
        cardOpen.Target = open && !detailOpen && i >= 0 ? 1 : 0;
        int at = i >= 0 ? i : lastCard;
        cardY.Target = 12 + at * (RowH + 10) + RowH / 2;
        if (cardOpen.X < 0.05) { cardY.X = cardY.Target; cardY.V = 0; }
        if (open) openSince += dt; else openSince = 0;
        if (SnapshotMode) { grow.X = grow.Target; cardOpen.X = cardOpen.Target; cardY.X = cardY.Target; openSince = 9; }
        else { grow.Step(dt); cardOpen.Step(dt); cardY.Step(dt); }

        double g = Math.Max(0, grow.X);
        bool visible = open || g > 0.02;
        shape.Data = Ui.Goo(Edge, PillTop, PillH, g, cardY.X, cardOpen.X);
        // au repos : juste le point et sa petite languette
        if (!visible) shape.Data = new RectangleGeometry(new Rect(Edge - 14, H / 2 - 22, 28, 44), 12, 12);
        shape.RenderTransform = Prefs.Left ? new MatrixTransform(-1, 0, 0, 1, W, 0) : Transform.Identity;
        shape.Visibility = dot.Visibility = party == null ? Visibility.Visible : Visibility.Hidden;
        if (visible) dot.Visibility = g < 0.15 && party == null ? Visibility.Visible : Visibility.Hidden;

        // Les anneaux « poussent » l'un après l'autre, puis s'effacent ensemble.
        for (int k = 0; k < pops.Count; k++)
        {
            var e = pops[k];
            double v = open ? Math.Min(1, Math.Max(0, (openSince - 0.10 - 0.09 * k) / 0.35)) : Math.Max(0, e.Opacity - dt / 0.16);
            double s = open ? 0.2 + 0.8 * (1 + 2.7 * Math.Pow(v - 1, 3) + 1.7 * Math.Pow(v - 1, 2)) : 0.2 + 0.8 * v;
            if (SnapshotMode) { v = open ? 1 : 0; s = 1; }
            e.Opacity = v;
            e.Visibility = v > 0.01 ? Visibility.Visible : Visibility.Hidden;
            e.RenderTransformOrigin = new Point(Prefs.Left ? 0 : 1, 0.5);
            e.RenderTransform = new ScaleTransform(s, s);
        }
        cardLayer.Opacity = Math.Min(1, Math.Max(0, (cardOpen.X - 0.55) * 2.5));
        AnimateParty();
    }
    double openSince;

    // Contrôle : images de la barre avec les vraies données.
    public void Snapshot(string dir)
    {
        SnapshotMode = true;
        string err; var q = Data.Usage(out err);
        Apply(Data.Scan(DateTime.Now.AddDays(-30)), true, q, err);
        Directory.CreateDirectory(dir);
        Action<string> shot = name =>
        {
            Rebuild();
            var back = new Border { Width = W, Height = H, Background = Ui.B("#2B5B5A") };
            Content = null; back.Child = canvas;
            back.Measure(new Size(W, H)); back.Arrange(new Rect(0, 0, W, H)); back.UpdateLayout();
            var bmp = new RenderTargetBitmap((int)W, (int)H, 96, 96, PixelFormats.Pbgra32);
            bmp.Render(back);
            var enc = new PngBitmapEncoder(); enc.Frames.Add(BitmapFrame.Create(bmp));
            using (var f = File.Create(System.IO.Path.Combine(dir, name + ".png"))) enc.Save(f);
            back.Child = null;
        };
        barHover = true; hovered = 1; shot("bulle");
        hovered = -1; detailOpen = true; tab = 0; shot("quotas");
        tab = 1; shot("sessions");
        tab = 2; shot("historique");
        detailOpen = false; barHover = false; shot("point");
        Celebrate(true, 82); party.Fixed = 3.0; shot("fleur");
    }
}
