// Dessin : mêmes valeurs que Sources/Views.swift de l'application Mac.
using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using Path = System.Windows.Shapes.Path;

static class Ui
{
    public const string Ink = "#FF0B0C0E", Rim = "#FF4D4D4D", Purple = "#B58CFF", Red = "#F26B6B", Teal = "#4FE3C1", Orange = "#FFB547";
    public static readonly FontFamily Font = new FontFamily("Segoe UI");
    static readonly FontFamily Icons = new FontFamily("Segoe MDL2 Assets");

    public static Color C(string hex) { return (Color)ColorConverter.ConvertFromString(hex); }
    public static SolidColorBrush B(string hex) { return new SolidColorBrush(C(hex)); }
    public static SolidColorBrush White(double a) { return new SolidColorBrush(Color.FromArgb((byte)(a * 255), 255, 255, 255)); }

    public static TextBlock T(string s, double size, Brush color = null, bool bold = false)
    {
        return new TextBlock { Text = s, FontSize = size, Foreground = color ?? Brushes.White, FontFamily = Font,
            FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal, TextTrimming = TextTrimming.CharacterEllipsis };
    }

    static ImageBrush logo;
    // Logo teinté : l'image sert de masque.
    public static FrameworkElement Mark(string color, double size)
    {
        if (logo == null)
        {
            var img = new BitmapImage();
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("ClaudeLogo.png"))
            { img.BeginInit(); img.CacheOption = BitmapCacheOption.OnLoad; img.StreamSource = s; img.EndInit(); }
            logo = new ImageBrush(img) { Stretch = Stretch.Uniform };
        }
        return new Rectangle { Width = size, Height = size, Fill = B(color), OpacityMask = logo, VerticalAlignment = VerticalAlignment.Center };
    }

    public static Geometry Arc(double cx, double cy, double r, double fraction)
    {
        double a = Math.Min(fraction, 0.9999) * 2 * Math.PI;
        var fig = new PathFigure { StartPoint = new Point(cx, cy - r) };
        fig.Segments.Add(new ArcSegment(new Point(cx + r * Math.Sin(a), cy - r * Math.Cos(a)), new Size(r, r), 0, a > Math.PI, SweepDirection.Clockwise, true));
        return new PathGeometry(new[] { fig });
    }

    public static Grid Ring(string color, double? percent)
    {
        var g = new Grid { Width = 48, Height = 48 };
        g.Children.Add(new Ellipse { Stroke = White(0.13), StrokeThickness = 4.5 });
        if (percent != null)
            g.Children.Add(new Path { Stroke = B(color), StrokeThickness = 4.5, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round,
                Data = Arc(24, 24, 21.75, Math.Min(Math.Max(percent.Value / 100, 0.012), 1)) });
        g.Children.Add(Mark(color, 25));
        return g;
    }

    public static Border Pressable(FrameworkElement child, Action click)
    {
        var b = new Border { Child = child, Background = Brushes.Transparent, Cursor = Cursors.Hand };
        b.MouseLeftButtonUp += (s, e) => { e.Handled = true; click(); };
        return b;
    }

    public static Border IconButton(string glyph, double box, double size, Action click, double background = 0.10)
    {
        var t = new TextBlock { Text = glyph, FontFamily = Icons, FontSize = size, Foreground = White(0.85),
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        var b = Pressable(t, click);
        b.Width = box; b.Height = box; b.CornerRadius = new CornerRadius(box / 2); b.Background = White(Math.Max(background, 0.004));
        return b;
    }

    public static Border Chip(string title, bool on, Action click)
    {
        var b = Pressable(T(title, 11, White(on ? 1 : 0.65), on), click);
        b.Padding = new Thickness(10, 4, 10, 5); b.CornerRadius = new CornerRadius(11);
        b.Background = White(on ? 0.20 : 0.07); b.Margin = new Thickness(0, 0, 6, 0);
        return b;
    }

    public static FrameworkElement Divider() { return new Rectangle { Height = 1, Fill = White(0.18), Margin = new Thickness(0, 9, 0, 9) }; }

    // Ligne « gauche … droite »
    public static DockPanel Split(UIElement leftSide, FrameworkElement rightSide)
    {
        var d = new DockPanel { Margin = new Thickness(0, 2, 0, 2) };
        DockPanel.SetDock(rightSide, Dock.Right);
        rightSide.Margin = new Thickness(8, 0, 0, 0);
        rightSide.VerticalAlignment = VerticalAlignment.Center;
        d.Children.Add(rightSide);
        d.Children.Add(leftSide);
        return d;
    }

    public static StackPanel Row(params UIElement[] items)
    {
        var p = new StackPanel { Orientation = Orientation.Horizontal };
        foreach (var i in items) p.Children.Add(i);
        return p;
    }

    public static StackPanel Column(params UIElement[] items)
    {
        var p = new StackPanel();
        foreach (var i in items) if (i != null) p.Children.Add(i);
        return p;
    }

    static Geometry Box(double x, double y, double w, double h, double r)
    {
        return new RectangleGeometry(new Rect(x, y, Math.Max(0, w), Math.Max(0, h)), r, r);
    }

    static Geometry Union(Geometry a, Geometry b) { return Geometry.Combine(a, b, GeometryCombineMode.Union, null); }

    // Congé concave entre la barre et la bulle, pour l'effet « liquide ».
    static Geometry Fillet(double x, double y, double r, bool above)
    {
        var square = Box(x - r, above ? y - r : y, r + 1, r, 0);
        var circle = new EllipseGeometry(new Point(x - r, above ? y - r : y + r), r, r);
        return Geometry.Combine(square, circle, GeometryCombineMode.Exclude, null);
    }

    // Barre et bulle fondues en une seule forme. « edge » : bord de l'écran (à droite).
    public static Geometry Goo(double edge, double top, double pillH, double grow, double cardY, double open)
    {
        double g = Math.Max(0, grow), gw = Math.Pow(g, 0.55);
        double w = 14 + (86 - 14) * gw, h = 44 + (pillH - 44) * g, r = 12 + 18 * Math.Min(g, 1);
        double py = top + (pillH - h) / 2, px = edge - w;
        Geometry shape = Box(px, py, w + 40, h, r);
        double o = Math.Max(0, open), cw = 208 * o, ch = 84 * (0.5 + 0.5 * Math.Min(o, 1.15));
        if (cw > 2)
        {
            double cx = edge - 46 - cw, cy = top + cardY - ch / 2, rc = Math.Min(24, Math.Min(ch / 2, cw / 2));
            shape = Union(shape, Box(cx, cy, cw, ch, rc));
            double f = Math.Min(18, Math.Max(0, px - cx - rc));
            if (f > 1)
            {
                // la bulle se raccorde à la barre
                shape = Union(shape, Box(px - 1, cy, 30, ch, 0));
                if (cy - f > py) shape = Union(shape, Fillet(px, cy, f, true));
                if (cy + ch + f < py + h) shape = Union(shape, Fillet(px, cy + ch, f, false));
            }
        }
        return shape;
    }
}
