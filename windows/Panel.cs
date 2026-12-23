// Panneau détaillé : Quotas, Sessions du jour, Historique. Puis la fenêtre de réglages.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

partial class Bar
{
    static readonly string[] Periods = { "5 h", "Aujourd'hui", "7 jours", "30 jours" };
    static readonly string[] Models = { "Fable", "Opus", "Sonnet", "Haiku", "Autre" };
    static string ColorOf(string m) { return m == "Fable" ? "#F2C14E" : m == "Opus" ? "#B58CFF" : m == "Sonnet" ? "#F26B6B" : m == "Haiku" ? "#6CB6FF" : "#A0A4AD"; }
    static string Name(string m) { return m == "Autre" ? "Autre modèle" : "Claude " + m; }

    static FrameworkElement MarkRow(string color, string name)
    {
        var t = Ui.T(name, 13); t.Margin = new Thickness(7, 0, 0, 0);
        return Ui.Row(Ui.Mark(color, 15), t);
    }

    static ScrollViewer Scroll(UIElement content)
    {
        return new ScrollViewer { Content = content, VerticalScrollBarVisibility = ScrollBarVisibility.Hidden };
    }

    Border Detail()
    {
        var chips = Ui.Row(Ui.Chip("Quotas", tab == 0, () => { tab = 0; Rebuild(); }),
                           Ui.Chip("Sessions du jour", tab == 1, () => { tab = 1; Rebuild(); }),
                           Ui.Chip("Historique", tab == 2, () => { tab = 2; historyProject = null; Rebuild(); }));
        var close = Ui.IconButton("\uE8BB", 26, 9, () => { detailOpen = false; Rebuild(); });
        var gear = Ui.IconButton("\uE713", 26, 12, OpenSettings); gear.Margin = new Thickness(0, 0, 8, 0);
        var head = Ui.Split(chips, Ui.Row(gear, close));
        head.Margin = new Thickness(0, 0, 0, 12);
        DockPanel.SetDock(head, Dock.Top);
        var dock = new DockPanel();
        dock.Children.Add(head);
        dock.Children.Add(tab == 0 ? QuotasTab() : tab == 1 ? SessionsTab() : HistoryTab());
        return new Border { Width = 390, Height = 450, CornerRadius = new CornerRadius(26), Background = Ui.B(Ui.Ink),
            BorderBrush = Ui.B(Ui.Rim), BorderThickness = new Thickness(1.4), Padding = new Thickness(18, 16, 18, 14), Child = dock };
    }

    UIElement QuotasTab()
    {
        var s = new StackPanel();
        var grid = new Grid();
        foreach (var w in new[] { 1.6, 0.7, 0.7, 1.2 }) grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(w, GridUnitType.Star) });
        Action<int, int, FrameworkElement> cell = (r, c, e) =>
        {
            while (grid.RowDefinitions.Count <= r) grid.RowDefinitions.Add(new RowDefinition());
            e.Margin = new Thickness(0, 3, 0, 3);
            if (c > 0) e.HorizontalAlignment = HorizontalAlignment.Right;
            Grid.SetRow(e, r); Grid.SetColumn(e, c); grid.Children.Add(e);
        };
        var titles = new[] { "Limite", "Utilisé", "Restant", "Remise à zéro" };
        for (int c = 0; c < 4; c++) cell(0, c, Ui.T(titles[c], 10.5, Ui.White(0.5)));
        for (int i = 0; i < 3; i++)
        {
            double? p = Percent(i);
            var note = Note(i);
            cell(i + 1, 0, MarkRow(Colors[i], Names[i]));
            cell(i + 1, 1, Ui.T(Pc(p), 13));
            cell(i + 1, 2, Ui.T(p == null ? "–" : Pc(100 - p), 13));
            cell(i + 1, 3, Ui.T(note == "" ? "–" : note.Replace("↻ ", "dans "), 13, Ui.White(0.65)));
        }
        s.Children.Add(grid);
        if (error != null) s.Children.Add(Ui.T(error, 11, Ui.B(Ui.Orange)));
        s.Children.Add(Ui.Divider());

        double added;
        bool has = days.TryGetValue(DateTime.Today.ToString("yyyy-MM-dd"), out added);
        var today = Ui.Column(Ui.T("Aujourd'hui", 10.5, Ui.White(0.5)), Ui.T(has ? "+" + Math.Round(added) + "% de la semaine" : "–", 13, null, true),
                              Ui.T(Tok(entries.Where(e => e.Time >= DateTime.Today).Sum(e => e.Total)) + " tok", 10.5, Ui.White(0.65)));
        var week = Ui.Column(Ui.T("Cette semaine (7 j)", 10.5, Ui.White(0.5)), Ui.T(Percent(1) == null ? "–" : Pc(Percent(1)) + " utilisés", 13, null, true),
                             Ui.T(Note(1).Replace("↻ ", "remise à zéro dans "), 10.5, Ui.White(0.65)));
        foreach (TextBlock t in week.Children) t.HorizontalAlignment = HorizontalAlignment.Right;
        s.Children.Add(Ui.Split(today, week));
        s.Children.Add(Ui.Divider());

        s.Children.Add(Ui.T("Tokens consommés par modèle", 10.5, Ui.White(0.5)));
        var periods = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 6, 0, 6) };
        for (int i = 0; i < 4; i++) { int n = i; periods.Children.Add(Ui.Chip(Periods[i], Prefs.Period == i, () => { Prefs.Period = n; SavePrefs(); })); }
        s.Children.Add(periods);
        var now = DateTime.Now;
        var since = new[] { now.AddHours(-5), now.Date, now.AddDays(-7), now.AddDays(-30) }[Prefs.Period];
        var sel = entries.Where(e => e.Time >= since).ToList();
        if (sel.Count == 0) s.Children.Add(Ui.T("Aucun sur cette période.", 12, Ui.White(0.55)));
        foreach (var m in Models.Where(m => sel.Any(e => e.Model == m)))
            s.Children.Add(Ui.Split(MarkRow(ColorOf(m), Name(m)), Ui.T(Tok(sel.Where(e => e.Model == m).Sum(e => e.Total)) + " tok", 13)));
        if (sel.Count > 0) s.Children.Add(Ui.Split(Ui.T("Total", 13, null, true), Ui.T(Tok(sel.Sum(e => e.Total)) + " tok", 13, null, true)));

        var foot = Ui.T(measured == DateTime.MinValue ? "Chargement des quotas…" : "Mesuré par Claude Code à " + measured.ToString("HH:mm") + ".", 10.5, Ui.White(0.45));
        foot.Margin = new Thickness(0, 6, 0, 0);
        DockPanel.SetDock(foot, Dock.Bottom);
        var d = new DockPanel();
        d.Children.Add(foot); d.Children.Add(Scroll(s));
        return d;
    }

    UIElement SessionsTab()
    {
        var list = entries.Where(e => e.Time >= DateTime.Today).GroupBy(e => e.Session).OrderByDescending(g => g.Max(e => e.Time)).ToList();
        if (list.Count == 0) return Ui.T("Aucune session Claude Code aujourd'hui.", 13, Ui.White(0.55));
        var rows = new StackPanel();
        foreach (var g in list)
        {
            var start = g.Min(e => e.Time); var end = g.Max(e => e.Time);
            var models = g.GroupBy(e => e.Model).OrderByDescending(m => m.Sum(e => e.Total)).Select(m => m.Key).ToList();
            int min = Math.Max(1, (int)(end - start).TotalMinutes);
            var title = Ui.Row(Ui.T(g.OrderBy(e => e.Time).First().Project, 13, null, true));
            ((TextBlock)title.Children[0]).MaxWidth = 190;
            if (DateTime.Now - end < TimeSpan.FromMinutes(5))
            {
                var live = Ui.T("● en cours", 10, Ui.B(Ui.Teal)); live.Margin = new Thickness(6, 3, 0, 0); title.Children.Add(live);
            }
            var sub = Ui.T(start.ToString("HH:mm") + " – " + end.ToString("HH:mm") + " · " + (min >= 60 ? (min / 60) + " h " + (min % 60).ToString("00") : min + " min") + " · " + string.Join(" + ", models), 10.5, Ui.White(0.5));
            var mark = Ui.Mark(ColorOf(models[0]), 18); mark.Margin = new Thickness(0, 0, 10, 0);
            var text = Ui.Column(title, sub); text.MaxWidth = 250;
            var row = Ui.Split(Ui.Row(mark, text), Ui.T(Tok(g.Sum(e => e.Total)) + " tok", 13, null, true));
            row.Margin = new Thickness(0, 0, 0, 12);
            rows.Children.Add(row);
        }
        var foot = Ui.Column(Ui.Divider(), Ui.Split(Ui.T(list.Count + " session" + (list.Count > 1 ? "s" : "") + " aujourd'hui", 10.5, Ui.White(0.75)),
                             Ui.T(Tok(list.Sum(g => g.Sum(e => e.Total))) + " tok", 12, null, true)));
        DockPanel.SetDock(foot, Dock.Bottom);
        var d = new DockPanel();
        d.Children.Add(foot); d.Children.Add(Scroll(rows));
        return d;
    }

    static string ProjectName(string path) { return path.TrimEnd('\\', '/').Split('\\', '/').Last(); }
    static string Day(long ticks) { return new DateTime(ticks).ToString("dd/MM/yy"); }

    UIElement Totals(string title, string subtitle, List<Kept> list)
    {
        Func<int, long> sum = i => list.Sum(k => k.models.Values.Sum(v => v[i]));
        var p = Ui.Column(Ui.Split(Ui.T(title, 13, null, true), Ui.T(Tok(list.Sum(k => Total(k))) + " tok", 20, null, true)),
            Ui.T(subtitle, 10.5, Ui.White(0.5)),
            Ui.T("Entrée " + Tok(sum(0)) + " · Sortie " + Tok(sum(1)) + " · Cache écrit " + Tok(sum(2)) + " · relu " + Tok(sum(3)), 11, Ui.White(0.65)));
        foreach (var m in Models.Where(m => list.Any(k => k.models.ContainsKey(m))))
            p.Children.Add(Ui.Split(MarkRow(ColorOf(m), Name(m)), Ui.T(Tok(list.Where(k => k.models.ContainsKey(m)).Sum(k => k.models[m].Sum())) + " tok", 12)));
        p.Children.Add(Ui.Divider());
        return p;
    }

    UIElement HistoryTab()
    {
        if (history.Count == 0) return Ui.T("Aucune session Claude Code enregistrée.", 13, Ui.White(0.55));
        var projects = history.GroupBy(k => k.path, StringComparer.OrdinalIgnoreCase).OrderByDescending(g => g.Sum(k => Total(k))).ToList();
        var chosen = projects.FirstOrDefault(g => g.Key == historyProject);
        var rows = new StackPanel();
        var top = new StackPanel();
        if (chosen != null)
        {
            top.Children.Add(Ui.Pressable(Ui.T("‹ Tous les projets", 11, Ui.White(0.7)), () => { historyProject = null; Rebuild(); }));
            top.Children.Add(Totals(ProjectName(chosen.Key), chosen.Count() + " session(s)", chosen.ToList()));
            foreach (var k in chosen)
                rows.Children.Add(Ui.Split(Ui.Column(Ui.T(Day(k.start) + " à " + new DateTime(k.start).ToString("HH:mm"), 12, null, true),
                    Ui.T(string.Join(" + ", k.models.Keys), 10.5, Ui.White(0.5))), Ui.T(Tok(Total(k)) + " tok", 12)));
        }
        else
        {
            top.Children.Add(Totals("Tous les projets", history.Count + " session(s) · " + projects.Count + " projet(s) · depuis le " + Day(history.Min(k => k.start)), history));
            foreach (var g in projects)
            {
                var key = g.Key;
                var text = Ui.Column(Ui.T(ProjectName(key), 13, null, true), Ui.T(g.Count() + " session(s) · dernière le " + Day(g.Max(k => k.end)), 10.5, Ui.White(0.5)));
                text.MaxWidth = 250;
                rows.Children.Add(Ui.Pressable(Ui.Split(text, Ui.T(Tok(g.Sum(k => Total(k))) + " tok  ›", 13)), () => { historyProject = key; Rebuild(); }));
            }
        }
        DockPanel.SetDock(top, Dock.Top);
        var d = new DockPanel();
        d.Children.Add(top); d.Children.Add(Scroll(rows));
        return d;
    }

    // ---------- Réglages ----------

    public static readonly string Startup = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Startup), "Claude Quota.cmd");
    Window settings;

    public void OpenSettings()
    {
        if (settings != null) { settings.Activate(); return; }
        settings = new Window { Title = "Claude Quota — Réglages", Width = 380, SizeToContent = SizeToContent.Height, ResizeMode = ResizeMode.NoResize,
            Background = Ui.B("#FF17181B"), WindowStartupLocation = WindowStartupLocation.CenterScreen, Topmost = true };
        settings.Closed += (s, e) => settings = null;
        Fill();
        settings.Show();
    }

    void Fill()
    {
        Func<string, bool, Action, CheckBox> check = (label, on, change) =>
        {
            var c = new CheckBox { Content = Ui.T(label, 13), IsChecked = on, Margin = new Thickness(0, 6, 0, 6) };
            c.Click += (s, e) => change();
            return c;
        };
        var side = Ui.Row(Ui.Chip("Droite", !Prefs.Left, () => { Prefs.Left = false; SavePrefs(); Fill(); }),
                          Ui.Chip("Gauche", Prefs.Left, () => { Prefs.Left = true; SavePrefs(); Fill(); }));
        var demo = Ui.Chip("Voir l'animation", false, () => Celebrate(false, 82));
        demo.HorizontalAlignment = HorizontalAlignment.Left;
        var p = Ui.Column(Ui.T("Quotas", 14, null, true),
            Ui.T(error ?? (measured == DateTime.MinValue ? "Chargement…" : "Lus par Claude Code à " + measured.ToString("HH:mm")), 12, Ui.White(0.65)),
            Ui.Divider(), Ui.T("Côté de l'écran", 13), side, Ui.Divider(),
            check("Animation de remise à zéro", Prefs.Celebrate, () => { Prefs.Celebrate = !Prefs.Celebrate; SavePrefs(); }), demo,
            check("Lancer au démarrage de Windows", File.Exists(Startup), ToggleStartup));
        p.Margin = new Thickness(18);
        settings.Content = p;
    }

    public static void ToggleStartup()
    {
        if (File.Exists(Startup)) File.Delete(Startup);
        else File.WriteAllText(Startup, "@start \"\" \"" + Process.GetCurrentProcess().MainModule.FileName + "\"\r\n", Encoding.Default);
    }
}
