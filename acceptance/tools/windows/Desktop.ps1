#!/usr/bin/env pwsh
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class Desktop
{
    const int SM_CXSCREEN = 0;
    const int SM_CYSCREEN = 1;
    const uint SPI_GETWORKAREA = 0x30;
    static readonly IntPtr PerMonitorAwareV2 = new IntPtr(-4);

    [StructLayout(LayoutKind.Sequential)]
    struct RECT { public int Left, Top, Right, Bottom; }

    [DllImport("user32.dll", SetLastError = true)]
    static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")]
    static extern int GetSystemMetrics(int index);
    [DllImport("user32.dll", EntryPoint = "SystemParametersInfoW", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool SystemParametersInfo(uint action, uint parameter, out RECT value, uint flags);

    // The primary screen and its work area, each as x, y, width, height.
    public static int[][] Areas()
    {
        if (SetThreadDpiAwarenessContext(PerMonitorAwareV2) == IntPtr.Zero) throw new Win32Exception();
        RECT work;
        if (!SystemParametersInfo(SPI_GETWORKAREA, 0, out work, 0)) throw new Win32Exception();
        return new[]
        {
            new[] { 0, 0, GetSystemMetrics(SM_CXSCREEN), GetSystemMetrics(SM_CYSCREEN) },
            new[] { work.Left, work.Top, work.Right - work.Left, work.Bottom - work.Top },
        };
    }
}
'@

function ConvertTo-Frame([int[]]$Values)
{
  [ordered]@{ x = $Values[0]; y = $Values[1]; width = $Values[2]; height = $Values[3] }
}

$screen, $usableArea = [Desktop]::Areas()
$session = (Get-Process -Id $PID).SessionId
# The lock screen belongs to this process, which only runs while it is shown.
$lockScreen = Get-Process -Name 'LogonUI' -ErrorAction SilentlyContinue | Where-Object SessionId -EQ $session

ConvertTo-Json -Compress -InputObject ([ordered]@{
    screen = ConvertTo-Frame $screen
    usableArea = ConvertTo-Frame $usableArea
    locked = [bool]$lockScreen
  })
