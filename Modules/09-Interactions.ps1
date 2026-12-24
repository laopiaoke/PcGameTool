# 09-Interactions：交互体验增强（独立模块，集中管理新增交互，不改动列表自绘与滚动条核心逻辑）
# 包含：列宽拖拽参考线+实时宽度提示、键盘快捷键（空格勾选/Ctrl+A）、双击行切换勾选、
#       深色右键菜单、密码框回车直接开始。

# ============================================================ 1. 深色右键菜单配色
try {
  Add-Type -TypeDefinition @'
using System;
using System.Drawing;
using System.Windows.Forms;
public class DarkMenuColors : ProfessionalColorTable {
  public override Color MenuBorder { get { return Color.FromArgb(58, 65, 82); } }
  public override Color MenuItemBorder { get { return Color.FromArgb(47, 107, 255); } }
  public override Color MenuItemSelected { get { return Color.FromArgb(42, 62, 104); } }
  public override Color MenuItemSelectedGradientBegin { get { return Color.FromArgb(42, 62, 104); } }
  public override Color MenuItemSelectedGradientEnd { get { return Color.FromArgb(42, 62, 104); } }
  public override Color MenuItemPressedGradientBegin { get { return Color.FromArgb(37, 89, 214); } }
  public override Color MenuItemPressedGradientEnd { get { return Color.FromArgb(37, 89, 214); } }
  public override Color Separator { get { return Color.FromArgb(58, 65, 82); } }
  public override Color ToolStripDropDownBackground { get { return Color.FromArgb(30, 34, 43); } }
}
'@ -ErrorAction SilentlyContinue
} catch {}

function Set-AllGamesChecked([bool]$value){
  $lv.BeginUpdate()
  try {
    foreach($it in $lv.Items){
      $it.Checked = $value
      $script:CheckedMap[[string]$it.Text] = $value
    }
  } finally { $lv.EndUpdate() }
  $lv.Invalidate()
}

$script:MenuTargetItem = $null
$menuStrip = New-Object System.Windows.Forms.ContextMenuStrip
$menuStrip.BackColor = C '#1E222B'
$menuStrip.ForeColor = C '#E6E9F0'
$menuStrip.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
# 去掉左侧无图标时的空白边距列（关闭图标列与勾选列）
$menuStrip.ShowImageMargin = $false
$menuStrip.ShowCheckMargin = $false
try { $menuStrip.Renderer = New-Object System.Windows.Forms.ToolStripProfessionalRenderer((New-Object DarkMenuColors)) } catch {}

function Add-LvMenuItem([string]$text, [scriptblock]$onClick, [switch]$separator){
  if($separator){ [void]$menuStrip.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)) }
  $mi = New-Object System.Windows.Forms.ToolStripMenuItem($text)
  $mi.ForeColor = C '#E6E9F0'
  $mi.BackColor = C '#1E222B'
  $mi.Padding = New-Object System.Windows.Forms.Padding(8, 4, 14, 4)
  $mi.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 0)
  if($onClick){ $mi.Add_Click($onClick) }
  [void]$menuStrip.Items.Add($mi)
  return $mi
}

Add-LvMenuItem '全选' { Set-AllGamesChecked $true } | Out-Null
Add-LvMenuItem '全不选' { Set-AllGamesChecked $false } | Out-Null
Add-LvMenuItem '反选' {
  $lv.BeginUpdate()
  try {
    foreach($it in $lv.Items){ $nv = -not [bool]$it.Checked; $it.Checked = $nv; $script:CheckedMap[[string]$it.Text] = $nv }
  } finally { $lv.EndUpdate() }
  $lv.Invalidate()
} | Out-Null
Add-LvMenuItem '仅勾选未完成' {
  $lv.BeginUpdate()
  try {
    foreach($it in $lv.Items){
      $st = [string]$it.SubItems[2].Text
      $done = $st.StartsWith('√ 完成') -or $st.StartsWith('√')
      $nv = -not $done
      $it.Checked = $nv; $script:CheckedMap[[string]$it.Text] = $nv
    }
  } finally { $lv.EndUpdate() }
  $lv.Invalidate()
} | Out-Null

Add-LvMenuItem '' $null -separator | Out-Null
Add-LvMenuItem '按大小：从大到小 ↓' { $script:SortMode = 'size_desc'; Apply-Sort; Save-Settings } | Out-Null
Add-LvMenuItem '按大小：从小到大 ↑' { $script:SortMode = 'size_asc'; Apply-Sort; Save-Settings } | Out-Null
Add-LvMenuItem '按名称：A → Z ↑' { $script:SortMode = 'name_asc'; Apply-Sort; Save-Settings } | Out-Null
Add-LvMenuItem '按名称：Z → A ↓' { $script:SortMode = 'name_desc'; Apply-Sort; Save-Settings } | Out-Null

Add-LvMenuItem '' $null -separator | Out-Null
Add-LvMenuItem '复制游戏名称' {
  $it = $script:MenuTargetItem
  if($it){ try { Set-Clipboard -Value ([string]$it.Text) } catch {} }
} | Out-Null
Add-LvMenuItem '复制完整路径' {
  $it = $script:MenuTargetItem
  if($it){
    $root = $txtSource.Text.Trim()
    $p = Join-Path $root ([string]$it.Text)
    try { Set-Clipboard -Value $p } catch {}
  }
} | Out-Null

# 使用 ContextMenuStrip 原生绑定，让系统托管菜单弹出与键盘焦点，避免手动 Show 与 WM_CONTEXTMENU 冲突
$menuStrip.Add_Opening({
  param($sender, $e)
  try {
    $ptScreen = [System.Windows.Forms.Cursor]::Position
    $ptClient = $lv.PointToClient($ptScreen)
    $hit = $lv.HitTest($ptClient.X, $ptClient.Y)
    if($hit -and $hit.Item){
      $script:MenuTargetItem = $hit.Item
      $hit.Item.Selected = $true
      $hit.Item.Focused = $true
    } else {
      $script:MenuTargetItem = $null
    }
  } catch { $script:MenuTargetItem = $null }
})
$lv.ContextMenuStrip = $menuStrip

# ============================================================ 2. 双击文字行切换勾选（左侧复选框区域仍走单击）
$lv.Add_MouseDoubleClick({
  param($sender, $e)
  if($e.Button -ne [System.Windows.Forms.MouseButtons]::Left){ return }
  if($e.X -le 24){ return }
  $hit = $sender.HitTest($e.X, $e.Y)
  if($hit -and $hit.Item){
    $it = $hit.Item
    $nv = -not [bool]$it.Checked
    $it.Checked = $nv
    $script:CheckedMap[[string]$it.Text] = $nv
    $sender.Invalidate()
  }
})

# ============================================================ 3. 键盘快捷键：空格切换勾选、Ctrl+A 全选（仅列表聚焦时）
$lv.Add_KeyDown({
  param($sender, $e)
  if($e.KeyCode -eq [System.Windows.Forms.Keys]::Space){
    $it = $null
    if($sender.FocusedItem){ $it = $sender.FocusedItem } elseif($sender.SelectedItems.Count -gt 0){ $it = $sender.SelectedItems[0] }
    if(-not $it -and $sender.Items.Count -gt 0){ $it = $sender.Items[0] }
    if($it){
      $nv = -not [bool]$it.Checked
      $it.Checked = $nv
      $script:CheckedMap[[string]$it.Text] = $nv
      $sender.Invalidate()
    }
    $e.Handled = $true
    $e.SuppressKeyPress = $true
  } elseif($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::A){
    Set-AllGamesChecked $true
    $e.Handled = $true
    $e.SuppressKeyPress = $true
  }
})

# ============================================================ 4. 密码框回车直接触发开始执行
$txtPwd.Add_KeyDown({
  param($sender, $e)
  if($e.KeyCode -eq [System.Windows.Forms.Keys]::Return){
    $e.Handled = $true
    $e.SuppressKeyPress = $true
    if(-not $script:Running){ try { $btnStart.PerformClick() } catch {} }
  }
})

# ============================================================ 5. 拖列宽参考线 + 实时宽度气泡
# 原理：拖动期间真实列宽不变（沿用 04 模块的原子应用防重影逻辑），只用独立覆盖控件画出目标位置与宽度提示。
$colGuideLine = New-Object System.Windows.Forms.Panel
$colGuideLine.BackColor = C '#38BDF8'
$colGuideLine.Location = New-Object System.Drawing.Point(0, 0)
$colGuideLine.Size = New-Object System.Drawing.Size(2, $lv.ClientSize.Height)
$colGuideLine.Visible = $false
$lv.Controls.Add($colGuideLine)

$colGuideTip = New-Object System.Windows.Forms.Panel
$colGuideTip.BackColor = C '#2F6BFF'
$colGuideTip.Size = New-Object System.Drawing.Size(124, 24)
$colGuideTip.Visible = $false
$colGuideLbl = New-Object System.Windows.Forms.Label
$colGuideLbl.ForeColor = C '#FFFFFF'
$colGuideLbl.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5, [System.Drawing.FontStyle]::Bold)
$colGuideLbl.Dock = 'Fill'
$colGuideLbl.TextAlign = 'MiddleCenter'
$colGuideLbl.Text = ''
$colGuideTip.Controls.Add($colGuideLbl)
$lv.Controls.Add($colGuideTip)

function Show-ColResizeGuide {
  if($null -eq $script:PendingColResize){ return }
  $idx = [int]$script:PendingColResize.Index
  $w = [int]$script:PendingColResize.Width
  if($idx -lt 0 -or $idx -ge $lv.Columns.Count){ return }
  $lineX = $w
  for($ci = 0; $ci -lt $idx; $ci++){ $lineX += [int]$lv.Columns[$ci].Width }
  if($lineX -lt 4){ $lineX = 4 }
  $maxLine = $lv.ClientSize.Width - 4
  if($lineX -gt $maxLine){ $lineX = $maxLine }
  $colGuideLine.Height = $lv.ClientSize.Height
  $colGuideLine.Left = ($lineX - 1)
  $colGuideLine.Top = 0
  $colGuideLbl.Text = ('{0} 列: {1} px' -f [string]$lv.Columns[$idx].Text, $w)
  $tipX = $lineX + 8
  if($tipX + $colGuideTip.Width -gt ($lv.ClientSize.Width - 4)){ $tipX = $lineX - $colGuideTip.Width - 8 }
  if($tipX -lt 2){ $tipX = 2 }
  $colGuideTip.Left = $tipX
  $colGuideTip.Top = 32
  if(-not $colGuideLine.Visible){ $colGuideLine.Visible = $true }
  if(-not $colGuideTip.Visible){ $colGuideTip.Visible = $true }
  $colGuideLine.BringToFront()
  $colGuideTip.BringToFront()
}

function Hide-ColResizeGuide {
  if($colGuideLine.Visible){ $colGuideLine.Visible = $false }
  if($colGuideTip.Visible){ $colGuideTip.Visible = $false }
}

# 在原 ColumnWidthChanging 之后追加监听（此时 $script:PendingColResize 已完成最小/最大宽度约束）
$lv.Add_ColumnWidthChanging({
  param($sender, $e)
  if($script:ApplyingColResize){ return }
  if($null -eq $script:PendingColResize){ return }
  Show-ColResizeGuide
  if($null -eq $script:ColGuideTimer){
    $script:ColGuideTimer = New-Object System.Windows.Forms.Timer
    $script:ColGuideTimer.Interval = 40
    $script:ColGuideTimer.Add_Tick({
      try {
        $leftDown = ([System.Windows.Forms.Control]::MouseButtons -band [System.Windows.Forms.MouseButtons]::Left) -ne 0
        if(-not $leftDown -and ($null -eq $script:PendingColResize -or -not $script:ColGuideWaitSince)){
          # 左键松开且 Pending 已被原子应用清空 -> 隐藏
          if($null -eq $script:PendingColResize){ Hide-ColResizeGuide; $script:ColGuideTimer.Stop(); $script:ColGuideWaitSince = $null; return }
          if(-not $script:ColGuideWaitSince){ $script:ColGuideWaitSince = Get-Date }
        }
        if($script:ColGuideWaitSince -and ((Get-Date) - $script:ColGuideWaitSince).TotalMilliseconds -gt 350){
          Hide-ColResizeGuide; $script:ColGuideTimer.Stop(); $script:ColGuideWaitSince = $null
        }
      } catch {}
    })
  }
  $script:ColGuideWaitSince = $null
  if(-not $script:ColGuideTimer.Enabled){ $script:ColGuideTimer.Start() }
})

# 双击标题分隔线（自动适配列宽）后同样清理参考线
$lv.Add_MouseLeave({
  if($colGuideLine -and -not $colGuideLine.IsDisposed -and $colGuideLine.Visible){
    # 鼠标移出窗口但左键已松开时兜底清理
    if(([System.Windows.Forms.Control]::MouseButtons -band [System.Windows.Forms.MouseButtons]::Left) -eq 0){ Hide-ColResizeGuide }
  }
})
