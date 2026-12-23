using System;
using System.Threading;
using System.Windows;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        if (args.Length == 2 && args[0] == "--snapshot") { new Application(); new Bar().Snapshot(args[1]); return; }
        if (args.Length == 1 && args[0] == "--selftest") { Environment.Exit(Bar.SelfTest()); }
        bool first;
        using (var signal = new EventWaitHandle(false, EventResetMode.AutoReset, "ClaudeQuota.Windows.Show"))
        using (var mutex = new Mutex(true, "ClaudeQuota.Windows", out first))
        {
            if (!first) { signal.Set(); return; }
            var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
            var bar = new Bar();
            var menu = new Forms.ContextMenuStrip();
            menu.Items.Add("Quotas", null, (s, e) => bar.ShowDetail());
            menu.Items.Add("Actualiser", null, (s, e) => bar.Refresh(true));
            menu.Items.Add("Réglages…", null, (s, e) => bar.OpenSettings());
            menu.Items.Add("Quitter", null, (s, e) => app.Shutdown());
            var tray = new Forms.NotifyIcon { Icon = System.Drawing.SystemIcons.Information, Text = "Claude Quota", Visible = true, ContextMenuStrip = menu };
            tray.MouseClick += (s, e) => { if (e.Button == Forms.MouseButtons.Left) bar.ShowDetail(); };
            var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(15) };
            timer.Tick += (s, e) => bar.Refresh(false);
            timer.Start();
            bar.Show();
            bar.Place();
            ThreadPool.RegisterWaitForSingleObject(signal, (o, late) => bar.Dispatcher.BeginInvoke(new Action(bar.ShowDetail)), null, -1, false);
            bar.Refresh(true);
            app.Run();
            tray.Dispose();
        }
    }
}
