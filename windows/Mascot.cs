// La fleur et la fête de la remise à zéro, d'après Sources/Mascot.swift.
using System;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

class Party { public bool Week; public double Previous; public DateTime Start; public double? Fixed; }

static class Easing
{
    public static double Clamp(double x) { return Math.Min(Math.Max(x, 0), 1); }
    public static double Phase(double t, double from, double len) { return Clamp((t - from) / len); }
    public static double InOut(double x) { return x < 0.5 ? 2 * x * x : 1 - Math.Pow(-2 * x + 2, 2) / 2; }
    public static double Out(double x) { return 1 - Math.Pow(1 - x, 3); }
    public static double In(double x) { return x * x * x; }
    public static double Back(double x) { return 1 + 2.70158 * Math.Pow(x - 1, 3) + 1.70158 * Math.Pow(x - 1, 2); }
    public static double Bump(double t, double at, double width) { double x = Math.Abs(t - at) / width; return x >= 1 ? 0 : (1 + Math.Cos(Math.PI * x)) / 2; }
    public static double Mix(double a, double b, double k) { return a + (b - a) * k; }
}

class Scene : FrameworkElement
{
    public double T; public Party P; public bool Left;
    public static readonly double[] Radii = {
45.6, 47.8, 50.3, 52.8, 55.2, 57.4, 59.6, 61.7, 63.8, 65.9, 67.8, 69.7, 71.5, 73.6, 75.5, 77.4, 79.2, 80.9, 82.5, 84.0, 85.3, 86.4, 87.5, 88.3, 89.1, 89.6, 90.1, 90.3, 90.2, 89.9,
        89.4, 88.6, 87.6, 86.4, 84.9, 83.1, 81.1, 78.9, 76.4, 73.7, 71.1, 69.7, 70.4, 73.1, 76.9, 80.5, 83.5, 86.0, 88.2, 90.0, 91.5, 92.7, 93.6, 94.4, 95.0, 95.5, 95.9, 96.0, 95.9, 95.6,
        95.1, 94.3, 93.3, 91.8, 90.1, 88.1, 85.8, 83.0, 79.9, 76.6, 73.2, 69.7, 66.3, 62.8, 59.7, 57.4, 56.4, 56.9, 58.3, 60.3, 62.2, 64.0, 65.8, 67.6, 69.2, 71.0, 72.6, 74.1, 75.5, 76.7,
        77.8, 78.6, 79.4, 80.0, 80.5, 80.7, 80.7, 80.5, 80.0, 79.3, 78.3, 77.0, 75.4, 73.5, 71.4, 69.3, 67.0, 64.6, 62.0, 59.4, 56.6, 54.4, 53.0, 53.3, 54.9, 57.0, 59.3, 61.5, 63.7, 65.7,
        67.6, 69.3, 71.0, 72.7, 74.4, 76.0, 77.6, 79.2, 80.7, 82.0, 83.2, 84.3, 85.4, 86.4, 87.2, 88.0, 88.6, 89.1, 89.4, 89.7, 89.8, 89.7, 89.4, 88.9, 88.3, 87.5, 86.4, 85.2, 83.8, 82.1,
        80.3, 78.2, 75.9, 73.3, 70.6, 67.6, 65.1, 63.5, 63.8, 65.2, 67.2, 69.1, 70.9, 72.5, 74.1, 75.6, 77.0, 78.2, 79.4, 80.5, 81.4, 82.3, 83.1, 83.9, 84.4, 84.9, 85.2, 85.4, 85.6, 85.7,
        85.7, 85.7, 85.5, 85.3, 85.0, 84.6, 84.1, 83.5, 82.8, 82.0, 81.0, 79.9, 78.7, 77.5, 76.2, 74.8, 73.4, 71.9, 70.3, 68.6, 66.8, 64.8, 62.8, 60.7, 58.6, 56.5, 54.2, 51.8, 49.8, 48.8,
        49.1, 50.2, 51.5, 52.7, 54.0, 55.3, 56.7, 58.1, 59.8, 61.4, 63.2, 64.8, 66.4, 68.1, 69.8, 71.6, 73.3, 75.0, 76.7, 78.6, 80.5, 82.4, 84.2, 86.1, 87.9, 89.7, 91.4, 93.2, 94.8, 96.2,
        97.4, 98.3, 99.1, 99.5, 99.8, 99.7, 99.3, 98.5, 97.3, 95.7, 93.6, 91.2, 88.3, 85.0, 81.3, 77.4, 73.1, 68.6, 64.1, 59.8, 55.6, 51.8, 49.5, 48.8, 50.2, 53.0, 56.8, 60.9, 65.0, 68.7,
        72.1, 75.2, 78.3, 81.3, 84.0, 86.3, 88.3, 89.9, 91.2, 92.0, 92.5, 92.6, 92.3, 91.7, 90.7, 89.4, 87.7, 85.7, 83.7, 81.5, 79.3, 77.0, 74.7, 72.3, 69.9, 67.6, 65.3, 63.1, 60.7, 58.3,
        55.9, 53.7, 51.5, 49.4, 48.1, 48.3, 50.7, 54.4, 58.6, 62.5, 66.1, 69.5, 72.7, 75.6, 78.3, 80.6, 82.8, 84.7, 86.3, 87.7, 88.8, 89.8, 90.6, 91.2, 91.5, 91.7, 91.8, 91.7, 91.3, 90.8,
        90.1, 89.3, 88.3, 87.1, 85.7, 84.1, 82.4, 80.6, 78.7, 76.7, 74.7, 72.7, 70.6, 68.5, 66.6, 64.8, 63.0, 61.1, 59.3, 57.5, 55.8, 54.1, 52.4, 50.8, 49.1, 47.7, 46.4, 45.2, 44.3, 44.4 };
    const double W = 250, H = 262, End = 5.6;

    static SolidColorBrush B(Color c, double a = 1) { return new SolidColorBrush(Color.FromArgb((byte)(255 * Easing.Clamp(a)), c.R, c.G, c.B)); }
    static Pen Round(Brush b, double w) { return new Pen(b, w) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round }; }

    static Geometry Curve(Point a, Point control, Point b)
    {
        var f = new PathFigure { StartPoint = a };
        f.Segments.Add(new QuadraticBezierSegment(control, b, true));
        return new PathGeometry(new[] { f });
    }

    void Text(DrawingContext dc, string s, double size, FontWeight weight, Brush color, double cx, double y)
    {
        var f = new FormattedText(s, CultureInfo.CurrentCulture, FlowDirection.LeftToRight,
            new Typeface(Ui.Font, FontStyles.Normal, weight, FontStretches.Normal), size, color);
        dc.DrawText(f, new Point(cx - f.Width / 2, y - f.Height / 2));
    }

    protected override void OnRender(DrawingContext dc)
    {
        double t = T, side = Left ? -1 : 1;
        double grow = Math.Max(0, Easing.Back(Easing.Phase(t, 0, 0.55)) * (1 - Easing.In(Easing.Phase(t, End - 0.55, 0.5))));
        double cw = Easing.Mix(26, 228, grow), ch = Easing.Mix(44, 236, grow);
        double cardX = Left ? cw / 2 - 7 : W - cw / 2 + 7, cx = Left ? 114 : W - 114;
        double radius = Easing.Mix(12, 30, Math.Min(grow, 1));
        var card = new Rect(cardX - cw / 2, H / 2 - ch / 2, cw, ch);
        dc.DrawRoundedRectangle(Ui.B(Ui.Ink), new Pen(Ui.B(Ui.Rim), 1.6), card, radius, radius);
        dc.PushClip(new RectangleGeometry(card, radius, radius));

        double inP = Easing.Phase(t, 0.3, 0.75), outP = Easing.Phase(t, End - 0.95, 0.6);
        double arrive = Easing.Back(inP) * (1 - Easing.In(outP)), travel = (1 - arrive) * 80 * side;
        double appear = Easing.Out(Easing.Phase(t, 0.3, 0.3));
        double roll = ((1 - Easing.Out(inP)) + Easing.In(outP)) * 300 * side;
        double spin = P.Week ? Easing.InOut(Easing.Phase(t, 2.05, 0.7)) * 360 : 0;
        double sway = Math.Sin(t * 3.2) * 7 * Easing.Phase(t, 2.8, 0.4) * (1 - outP);

        double left0 = 1 - Math.Min(Math.Max(P.Previous, 0), 100) / 100, fillP = Easing.InOut(Easing.Phase(t, 0.85, 1.15));
        double fill = Easing.Mix(left0, 1, fillP), flash = Easing.Bump(t, 2.12, 0.45);
        double ringIn = Easing.Phase(t, 0.55, 0.3) * (1 - Easing.Phase(t, End - 1.1, 0.3));
        var col = Color.FromRgb((byte)(255 * Easing.Mix(0.95, 0.31, fillP)), (byte)(255 * Easing.Mix(0.42, 0.89, fillP)), (byte)(255 * Easing.Mix(0.42, 0.76, fillP)));

        double jt = t - 2.0;
        double squash = jt > 0 && jt < 0.16 ? jt / 0.16 : (jt >= 0.16 && jt < 0.7 ? Math.Max(0, 1 - (jt - 0.16) / 0.1) : 0);
        double air = jt > 0.16 && jt < 0.7 ? Math.Sin(Math.PI * (jt - 0.16) / 0.54) : 0, land = Easing.Bump(t, 2.75, 0.14);
        double sx = 1 + 0.14 * squash - 0.06 * air + 0.1 * land, sy = 1 - 0.2 * squash + 0.1 * air - 0.12 * land, fy = 98;

        // jauge
        dc.PushOpacity(ringIn);
        dc.DrawEllipse(null, new Pen(Ui.White(0.12), 6), new Point(cx, fy), 58, 58);
        dc.DrawGeometry(null, Round(B(col), 6 + 4 * flash), Ui.Arc(cx, fy, 58, fill));
        dc.Pop();

        // pluie de pétales
        double ct = t - 2.05;
        var orange = Color.FromRgb(255, 111, 61);
        if (ct > 0 && ct < 1.6)
            for (int i = 0, n = P.Week ? 26 : 18; i < n; i++)
            {
                double r1 = Math.Abs(Math.Sin(i * 12.9898) * 43758.5453) % 1, r2 = Math.Abs(Math.Sin(i * 78.233) * 12345.678) % 1;
                double a = (double)i / n * 2 * Math.PI + r1 * 0.4, d = (95 + 70 * r2) * ct * (1 - ct / 3.2), life = 1 - ct / 1.6;
                double s = (0.55 + 0.5 * r2) * (0.6 + 0.4 * life);
                var m = Matrix.Identity;
                m.Scale(s, s); m.Rotate((a + ct * (4 + 6 * r1)) * 180 / Math.PI);
                m.Translate(cx + Math.Cos(a) * d, fy + Math.Sin(a) * d + 55 * ct * ct);
                dc.PushTransform(new MatrixTransform(m));
                dc.DrawEllipse(B(i % 3 == 0 ? col : orange, life), null, new Point(), 7, 3.2);
                dc.Pop();
            }

        // la fleur
        double tip = (-90 + 360 * fill) * Math.PI / 180, follow = Easing.Phase(t, 0.8, 0.25) * (1 - Easing.Phase(t, 1.95, 0.15));
        double lx = Easing.Mix(0.42, Math.Cos(tip), follow), ly = Easing.Mix(-0.91, Math.Sin(tip), follow);
        double happy = Easing.Phase(t, 2.02, 0.12) * (1 - Easing.Phase(t, 3.25, 0.2));
        double blink = Math.Min(1, Easing.Bump(t, 3.75, 0.09) + Easing.Bump(t, End - 1.25, 0.08));
        double bloom = Easing.Mix(0.25, 1, Easing.Back(Easing.Phase(t, 0.35, 0.6))) * (1 - 0.6 * Easing.In(outP));
        double smile = Easing.Clamp(happy * 0.9 + 0.35 * Easing.Bump(t, 1.4, 0.5));

        var tm = Matrix.Identity;
        tm.ScaleAt(sx, sy, 0, 50);
        tm.Rotate(roll + spin + sway);
        double scale = Math.Max(0.05, Easing.Mix(0.15, 1, arrive)) * appear;
        tm.Scale(scale, scale);
        tm.Translate(cx + travel, fy - 26 * air);
        dc.PushTransform(new MatrixTransform(tm));
        dc.PushTransform(new ScaleTransform(100.0 / 240, 100.0 / 240));
        Flower(dc, t, bloom, orange, blink, happy, lx, ly, smile);
        dc.Pop(); dc.Pop();

        double textP = Easing.Out(Easing.Phase(t, 2.3, 0.4)) * (1 - Easing.Phase(t, End - 1.3, 0.3));
        dc.PushOpacity(textP);
        Text(dc, P.Week ? "Semaine rechargée !" : "Session 5 h rechargée !", 14, FontWeights.Bold, Brushes.White, cx, 199 + 10 * (1 - textP));
        Text(dc, "100 % disponible · avant : " + Math.Round(P.Previous) + " % utilisés", 10.5, FontWeights.Normal, Ui.White(0.65), cx, 217 + 10 * (1 - textP));
        dc.Pop();
        dc.Pop();
    }

    static void Flower(DrawingContext dc, double time, double bloom, Color orange, double blink, double happy, double lx, double ly, double smile)
    {
        var geo = new StreamGeometry();
        double open = 0.3 + 0.7 * bloom;
        using (var g = geo.Open())
            for (int k = 0; k < Radii.Length; k++)
            {
                double deg = k * 360.0 / Radii.Length, r = Radii[k], tip = Easing.Clamp((r - 44) / 56);
                double sway = (0.05 * Math.Sin(time * 4.6 + deg * 0.07) + 0.03 * Math.Sin(time * 3.1 + deg * 0.12 + 1)) * tip;
                double rr = 44 + (r - 44) * open * (1 + 0.035 * Math.Sin(time * 3.1 + deg * 0.05)), a = deg * Math.PI / 180 + sway;
                var pt = new Point(Math.Cos(a) * rr, Math.Sin(a) * rr);
                if (k == 0) g.BeginFigure(pt, true, true); else g.LineTo(pt, true, true);
            }
        dc.DrawGeometry(B(orange), null, geo);
        var ink = Color.FromRgb(18, 18, 18);
        double eye = Math.Max(0, 1 - blink) * (1 - happy);
        foreach (var e in new[] { new Point(-19.2, 1.5), new Point(19, -4.6) })
        {
            if (eye > 0.03)
            {
                var white = new EllipseGeometry(e, 10.2, 11.2 * eye);
                dc.DrawGeometry(Brushes.White, null, white);
                dc.PushClip(white);
                dc.DrawEllipse(B(ink), null, new Point(e.X + lx * 7.4, e.Y + ly * 7.4), 6.4, 6.4);
                dc.Pop();
            }
            if (happy > 0.03) dc.DrawGeometry(null, Round(B(ink, happy), 2.8), Curve(new Point(e.X - 8, e.Y + 3), new Point(e.X, e.Y - 9), new Point(e.X + 8, e.Y + 3)));
            else if (blink > 0.5) dc.DrawGeometry(null, Round(B(ink), 2.4), Curve(new Point(e.X - 9, e.Y), new Point(e.X, e.Y + 5), new Point(e.X + 9, e.Y)));
        }
        dc.DrawGeometry(smile > 0.05 ? B(Color.FromRgb(90, 13, 13), smile) : null, Round(B(ink), 2.6),
            Curve(new Point(-3.2 - 3 * smile, 3.6), new Point(1.2, 10 + 9 * smile), new Point(5.5 + 3 * smile, 3.5)));
    }
}

partial class Bar
{
    Party party;

    public void Celebrate(bool week, double previous)
    {
        if (barHover && !SnapshotMode && settings == null) return;
        party = new Party { Week = week, Previous = previous, Start = DateTime.Now };
        partyLayer.Children.Clear();
    }

    void AnimateParty()
    {
        if (party == null) { if (partyLayer.Children.Count > 0) partyLayer.Children.Clear(); return; }
        double t = party.Fixed ?? (DateTime.Now - party.Start).TotalSeconds;
        if (t > 5.6) { party = null; partyLayer.Children.Clear(); settleUntil = DateTime.Now.AddSeconds(1); return; }
        if (partyLayer.Children.Count == 0)
        {
            var scene = new Scene { Width = 250, Height = 262 };
            scene.MouseLeftButtonUp += (s, e) => { party = null; settleUntil = DateTime.Now.AddSeconds(1); };   // un clic la congédie
            partyLayer.Children.Add(scene);
        }
        var v = (Scene)partyLayer.Children[0];
        v.P = party; v.T = t; v.Left = Prefs.Left;
        Canvas.SetLeft(v, Mx(Edge - 250, 250)); Canvas.SetTop(v, (H - 262) / 2);
        v.InvalidateVisual();
    }
}
