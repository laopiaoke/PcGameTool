$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Security
[System.Windows.Forms.Application]::EnableVisualStyles()

# 隐藏可能存在的控制台窗口
try {
  $sig = '[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);'
  $wtype = Add-Type -MemberDefinition $sig -Name 'PcGameWinHidden' -Namespace 'PcGameTool' -PassThru
  foreach($wt in @($wtype)){ $h = $wt::GetConsoleWindow(); if($h -ne [IntPtr]::Zero){ [void]$wt::ShowWindow($h, 0) } }
} catch {}

# ============================================================ 路径与目录（必须在入口定义，dot-source 后各模块共享）
$ToolDir      = Split-Path -Parent $MyInvocation.MyCommand.Path
$StateDir     = Join-Path $ToolDir 'state'
$LogDir       = Join-Path $ToolDir 'logs'
$Utf8         = New-Object System.Text.UTF8Encoding($false)
$ConfigPath   = Join-Path $ToolDir 'config.json'
$WorkerPath   = Join-Path $ToolDir 'Worker.ps1'
$EventsPath   = Join-Path $StateDir 'events.log'
$ProgressPath = Join-Path $StateDir 'progress.json'
foreach($d in @($StateDir, $LogDir)){ if(-not (Test-Path -LiteralPath $d)){ New-Item -ItemType Directory -Path $d -Force | Out-Null } }

# ============================================================ 跨模块共享的运行时状态
$script:Running  = $false
$script:Worker   = $null
$script:LogPos   = 0L
$script:RowMap   = @{}
$script:CheckedMap = @{}
$script:HasSavedSelection = $false
$script:GameSizes = @{}
$script:LvRowH = 22
$script:SortMode = 'none'
$script:DbgRenderCount = 0
$script:DbgLastRenderMs = 0.0
$script:DbgLastWidthChange = [DateTime]::MinValue
$script:DebugPanelOn = $false
$script:PendingColResize = $null
$script:ColResizeTimer = $null
$script:ApplyingColResize = $false
$script:ColMinWidths = @()
$script:SelectedProvider = 'Baidu'
$script:ProviderMap = @{}
$script:SuppressProviderEvent = $false
$script:Timer    = $null
$script:ScanProc = $null
$script:ScanFile = Join-Path $StateDir 'scan_result.json'
$script:InitTimer = $null

# ============================================================ 按依赖顺序加载模块（dot-source 到同一脚本作用域）
$ModuleDir = Join-Path $ToolDir 'Modules'
$ModuleOrder = @(
  '00-Native.ps1',
  '01-Helpers.ps1',
  '02-Layout.ps1',
  '03-ListView.ps1',
  '04-ListChrome.ps1',
  '05-Settings.ps1',
  '06-CloudAccounts.ps1',
  '07-Progress.ps1',
  '08-Events.ps1',
  '09-Interactions.ps1'
)
foreach($m in $ModuleOrder){
  $mp = Join-Path $ModuleDir $m
  if(-not (Test-Path -LiteralPath $mp)){
    [System.Windows.Forms.MessageBox]::Show("缺少界面模块文件：`n$mp`n`n请重新运行最新版 PcGameTool.exe 自动释放完整模块。", '模块缺失', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    exit 1
  }
  . $mp
}

# ============================================================ 调试面板模块（独立文件 DebugPanel.ps1；默认隐藏，F5 开关；PCGAME_DISABLE_DEBUG=1 可彻底禁用）
$form.KeyPreview = $true
if($env:PCGAME_DISABLE_DEBUG -ne '1'){
  $dbgPath = Join-Path $ToolDir 'DebugPanel.ps1'
  if(Test-Path -LiteralPath $dbgPath){
    try {
      . $dbgPath
      if(Get-Command Initialize-DebugPanel -ErrorAction SilentlyContinue){ Initialize-DebugPanel }
    } catch {}
  }
}
$form.Add_KeyDown({
  param($sender, $e)
  if($e.KeyCode -eq [System.Windows.Forms.Keys]::F5){
    $e.Handled = $true
    $e.SuppressKeyPress = $true
    try { if(Get-Command Toggle-DebugPanel -ErrorAction SilentlyContinue){ Toggle-DebugPanel } } catch {}
  }
})

[System.Windows.Forms.Application]::Run($form)
