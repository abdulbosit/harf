using System;
using System.Threading;
using System.Windows.Forms;

namespace Harf
{
    internal static class Program
    {
        [STAThread]
        private static void Main()
        {
            using (var mutex = new Mutex(true, @"Local\Harf.SingleInstance", out bool firstInstance))
            {
                if (!firstInstance)
                {
                    MessageBox.Show(L.T("win.alreadyRunning"), "Harf", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    return;
                }
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
                Application.ThreadException += (s, e) =>
                    MessageBox.Show(L.T("error.generic") + "\n\n" + e.Exception.Message, "Harf", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                Application.Run(new TrayApp());
            }
        }
    }
}
