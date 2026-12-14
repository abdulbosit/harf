using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Windows.Forms;

namespace Harf
{
    /// Draws the tray icon: the badge text (ЎЗ, OʻZ, ÖZ, EN) on a rounded square.
    internal static class BadgeIcon
    {
        public static readonly Color On = Color.FromArgb(37, 99, 235);   // blue
        public static readonly Color Off = Color.FromArgb(107, 114, 128); // gray
        public static readonly Color Problem = Color.FromArgb(234, 88, 12); // orange

        public static Icon Create(string text, Color background)
        {
            var size = SystemInformation.SmallIconSize;
            using (var bitmap = new Bitmap(size.Width, size.Height))
            {
                using (var g = Graphics.FromImage(bitmap))
                {
                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                    g.Clear(Color.Transparent);

                    float radius = size.Width / 4f;
                    using (var path = RoundedRect(new RectangleF(0, 0, size.Width - 1, size.Height - 1), radius))
                    using (var fill = new SolidBrush(background))
                        g.FillPath(fill, path);

                    var format = new StringFormat(StringFormat.GenericTypographic)
                    {
                        Alignment = StringAlignment.Center,
                        LineAlignment = StringAlignment.Center,
                        FormatFlags = StringFormatFlags.NoWrap,
                    };
                    // Shrink the font until the text fits.
                    float fontSize = size.Height * 0.62f;
                    Font font = null;
                    while (true)
                    {
                        font?.Dispose();
                        font = new Font("Segoe UI", fontSize, FontStyle.Bold, GraphicsUnit.Pixel);
                        var width = g.MeasureString(text, font, PointF.Empty, format).Width;
                        if (width <= size.Width - 2 || fontSize <= 5) break;
                        fontSize -= 0.5f;
                    }
                    using (font)
                    using (var ink = new SolidBrush(Color.White))
                        g.DrawString(text, font, ink, new RectangleF(0, 0.5f, size.Width, size.Height), format);
                }

                IntPtr handle = bitmap.GetHicon();
                try { return (Icon)Icon.FromHandle(handle).Clone(); }
                finally { NativeMethods.DestroyIcon(handle); }
            }
        }

        private static GraphicsPath RoundedRect(RectangleF r, float radius)
        {
            float d = radius * 2;
            var path = new GraphicsPath();
            path.AddArc(r.X, r.Y, d, d, 180, 90);
            path.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            path.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            path.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }
    }
}
