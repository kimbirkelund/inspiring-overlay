#!/usr/bin/env pwsh
[CmdletBinding()]
param(
  [Parameter(Mandatory, Position = 0)]
  [ValidateSet('key', 'click', 'move')]
  [string]$Action,

  [Parameter(Mandatory, Position = 1, ValueFromRemainingArguments)]
  [string[]]$Values
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class Input
{
    const uint INPUT_MOUSE = 0;
    const uint INPUT_KEYBOARD = 1;
    const uint KEYEVENTF_KEYUP = 0x2;
    const uint MOUSEEVENTF_MOVE = 0x1;
    const uint MOUSEEVENTF_LEFTDOWN = 0x2;
    const uint MOUSEEVENTF_LEFTUP = 0x4;
    const uint MOUSEEVENTF_VIRTUALDESK = 0x4000;
    const uint MOUSEEVENTF_ABSOLUTE = 0x8000;
    const uint MAPVK_VK_TO_VSC = 0;
    const int SM_XVIRTUALSCREEN = 76;
    const int SM_YVIRTUALSCREEN = 77;
    const int SM_CXVIRTUALSCREEN = 78;
    const int SM_CYVIRTUALSCREEN = 79;
    static readonly IntPtr PerMonitorAwareV2 = new IntPtr(-4);

    [StructLayout(LayoutKind.Sequential)]
    struct MOUSEINPUT { public int X, Y; public uint Data, Flags, Time; public UIntPtr ExtraInfo; }

    [StructLayout(LayoutKind.Sequential)]
    struct KEYBDINPUT { public ushort Key, Scan; public uint Flags, Time; public UIntPtr ExtraInfo; }

    [StructLayout(LayoutKind.Explicit)]
    struct InputUnion
    {
        [FieldOffset(0)] public MOUSEINPUT Mouse;
        [FieldOffset(0)] public KEYBDINPUT Keyboard;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct INPUT { public uint Type; public InputUnion Data; }

    [DllImport("user32.dll", SetLastError = true)]
    static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll", SetLastError = true)]
    static extern uint SendInput(uint count, INPUT[] inputs, int size);
    [DllImport("user32.dll", EntryPoint = "MapVirtualKeyW")]
    static extern uint MapVirtualKey(uint code, uint mapType);
    [DllImport("user32.dll")]
    static extern int GetSystemMetrics(int index);
    [DllImport("user32.dll")]
    static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")]
    static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);

    public static void Key(ushort key, uint frontmost)
    {
        INPUT press = Keyboard(key, 0);
        RequireFrontmost(frontmost);
        Send(press);
        System.Threading.Thread.Sleep(30);
        Send(Keyboard(key, KEYEVENTF_KEYUP));
    }

    public static void Move(int x, int y, uint frontmost)
    {
        INPUT move = MoveTo(x, y);
        RequireFrontmost(frontmost);
        Send(move);
    }

    public static void Click(int x, int y, uint frontmost)
    {
        INPUT move = MoveTo(x, y);
        RequireFrontmost(frontmost);
        Send(move, Mouse(0, 0, MOUSEEVENTF_LEFTDOWN), Mouse(0, 0, MOUSEEVENTF_LEFTUP));
    }

    static void RequireFrontmost(uint expected)
    {
        uint actual = 0;
        IntPtr window = GetForegroundWindow();
        bool known = window != IntPtr.Zero && GetWindowThreadProcessId(window, out actual) != 0;
        if (known && actual == expected) return;
        throw new InvalidOperationException(string.Format(
            "sent no input: expected process {0} to be frontmost, found {1}",
            expected, known ? "process " + actual : "nothing"));
    }

    static INPUT Keyboard(ushort key, uint flags)
    {
        var input = new INPUT { Type = INPUT_KEYBOARD };
        input.Data.Keyboard = new KEYBDINPUT
        {
            Key = key,
            Scan = (ushort)MapVirtualKey(key, MAPVK_VK_TO_VSC),
            Flags = flags,
        };
        return input;
    }

    static INPUT Mouse(int x, int y, uint flags)
    {
        var input = new INPUT { Type = INPUT_MOUSE };
        input.Data.Mouse = new MOUSEINPUT { X = x, Y = y, Flags = flags };
        return input;
    }

    static INPUT MoveTo(int x, int y)
    {
        if (SetThreadDpiAwarenessContext(PerMonitorAwareV2) == IntPtr.Zero) throw new Win32Exception();
        return Mouse(
            Normalize(x - GetSystemMetrics(SM_XVIRTUALSCREEN), GetSystemMetrics(SM_CXVIRTUALSCREEN)),
            Normalize(y - GetSystemMetrics(SM_YVIRTUALSCREEN), GetSystemMetrics(SM_CYVIRTUALSCREEN)),
            MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK);
    }

    // Rounds up, because the system rounds down when it maps back to pixels.
    public static int Normalize(int offset, int size)
    {
        if (offset < 0 || offset >= size) throw new ArgumentException("the point is not on any screen");
        return (int)(((long)offset * 65536 + size - 1) / size);
    }

    static void Send(params INPUT[] inputs)
    {
        uint sent = SendInput((uint)inputs.Length, inputs, Marshal.SizeOf(typeof(INPUT)));
        if (sent != inputs.Length) throw new Win32Exception();
    }
}
'@

$keys = @{ a = 0x41; space = 0x20; shift = 0xA0; control = 0xA2 }

if ($Action -eq 'key')
{
  $name = $Values[0]
  if ($Values.Count -ne 2 -or -not $keys.ContainsKey($name))
  {
    throw "usage: Input.ps1 key <$(($keys.Keys | Sort-Object) -join '|')> <pid>"
  }
  [Input]::Key($keys[$name], $Values[1])
  @{ key = $name } | ConvertTo-Json -Compress
}
else
{
  if ($Values.Count -ne 3) { throw "usage: Input.ps1 $Action <x> <y> <pid>" }
  $x, $y = $Values[0, 1] | ForEach-Object { [int][Math]::Floor([double]::Parse($_, [cultureinfo]::InvariantCulture)) }
  if ($Action -eq 'click') { [Input]::Click($x, $y, $Values[2]) } else { [Input]::Move($x, $y, $Values[2]) }
  @{ $Action = [ordered]@{ x = $x; y = $y } } | ConvertTo-Json -Compress
}
