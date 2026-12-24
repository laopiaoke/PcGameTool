param(
  [Parameter(Mandatory=$true)][string]$LocalPath,
  [Parameter(Mandatory=$true)][string]$FolderName,
  [string]$AsterExe = 'C:\APP\AsterLink\asterlink.exe',
  [string]$RunLog = ''
)
$ErrorActionPreference = 'Stop'

$ToolDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$StateDir = Join-Path $ToolDir 'state'
if(-not (Test-Path -LiteralPath $StateDir)){ New-Item -ItemType Directory -Path $StateDir -Force | Out-Null }
$GuiLog = Join-Path $StateDir 'gui_upload.log'
$Utf8 = New-Object System.Text.UTF8Encoding($false)

function Log([string]$m){
  $line = ('[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $m)
  try { [IO.File]::AppendAllText($GuiLog, $line + "`r`n", $Utf8) } catch {}
  if($RunLog){ try { [IO.File]::AppendAllText($RunLog, ('[' + (Get-Date -Format 'HH:mm:ss') + '] [GUI] ' + $m) + "`r`n", $Utf8) } catch {} }
}

Add-Type @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class GuiAuto {
  [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Sequential)] public struct HARDWAREINPUT { public uint uMsg; public ushort wParamL; public ushort wParamH; }
  [StructLayout(LayoutKind.Explicit)] public struct InputUnion { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; [FieldOffset(0)] public HARDWAREINPUT hi; }
  [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public InputUnion U; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  public delegate bool EnumProc(IntPtr h, IntPtr lp);

  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] inputs, int size);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int hgt, bool repaint);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string title);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr lp);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder sb, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder sb, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool attach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();

  public static void Click(int x, int y){
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(120);
    mouse_event(2, 0, 0, 0, UIntPtr.Zero);
    System.Threading.Thread.Sleep(60);
    mouse_event(4, 0, 0, 0, UIntPtr.Zero);
  }
  public static void DoubleClick(int x, int y){
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(120);
    mouse_event(2, 0, 0, 0, UIntPtr.Zero); mouse_event(4, 0, 0, 0, UIntPtr.Zero);
    System.Threading.Thread.Sleep(80);
    mouse_event(2, 0, 0, 0, UIntPtr.Zero); mouse_event(4, 0, 0, 0, UIntPtr.Zero);
  }
  public static void TypeText(string s){
    foreach(char c in s){
      INPUT down = new INPUT(); down.type = 1; down.U.ki.wScan = (ushort)c; down.U.ki.dwFlags = 0x0004;
      INPUT up = new INPUT(); up.type = 1; up.U.ki.wScan = (ushort)c; up.U.ki.dwFlags = 0x0004 | 0x0002;
      SendInput(1, new INPUT[]{ down }, Marshal.SizeOf(typeof(INPUT)));
      SendInput(1, new INPUT[]{ up }, Marshal.SizeOf(typeof(INPUT)));
      System.Threading.Thread.Sleep(20);
    }
  }
  public static IntPtr FindFlutterWindow(string title){
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, lp) => {
      if(!IsWindowVisible(h)) return true;
      var c = new StringBuilder(128); GetClassName(h, c, 128);
      var t = new StringBuilder(128); GetWindowText(h, t, 128);
      if(c.ToString() == "FLUTTER_RUNNER_WIN32_WINDOW" && (title == "" || t.ToString() == title)){ found = h; return false; }
      return true;
    }, IntPtr.Zero);
    if(found == IntPtr.Zero) found = FindWindow(null, title);
    return found;
  }
  public static IntPtr FindDialog(uint pid){
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, lp) => {
      if(!IsWindowVisible(h)) return true;
      var c = new StringBuilder(64); GetClassName(h, c, 64);
      if(c.ToString() != "#32770") return true;
      uint p; GetWindowThreadProcessId(h, out p);
      if(p == pid){ found = h; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  public static void ForceForeground(IntPtr target){
    uint pid; uint tid = GetWindowThreadProcessId(target, out pid);
    uint cur = GetCurrentThreadId();
    AttachThreadInput(cur, tid, true);
    ShowWindow(target, 9);
    SetForegroundWindow(target);
    AttachThreadInput(cur, tid, false);
  }
}
'@

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$script:OcrOk = $false
try {
  $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType=WindowsRuntime]
  $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType=WindowsRuntime]
  $null = [Windows.Storage.StorageFile, Windows.Foundation, ContentType=WindowsRuntime]
  $script:OcrAsTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
  $script:OcrEngine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
  if($script:OcrEngine){ $script:OcrOk = $true }
} catch { $script:OcrOk = $false }

function Await-WinRt($op, $type){
  $m = $script:OcrAsTask.MakeGenericMethod($type)
  $task = $m.Invoke($null, @($op))
  if(-not $task.Wait(15000)){ throw 'OCR 超时' }
  return $task.Result
}
function Get-ScreenText {
  if(-not $script:OcrOk){ return '' }
  try {
    $bmp = New-Object System.Drawing.Bitmap $WIN_W, $WIN_H
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($WIN_X, $WIN_Y, 0, 0, $bmp.Size)
    $shot = Join-Path $StateDir 'gui_ocr.png'
    $bmp.Save($shot, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    $file = Await-WinRt ([Windows.Storage.StorageFile]::GetFileFromPathAsync($shot)) ([Windows.Storage.StorageFile])
    $stream = Await-WinRt ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
    $decoder = Await-WinRt ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
    $sbmp = Await-WinRt ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
    $res = Await-WinRt ($script:OcrEngine.RecognizeAsync($sbmp)) ([Windows.Media.Ocr.OcrResult])
    try { $stream.Dispose() } catch {}
    $s = (($res.Lines | ForEach-Object { $_.Text }) -join '')
    return ($s -replace '\s+','')
  } catch { return '' }
}

$WIN_X = 40; $WIN_Y = 40; $WIN_W = 1375; $WIN_H = 975
function ClickRel([int]$x, [int]$y){ [GuiAuto]::Click($WIN_X + $x, $WIN_Y + $y) }
function DblRel([int]$x, [int]$y){ [GuiAuto]::DoubleClick($WIN_X + $x, $WIN_Y + $y) }
function SendKeys([string]$k){ [System.Windows.Forms.SendKeys]::SendWait($k) }
function Save-Shot([string]$tag){
  try {
    $bmp = New-Object System.Drawing.Bitmap $WIN_W, $WIN_H
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($WIN_X, $WIN_Y, 0, 0, $bmp.Size)
    $bmp.Save((Join-Path $StateDir ('gui_debug_' + $tag + '.png')), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
  } catch {}
}

try {
  if(-not (Test-Path -LiteralPath $LocalPath)){ throw ('本地待上传文件不存在：' + $LocalPath) }
  $fullLocal = [IO.Path]::GetFullPath($LocalPath)
  if($fullLocal.Contains('"')){ throw '文件路径包含双引号，无法通过对话框上传' }
  Log ('启动 GUI 上传：' + [IO.Path]::GetFileName($fullLocal) + ' -> /' + $FolderName)

  # 1. 找到或启动 AsterLink
  $p = @(Get-Process -Name 'asterlink' -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1)
  if($p.Count -eq 0){
    Log 'AsterLink 未运行，正在启动...'
    Start-Process -FilePath $AsterExe | Out-Null
    $deadline = (Get-Date).AddSeconds(25)
    while((Get-Date) -lt $deadline){
      Start-Sleep -Milliseconds 500
      $p = @(Get-Process -Name 'asterlink' -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1)
      if($p.Count -gt 0){ break }
    }
  }
  if($p.Count -eq 0){ throw '未找到 AsterLink 窗口' }
  $proc = $p[0]
  $hwnd = $proc.MainWindowHandle
  if($hwnd -eq [IntPtr]::Zero){ $hwnd = [GuiAuto]::FindFlutterWindow('文析助手') }
  if($hwnd -eq [IntPtr]::Zero){ throw '未找到 AsterLink 主窗口句柄' }

  # 2. 固定窗口位置/大小，保证点击坐标可复现
  $oldRect = New-Object 'GuiAuto+RECT'
  [void][GuiAuto]::GetWindowRect($hwnd, [ref]$oldRect)
  [GuiAuto]::ShowWindow($hwnd, 9) | Out-Null
  [GuiAuto]::MoveWindow($hwnd, $WIN_X, $WIN_Y, $WIN_W, $WIN_H, $true) | Out-Null
  [GuiAuto]::ForceForeground($hwnd)
  Start-Sleep -Milliseconds 800

  # 3-6. 识别页面 -> 进入百度网盘 -> 搜索并进入目标文件夹 -> + -> 上传文件 -> 等文件对话框
  function Enter-BaiduPage {
    for($attempt = 1; $attempt -le 5; $attempt++){
      $txt = Get-ScreenText
      if($txt -match '网盘列表'){
        Log '当前在网盘列表页，打开百度网盘...'
        ClickRel 900 278
        Start-Sleep -Milliseconds 3200
        continue
      }
      if($txt -match '我的百度网盘'){
        Log '已位于百度网盘页面'
        ClickRel 68 135
        Start-Sleep -Milliseconds 900
        return $true
      }
      $short = ''
      if($txt){ $short = $txt.Substring(0, [Math]::Min(24, $txt.Length)) }
      Log ('当前不在网盘页面（OCR: ' + $short + '），点击侧栏「网盘」...')
      ClickRel 62 378
      Start-Sleep -Milliseconds 2200
    }
    Log '页面识别未命中，使用固定步骤进入百度网盘'
    ClickRel 62 378; Start-Sleep -Milliseconds 2200
    ClickRel 900 278; Start-Sleep -Milliseconds 3200
    ClickRel 68 135; Start-Sleep -Milliseconds 900
    return $true
  }
  function Submit-GuiUpload([int]$attemptNo){
    [void](Enter-BaiduPage)
    ClickRel 400 190
    Start-Sleep -Milliseconds 1600
    [GuiAuto]::TypeText($FolderName)
    Start-Sleep -Milliseconds 400
    SendKeys '{ENTER}'
    Log ('已搜索网盘文件夹：' + $FolderName + '，等待结果...')
    $found = $false
    $deadline = (Get-Date).AddSeconds(30)
    while((Get-Date) -lt $deadline){
      Start-Sleep -Milliseconds 2000
      $t = Get-ScreenText
      if($t -match '找到0项' -or $t -match '找到０项'){ break }
      if($t -match '找到'){ $found = $true; break }
    }
    if(-not $found){
      SendKeys '{ENTER}'
      Start-Sleep -Seconds 5
    }
    DblRel 300 400
    Start-Sleep -Milliseconds 2500
    $t2 = Get-ScreenText
    if($t2 -notmatch '我的百度网盘'){
      Log '双击搜索结果后未进入文件夹页面，重试双击...'
      DblRel 300 400
      Start-Sleep -Milliseconds 2500
    }
    ClickRel 1338 72
    Start-Sleep -Milliseconds 900
    ClickRel 1180 137
    Log '已点击「上传文件」，等待文件对话框出现...'
    $dl = [IntPtr]::Zero
    $deadline = (Get-Date).AddSeconds(15)
    while((Get-Date) -lt $deadline){
      $dl = [GuiAuto]::FindDialog([uint32]$proc.Id)
      if($dl -ne [IntPtr]::Zero){ break }
      Start-Sleep -Milliseconds 300
    }
    return $dl
  }

  $dlg = [IntPtr]::Zero
  for($attempt = 1; $attempt -le 2; $attempt++){
    try { $dlg = Submit-GuiUpload $attempt }
    catch { Log ('界面流程异常（第 {0}/2 次）：{1}' -f $attempt, $_.Exception.Message); $dlg = [IntPtr]::Zero }
    if($dlg -ne [IntPtr]::Zero){ break }
    Log ('未等到文件对话框，重试整个界面流程（第 {0}/2 次）' -f $attempt)
    Start-Sleep -Seconds 2
  }
  if($dlg -eq [IntPtr]::Zero){ throw '未等到「打开」文件对话框（界面路径可能变化）' }

  # 7. 把本地路径粘贴到文件名框并确认
  [GuiAuto]::ForceForeground($dlg)
  Start-Sleep -Milliseconds 500
  $oldClip = ''
  try { $oldClip = Get-Clipboard -Raw -ErrorAction SilentlyContinue } catch {}
  Set-Clipboard -Value $fullLocal
  Start-Sleep -Milliseconds 300
  SendKeys '^v'
  Start-Sleep -Milliseconds 700
  SendKeys '{ENTER}'
  Start-Sleep -Seconds 2
  if([GuiAuto]::IsWindowVisible($dlg)){
    Log '对话框未关闭，重试一次粘贴+回车'
    [GuiAuto]::ForceForeground($dlg)
    Start-Sleep -Milliseconds 300
    Set-Clipboard -Value $fullLocal
    SendKeys '^a'
    SendKeys '^v'
    Start-Sleep -Milliseconds 500
    SendKeys '{ENTER}'
    Start-Sleep -Seconds 2
  }
  if([GuiAuto]::IsWindowVisible($dlg)){ throw '文件对话框未接受路径（可能路径过长或界面变化）' }
  try { if($oldClip){ Set-Clipboard -Value $oldClip } } catch {}
  Start-Sleep -Seconds 2

  # 8. 还原窗口位置
  try {
    $ow = $oldRect.Right - $oldRect.Left; $oh = $oldRect.Bottom - $oldRect.Top
    if($ow -gt 200 -and $oh -gt 200){ [void][GuiAuto]::MoveWindow($hwnd, $oldRect.Left, $oldRect.Top, $ow, $oh, $true) }
  } catch {}
  Log '已通过 AsterLink 界面提交上传任务'
  exit 0
} catch {
  Log ('GUI 上传失败：' + $_.Exception.Message)
  exit 1
}
