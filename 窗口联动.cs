using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
using System.Windows.Forms;

static class CodeWindowMonitor
{
    static bool HasWindow()
    {
        foreach (Process process in Process.GetProcessesByName("Code"))
        {
            using (process)
            {
                try
                {
                    if (process.MainWindowHandle != IntPtr.Zero) return true;
                }
                catch (InvalidOperationException) { } // The window closed during enumeration.
            }
        }
        return false;
    }

    [STAThread]
    static void Main()
    {
        bool first;
        using (var mutex = new Mutex(true, @"Local\CodexQuotaWindowMonitor", out first))
        {
            if (!first) return;
            var directory = AppDomain.CurrentDomain.BaseDirectory;
            var script = Path.Combine(directory, "浮窗.ps1");
            var ps = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            using (var closed = new EventWaitHandle(false, EventResetMode.ManualReset, @"Local\CodexQuotaWindowsClosed"))
            {
                bool wasOpen = false;
                while (true)
                {
                    bool open = HasWindow();
                    if (open && !wasOpen)
                    {
                        closed.Reset();
                        var start = new ProcessStartInfo(ps, "-NoProfile -STA -ExecutionPolicy Bypass -File \"" + script + "\"");
                        start.WorkingDirectory = directory;
                        start.UseShellExecute = false;
                        start.CreateNoWindow = true;
                        using (Process child = Process.Start(start)) { }
                    }
                    if (!open) closed.Set();
                    wasOpen = open;
                    Thread.Sleep(2000);
                }
            }
        }
    }
}
