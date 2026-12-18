using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;

namespace Harf
{
    /// A small bar at the bottom of the screen while dictating, drawn as one of Harf's keys: it sinks while right Ctrl
    /// is held and pops up when it is let go. It shows the language (a globe until it is known) and bars that move with
    /// the voice, not the words: those are typed where the cursor is. It never takes the keyboard and lets clicks
    /// through. Port of mac/Sources/DictationBar.swift.
    internal sealed class DictationBar
    {
        private const double Depth = 5;
        private readonly Window window;
        private readonly Border face;
        private readonly ContentControl badge = new ContentControl { Focusable = false };
        private readonly Rectangle[] bars = new Rectangle[9];
        private static readonly double[] BarShape = { 0.4, 0.6, 0.8, 0.95, 1, 0.95, 0.8, 0.6, 0.4 };
        private readonly TranslateTransform press = new TranslateTransform();
        private readonly TranslateTransform rise = new TranslateTransform();
        private string shownBadge;
        private double level;
        private bool listening;
        private bool shown;

        public DictationBar()
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal };
            row.Children.Add(badge);
            var canvas = new Canvas { Width = 76, Height = 26, Margin = new Thickness(14, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
            for (int i = 0; i < bars.Length; i++)
            {
                bars[i] = new Rectangle { Width = 4, RadiusX = 2, RadiusY = 2 };
                bars[i].SetResourceReference(Shape.FillProperty, "HeroBrush");
                Canvas.SetLeft(bars[i], i * (76 - 4) / (bars.Length - 1.0));
                canvas.Children.Add(bars[i]);
            }
            row.Children.Add(canvas);

            face = new Border
            {
                CornerRadius = new CornerRadius(15),
                Padding = new Thickness(10, 10, 16, 10),
                BorderThickness = new Thickness(0.5),
                Child = row,
                RenderTransform = press,
            };
            face.SetResourceReference(Border.BackgroundProperty, "KeyFace");
            face.SetResourceReference(Border.BorderBrushProperty, "KeyEdge");
            var side = new Border { CornerRadius = new CornerRadius(15), Margin = new Thickness(0, Depth, 0, -Depth) };
            side.SetResourceReference(Border.BackgroundProperty, "KeySide");
            var key = new Grid { Margin = new Thickness(18, 14, 18, 18 + Depth), RenderTransform = rise };
            key.Children.Add(side);
            key.Children.Add(face);
            key.Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 10, ShadowDepth = 4, Direction = 270, Opacity = 0.18 };

            window = new Window
            {
                WindowStyle = WindowStyle.None,
                AllowsTransparency = true,
                Background = Brushes.Transparent,
                Topmost = true,
                ShowInTaskbar = false,
                ShowActivated = false,
                ResizeMode = ResizeMode.NoResize,
                SizeToContent = SizeToContent.WidthAndHeight,
                Focusable = false,
                IsHitTestVisible = false,
                Opacity = 0,
                Content = key,
            };
            window.SourceInitialized += (s, e) =>
            {
                var handle = new WindowInteropHelper(window).Handle;
                SetWindowLong(handle, GWL_EXSTYLE, GetWindowLong(handle, GWL_EXSTYLE) | WS_EX_NOACTIVATE | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW);
            };
            CompositionTarget.Rendering += (s, e) => { if (shown) Animate(); };
        }

        /// Listening (the key sinks), finishing (it pops up) or done (the bar goes).
        public void Show(Dictation.State state)
        {
            listening = state == Dictation.State.Listening;
            Move(press, listening ? Depth : 0, 0.12);
            if (state == Dictation.State.Idle)
            {
                shown = false;
                Fade(0, 10, 0.25, () => { if (!shown) window.Hide(); });
                return;
            }
            if (shown) return;
            shown = true;
            ShowBadge("");
            level = 0;
            Place();
            window.Show();
            rise.Y = 16;
            Fade(1, 0, 0.3, null);
        }

        /// The language's badge (OʻZ, EN…); "" while Harf is still finding out which language it is.
        public void ShowBadge(string text)
        {
            if (text == shownBadge) return;
            shownBadge = text;
            FrameworkElement chip;
            if (string.IsNullOrEmpty(text))
            {
                chip = new Border
                {
                    Width = 26,
                    Height = 26,
                    CornerRadius = new CornerRadius(26 * 0.24),
                    Child = new TextBlock
                    {
                        Text = "\uE774", // Globe
                        FontFamily = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets"),
                        FontSize = 15,
                        Foreground = Brushes.White,
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center,
                    },
                };
                chip.SetResourceReference(Border.BackgroundProperty, "HeroBrush");
            }
            else
            {
                chip = Visuals.BadgeChip(text, 26);
            }
            var pop = new ScaleTransform(0.6, 0.6, 13, 13);
            chip.RenderTransform = pop;
            badge.Content = chip;
            var grow = new DoubleAnimation(1, TimeSpan.FromSeconds(0.3)) { EasingFunction = new BackEase { Amplitude = 0.5, EasingMode = EasingMode.EaseOut } };
            pop.BeginAnimation(ScaleTransform.ScaleXProperty, grow);
            pop.BeginAnimation(ScaleTransform.ScaleYProperty, grow);
        }

        /// How loud the voice is, 0…1: rises at once, falls slowly, so the bars don't flicker.
        public void Hear(float loudness) => level = Math.Max(loudness, level * 0.82);

        private void Animate()
        {
            double time = Environment.TickCount / 1000.0;
            for (int i = 0; i < bars.Length; i++)
            {
                double sway = listening && !SystemParameters.ClientAreaAnimation ? 1 : listening ? 0.7 + 0.3 * Math.Sin(time * 9 + i * 1.3) : 1;
                double amount = Math.Max(0.16, (listening ? level : 0) * BarShape[i] * sway);
                double height = Math.Max(4, 26 * amount);
                bars[i].Height = height;
                Canvas.SetTop(bars[i], (26 - height) / 2);
            }
            if (!listening) level *= 0.8;
        }

        /// Bottom centre of the screen the pointer is on, just above the taskbar.
        private void Place()
        {
            var screen = System.Windows.Forms.Screen.FromPoint(System.Windows.Forms.Cursor.Position).WorkingArea;
            window.UpdateLayout();
            var source = PresentationSource.FromVisual(window);
            double scale = source?.CompositionTarget?.TransformToDevice.M11 ?? 1;
            double width = window.ActualWidth > 0 ? window.ActualWidth : 160;
            double height = window.ActualHeight > 0 ? window.ActualHeight : 90;
            window.Left = screen.Left / scale + (screen.Width / scale - width) / 2;
            window.Top = screen.Bottom / scale - height - 4;
        }

        private void Fade(double opacity, double y, double seconds, Action done)
        {
            var fade = new DoubleAnimation(opacity, TimeSpan.FromSeconds(seconds));
            if (done != null) fade.Completed += (s, e) => done();
            window.BeginAnimation(UIElement.OpacityProperty, fade);
            Move(rise, y, seconds);
        }

        private static void Move(TranslateTransform transform, double y, double seconds) =>
            transform.BeginAnimation(TranslateTransform.YProperty,
                new DoubleAnimation(y, TimeSpan.FromSeconds(seconds)) { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } });

        private const int GWL_EXSTYLE = -20;
        private const int WS_EX_TRANSPARENT = 0x00000020;
        private const int WS_EX_TOOLWINDOW = 0x00000080;
        private const int WS_EX_NOACTIVATE = 0x08000000;

        [DllImport("user32.dll")]
        private static extern int GetWindowLong(IntPtr hWnd, int nIndex);

        [DllImport("user32.dll")]
        private static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);
    }
}
