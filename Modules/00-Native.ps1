# 00-Native：Win32/C# 原生辅助类型与深色主题色板
# 本文件由主入口 PcGameTool.ps1 以 dot-source（.）方式在同一脚本作用域内加载。

try {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class DarkTitleBar {
  [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int val, int size);
  public static void Apply(IntPtr h) {
    try { int v = 1; DwmSetWindowAttribute(h, 20, ref v, 4); } catch {}
    try { int v2 = 1; DwmSetWindowAttribute(h, 19, ref v2, 4); } catch {}
  }
}
'@ -ErrorAction SilentlyContinue
} catch {}
try {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class DarkCtl {
  [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] public static extern int SetWindowTheme(IntPtr hwnd, string subAppName, string subIdList);
  [DllImport("user32.dll")] public static extern bool ShowScrollBar(IntPtr hWnd, int wBar, bool bShow);
  public static void DarkScroll(IntPtr h) {
    try { SetWindowTheme(h, "DarkMode_Explorer", null); } catch {}
    try { SetWindowTheme(h, "DarkMode_Explorer", "ScrollBar"); } catch {}
  }
}
'@ -ErrorAction SilentlyContinue
} catch {}
try {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class NativeScroll {
  [StructLayout(LayoutKind.Sequential)] public struct SCROLLINFO { public uint cbSize; public uint fMask; public int nMin; public int nMax; public uint nPage; public int nPos; public int nTrackPos; }
  [DllImport("user32.dll")] public static extern bool ShowScrollBar(IntPtr h, int bar, bool show);
  [DllImport("user32.dll")] public static extern bool GetScrollInfo(IntPtr h, int bar, ref SCROLLINFO si);
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  public static bool GetV(IntPtr h, out int pos, out int max, out int page){
    SCROLLINFO si = new SCROLLINFO();
    si.cbSize = (uint)Marshal.SizeOf(typeof(SCROLLINFO));
    si.fMask = 0x17;
    if(!GetScrollInfo(h, 1, ref si)){ pos = 0; max = 0; page = 1; return false; }
    pos = si.nPos; max = si.nMax; page = (int)si.nPage;
    return true;
  }
  public static void SetVPosition(IntPtr h, int pos){
    if(pos < 0) pos = 0;
    if(pos > 65535) pos = 65535;
    int wParam = ((pos & 0xFFFF) << 16) | 4;
    SendMessage(h, 0x115, (IntPtr)wParam, IntPtr.Zero);
  }
  public static int GetFirstVisibleLine(IntPtr h){ return (int)(long)SendMessage(h, 0xCE, IntPtr.Zero, IntPtr.Zero); }
  public static int GetLineCount(IntPtr h){ return (int)(long)SendMessage(h, 0xBA, IntPtr.Zero, IntPtr.Zero); }
  public static void ScrollLines(IntPtr h, int lines){ SendMessage(h, 0xB6, IntPtr.Zero, (IntPtr)lines); }
}
'@ -ErrorAction SilentlyContinue
} catch {}
try {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class CtlStyle {
  [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int idx);
  [DllImport("user32.dll", EntryPoint="SetWindowLongPtrW")] public static extern IntPtr SetWindowLongPtr(IntPtr h, int idx, IntPtr val);
  public static void StripScrollbars(IntPtr h){
    try {
      long s = GetWindowLongPtr(h, -16).ToInt64();
      s &= ~0x00200000L; // WS_VSCROLL
      s &= ~0x00100000L; // WS_HSCROLL
      SetWindowLongPtr(h, -16, (IntPtr)s);
    } catch {}
  }
}
'@ -ErrorAction SilentlyContinue
} catch {}
try {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class HeaderTheme {
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  [DllImport("gdi32.dll")] public static extern IntPtr CreateSolidBrush(uint crColor);
  [DllImport("user32.dll", EntryPoint="SetClassLongPtrW")] public static extern IntPtr SetClassLongPtr(IntPtr h, int idx, IntPtr val);
  [DllImport("user32.dll")] public static extern bool InvalidateRect(IntPtr h, IntPtr r, bool erase);
  [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] public static extern int SetWindowTheme(IntPtr h, string app, string id);
  public static IntPtr Brush = IntPtr.Zero;
  public static void DarkenHeader(IntPtr lv){
    try {
      IntPtr hdr = SendMessage(lv, 0x101F, IntPtr.Zero, IntPtr.Zero);
      if(hdr == IntPtr.Zero) return;
      if(Brush == IntPtr.Zero){ Brush = CreateSolidBrush(0x00332823); }
      SetWindowTheme(hdr, null, null);
      SetClassLongPtr(hdr, -10, Brush);
      InvalidateRect(hdr, IntPtr.Zero, true);
    } catch {}
  }
}
'@ -ErrorAction SilentlyContinue
} catch {}
try {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class HeaderFix {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public delegate IntPtr WndProc(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, uint msg, IntPtr w, ref RECT l);
  [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
  [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
  [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern bool FillRect(IntPtr hdc, ref RECT r, IntPtr hbr);
  [DllImport("gdi32.dll")] static extern IntPtr CreateSolidBrush(uint c);
  [DllImport("user32.dll", EntryPoint="SetWindowLongPtrW")] static extern IntPtr SetWindowLongPtr(IntPtr h, int idx, IntPtr val);
  [DllImport("user32.dll", EntryPoint="SetWindowLongPtrW")] static extern IntPtr SetWindowLongPtr(IntPtr h, int idx, WndProc val);
  [DllImport("user32.dll")] static extern IntPtr CallWindowProc(IntPtr prev, IntPtr h, uint msg, IntPtr wp, IntPtr lp);
  static IntPtr _old = IntPtr.Zero;
  static WndProc _proc;
  static IntPtr _brush = IntPtr.Zero;
  static IntPtr _hdr = IntPtr.Zero;
  public static void Attach(IntPtr lv){
    try {
      IntPtr hdr = SendMessage(lv, 0x101F, IntPtr.Zero, IntPtr.Zero);
      if(hdr == IntPtr.Zero || hdr == _hdr) return;
      _hdr = hdr;
      _brush = CreateSolidBrush(0x00332823);
      _proc = WndProcImpl;
      _old = SetWindowLongPtr(hdr, -4, _proc);
    } catch {}
  }
  static IntPtr WndProcImpl(IntPtr h, uint msg, IntPtr wp, IntPtr lp){
    if(msg == 0x14){
      RECT rc;
      if(GetClientRect(h, out rc)){ FillRect(wp, ref rc, _brush); return (IntPtr)1; }
    }
    IntPtr res = CallWindowProc(_old, h, msg, wp, lp);
    if(msg == 0x0F){
      try {
        int cnt = (int)SendMessage(h, 0x1200, IntPtr.Zero, IntPtr.Zero);
        if(cnt > 0){
          RECT item; item.Left = item.Top = item.Right = item.Bottom = 0;
          if(SendMessage(h, 0x1207, (IntPtr)(cnt - 1), ref item) != IntPtr.Zero){
            RECT cl;
            if(GetClientRect(h, out cl) && item.Right < cl.Right){
              RECT gap; gap.Left = item.Right; gap.Top = 0; gap.Right = cl.Right; gap.Bottom = cl.Bottom;
              IntPtr dc = GetDC(h);
              FillRect(dc, ref gap, _brush);
              ReleaseDC(h, dc);
            }
          }
        }
      } catch {}
    }
    return res;
  }
}
'@ -ErrorAction SilentlyContinue
} catch {}

$Theme = @{
  FormBg   = '#15171C'
  PanelBg  = '#1E222B'
  InputBg  = '#262B36'
  Border   = '#3A4152'
  Text     = '#E6E9F0'
  SubText  = '#9AA3B2'
  Accent   = '#2F6BFF'
  Accent2  = '#2559D6'
  BtnBg    = '#2A303C'
  BtnHover = '#343C4B'
  GroupFg  = '#8FB4FF'
}
function C([string]$hex){ return [System.Drawing.ColorTranslator]::FromHtml($hex) }
function Map-TextColor([string]$c){
  switch($c){
    '#2B2F36' { return '#E6E9F0' }
    '#6B7280' { return '#9AA3B2' }
    '#DC2626' { return '#F87171' }
    '#16A34A' { return '#34D399' }
    default   { return $c }
  }
}
function Set-DarkToggle($c){
  $c.BackColor = C $Theme.PanelBg
  $c.ForeColor = C $Theme.Text
  $c.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
  $c.UseVisualStyleBackColor = $false
  $c.FlatAppearance.BorderColor = C $Theme.Border
  $c.FlatAppearance.CheckedBackColor = C $Theme.PanelBg
  $c.FlatAppearance.MouseOverBackColor = C $Theme.PanelBg
}
function Set-DarkCombo($c){
  $c.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
  $c.BackColor = C $Theme.InputBg
  $c.ForeColor = C $Theme.Text
}
