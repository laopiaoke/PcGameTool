# 04-ListChrome：自绘滚动条与列宽原子调整（防重影核心，逻辑保持原样）
# 本文件由主入口 PcGameTool.ps1 以 dot-source（.）方式在同一脚本作用域内加载。

# ---- 自绘现代滚动条（细圆角滑块，替代系统白色滚动条）
function Get-RoundThumbPath([int]$x, [int]$y, [int]$w, [int]$h){
  $path = New-Object System.Drawing.Drawing2D.GraphicsPath
  $d = $w
  if($d -gt $h){ $d = $h }
  if($d -le 0){ return $path }
  $path.AddArc($x, $y, $d, $d, 180, 90)
  $path.AddArc(($x + $w - $d), $y, $d, $d, 270, 90)
  $path.AddArc(($x + $w - $d), ($y + $h - $d), $d, $d, 0, 90)
  $path.AddArc($x, ($y + $h - $d), $d, $d, 90, 90)
  $path.CloseFigure()
  return $path
}

$sbList = New-Object System.Windows.Forms.Panel
$sbList.Location = New-Object System.Drawing.Point(591, 643)
$sbList.Size = New-Object System.Drawing.Size(24, 298)
$sbList.BackColor = C '#171B22'
$script:LvSbHover = $false; $script:LvSbDrag = $false; $script:LvSbOffset = 0
$form.Controls.Add($sbList)
$sbList.BringToFront()

function Get-LvScrollGeo {
  $pos = 0; $max = 0; $page = 1
  try { if(-not [NativeScroll]::GetV($lv.Handle, [ref]$pos, [ref]$max, [ref]$page)){ return $null } } catch { return $null }
  $total = $max + 1
  if($page -lt 1){ $page = 1 }
  if($total -le $page){ return $null }
  $H = $sbList.ClientSize.Height
  $hdrH = 26
  $trackH = [Math]::Max(1, ($H - $hdrH))
  $thumbH = [int][Math]::Round($trackH * $page / $total)
  if($thumbH -lt 24){ $thumbH = 24 }
  if($thumbH -gt $trackH){ $thumbH = $trackH }
  $maxPos = $total - $page
  $ratio = 0.0
  if($maxPos -gt 0){ $ratio = [double]$pos / [double]$maxPos }
  if($ratio -lt 0){ $ratio = 0 }
  if($ratio -gt 1){ $ratio = 1 }
  $thumbY = $hdrH + [int][Math]::Round(($trackH - $thumbH) * $ratio)
  return @{ Y = $thumbY; H = $thumbH; MaxPos = $maxPos; Pos = $pos }
}
function Set-LvScrollRatio([double]$r){
  if($r -lt 0){ $r = 0 }
  if($r -gt 1){ $r = 1 }
  $geo = Get-LvScrollGeo
  if($null -eq $geo){ return }
  $pos = [int][Math]::Round($r * $geo.MaxPos)
  if($pos -lt 0){ $pos = 0 }
  if($pos -ge $lv.Items.Count){ $pos = $lv.Items.Count - 1 }
  try { if($pos -ge 0 -and $lv.Items.Count -gt 0){ $lv.TopItem = $lv.Items[$pos] } } catch {}
  $sbList.Invalidate()
}
$sbList.Add_Paint({
  param($sender, $e)
  $g = $e.Graphics
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $W = $sender.ClientSize.Width; $H = $sender.ClientSize.Height
  $base = New-Object System.Drawing.SolidBrush((C '#171B22'))
  $g.FillRectangle($base, 0, 0, $W, $H); $base.Dispose()
  $hdrH = 26
  $hb = New-Object System.Drawing.SolidBrush((C '#232833'))
  $g.FillRectangle($hb, 0, 0, $W, $hdrH); $hb.Dispose()
  # 用列表行底色填充覆盖区域，让滚动条像 Win11 资源管理器一样叠在内容右侧
  $pos0 = 0; $max0 = 0; $page0 = 1
  try { [void][NativeScroll]::GetV($lv.Handle, [ref]$pos0, [ref]$max0, [ref]$page0) } catch {}
  $rowH = [int]$script:LvRowH
  if($rowH -lt 8){ $rowH = 22 }
  $nItems = $lv.Items.Count
  $j = 0
  while($true){
    $y0 = $hdrH + $j * $rowH
    if($y0 -ge $H){ break }
    $idx = $pos0 + $j
    if($idx -ge $nItems){ break }
    $rowCol = '#181C24'
    if(($idx % 2) -eq 1){ $rowCol = '#1C212A' }
    $rb = New-Object System.Drawing.SolidBrush((C $rowCol))
    $hh = [Math]::Min($rowH, ($H - $y0))
    $g.FillRectangle($rb, 0, $y0, $W, $hh); $rb.Dispose()
    $j++
  }
  $geo = Get-LvScrollGeo
  if($null -eq $geo){ return }
  # 注意：PowerShell 变量不区分大小写，滑块宽度必须命名 $thumbW，不能用 $w（会覆盖面板宽 $W）
  $thumbW = 6; $col = '#6B778E'
  if($script:LvSbHover -or $script:LvSbDrag){ $thumbW = 9; $col = '#C8D2E3' }
  $x = [int]($W - $thumbW - 3)
  $path = Get-RoundThumbPath $x $geo.Y $thumbW $geo.H
  $br = New-Object System.Drawing.SolidBrush((C $col))
  $g.FillPath($br, $path); $br.Dispose(); $path.Dispose()
})
$sbList.Add_MouseEnter({ $script:LvSbHover = $true; $sbList.Invalidate() })
$sbList.Add_MouseLeave({ $script:LvSbHover = $false; $sbList.Invalidate() })
$sbList.Add_MouseDown({
  param($sender, $e)
  if($e.Button -ne [System.Windows.Forms.MouseButtons]::Left){ return }
  $geo = Get-LvScrollGeo
  if($null -eq $geo){ return }
  if($e.Y -ge $geo.Y -and $e.Y -le ($geo.Y + $geo.H)){
    $script:LvSbDrag = $true
    $script:LvSbOffset = $e.Y - $geo.Y
  } else {
    $trackH = [Math]::Max(1, ($sender.ClientSize.Height - 26))
    $span = [Math]::Max(1, ($trackH - $geo.H))
    $r = [double]($e.Y - 26) / [double]$span
    if($r -lt 0){ $r = 0 }
    if($r -gt 1){ $r = 1 }
    Set-LvScrollRatio $r
  }
})
$sbList.Add_MouseMove({
  param($sender, $e)
  if(-not $script:LvSbDrag){ return }
  $geo = Get-LvScrollGeo
  if($null -eq $geo){ return }
  $trackH = [Math]::Max(1, ($sender.ClientSize.Height - 26))
  $span = [Math]::Max(1, ($trackH - $geo.H))
  $top = $e.Y - $script:LvSbOffset - 26
  if($top -lt 0){ $top = 0 }
  if($top -gt $span){ $top = $span }
  Set-LvScrollRatio ([double]$top / [double]$span)
})
$sbList.Add_MouseUp({ param($sender, $e) $script:LvSbDrag = $false; $sbList.Invalidate() })

$sbLog = New-Object System.Windows.Forms.Panel
$sbLog.Location = New-Object System.Drawing.Point(1013, 645)
$sbLog.Size = New-Object System.Drawing.Size(11, 294)
$sbLog.BackColor = C '#15171C'
$script:LogSbHover = $false; $script:LogSbDrag = $false; $script:LogSbOffset = 0
$form.Controls.Add($sbLog)

function Get-LogScrollGeo {
  try {
    $lc = [NativeScroll]::GetLineCount($logBox.Handle)
    $first = [NativeScroll]::GetFirstVisibleLine($logBox.Handle)
  } catch { return $null }
  if($lc -le 1){ return $null }
  $lineH = [Math]::Max(12, ([int]$logBox.Font.Height + 2))
  $viewLines = [int][Math]::Floor($logBox.ClientSize.Height / $lineH)
  if($viewLines -lt 1){ $viewLines = 1 }
  $maxFirst = $lc - $viewLines
  if($maxFirst -le 0){ return $null }
  $H = $sbLog.ClientSize.Height
  $thumbH = [int][Math]::Round($H * $viewLines / $lc)
  if($thumbH -lt 24){ $thumbH = 24 }
  if($thumbH -gt $H){ $thumbH = $H }
  $ratio = [double]$first / [double]$maxFirst
  if($ratio -lt 0){ $ratio = 0 }
  if($ratio -gt 1){ $ratio = 1 }
  $thumbY = [int][Math]::Round(($H - $thumbH) * $ratio)
  return @{ Y = $thumbY; H = $thumbH; MaxFirst = $maxFirst; First = $first }
}
function Set-LogScrollRatio([double]$r){
  if($r -lt 0){ $r = 0 }
  if($r -gt 1){ $r = 1 }
  $geo = Get-LogScrollGeo
  if($null -eq $geo){ return }
  $target = [int][Math]::Round($r * $geo.MaxFirst)
  $delta = $target - $geo.First
  if($delta -ne 0){ try { [NativeScroll]::ScrollLines($logBox.Handle, $delta) } catch {} }
  $sbLog.Invalidate()
}
$sbLog.Add_Paint({
  param($sender, $e)
  $g = $e.Graphics
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $W = $sender.ClientSize.Width
  $geo = Get-LogScrollGeo
  if($null -eq $geo){ return }
  $thumbW = 5; $col = '#6B778E'
  if($script:LogSbHover -or $script:LogSbDrag){ $thumbW = 8; $col = '#C8D2E3' }
  $x = [int]($W - $thumbW - 3)
  $path = Get-RoundThumbPath $x $geo.Y $thumbW $geo.H
  $br = New-Object System.Drawing.SolidBrush((C $col))
  $g.FillPath($br, $path); $br.Dispose(); $path.Dispose()
})
$sbLog.Add_MouseEnter({ $script:LogSbHover = $true; $sbLog.Invalidate() })
$sbLog.Add_MouseLeave({ $script:LogSbHover = $false; $sbLog.Invalidate() })
$sbLog.Add_MouseDown({
  param($sender, $e)
  if($e.Button -ne [System.Windows.Forms.MouseButtons]::Left){ return }
  $geo = Get-LogScrollGeo
  if($null -eq $geo){ return }
  if($e.Y -ge $geo.Y -and $e.Y -le ($geo.Y + $geo.H)){
    $script:LogSbDrag = $true
    $script:LogSbOffset = $e.Y - $geo.Y
  } else {
    $span = [Math]::Max(1, ($sender.ClientSize.Height - $geo.H))
    Set-LogScrollRatio ([double]$e.Y / [double]$span)
  }
})
$sbLog.Add_MouseMove({
  param($sender, $e)
  if(-not $script:LogSbDrag){ return }
  $geo = Get-LogScrollGeo
  if($null -eq $geo){ return }
  $span = [Math]::Max(1, ($sender.ClientSize.Height - $geo.H))
  $top = $e.Y - $script:LogSbOffset
  if($top -lt 0){ $top = 0 }
  if($top -gt $span){ $top = $span }
  Set-LogScrollRatio ([double]$top / [double]$span)
})
$sbLog.Add_MouseUp({ param($sender, $e) $script:LogSbDrag = $false; $sbLog.Invalidate() })

# ---- 滚动条：双缓冲 + 仅内容变化时重绘 + 列宽下限，避免闪烁与右侧漏白
try {
  $pi2 = [System.Windows.Forms.Control].GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'NonPublic,Instance')
  if($pi2){ [void]$pi2.SetValue($sbList, $true, $null); [void]$pi2.SetValue($sbLog, $true, $null) }
} catch {}
$script:LvSbSig = ''
$script:LogSbSig = ''
function Update-Scrollbars {
  $sig = ''
  try {
    $p = 0; $mx = 0; $pg = 1
    [void][NativeScroll]::GetV($lv.Handle, [ref]$p, [ref]$mx, [ref]$pg)
    $sig = ('{0}|{1}|{2}|{3}|{4}' -f $p, $mx, $pg, $lv.Items.Count, $script:LvRowH)
  } catch {}
  if($script:LvSbSig -ne $sig){ $script:LvSbSig = $sig; $sbList.Invalidate() }
  $sig2 = ''
  try { $sig2 = ('{0}|{1}|{2}' -f ([NativeScroll]::GetFirstVisibleLine($logBox.Handle)), ([NativeScroll]::GetLineCount($logBox.Handle)), $logBox.ClientSize.Height) } catch {}
  if($script:LogSbSig -ne $sig2){ $script:LogSbSig = $sig2; $sbLog.Invalidate() }
}
$lv.Add_MouseWheel({ try { $sbList.Invalidate() } catch {} })
$lv.Add_Resize({ try { $sbList.Invalidate() } catch {} })
$logBox.Add_MouseWheel({ try { $sbLog.Invalidate() } catch {} })

function Apply-ColumnWidthsNow([int]$idx, [int]$newW){
  if($script:ApplyingColResize){ return }
  $last = $lv.Columns.Count - 1
  $minTotal = $sbList.Left - $lv.Left
  $minArr = @($script:ColMinWidths)
  if($idx -lt 0 -or $idx -ge $lv.Columns.Count){ $idx = $last }
  $minW = 60; if($idx -lt $minArr.Count){ $minW = [int]$minArr[$idx] }
  $lastMin = 53; if($last -lt $minArr.Count){ $lastMin = [int]$minArr[$last]; if($lastMin -lt 40){ $lastMin = 40 } }
  $script:ApplyingColResize = $true
  $hdrHwnd = [IntPtr]::Zero
  try { $hdrHwnd = [NativeScroll]::SendMessage($lv.Handle, 0x101F, [IntPtr]::Zero, [IntPtr]::Zero) } catch {}
  # 一次性原子更新：暂停 ListView 与表头重绘，所有列宽设置完再恢复，杜绝中间态
  try { [void][NativeScroll]::SendMessage($lv.Handle, 0x000B, [IntPtr]::Zero, [IntPtr]::Zero) } catch {}
  try { if($hdrHwnd -ne [IntPtr]::Zero){ [void][NativeScroll]::SendMessage($hdrHwnd, 0x000B, [IntPtr]::Zero, [IntPtr]::Zero) } } catch {}
  $lv.BeginUpdate()
  try {
    if($idx -ne $last){
      $others = 0
      for($ci = 0; $ci -lt $last; $ci++){ if($ci -ne $idx){ $others += [int]$lv.Columns[$ci].Width } }
      $maxW = $minTotal - $others - $lastMin
      if($newW -gt $maxW){ $newW = $maxW }
      if($newW -lt $minW){ $newW = $minW }
      if($newW -gt $maxW){ $newW = $maxW }
      $lv.Columns[$idx].Width = $newW
      $needLast = $minTotal - $others - $newW
      if($needLast -lt $lastMin){ $needLast = $lastMin }
      if([int]$lv.Columns[$last].Width -ne $needLast){ $lv.Columns[$last].Width = $needLast }
    } else {
      $others = 0
      for($ci = 0; $ci -lt $last; $ci++){ $others += [int]$lv.Columns[$ci].Width }
      $need = $minTotal - $others
      if($need -lt $lastMin){ $need = $lastMin }
      if([int]$lv.Columns[$last].Width -ne $need){ $lv.Columns[$last].Width = $need }
    }
  } finally {
    try { if($hdrHwnd -ne [IntPtr]::Zero){ [void][NativeScroll]::SendMessage($hdrHwnd, 0x000B, [IntPtr]1, [IntPtr]::Zero) } } catch {}
    try { [void][NativeScroll]::SendMessage($lv.Handle, 0x000B, [IntPtr]1, [IntPtr]::Zero) } catch {}
    $lv.EndUpdate()
    $script:ApplyingColResize = $false
  }
  $script:PendingColResize = $null
  try { $script:DbgLastWidthChange = [DateTime]::MinValue } catch {}
  try { $sbList.Invalidate(); $lv.Invalidate(); $lv.Update() } catch {}
}
$lv.Add_ColumnWidthChanging({
  param($sender, $e)
  if($e.ColumnIndex -lt 0 -or $e.ColumnIndex -ge $sender.Columns.Count){ return }
  $idx = [int]$e.ColumnIndex
  $last = $sender.Columns.Count - 1
  $minTotal = $sbList.Left - $lv.Left
  $minArr = @($script:ColMinWidths)
  $minW = 60; if($idx -lt $minArr.Count){ $minW = [int]$minArr[$idx] }
  $newW = [int]$e.NewWidth
  if($newW -lt $minW){ $newW = $minW }
  if($idx -ne $last){
    $others = 0
    for($ci = 0; $ci -lt $last; $ci++){ if($ci -ne $idx){ $others += [int]$sender.Columns[$ci].Width } }
    $lastMin = 53; if($last -lt $minArr.Count){ $lastMin = [int]$minArr[$last]; if($lastMin -lt 40){ $lastMin = 40 } }
    $maxW = $minTotal - $others - $lastMin
    if($newW -gt $maxW){ $newW = $maxW }
  } else {
    $newW = [int]$sender.Columns[$last].Width
  }
  # 拖动中不实时改列宽：仅记录目标宽度，松手后一次性应用，避免局部重绘产生重影/残影
  $script:PendingColResize = @{ Index = $idx; Width = [int]$newW }
  $e.Cancel = $true
  try { $script:DbgLastWidthChange = Get-Date } catch {}
  if($null -eq $script:ColResizeTimer){
    $script:ColResizeTimer = New-Object System.Windows.Forms.Timer
    $script:ColResizeTimer.Interval = 30
    $script:ColResizeTimer.Add_Tick({
      try {
        if(([System.Windows.Forms.Control]::MouseButtons -band [System.Windows.Forms.MouseButtons]::Left) -ne 0){ return }
        $script:ColResizeTimer.Stop()
        $pend = $script:PendingColResize
        if($null -ne $pend){ Apply-ColumnWidthsNow ([int]$pend.Index) ([int]$pend.Width) }
      } catch {}
    })
  }
  if(-not $script:ColResizeTimer.Enabled){ $script:ColResizeTimer.Start() }
})
$lv.Add_ColumnWidthChanged({
  param($sender, $e)
  if($script:ApplyingColResize){ return }
  # 松手时系统会直接应用最终列宽（可能绕过 Changing 的最小值限制），在此立即按目标宽度做一次原子修正
  $idx = [int]$e.ColumnIndex
  $actualW = [int]$sender.Columns[$idx].Width
  $pend = $script:PendingColResize
  $targetW = $actualW
  if($null -ne $pend -and [int]$pend.Index -eq $idx -and [int]$pend.Width -ne $actualW){
    # 以系统实际松手宽度为准，但受最小/最大约束（Apply 内部会 clamp）
    $targetW = $actualW
  }
  try { if($script:ColResizeTimer){ $script:ColResizeTimer.Stop() } } catch {}
  Apply-ColumnWidthsNow $idx $targetW
})
