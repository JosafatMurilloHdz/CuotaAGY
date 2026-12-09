# ============================================================================
#  CuotaAGY — Listener silencioso de Ctrl+Alt+P para Orca y Warp (Windows)
#
#  Usa un hook WH_KEYBOARD_LL que SOLO actúa cuando la ventana en primer plano
#  es Orca o Warp. Para todos los demás programas (Windows Terminal, VS Code,
#  Cursor, Zed, navegador, etc.) deja pasar la tecla intacta sin interferir.
# ============================================================================
$ErrorActionPreference = 'SilentlyContinue'

$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\CuotaAGY_HotkeyDaemon', [ref]$createdNew)
if (-not $createdNew) {
    exit 0
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$helperPath = Join-Path $scriptDir 'hotkey-helper.js'
$pidPath = Join-Path $scriptDir 'hotkey-daemon.pid'
$nodeExe = (Get-Command node -ErrorAction SilentlyContinue | Select-Object -First 1).Source
if (-not $nodeExe) { $nodeExe = 'node' }

try {
    [System.IO.File]::WriteAllText($pidPath, "$PID")
} catch {}

Add-Type -ReferencedAssemblies @('System.Windows.Forms') -TypeDefinition @"
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class CuotaAgyHotkeyHook {
    private const int WH_KEYBOARD_LL = 13;
    private const int WM_KEYDOWN = 0x0100;
    private const int WM_SYSKEYDOWN = 0x0104;
    private const int VK_P = 0x50;
    private const int VK_CONTROL = 0x11;
    private const int VK_MENU = 0x12;
    private const int VK_SHIFT = 0x10;

    private delegate IntPtr LowLevelKeyboardProc(int nCode, IntPtr wParam, IntPtr lParam);
    private static LowLevelKeyboardProc _proc = HookCallback;
    private static IntPtr _hookID = IntPtr.Zero;
    private static string _nodeExe = "node";
    private static string _helperPath = "";
    private static long _lastTriggerTicks = 0;

    [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    private static extern IntPtr SetWindowsHookEx(int idHook, LowLevelKeyboardProc lpfn, IntPtr hMod, uint dwThreadId);

    [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool UnhookWindowsHookEx(IntPtr hhk);

    [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    private static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);

    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    private static extern IntPtr GetModuleHandle(string lpModuleName);

    [DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int vKey);

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    public static void Start(string nodeExe, string helperPath) {
        _nodeExe = nodeExe;
        _helperPath = helperPath;
        using (Process curProc = Process.GetCurrentProcess())
        using (ProcessModule curMod = curProc.MainModule) {
            _hookID = SetWindowsHookEx(WH_KEYBOARD_LL, _proc, GetModuleHandle(curMod.ModuleName), 0);
        }
        if (_hookID == IntPtr.Zero) return;
        try {
            Application.Run();
        } finally {
            UnhookWindowsHookEx(_hookID);
        }
    }

    private static string GetForegroundProcessName() {
        try {
            IntPtr hwnd = GetForegroundWindow();
            if (hwnd == IntPtr.Zero) return "";
            uint pid;
            GetWindowThreadProcessId(hwnd, out pid);
            if (pid == 0) return "";
            using (Process p = Process.GetProcessById((int)pid)) {
                return (p.ProcessName ?? "").ToLowerInvariant();
            }
        } catch {
            return "";
        }
    }

    private static IntPtr HookCallback(int nCode, IntPtr wParam, IntPtr lParam) {
        if (nCode >= 0 && (wParam == (IntPtr)WM_KEYDOWN || wParam == (IntPtr)WM_SYSKEYDOWN)) {
            int vkCode = Marshal.ReadInt32(lParam);
            if (vkCode == VK_P) {
                bool ctrl = (GetAsyncKeyState(VK_CONTROL) & 0x8000) != 0;
                bool alt = (GetAsyncKeyState(VK_MENU) & 0x8000) != 0;
                bool shift = (GetAsyncKeyState(VK_SHIFT) & 0x8000) != 0;
                if (ctrl && alt && !shift) {
                    string proc = GetForegroundProcessName();
                    string mode = null;
                    if (proc == "orca") mode = "orca";
                    else if (proc == "warp") mode = "warp";

                    if (mode != null) {
                        long now = DateTime.UtcNow.Ticks;
                        if (now - _lastTriggerTicks > TimeSpan.FromMilliseconds(600).Ticks) {
                            _lastTriggerTicks = now;
                            try {
                                ProcessStartInfo psi = new ProcessStartInfo();
                                psi.FileName = _nodeExe;
                                psi.Arguments = "\"" + _helperPath + "\" " + mode;
                                psi.UseShellExecute = false;
                                psi.CreateNoWindow = true;
                                psi.WindowStyle = ProcessWindowStyle.Hidden;
                                Process.Start(psi);
                            } catch {}
                        }
                        return (IntPtr)1;
                    }
                }
            }
        }
        return CallNextHookEx(_hookID, nCode, wParam, lParam);
    }
}
"@

try {
    [CuotaAgyHotkeyHook]::Start($nodeExe, $helperPath)
} finally {
    try { Remove-Item $pidPath -Force -ErrorAction SilentlyContinue } catch {}
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
