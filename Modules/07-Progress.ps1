# 07-Progress：进度文件读取、列表状态刷新与日志追加
# 本文件由主入口 PcGameTool.ps1 以 dot-source（.）方式在同一脚本作用域内加载。

# ============================================================ 进度显示
function Convert-StateLabel([string]$st, [double]$pct){
  switch($st){
    'waiting'     { return '等待' }
    'compressing' { return ('压缩中 {0}%' -f [int]$pct) }
    'compressed'  { return '已压缩' }
    'uploading'   { return '上传中' }
    'uploaded'    { return '已上传' }
    'deleting'    { return '删除本地包' }
    'done'        { return '√ 完成' }
    'failed'      { return '× 失败' }
    default       { return $st }
  }
}
function Read-ProgressFile {
  if(-not (Test-Path -LiteralPath $ProgressPath)){ return $null }
  for($t = 0; $t -lt 3; $t++){
    try { return ([IO.File]::ReadAllText($ProgressPath, $Utf8) | ConvertFrom-Json) } catch { Start-Sleep -Milliseconds 60 }
  }
  return $null
}
function Update-FromProgress($pg){
  $items = @($pg.items)
  $sum = 0.0; $cnt = 0
  $lv.BeginUpdate()
  try {
    foreach($it in $items){
      $cnt++
      $sum += [double]$it.percent
      $row = $script:RowMap[[string]$it.name]
      if($row){
        $sz = ('{0:N2}' -f ([double]$it.sizeBytes / 1GB))
        if($row.SubItems[1].Text -ne $sz){ $row.SubItems[1].Text = $sz }
        $label = Convert-StateLabel ([string]$it.state) ([double]$it.percent)
        $note = [string]$it.note
        $txt = $label
        if($note -and $note -ne '等待'){ $txt = $label + ' · ' + $note }
        if($row.SubItems[2].Text -ne $txt){ $row.SubItems[2].Text = $txt }
      }
    }
  } finally { $lv.EndUpdate() }
  if($cnt -gt 0){
    $v = [int][Math]::Round($sum / $cnt)
    if($v -lt 0){ $v = 0 }
    if($v -gt 100){ $v = 100 }
    Set-Progress $v
  }
  if($pg.message){
    $ms = [string]$pg.message
    if($lblStatus.Text -ne $ms){ $lblStatus.Text = $ms }
  }
  $spdTxt = '上传速度：--'; $spdOn = $false
  if($pg.PSObject.Properties.Name -contains 'speedBytesPerSec'){
    $sp = [double]$pg.speedBytesPerSec
    if($sp -gt 0){
      $spdOn = $true
      if($sp -ge 1MB){ $spdTxt = ('上传速度：{0:N2} MB/s' -f ($sp / 1MB)) }
      else { $spdTxt = ('上传速度：{0:N0} KB/s' -f ($sp / 1KB)) }
    }
  }
  if($lblSpeed.Text -ne $spdTxt){ $lblSpeed.Text = $spdTxt }
  $spdColor = '#9AA3B2'; if($spdOn){ $spdColor = '#7DD3FC' }
  if($lblSpeed.ForeColor -ne (C $spdColor)){ $lblSpeed.ForeColor = C $spdColor }
}
function Append-LogTail {
  try {
    if(-not (Test-Path -LiteralPath $EventsPath)){ return }
    $fs = [IO.File]::Open($EventsPath, 'Open', 'Read', 'ReadWrite')
    try {
      $len = $fs.Length
      if($len -gt $script:LogPos){
        [void]$fs.Seek($script:LogPos, 'Begin')
        $cntBytes = [int]($len - $script:LogPos)
        $buf = New-Object byte[] $cntBytes
        $readTotal = 0
        while($readTotal -lt $cntBytes){
          $n = $fs.Read($buf, $readTotal, $cntBytes - $readTotal)
          if($n -le 0){ break }
          $readTotal += $n
        }
        $script:LogPos = $len
        $txt = [Text.Encoding]::UTF8.GetString($buf, 0, $readTotal)
        $logBox.AppendText($txt)
        $logBox.SelectionStart = $logBox.TextLength
        $logBox.ScrollToCaret()
        try { $sbLog.Invalidate() } catch {}
      }
    } finally { $fs.Dispose() }
  } catch {}
}
