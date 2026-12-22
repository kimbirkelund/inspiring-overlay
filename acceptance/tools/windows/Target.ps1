#!/usr/bin/env pwsh
[CmdletBinding()]
param(
  # Gathered into one parameter, because a negative coordinate would be taken for a parameter name.
  [Parameter(Mandatory, ValueFromRemainingArguments)]
  [ValidateCount(4, 4)]
  [int[]]$Frame
)

$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

public static class Target
{
    const uint MOUSEEVENTF_MOVE = 0x1;
    const int SW_SHOW = 5;
    const uint SWP_NOZORDER = 0x4;
    const uint SWP_NOACTIVATE = 0x10;
    static readonly IntPtr PerMonitorAwareV2 = new IntPtr(-4);
    static volatile bool inputEnded;

    [StructLayout(LayoutKind.Sequential)]
    struct RECT { public int Left, Top, Right, Bottom; }

    [DllImport("user32.dll", SetLastError = true)]
    static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool GetWindowRect(IntPtr window, out RECT rect);
    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool ShowWindow(IntPtr window, int command);
    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")]
    static extern void mouse_event(uint flags, uint x, uint y, uint data, UIntPtr extraInfo);
    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")]
    static extern IntPtr GetForegroundWindow();

    public static bool InputEnded { get { return inputEnded; } }

    // The pipe closes when the process that started this one is gone. The thread only sets a flag,
    // so the window stays the business of its own thread.
    public static void WatchInput()
    {
        var thread = new Thread(() =>
        {
            try
            {
                var buffer = new byte[256];
                using (Stream input = Console.OpenStandardInput())
                {
                    while (input.Read(buffer, 0, buffer.Length) > 0) { }
                }
            }
            catch (IOException) { }
            inputEnded = true;
        });
        thread.IsBackground = true;
        thread.Start();
    }

    public static void UsePhysicalPixels()
    {
        if (SetThreadDpiAwarenessContext(PerMonitorAwareV2) == IntPtr.Zero) throw new Win32Exception();
    }

    public static void Place(IntPtr window, int x, int y, int width, int height)
    {
        if (!SetWindowPos(window, IntPtr.Zero, x, y, width, height, SWP_NOZORDER | SWP_NOACTIVATE))
            throw new Win32Exception();
    }

    // A process started hidden can have its first request to show a window ignored, so WinForms
    // showing the form is not enough.
    public static void Show(IntPtr window)
    {
        ShowWindow(window, SW_SHOW);
    }

    // Only the process behind the latest input may take the foreground, hence the empty movement.
    public static void TakeForeground(IntPtr window)
    {
        mouse_event(MOUSEEVENTF_MOVE, 0, 0, 0, UIntPtr.Zero);
        SetForegroundWindow(window);
    }

    public static bool IsReady(IntPtr window)
    {
        return IsWindowVisible(window) && GetForegroundWindow() == window;
    }

    public static int[] Frame(IntPtr window)
    {
        RECT rect;
        if (!GetWindowRect(window, out rect)) throw new Win32Exception();
        return new[] { rect.Left, rect.Top, rect.Right - rect.Left, rect.Bottom - rect.Top };
    }
}
'@

function Write-Event($fields)
{
  [Console]::Out.WriteLine((ConvertTo-Json -InputObject $fields -Compress))
}

$x, $y, $width, $height = $Frame

[Target]::UsePhysicalPixels()
$null = [System.Windows.Forms.Application]::SetHighDpiMode('PerMonitorV2')

$form = [System.Windows.Forms.Form]@{
  Text = 'Acceptance target'
  FormBorderStyle = 'None'
  StartPosition = 'Manual'
  AutoScaleMode = 'None'
  BackColor = 'Teal'
}

$form.add_KeyDown({
    $name = switch ($_.KeyCode)
    {
      'ShiftKey' { 'shift' }
      'ControlKey' { 'control' }
      default { "$_".ToLowerInvariant() }
    }
    Write-Event ([ordered]@{ event = 'key'; key = $name })
  })

$form.add_MouseDown({
    $point = $form.PointToScreen($_.Location)
    Write-Event ([ordered]@{ event = 'click'; x = $point.X; y = $point.Y })
  })

$script:failure = $null
$deadline = [DateTime]::UtcNow.AddSeconds(5)
$timer = [System.Windows.Forms.Timer]@{ Interval = 50 }
$timer.add_Tick({
    if ([Target]::IsReady($form.Handle))
    {
      $timer.Stop()
      $actual = [Target]::Frame($form.Handle)
      Write-Event ([ordered]@{
          event = 'ready'
          pid = $PID
          frame = [ordered]@{ x = $actual[0]; y = $actual[1]; width = $actual[2]; height = $actual[3] }
        })
    }
    elseif ([DateTime]::UtcNow -gt $deadline)
    {
      $script:failure = 'the target did not become the visible foreground window'
      $form.Close()
    }
    else
    {
      [Target]::Show($form.Handle)
      [Target]::TakeForeground($form.Handle)
    }
  })

$inputTimer = [System.Windows.Forms.Timer]@{ Interval = 50 }
$inputTimer.add_Tick({ if ([Target]::InputEnded) { $form.Close() } })

# Arriving on a screen with another scale factor makes the window resize itself.
[Target]::Place($form.Handle, $x, $y, $width, $height)
[Target]::Place($form.Handle, $x, $y, $width, $height)
$timer.Start()
$inputTimer.Start()

[Target]::WatchInput()
[System.Windows.Forms.Application]::Run($form)
if ($script:failure) { throw $script:failure }
