# 03-ListView：游戏目录列表创建、自绘、排序与目录扫描
# 本文件由主入口 PcGameTool.ps1 以 dot-source（.）方式在同一脚本作用域内加载。

$lv = New-Object System.Windows.Forms.ListView
$lv.Location = New-Object System.Drawing.Point(16, 642)
$lv.Size = New-Object System.Drawing.Size(600, 300)
$lv.View = 'Details'
$lv.CheckBoxes = $false
$lv.OwnerDraw = $true
$lv.FullRowSelect = $true
$lv.GridLines = $false
$lv.MultiSelect = $false
$lv.HideSelection = $false
$lv.BackColor = C '#171B22'
$lv.ForeColor = C $Theme.Text
$lv.BorderStyle = 'FixedSingle'
Set-Normal $lv
try {
  $pi = [System.Windows.Forms.Control].GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'NonPublic,Instance')
  if($pi){ $pi.SetValue($lv, $true, $null) }
} catch {}
[void]$lv.Columns.Add('游戏目录', 252)
[void]$lv.Columns.Add('大小 (GB)', 112)
[void]$lv.Columns.Add('状态', 211)
$form.Controls.Add($lv)
# 按实际表头文字宽度计算每列最小宽度（包含排序箭头与左右边距），避免用户把列拖到表头必然截断
try {
  $hfMin = New-Object System.Drawing.Font('Microsoft YaHei UI', 9, [System.Drawing.FontStyle]::Bold)
  for($ci = 0; $ci -lt $lv.Columns.Count; $ci++){
    $tw = [System.Windows.Forms.TextRenderer]::MeasureText([string]$lv.Columns[$ci].Text, $hfMin).Width
    $need = $tw + 14
    if($ci -le 1){ $need += 18 }
    $script:ColMinWidths += [int]$need
  }
  $hfMin.Dispose()
} catch { $script:ColMinWidths = @(101, 108, 53) }
$lv.Add_DrawColumnHeader({
  param($sender, $e)
  $swDbg = [System.Diagnostics.Stopwatch]::StartNew()
  $g = $e.Graphics
  $rect = $e.Bounds
  $bg = New-Object System.Drawing.SolidBrush((C '#232833'))
  $g.FillRectangle($bg, $rect); $bg.Dispose()
  $pen = New-Object System.Drawing.Pen((C '#39404E'), 1)
  $g.DrawLine($pen, ($rect.Right - 1), ($rect.Top + 4), ($rect.Right - 1), ($rect.Bottom - 4))
  $pen.Dispose()
  $hdrFont = New-Object System.Drawing.Font('Microsoft YaHei UI', 9, [System.Drawing.FontStyle]::Bold)
  $hdrText = [string]$e.Header.Text
  $sm = [string]$script:SortMode
  $active = $false; $arrow = ''
  if($e.ColumnIndex -eq 0 -and $sm.StartsWith('name_')){ $active = $true; if($sm.EndsWith('_asc')){ $arrow = ' ↑' } else { $arrow = ' ↓' } }
  if($e.ColumnIndex -eq 1 -and $sm.StartsWith('size_')){ $active = $true; if($sm.EndsWith('_asc')){ $arrow = ' ↑' } else { $arrow = ' ↓' } }
  $hdrCol = '#C7D2E5'; if($active){ $hdrCol = '#8FB4FF' }
  $arrowW = 0
  if($active){ $arrowW = 18 }
  $textRect = New-Object System.Drawing.Rectangle(($rect.X + 6), $rect.Y, [Math]::Max(0, ($rect.Width - 8 - $arrowW)), $rect.Height)
  $flags = [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis
  [System.Windows.Forms.TextRenderer]::DrawText($g, $hdrText, $hdrFont, $textRect, (C $hdrCol), $flags)
  if($active){
    $arrFont = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
    $arrRect = New-Object System.Drawing.Rectangle(($rect.Right - 18), $rect.Y, 16, $rect.Height)
    [System.Windows.Forms.TextRenderer]::DrawText($g, $arrow.Trim(), $arrFont, $arrRect, (C '#8FB4FF'), [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::HorizontalCenter)
    $arrFont.Dispose()
  }
  $hdrFont.Dispose()
  try { $swDbg.Stop(); $script:DbgRenderCount++; $script:DbgLastRenderMs = [math]::Round($swDbg.Elapsed.TotalMilliseconds, 2) } catch {}
})
$lv.Add_ColumnClick({
  param($sender, $e)
  $cur = [string]$script:SortMode
  if($e.Column -eq 1){
    if($cur -eq 'size_asc'){ $script:SortMode = 'size_desc' }
    elseif($cur -eq 'size_desc'){ $script:SortMode = 'size_asc' }
    else { $script:SortMode = 'size_desc' }
  } elseif($e.Column -eq 0){
    if($cur -eq 'name_asc'){ $script:SortMode = 'name_desc' }
    elseif($cur -eq 'name_desc'){ $script:SortMode = 'name_asc' }
    else { $script:SortMode = 'name_asc' }
  } else { return }
  Apply-Sort
  Save-Settings
})
$lv.Add_DrawItem({
  param($sender, $e)
  # 行背景与文字全部交给 DrawSubItem 逐格绘制：
  # 鼠标悬停时 ListView 只会局部重绘悬停项，如果这里整行擦背景会造成其他列文字被抹掉
})
$lv.Add_DrawSubItem({
  param($sender, $e)
  $swDbg = [System.Diagnostics.Stopwatch]::StartNew()
  $g = $e.Graphics
  $rect = $e.Bounds
  $sel = $false
  try { $sel = [bool]$e.Item.Selected } catch {}
  $bg = '#181C24'
  if($sel){ $bg = '#26344B' } elseif(($e.ItemIndex % 2) -eq 1){ $bg = '#1C212A' }
  $br = New-Object System.Drawing.SolidBrush((C $bg))
  $g.FillRectangle($br, $rect); $br.Dispose()
  $txtColor = '#E6E9F0'; if($sel){ $txtColor = '#FFFFFF' }
  $f = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
  if($e.ColumnIndex -eq 0){
    $cb = New-Object System.Drawing.Rectangle(($rect.X + 6), ($rect.Y + [int](($rect.Height - 14) / 2)), 14, 14)
    $borderPen = New-Object System.Drawing.Pen((C '#6B7A93'), 1)
    if($e.Item.Checked){
      $fillBr = New-Object System.Drawing.SolidBrush((C '#2F6BFF'))
      $g.FillRectangle($fillBr, $cb); $fillBr.Dispose()
      $g.DrawRectangle($borderPen, $cb.X, $cb.Y, ($cb.Width - 1), ($cb.Height - 1))
      $chkPen = New-Object System.Drawing.Pen((C '#FFFFFF'), 1.8)
      $pts = [System.Drawing.Point[]]@(
        (New-Object System.Drawing.Point(($cb.X + 3), ($cb.Y + 7))),
        (New-Object System.Drawing.Point(($cb.X + 6), ($cb.Y + 10))),
        (New-Object System.Drawing.Point(($cb.X + 11), ($cb.Y + 4)))
      )
      $g.DrawLines($chkPen, $pts); $chkPen.Dispose()
    } else {
      $g.DrawRectangle($borderPen, $cb.X, $cb.Y, ($cb.Width - 1), ($cb.Height - 1))
    }
    $borderPen.Dispose()
    $flags = [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis
    $textRect = New-Object System.Drawing.Rectangle(($rect.X + 26), $rect.Y, [Math]::Max(0, ($rect.Width - 30)), $rect.Height)
    [System.Windows.Forms.TextRenderer]::DrawText($g, [string]$e.SubItem.Text, $f, $textRect, (C $txtColor), $flags)
  } else {
    $flags = [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis
    $textRect = New-Object System.Drawing.Rectangle(($rect.X + 6), $rect.Y, [Math]::Max(0, ($rect.Width - 8)), $rect.Height)
    [System.Windows.Forms.TextRenderer]::DrawText($g, [string]$e.SubItem.Text, $f, $textRect, (C $txtColor), $flags)
  }
  $f.Dispose()
  try { $swDbg.Stop(); $script:DbgRenderCount++; $script:DbgLastRenderMs = [math]::Round($swDbg.Elapsed.TotalMilliseconds, 2) } catch {}
})
$lv.Add_MouseClick({
  param($sender, $e)
  if($e.X -gt 24){ return }
  $hit = $sender.HitTest($e.X, $e.Y)
  if($hit -and $hit.Item){
    $it = $hit.Item
    $newVal = -not [bool]$it.Checked
    $it.Checked = $newVal
    $script:CheckedMap[[string]$it.Text] = $newVal
    $sender.Invalidate()
  }
})

# ============================================================ 列表与扫描
function Set-ListRows($rows){
  $lv.BeginUpdate()
  try {
    $lv.Items.Clear()
    $script:RowMap = @{}
    foreach($r in $rows){
      $nm = [string]$r.name
      $it = New-Object System.Windows.Forms.ListViewItem($nm)
      [void]$it.SubItems.Add(('{0:N2}' -f [double]$r.gb))
      [void]$it.SubItems.Add('等待')
      $script:GameSizes[$nm] = [double]$r.gb
      if($script:HasSavedSelection){
        # 已在勾选记录里的按原状态保留；刷新后新出现的文件夹默认勾选
        $chk = $true
        if($script:CheckedMap.ContainsKey($nm)){ $chk = [bool]$script:CheckedMap[$nm] }
        $it.Checked = $chk
      } else {
        $it.Checked = $true
      }
      [void]$lv.Items.Add($it)
      $script:RowMap[$nm] = $it
    }
  } finally { $lv.EndUpdate() }
  try {
    [CtlStyle]::StripScrollbars($lv.Handle)
    if($lv.Items.Count -gt 0){ $rr = $lv.GetItemRect(0); if($rr.Height -gt 8){ $script:LvRowH = $rr.Height } }
    $lv.Invalidate()
  } catch {}
}
$lv.Add_ItemChecked({
  param($sender, $e)
  if($e.Item){ $script:CheckedMap[[string]$e.Item.Text] = [bool]$e.Item.Checked }
})
function Apply-Sort {
  $sm = [string]$script:SortMode
  if($sm -notin @('name_asc', 'name_desc', 'size_asc', 'size_desc')){ return }
  if($lv.Items.Count -le 1){ return }
  $rows = @()
  foreach($it in $lv.Items){
    $nm = [string]$it.Text
    $gb = 0.0
    if($script:GameSizes.ContainsKey($nm)){ $gb = [double]$script:GameSizes[$nm] }
    $rows += @{ name = $nm; gb = $gb; sizeTxt = [string]$it.SubItems[1].Text; statusTxt = [string]$it.SubItems[2].Text; checked = [bool]$it.Checked }
  }
  $asc = $sm.EndsWith('_asc')
  if($sm.StartsWith('name_')){
    $sorted = @($rows | Sort-Object @{ Expression = { [string]$_.name }; Ascending = $asc }, @{ Expression = { [double]$_.gb }; Ascending = $false })
  } else {
    $sorted = @($rows | Sort-Object @{ Expression = { [double]$_.gb }; Ascending = $asc }, @{ Expression = { [string]$_.name }; Ascending = $true })
  }
  $lv.BeginUpdate()
  try {
    $lv.Items.Clear()
    $script:RowMap = @{}
    foreach($r in $sorted){
      $ni = New-Object System.Windows.Forms.ListViewItem([string]$r.name)
      [void]$ni.SubItems.Add([string]$r.sizeTxt)
      [void]$ni.SubItems.Add([string]$r.statusTxt)
      $ni.Checked = [bool]$r.checked
      [void]$lv.Items.Add($ni)
      $script:RowMap[[string]$r.name] = $ni
    }
  } finally { $lv.EndUpdate() }
  try { [CtlStyle]::StripScrollbars($lv.Handle) } catch {}
  $lv.Invalidate()
}
function Fill-NamesOnly {
  $src = $txtSource.Text.Trim()
  if(-not $src -or -not (Test-Path -LiteralPath $src)){
    Set-ListRows @()
    $lblScan.Text = '源目录当前不可访问（移动硬盘可能未插入/已拔出），插入后请点击「刷新列表」'
    return
  }
  $dirs = @(Get-ChildItem -LiteralPath $src -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
  $rows = @()
  foreach($d in $dirs){ $rows += @{ name = $d.Name; gb = 0.0 } }
  Set-ListRows $rows
  $lblScan.Text = ('已发现 {0} 个游戏文件夹' -f $dirs.Count)
}
function Start-ScanAsync {
  try { if($script:ScanProc -and (-not $script:ScanProc.HasExited)){ try { $script:ScanProc.Kill() } catch {} } } catch {}
  if(Test-Path -LiteralPath $script:ScanFile){ try { Remove-Item -LiteralPath $script:ScanFile -Force -ErrorAction SilentlyContinue } catch {} }
  Fill-NamesOnly
  $src = $txtSource.Text.Trim()
  if(-not $src -or -not (Test-Path -LiteralPath $src)){ return }
  $srcEsc = $src.Replace("'", "''")
  $fileEsc = $script:ScanFile.Replace("'", "''")
  $cmd = "& { `$dirs = @(Get-ChildItem -LiteralPath '$srcEsc' -Directory | Sort-Object Name); `$out = @(); foreach(`$d in `$dirs){ `$s = (@(Get-ChildItem -LiteralPath `$d.FullName -File -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum); if(-not `$s){ `$s = 0 }; `$out += @{ name = `$d.Name; gb = ([double]`$s / 1GB) } }; `$json = ConvertTo-Json -InputObject @(`$out) -Compress; [IO.File]::WriteAllText('$fileEsc', `$json, (New-Object Text.UTF8Encoding(`$false))) }"
  try {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "' + $cmd.Replace('"', '\"') + '"'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WindowStyle = 'Hidden'
    $script:ScanProc = [System.Diagnostics.Process]::Start($psi)
    $lblScan.Text = '正在统计各游戏目录大小，请稍候...'
  } catch {
    $lblScan.Text = '已发现文件夹（大小统计启动失败）'
  }
}
function Check-ScanResult {
  if(-not $script:ScanProc){ return }
  $exited = $true
  try { $exited = $script:ScanProc.HasExited } catch { $exited = $true }
  if(-not $exited){ return }
  $script:ScanProc = $null
  try {
    if(Test-Path -LiteralPath $script:ScanFile){
      $txt = [IO.File]::ReadAllText($script:ScanFile, $Utf8)
      $parsed = $txt | ConvertFrom-Json
      $rows = @(); $total = 0.0
      foreach($r in $parsed){ $rows += @{ name = [string]$r.name; gb = [double]$r.gb }; $total += [double]$r.gb }
      if($rows.Count -gt 0 -and (-not $script:Running)){ Set-ListRows $rows }
      Apply-Sort
      $lblScan.Text = ('已发现 {0} 个游戏文件夹 · 合计 {1:N2} GB' -f $rows.Count, $total)
    }
  } catch {}
}
