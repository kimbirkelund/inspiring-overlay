#!/usr/bin/env pwsh
[CmdletBinding()]
param(
  [Parameter(Mandatory)]
  [uint32]$ProcessId,

  [long]$Window = 0
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;

public static class Probe
{
    const int GWL_EXSTYLE = -20;
    const long WS_EX_TOPMOST = 0x8;
    const long WS_EX_TRANSPARENT = 0x20;
    const long WS_EX_LAYERED = 0x80000;
    const long WS_EX_NOACTIVATE = 0x08000000;
    const uint LWA_ALPHA = 0x2;
    static readonly IntPtr PerMonitorAwareV2 = new IntPtr(-4);

    delegate bool EnumWindowsProc(IntPtr window, IntPtr parameter);

    [StructLayout(LayoutKind.Sequential)]
    struct RECT { public int Left, Top, Right, Bottom; }

    [DllImport("user32.dll", SetLastError = true)]
    static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool EnumWindows(EnumWindowsProc callback, IntPtr parameter);
    [DllImport("user32.dll")]
    static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern int GetClassNameW(IntPtr window, StringBuilder name, int size);
    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool GetWindowRect(IntPtr window, out RECT rect);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW", SetLastError = true)]
    static extern IntPtr GetWindowLongPtr(IntPtr window, int index);
    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool GetLayeredWindowAttributes(IntPtr window, out uint colorKey, out byte alpha, out uint flags);
    [DllImport("user32.dll")]
    static extern IntPtr GetForegroundWindow();

    public static Dictionary<string, object> Run(uint processId, long wanted)
    {
        if (SetThreadDpiAwarenessContext(PerMonitorAwareV2) == IntPtr.Zero) throw new Win32Exception();

        // Front to back, so the first match is the frontmost one.
        IntPtr found = IntPtr.Zero;
        RECT rect = default(RECT);
        EnumWindows((window, parameter) =>
        {
            uint owner;
            RECT candidate;
            GetWindowThreadProcessId(window, out owner);
            if (owner != processId || (wanted != 0 && window.ToInt64() != wanted)) return true;
            if (!IsWindowVisible(window) || !GetWindowRect(window, out candidate)) return true;
            if (IsMessageReceiver(window)) return true;
            if (candidate.Right <= candidate.Left || candidate.Bottom <= candidate.Top) return true;
            found = window;
            rect = candidate;
            return false;
        }, IntPtr.Zero);

        var result = new Dictionary<string, object>
        {
            ["visible"] = found != IntPtr.Zero,
            ["frame"] = null,
            ["alpha"] = null,
            ["topmost"] = null,
            ["noActivate"] = null,
            ["clickThrough"] = null,
            ["frontmostPid"] = FrontmostPid(),
        };
        if (found == IntPtr.Zero) return result;

        long style = GetWindowLongPtr(found, GWL_EXSTYLE).ToInt64();
        const long clickThrough = WS_EX_TRANSPARENT | WS_EX_LAYERED;
        result["frame"] = new Dictionary<string, object>
        {
            ["x"] = rect.Left,
            ["y"] = rect.Top,
            ["width"] = rect.Right - rect.Left,
            ["height"] = rect.Bottom - rect.Top,
        };
        result["alpha"] = Alpha(found, style);
        result["topmost"] = (style & WS_EX_TOPMOST) != 0;
        result["noActivate"] = (style & WS_EX_NOACTIVATE) != 0;
        result["clickThrough"] = (style & clickThrough) == clickThrough;
        return result;
    }

    // Windows the app's libraries make only to receive messages. They count as visible, although
    // nothing of them is on screen.
    static bool IsMessageReceiver(IntPtr window)
    {
        var name = new StringBuilder(257);
        GetClassNameW(window, name, name.Capacity);
        string text = name.ToString();
        return text == "Tao Thread Event Target" || text.EndsWith("-sic", StringComparison.Ordinal);
    }

    // Null for a layered window that never had its attributes set: its opacity cannot be read.
    static object Alpha(IntPtr window, long style)
    {
        if ((style & WS_EX_LAYERED) == 0) return 1.0;
        uint colorKey, flags;
        byte alpha;
        if (!GetLayeredWindowAttributes(window, out colorKey, out alpha, out flags)) return null;
        return (flags & LWA_ALPHA) != 0 ? alpha / 255.0 : 1.0;
    }

    static object FrontmostPid()
    {
        uint owner;
        IntPtr window = GetForegroundWindow();
        if (window == IntPtr.Zero || GetWindowThreadProcessId(window, out owner) == 0) return null;
        return owner;
    }
}
'@

[Probe]::Run($ProcessId, $Window) | ConvertTo-Json -Compress
