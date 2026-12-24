# DebugPanel.ps1 — F5 调试面板（独立模块，仅开发调试使用）
# 默认隐藏，不影响业务布局；主窗体按 F5 开关。
# 如需在生产环境彻底禁用：设置环境变量 PCGAME_DISABLE_DEBUG=1（PcGameTool.ps1 将不加载本模块）。

$script:DbgPanelForm = $null
$script:DbgPanelBox = $null
$script:DbgPanelTimer = $null
$script:DbgLastTickAt = Get-Date
$script:DbgRendersPrev = 0

function Dbg-AddLine($lines, [string]$text, [string]$color = '#D6DEEB'){
  [void]$lines.Add(@{ t = $text; c = $color })
}

function Update-DebugPanel {
  if(-not $script:DbgPanelForm -or $script:DbgPanelForm.IsDisposed -or -not $script:DbgPanelForm.Visible){ return }
  $lines = New-Object System.Collections.ArrayList
  $ok = '#34D399'; $warn = '#F87171'; $dim = '#93A3B8'; $cy = '#7DD3FC'; $amber = '#FBBF24'

  # ---------- 布局检测 ----------
  Dbg-AddLine $lines '=== 布局检测（相对主窗体客户区） ===' $cy
  Dbg-AddLine $lines ("ListView 卡片: X={0} Y={1} W={2} H={3}  右边={4} 下边={5}" -f $lv.Left, $lv.Top, $lv.Width, $lv.Height, $lv.Right, $lv.Bottom)
  Dbg-AddLine $lines ("滚动条容器: X={0} Y={1} W={2} H={3}  右边={4} 下边={5}" -f $sbList.Left, $sbList.Top, $sbList.Width, $sbList.Height, $sbList.Right, $sbList.Bottom)
  $geo = $null
  try { $geo = Get-LvScrollGeo } catch {}
  if($geo){
    $thumbAbsTop = $sbList.Top + $geo.Y
    $thumbAbsBot = $thumbAbsTop + $geo.H
    Dbg-AddLine $lines ("滑块(面板内): Y={0} H={1} 底={2}；主窗体坐标: 顶={3} 底={4}" -f $geo.Y, $geo.H, ($geo.Y + $geo.H), $thumbAbsTop, $thumbAbsBot)
    Dbg-AddLine $lines ("滑块顶部距表头底: {0}px；滑块底部距列表底: {1}px" -f (($sbList.Top + $geo.Y) - ($lv.Top + 26)), ($lv.Bottom - $thumbAbsBot))
  } else {
    Dbg-AddLine $lines '滑块: 无需滚动 / 当前未绘制' $dim
  }
  $insideX = ($sbList.Left -ge $lv.Left) -and ($sbList.Right -le $lv.Right)
  $insideY = ($sbList.Top -ge $lv.Top) -and ($sbList.Bottom -le $lv.Bottom)
  $leftGap = $sbList.Left - $lv.Left
  $rightGap = $lv.Right - $sbList.Right
  $topGap = $sbList.Top - $lv.Top
  $bottomGap = $lv.Bottom - $sbList.Bottom
  if(-not ($insideX -and $insideY)){
    Dbg-AddLine $lines ("[WARN] 滚动条超出 ListView 卡片边界！左距卡片={0}px 右距卡片={1}px 上距={2}px 下距={3}px" -f $leftGap, $rightGap, $topGap, $bottomGap) $warn
  } else {
    Dbg-AddLine $lines ("[OK] 滚动条在卡片内侧：距左边 {0}px，距右边 {1}px，距上 {2}px，距下 {3}px" -f $leftGap, $rightGap, $topGap, $bottomGap) $ok
  }
  $geoOk = $true
  if($geo){
    $geoOk = (($geo.Y -ge 26) -and (($geo.Y + $geo.H) -le $sbList.ClientSize.Height) -and (($sbList.Top + $geo.Y) -ge ($lv.Top + 26)))
  }
  if(-not $geoOk){
    Dbg-AddLine $lines '[WARN] 滑块进入表头区域或超出列表可视区底部！' $warn
  } else {
    Dbg-AddLine $lines '[OK] 滑块位于表头下方、列表可视区内' $ok
  }

  # ---------- 渲染监控 ----------
  Dbg-AddLine $lines '' $dim
  Dbg-AddLine $lines '=== 渲染监控 ===' $cy
  $now = Get-Date
  $dtMs = [Math]::Max(1, ($now - $script:DbgLastTickAt).TotalMilliseconds)
  $deltaRenders = $script:DbgRenderCount - $script:DbgRendersPrev
  $script:DbgRendersPrev = $script:DbgRenderCount
  $script:DbgLastTickAt = $now
  Dbg-AddLine $lines ("累计绘制调用: {0} 次；最近一次绘制耗时: {1} ms" -f $script:DbgRenderCount, $script:DbgLastRenderMs)
  Dbg-AddLine $lines ("最近 {0:N0} ms 内绘制调用: {1} 次" -f $dtMs, $deltaRenders)
  $resizing = ($script:DbgLastWidthChange -ne [DateTime]::MinValue) -and (($now - $script:DbgLastWidthChange).TotalMilliseconds -lt 800)
  if($resizing){
    if($deltaRenders -gt 50){
      Dbg-AddLine $lines ("[WARN] 列宽调整期间绘制调用偏多（{0} 次 / {1:N0}ms），疑似同一帧重复渲染" -f $deltaRenders, $dtMs) $warn
    } else {
      Dbg-AddLine $lines ("列宽调整中：最近绘制 {0} 次 / {1:N0}ms" -f $deltaRenders, $dtMs) $amber
    }
  } else {
    Dbg-AddLine $lines '状态：空闲（当前无列宽拖动）' $dim
  }

  # ---------- 列宽信息 ----------
  Dbg-AddLine $lines '' $dim
  Dbg-AddLine $lines '=== 列宽信息 ===' $cy
  $hdrFont = New-Object System.Drawing.Font('Microsoft YaHei UI', 9, [System.Drawing.FontStyle]::Bold)
  $cellFont = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
  try {
    for($ci = 0; $ci -lt $lv.Columns.Count; $ci++){
      $col = $lv.Columns[$ci]; $cw = [int]$col.Width; $txt = [string]$col.Text
      $activeHdr = (($ci -eq 0 -and $script:SortMode.StartsWith('name_')) -or ($ci -eq 1 -and $script:SortMode.StartsWith('size_')))
      $hdrW = [System.Windows.Forms.TextRenderer]::MeasureText($txt, $hdrFont).Width
      $hdrNeed = $hdrW + 14 + $(if($activeHdr){ 18 } else { 0 })
      $padL = 6; $padR = 6
      if($ci -eq 0){ $padL = 26; $padR = 4 }
      $availTxt = [Math]::Max(0, ($cw - $padL - $padR))
      $maxDataW = 0
      foreach($it in $lv.Items){
        $st = [string]$it.SubItems[$ci].Text
        $tw = [System.Windows.Forms.TextRenderer]::MeasureText($st, $cellFont).Width
        if($tw -gt $maxDataW){ $maxDataW = $tw }
      }
      $hdrTrunc = ($hdrNeed -gt $cw)
      $dataFit = ($maxDataW -le $availTxt)
      Dbg-AddLine $lines ("列{0} [{1}] 宽={2}px 表头文字宽={3}px(含箭头/边距需{4}px) 最大内容宽={5}px(可用{6}px)" -f ($ci + 1), $txt, $cw, $hdrW, $hdrNeed, $maxDataW, $availTxt)
      if($hdrTrunc -and $dataFit){
        Dbg-AddLine $lines ("  [WARN] 表头被截断但内容放得下：建议列宽 >= {0}px" -f $hdrNeed) $warn
      } elseif($hdrTrunc){
        Dbg-AddLine $lines '  [WARN] 表头被截断' $warn
      } else {
        Dbg-AddLine $lines '  [OK] 表头完整显示，内容截断=EndEllipsis' $ok
      }
    }
  } finally { $hdrFont.Dispose(); $cellFont.Dispose() }

  # ---------- 滚动状态 ----------
  Dbg-AddLine $lines '' $dim
  Dbg-AddLine $lines '=== 滚动状态 ===' $cy
  $rowH = [int]$script:LvRowH
  if($rowH -lt 8){ $rowH = 22 }
  $totalH = $lv.Items.Count * $rowH
  $viewH = [Math]::Max(0, ($sbList.ClientSize.Height - 26))
  $p = 0; $mx = 0; $pg = 1
  try { [void][NativeScroll]::GetV($lv.Handle, [ref]$p, [ref]$mx, [ref]$pg) } catch {}
  Dbg-AddLine $lines ("项目数={0} 行高={1}px 内容总高(估算)={2}px 可视高={3}px 垂直溢出={4}" -f $lv.Items.Count, $rowH, $totalH, $viewH, ($totalH -gt $viewH))
  Dbg-AddLine $lines ("滚动信息: pos={0} max={1} page={2}；当前是否绘制滚动条={3}" -f $p, $mx, $pg, ($geo -ne $null))
  $sumW = 0
  foreach($col in $lv.Columns){ $sumW += [int]$col.Width }
  $availW = $sbList.Left - $lv.Left
  Dbg-AddLine $lines ("列宽合计={0}px 列表可用内容宽(至滚动条前)={1}px 列表控件宽={2}px 水平溢出={3}" -f $sumW, $availW, $lv.ClientSize.Width, ($sumW -gt $availW))
  if($sumW -gt $availW){
    Dbg-AddLine $lines '[WARN] 水平溢出：列宽合计超过可用宽度，会触发水平溢出/遮挡' $warn
  } else {
    Dbg-AddLine $lines '[OK] 无水平溢出' $ok
  }
  if($geo -eq $null -and $totalH -gt $viewH){
    Dbg-AddLine $lines '[WARN] 内容超出可视高度但未绘制滑块' $warn
  }

  # 输出到面板（按行着色）
  $rtb = $script:DbgPanelBox
  if($rtb -and -not $rtb.IsDisposed){
    $rtb.SuspendLayout()
    try {
      $rtb.Clear()
      foreach($ln in $lines){
        $rtb.SelectionStart = $rtb.TextLength
        $rtb.SelectionLength = 0
        $rtb.SelectionColor = C $ln.c
        $rtb.AppendText([string]$ln.t + "`r`n")
      }
      $rtb.SelectionStart = 0
      $rtb.SelectionLength = 0
    } finally { $rtb.ResumeLayout() }
  }
}

function Set-DebugPanelVisible([bool]$show){
  if($show){
    if(-not $script:DbgPanelForm -or $script:DbgPanelForm.IsDisposed){
      $f = New-Object System.Windows.Forms.Form
      $f.Text = 'PcGameTool 调试面板 (F5 关闭)'
      $f.FormBorderStyle = 'None'
      $f.ShowInTaskbar = $false
      $f.StartPosition = 'Manual'
      $f.BackColor = C '#0B0F14'
      $f.Opacity = 0.88
      $f.Width = 438
      $f.Height = 880
      $f.TopMost = $false
      try { $f.Owner = $form } catch {}
      $f.KeyPreview = $true
      $f.Add_KeyDown({
        param($sender, $e)
        if($e.KeyCode -eq [System.Windows.Forms.Keys]::F5){
          $e.Handled = $true
          $e.SuppressKeyPress = $true
          try { Toggle-DebugPanel } catch {}
        }
      })

      $top = New-Object System.Windows.Forms.Panel
      $top.Location = New-Object System.Drawing.Point(0, 0)
      $top.Size = New-Object System.Drawing.Size(438, 26)
      $top.BackColor = C '#182030'
      $lbl = New-Object System.Windows.Forms.Label
      $lbl.Text = '调试面板 · F5 切换 · 实时布局/渲染/列宽/滚动诊断'
      $lbl.Location = New-Object System.Drawing.Point(0, 0)
      $lbl.Size = New-Object System.Drawing.Size(438, 26)
      $lbl.ForeColor = C '#8FB4FF'
      $lbl.BackColor = C '#182030'
      $lbl.TextAlign = 'MiddleLeft'
      $lbl.Padding = New-Object System.Windows.Forms.Padding(8, 0, 0, 0)
      $lbl.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5, [System.Drawing.FontStyle]::Bold)
      $top.Controls.Add($lbl)
      $f.Controls.Add($top)

      $rtb = New-Object System.Windows.Forms.RichTextBox
      $rtb.Location = New-Object System.Drawing.Point(0, 26)
      $rtb.Size = New-Object System.Drawing.Size(438, 854)
      $rtb.BorderStyle = 'None'
      $rtb.ReadOnly = $true
      $rtb.BackColor = C '#0B0F14'
      $rtb.ForeColor = C '#D6DEEB'
      $rtb.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.2)
      $rtb.WordWrap = $true
      $rtb.DetectUrls = $false
      $rtb.ScrollBars = 'Vertical'
      $f.Controls.Add($rtb)

      $scr = [System.Windows.Forms.Screen]::FromPoint((New-Object System.Drawing.Point($form.Left, $form.Top))).WorkingArea
      $px = $form.Right + 6
      if($px + 438 -gt $scr.Right){ $px = $scr.Right - 438 - 6 }
      $py = [Math]::Max(($scr.Top + 4), $form.Top)
      if($py + 880 -gt $scr.Bottom){ $py = $scr.Bottom - 880 - 4 }
      $f.Location = New-Object System.Drawing.Point($px, $py)

      $script:DbgPanelForm = $f
      $script:DbgPanelBox = $rtb
      if(-not $script:DbgPanelTimer){
        $t = New-Object System.Windows.Forms.Timer
        $t.Interval = 350
        $t.Add_Tick({ try { Update-DebugPanel } catch {} })
        $script:DbgPanelTimer = $t
      }
    }
    $script:DebugPanelOn = $true
    $script:DbgLastTickAt = Get-Date
    $script:DbgRendersPrev = $script:DbgRenderCount
    try { $script:DbgPanelForm.Show() } catch {}
    try { if($script:DbgPanelTimer){ $script:DbgPanelTimer.Start() } } catch {}
    try { Update-DebugPanel } catch {}
  } else {
    $script:DebugPanelOn = $false
    try { if($script:DbgPanelTimer){ $script:DbgPanelTimer.Stop() } } catch {}
    try { if($script:DbgPanelForm -and -not $script:DbgPanelForm.IsDisposed){ $script:DbgPanelForm.Hide() } } catch {}
  }
}

function Toggle-DebugPanel {
  Set-DebugPanelVisible (-not [bool]$script:DebugPanelOn)
}

function Initialize-DebugPanel {
  try {
    $form.Add_FormClosed({ try { if($script:DbgPanelForm -and -not $script:DbgPanelForm.IsDisposed){ $script:DbgPanelForm.Close() } } catch {} })
  } catch {}
}
