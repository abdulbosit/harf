using System;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using Microsoft.Win32;

namespace Harf
{
    public partial class HarfStyles : ResourceDictionary
    {
        public HarfStyles() { InitializeComponent(); }
    }

    /// Light and dark colours (following the Windows "app mode" setting) and the shared styles.
    /// Harf's message loop is the Windows Forms one of the tray icon; the WPF Application object
    /// is only created to hold these resources for every window.
    internal static class Theme
    {
        private static ResourceDictionary palette;
        private static ResourceDictionary strings;

        public static void Init()
        {
            if (Application.Current == null)
                new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
            var resources = Application.Current.Resources;
            resources.MergedDictionaries.Add(new HarfStyles());
            Apply();
            ApplyStrings();
            L.LanguageChanged += ApplyStrings;
            var dispatcher = Application.Current.Dispatcher;
            // Windows may send this on another thread: change the colours on the UI thread.
            SystemEvents.UserPreferenceChanged += (s, e) =>
            {
                if (e.Category == UserPreferenceCategory.General || e.Category == UserPreferenceCategory.Color)
                    dispatcher.BeginInvoke(new Action(Apply));
            };
        }

        public static bool IsDark
        {
            get
            {
                using (var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"))
                    return key?.GetValue("AppsUseLightTheme") is int light && light == 0;
            }
        }

        private static void Apply()
        {
            var resources = Application.Current.Resources;
            if (palette != null) resources.MergedDictionaries.Remove(palette);
            palette = Palette(IsDark);
            resources.MergedDictionaries.Add(palette);
            foreach (Window window in Application.Current.Windows) UseDarkTitleBar(window);
        }

        /// Every text, under its key from strings.json, so XAML can say Text="{DynamicResource about.body}"
        /// and change the moment the language does.
        private static void ApplyStrings()
        {
            var resources = Application.Current.Resources;
            var updated = new ResourceDictionary();
            foreach (var key in L.Keys) updated[key] = L.T(key);
            resources.MergedDictionaries.Add(updated);
            if (strings != null) resources.MergedDictionaries.Remove(strings);
            strings = updated;
        }

        private static ResourceDictionary Palette(bool dark)
        {
            var d = new ResourceDictionary();
            void Set(string key, string light, string darkHex) => d[key] = Brush(dark ? darkHex : light);

            Set("WindowBg", "#F3F3F3", "#202020");
            Set("Card", "#FBFBFB", "#2B2B2B");
            Set("CardHover", "#F6F6F6", "#313131");
            Set("CardBorder", "#E5E5E5", "#1D1D1D");
            Set("Text", "#1B1B1B", "#FFFFFF");
            Set("SubtleText", "#5D5D5D", "#C5C5C5");
            Set("Ink", "#17367A", "#9EC7FF");          // the letter Harf writes (the navy Ў key)
            Set("Teal", "#0D859E", "#5CD6E6");         // the teal Ö key
            Set("Accent", "#1A54A6", "#7CB3F5");
            Set("AccentText", "#FFFFFF", "#0B1C36");
            Set("AccentTint", "#EAF1FB", "#26334A");
            Set("ControlBg", "#FFFFFF", "#2D2D2D");
            Set("ControlFocusedBg", "#FFFFFF", "#1F1F1F");
            Set("ControlBorder", "#D6D6D6", "#3B3B3B");
            Set("TrackOff", "#F7F7F7", "#272727");
            Set("NavHover", "#EAEAEA", "#2D2D2D");
            Set("NavSelected", "#E6E6E6", "#2D2D2D");
            Set("Danger", "#C42B1C", "#FF99A4");
            Set("Success", "#0F7B0F", "#6CCB5F");
            Set("Divider", "#E5E5E5", "#333333");
            Set("ScrollThumb", "#8A8A8A", "#9A9A9A");
            Set("KeySide", "#BDCCE3", "#24272E");
            Set("KeyEdge", "#14000000", "#30FFFFFF");
            Set("KeyLegend", "#60708C", "#AAB2C0");
            d["KeyShadow"] = Brush(dark ? "#40000000" : "#1A000000");
            d["HoverOverlay"] = Brush(dark ? "#12FFFFFF" : "#0A000000");
            d["PressedOverlay"] = Brush(dark ? "#08FFFFFF" : "#14000000");
            d["KeyFace"] = Gradient(dark ? "#545A66" : "#FFFFFF", dark ? "#424752" : "#E8EFF7");
            d["HeroBrush"] = Gradient("#26BDCF", "#1A54A6");
            return d;
        }

        public static SolidColorBrush Brush(string hex)
        {
            var brush = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex));
            brush.Freeze();
            return brush;
        }

        public static LinearGradientBrush Gradient(string top, string bottom)
        {
            var brush = new LinearGradientBrush((Color)ColorConverter.ConvertFromString(top),
                                                (Color)ColorConverter.ConvertFromString(bottom), 90);
            brush.Freeze();
            return brush;
        }

        // MARK: Window chrome

        /// Every Harf window: the shared look, a dark title bar in dark mode, and keyboard input
        /// (WPF windows opened from a Windows Forms message loop need that last part switched on).
        public static void Prepare(Window window)
        {
            window.SetResourceReference(Window.BackgroundProperty, "WindowBg");
            window.SetResourceReference(Control.ForegroundProperty, "Text");
            window.SetResourceReference(Control.FontFamilyProperty, "BodyFont");
            window.FontSize = 14;
            window.UseLayoutRounding = true;
            TextOptions.SetTextFormattingMode(window, TextFormattingMode.Display);
            window.SourceInitialized += (s, e) => UseDarkTitleBar(window);
            System.Windows.Forms.Integration.ElementHost.EnableModelessKeyboardInterop(window);
        }

        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

        private static void UseDarkTitleBar(Window window)
        {
            var hwnd = new WindowInteropHelper(window).Handle;
            if (hwnd == IntPtr.Zero) return;
            int on = IsDark ? 1 : 0;
            // 20 on Windows 11 and Windows 10 20H1+, 19 on older Windows 10 builds.
            if (DwmSetWindowAttribute(hwnd, 20, ref on, sizeof(int)) != 0)
                DwmSetWindowAttribute(hwnd, 19, ref on, sizeof(int));
        }
    }
}
