param([Parameter(Mandatory=$true)][string]$ConfigPath)
$ErrorActionPreference = 'Stop'

$ToolDir      = Split-Path -Parent $MyInvocation.MyCommand.Path
$StateDir     = Join-Path $ToolDir 'state'
$LogDir       = Join-Path $ToolDir 'logs'
$ManifestPath = Join-Path $StateDir 'manifest.json'
$ProgressPath = Join-Path $StateDir 'progress.json'
$EventsPath   = Join-Path $StateDir 'events.log'
$Utf8         = New-Object System.Text.UTF8Encoding($false)

foreach($d in @($StateDir, $LogDir)){ if(-not (Test-Path -LiteralPath $d)){ New-Item -ItemType Directory -Path $d -Force | Out-Null } }

$script:RunLog        = Join-Path $LogDir ('run-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
$script:RunState      = 'running'
$script:RunMessage    = '正在准备...'
$script:Items         = New-Object System.Collections.ArrayList
$script:LastSave      = [DateTime]::MinValue
$script:CookieFile    = Join-Path $StateDir 'baidu_cookie.txt'
$script:Cookie        = ''
$script:Ua            = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
$script:BdsToken      = ''
$script:BlockSize     = 4MB
$script:Manifest      = @{}
$script:UpDone        = 0.0
$script:UpTotal       = 1.0
$script:ArchBasePct   = 50.0
$script:ArchSpan      = 50.0
$script:FailLimitSec   = 600
$script:FailStreakStart = $null
$script:AutoStopped    = $false
$script:ReportPath     = ''
$script:SpeedEpoch     = Get-Date
$script:SpeedSamples   = New-Object System.Collections.ArrayList
$script:DisplaySpeed   = 0.0
[IO.File]::WriteAllText($script:RunLog, '', $Utf8)

function Write-Log {
  param([string]$Msg, [string]$Level = 'INFO')
  $line = ('[{0}] [{1}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Msg)
  try { [IO.File]::AppendAllText($script:RunLog, $line + "`r`n", $Utf8) } catch {}
  try { [IO.File]::AppendAllText($EventsPath, $line + "`r`n", $Utf8) } catch {}
}

function Q([string]$s){ return '"' + ($s.Replace('"', '\"')) + '"' }

function Save-Progress {
  $arr = @()
  foreach($it in $script:Items){
    $arr += @{ name = $it.name; sizeBytes = [long]$it.sizeBytes; state = [string]$it.state; percent = [math]::Round([double]$it.percent, 1); note = [string]$it.note }
  }
  $spd = 0.0
  try { $spd = [double](Get-UploadSpeedNow) } catch {}
  $obj = @{ state = $script:RunState; message = $script:RunMessage; updatedAt = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); items = $arr; pid = $PID; reportFile = [string]$script:ReportPath; speedBytesPerSec = $spd }
  try {
    $json = $obj | ConvertTo-Json -Depth 4 -Compress
    $tmp = $ProgressPath + '.tmp'
    [IO.File]::WriteAllText($tmp, $json, $Utf8)
    if(Test-Path -LiteralPath $ProgressPath){ [IO.File]::Delete($ProgressPath) }
    [IO.File]::Move($tmp, $ProgressPath)
  } catch {}
  $script:LastSave = Get-Date
}

function Save-ProgressThrottled {
  if(((Get-Date) - $script:LastSave).TotalMilliseconds -ge 500){ Save-Progress }
}

function Note-UploadFailure([string]$what){
  if($script:FailLimitSec -le 0){ return }
  if($null -eq $script:FailStreakStart){ $script:FailStreakStart = Get-Date }
  $sec = ((Get-Date) - $script:FailStreakStart).TotalSeconds
  if($sec -ge $script:FailLimitSec){
    $script:AutoStopped = $true
    throw ('连续上传失败已超过 ' + [math]::Round($script:FailLimitSec / 60.0, 1) + ' 分钟，已自动停止。最后错误：' + $what)
  }
}

function Write-FailureReport([string]$msg){
  $ts = Get-Date -Format 'yyyyMMdd-HHmmss'
  $rep = Join-Path $LogDir ('FAILED-' + $ts + '.txt')
  $lines = New-Object System.Collections.ArrayList
  [void]$lines.Add('PC游戏工具 · 失败/自动停止报告')
  [void]$lines.Add('==================================================')
  [void]$lines.Add('时间：' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
  [void]$lines.Add('状态：' + [string]$script:RunState)
  [void]$lines.Add('原因：' + $msg)
  try {
    [void]$lines.Add('模式：' + [string]$script:Config.mode + '；压缩等级：-mx=' + [string]$script:Config.level + '；单文件/分卷上限：' + [string]$script:Config.volumeMB + ' MB')
    [void]$lines.Add('源目录：' + [string]$script:Config.source)
    [void]$lines.Add('输出目录：' + [string]$script:Config.output)
    [void]$lines.Add('网盘目录：/' + ([string]$script:Config.remoteFolder).Trim('/'))
  } catch {}
  [void]$lines.Add('')
  [void]$lines.Add('===== 本次运行日志 =====')
  try { foreach($l in [IO.File]::ReadAllLines($script:RunLog, $Utf8)){ [void]$lines.Add($l) } } catch {}
  [void]$lines.Add('')
  [void]$lines.Add('===== 近期事件（events.log 末尾 120 行） =====')
  try {
    $ev = [IO.File]::ReadAllLines($EventsPath, $Utf8)
    $start = [Math]::Max(0, $ev.Count - 120)
    for($k = $start; $k -lt $ev.Count; $k++){ [void]$lines.Add($ev[$k]) }
  } catch {}
  [IO.File]::WriteAllText($rep, ($lines -join "`r`n"), $Utf8)
  return $rep
}

function Reset-UploadSpeed {
  $script:SpeedSamples = New-Object System.Collections.ArrayList
  $script:DisplaySpeed = 0.0
}

function Add-UploadSpeedSample([long]$bytes, [double]$secs){
  $nowT = ((Get-Date) - $script:SpeedEpoch).TotalSeconds
  if($secs -lt 0.05){ $secs = 0.05 }
  [void]$script:SpeedSamples.Add(@{ t = $nowT; b = [double]$bytes; d = [double]$secs })
  while($script:SpeedSamples.Count -gt 0 -and ($nowT - $script:SpeedSamples[0].t) -gt 25){ $script:SpeedSamples.RemoveAt(0) }
}

function Get-UploadSpeedNow {
  if($script:SpeedSamples.Count -eq 0){ return 0.0 }
  $nowT = ((Get-Date) - $script:SpeedEpoch).TotalSeconds
  $last = $script:SpeedSamples[$script:SpeedSamples.Count - 1]
  if(($nowT - $last.t) -gt 12){ return 0.0 }
  $totB = 0.0; $totD = 0.0
  foreach($s in $script:SpeedSamples){
    if(($nowT - $s.t) -gt 20){ continue }
    $totB += $s.b; $totD += $s.d
  }
  if($totD -lt 0.5){ $totD = 0.5 }
  return ($totB / $totD)
}

function Load-Manifest {
  $h = @{}
  if(Test-Path -LiteralPath $ManifestPath){
    try {
      $j = [IO.File]::ReadAllText($ManifestPath, $Utf8) | ConvertFrom-Json
      if($j.entries){ foreach($p in $j.entries.PSObject.Properties){ $h[$p.Name] = $p.Value } }
    } catch {}
  }
  foreach($k in @($h.Keys)){
    $e = $h[$k]
    $up = @(); if($e.uploadedParts){ $up = @($e.uploadedParts) }
    $up = @($up | ForEach-Object { [string]$_ })
    $e | Add-Member -NotePropertyName uploadedParts -NotePropertyValue $up -Force
    $ps = @(); if($e.parts){ $ps = @($e.parts) }
    $e | Add-Member -NotePropertyName parts -NotePropertyValue $ps -Force
  }
  return $h
}

function Save-Manifest {
  $entriesOut = @{}
  foreach($k in $script:Manifest.Keys){
    $e = $script:Manifest[$k]
    try { $e.updatedAt = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') } catch {}
    $entriesOut[$k] = $e
  }
  $json = @{ entries = $entriesOut } | ConvertTo-Json -Depth 8
  $tmp = $ManifestPath + '.tmp'
  [IO.File]::WriteAllText($tmp, $json, $Utf8)
  if(Test-Path -LiteralPath $ManifestPath){ [IO.File]::Delete($ManifestPath) }
  [IO.File]::Move($tmp, $ManifestPath)
}

function Get-SafeArchiveBase([string]$name){
  $invalid = [IO.Path]::GetInvalidFileNameChars()
  $sb = New-Object System.Text.StringBuilder
  foreach($ch in $name.ToCharArray()){
    if($invalid -contains $ch -or [int]$ch -lt 32){ [void]$sb.Append('_') } else { [void]$sb.Append($ch) }
  }
  $s = $sb.ToString().Trim().TrimEnd('.')
  while($Utf8.GetByteCount($s) -gt 150){ $s = $s.Substring(0, $s.Length - 1) }
  if(-not $s){ $s = 'game' }
  return $s
}
function Get-ShortHash([string]$s){
  $md5 = [Security.Cryptography.MD5]::Create()
  try { $h = $md5.ComputeHash($Utf8.GetBytes($s)) } finally { $md5.Dispose() }
  return ([BitConverter]::ToString($h) -replace '-', '').ToLowerInvariant().Substring(0, 6)
}

function Test-ArchiveExists($entry){
  $dir = [string]$entry.archiveDir
  $parts = @($entry.parts)
  if(-not $dir -or $parts.Count -eq 0){ return $false }
  foreach($p in $parts){
    $lp = Join-Path $dir ([string]$p.file)
    if(-not (Test-Path -LiteralPath $lp)){ return $false }
  }
  return $true
}

# ------------------------------------------------------------------ 7zr 压缩
function Invoke-7zrCompress($entry, $item, [string]$srcRoot, [string]$volArg){
  $outDir = [string]$entry.archiveDir
  $prefix = [string]$entry.archiveBase + '.7z'
  $archivePath = Join-Path $outDir ($prefix)
  $folderArg = [string]$entry.folder
  if($folderArg.StartsWith('-')){ $folderArg = '.\' + $folderArg }
  $level = [int]$script:Config.level
  $argStr = 'a ' + (Q $archivePath) + ' ' + (Q $folderArg) + ' -t7z -mx=' + $level + ' -mhe=on ' + (Q ('-p' + $script:Password)) + $volArg + ' -bsp1 -y'
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = Join-Path $ToolDir '7zr.exe'
  $psi.Arguments = $argStr
  $psi.WorkingDirectory = $srcRoot
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $p = [System.Diagnostics.Process]::Start($psi)
  $buf = New-Object byte[] 4096
  $ebuf = New-Object byte[] 4096
  $outTask = $p.StandardOutput.BaseStream.ReadAsync($buf, 0, $buf.Length)
  $errTask = $p.StandardError.BaseStream.ReadAsync($ebuf, 0, $ebuf.Length)
  $outAcc = ''
  $errAcc = ''
  $lastPct = 0
  $progStep = 0
  while(-not $p.HasExited){
    $got = $false
    try {
      if($outTask.IsCompleted){
        $n = $outTask.Result
        if($n -gt 0){
          $outAcc += [Text.Encoding]::ASCII.GetString($buf, 0, $n)
          $outTask = $p.StandardOutput.BaseStream.ReadAsync($buf, 0, $buf.Length)
          $got = $true
        }
      }
    } catch {}
    try {
      if($errTask.IsCompleted){
        $n = $errTask.Result
        if($n -gt 0){
          $errAcc += [Text.Encoding]::UTF8.GetString($ebuf, 0, $n)
          $errTask = $p.StandardError.BaseStream.ReadAsync($ebuf, 0, $ebuf.Length)
          $got = $true
        }
      }
    } catch {}
    if($outAcc.Length -gt 4000){ $outAcc = $outAcc.Substring($outAcc.Length - 2000) }
    if($progStep -le 0){
      $ms = [regex]::Matches($outAcc, '(\d{1,3})%')
      if($ms.Count -gt 0){
        $v = [int]$ms[$ms.Count - 1].Groups[1].Value
        if($v -gt $lastPct){ $lastPct = $v }
        if([string]$script:Config.mode -eq 'compress'){ $item.percent = $lastPct } else { $item.percent = $lastPct * 0.5 }
        $item.note = ('压缩中 {0}%' -f $lastPct)
        $script:RunMessage = ('({0}/{1}) 正在压缩：{2}（{3}%）' -f ($i + 1), $n, $item.name, $lastPct)
        Save-ProgressThrottled
      }
      $progStep = 6
    }
    $progStep--
    if(-not $got){ Start-Sleep -Milliseconds 250 } else { Start-Sleep -Milliseconds 30 }
  }
  # 回收剩余输出
  $deadline = (Get-Date).AddSeconds(5)
  $outDone = $false; $errDone = $false
  while((Get-Date) -lt $deadline -and (-not ($outDone -and $errDone))){
    $moved = $false
    try {
      if(-not $outDone -and $outTask.IsCompleted){
        $n = $outTask.Result
        if($n -gt 0){
          $outAcc += [Text.Encoding]::ASCII.GetString($buf, 0, $n)
          $outTask = $p.StandardOutput.BaseStream.ReadAsync($buf, 0, $buf.Length)
          $moved = $true
        } else { $outDone = $true }
      }
    } catch { $outDone = $true }
    try {
      if(-not $errDone -and $errTask.IsCompleted){
        $n = $errTask.Result
        if($n -gt 0){
          $errAcc += [Text.Encoding]::UTF8.GetString($ebuf, 0, $n)
          $errTask = $p.StandardError.BaseStream.ReadAsync($ebuf, 0, $ebuf.Length)
          $moved = $true
        } else { $errDone = $true }
      }
    } catch { $errDone = $true }
    if(-not $moved){ Start-Sleep -Milliseconds 30 }
  }
  $p.WaitForExit()
  $code = $p.ExitCode
  $errTxt = $errAcc
  if($code -ne 0 -and $code -ne 1){
    throw ('7zr 压缩失败（exit=' + $code + '）：' + $errTxt.Trim())
  }
  if($code -eq 1){ Write-Log ('7zr 警告（exit=1）：' + $errTxt.Trim()) 'WARN' }
  $files = @(Get-ChildItem -LiteralPath $outDir -File | Where-Object { $_.Name.StartsWith($prefix) } | Sort-Object Name)
  if($files.Count -eq 0){ throw '7zr 未生成任何压缩包文件' }
  return $files
}

function Compress-Game($entry, $item, [string]$srcRoot){
  $outDir = [string]$entry.archiveDir
  if(-not (Test-Path -LiteralPath $outDir)){ New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
  $prefix = [string]$entry.archiveBase + '.7z'
  foreach($f in @(Get-ChildItem -LiteralPath $outDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name.StartsWith($prefix) })){
    Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
  }
  $limitMB = [int]$script:Config.volumeMB
  $rawBytes = [long]$item.sizeBytes
  if($rawBytes -le 0){
    try {
      $s = (@(Get-ChildItem -LiteralPath (Join-Path $srcRoot ([string]$entry.folder)) -File -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum)
      if($s){ $rawBytes = [long]$s }
    } catch {}
  }
  $limitBytes = 0.0
  if($limitMB -gt 0){ $limitBytes = [double]$limitMB * 1MB }
  $split = $false
  $files = @()
  if($limitMB -gt 0 -and $rawBytes -gt $limitBytes){
    # 文件夹原始大小已超过单文件上限：直接分卷压缩，保证每个分卷都能正常上传
    Write-Log ('文件夹大小 {0:N1} MB 超过单文件上限 {1} MB，直接分卷压缩：{2}' -f ($rawBytes / 1MB), $limitMB, $entry.archiveBase)
    $item.note = '压缩中（分卷）'
    Save-Progress
    $files = @(Invoke-7zrCompress $entry $item $srcRoot (' -v' + $limitMB + 'm'))
    $split = $true
  } else {
    # 文件夹原始大小不超过上限：先按普通单文件压缩
    if($limitMB -gt 0){ Write-Log ('文件夹大小 {0:N1} MB 未超过单文件上限 {1} MB，按单文件压缩：{2}' -f ($rawBytes / 1MB), $limitMB, $entry.archiveBase) }
    $files = @(Invoke-7zrCompress $entry $item $srcRoot '')
  }
  if(-not $split -and $limitMB -gt 0){
    # 兜底：若压缩结果仍超过上限（极少见），重新用分卷压缩
    $sum = 0.0; foreach($f in $files){ $sum += [double]$f.Length }
    if($sum -gt $limitBytes){
      Write-Log ('压缩包 {0:N1} MB 超过单文件上限 {1} MB，自动改用分卷压缩：{2}' -f ($sum / 1MB), $limitMB, $entry.archiveBase)
      foreach($f in $files){ Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue }
      $item.percent = 0
      $item.note = '压缩中（分卷）'
      Save-Progress
      $files = @(Invoke-7zrCompress $entry $item $srcRoot (' -v' + $limitMB + 'm'))
      $split = $true
    }
  }
  $parts = @()
  foreach($f in $files){ $parts += @{ file = $f.Name; size = [long]$f.Length } }
  $entry.parts = $parts
  $entry.state = 'compressed'
  Save-Manifest
  $mb = (@($parts | ForEach-Object { $_.size }) | Measure-Object -Sum).Sum / 1MB
  if($split){ Write-Log ('压缩完成：{0}，分卷 {1} 个，合计 {2:N1} MB' -f $entry.archiveBase, $parts.Count, $mb) }
  else { Write-Log ('压缩完成：{0}，单文件 {1:N1} MB' -f $entry.archiveBase, $mb) }
}

# ------------------------------------------------------------------ 进程/网络
function Invoke-Exe([string]$Exe, [string]$ArgString, [int]$TimeoutSec = 180){
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $Exe
  $psi.Arguments = $ArgString
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $p = [System.Diagnostics.Process]::Start($psi)
  $outTask = $p.StandardOutput.ReadToEndAsync()
  $errTask = $p.StandardError.ReadToEndAsync()
  if(-not $p.WaitForExit($TimeoutSec * 1000)){
    try { $p.Kill() } catch {}
    return @{ exit = -99; out = ''; err = ('timeout after ' + $TimeoutSec + 's') }
  }
  $outTxt = ''
  try { $outTxt = $outTask.Result } catch {}
  $errTxt = ''
  try { $errTxt = $errTask.Result } catch {}
  $ex = 0
  try { $ex = $p.ExitCode } catch { $ex = -98 }
  return @{ exit = $ex; out = $outTxt; err = $errTxt }
}

function Invoke-BaiduGet([string]$Url, [int]$Timeout = 60){
  $a = '-sS --max-time ' + $Timeout + ' -H ' + (Q ('Cookie: ' + $script:Cookie)) + ' -A ' + (Q $script:Ua) + ' -H ' + (Q 'Referer: https://pan.baidu.com/disk/main') + ' -H ' + (Q 'Origin: https://pan.baidu.com') + ' ' + (Q $Url)
  $r = Invoke-Exe 'curl.exe' $a ($Timeout + 10)
  if($r.exit -ne 0){ throw ('百度接口请求失败(curl exit=' + $r.exit + ')：' + $r.err.Trim()) }
  try { return ($r.out | ConvertFrom-Json) } catch { throw ('百度返回非 JSON：' + $r.out.Substring(0, [Math]::Min(200, $r.out.Length))) }
}

function Encode-Form([string]$v){
  if($v.Length -gt 2000){
    return $v.Replace('%', '%25').Replace('"', '%22').Replace('[', '%5B').Replace(']', '%5D').Replace(',', '%2C').Replace(' ', '%20')
  }
  return [uri]::EscapeDataString($v)
}

function Invoke-BaiduPost([string]$Url, $Fields, [int]$Timeout = 300){
  $sb = New-Object System.Text.StringBuilder
  foreach($k in $Fields.Keys){
    if($sb.Length -gt 0){ [void]$sb.Append('&') }
    [void]$sb.Append([uri]::EscapeDataString([string]$k))
    [void]$sb.Append('=')
    [void]$sb.Append((Encode-Form ([string]$Fields[$k])))
  }
  $bf = Join-Path $StateDir 'post_body.txt'
  [IO.File]::WriteAllText($bf, $sb.ToString(), $Utf8)
  $a = '-sS --max-time ' + $Timeout + ' -H ' + (Q ('Cookie: ' + $script:Cookie)) + ' -A ' + (Q $script:Ua) + ' -H ' + (Q 'Referer: https://pan.baidu.com/disk/main') + ' -H ' + (Q 'Origin: https://pan.baidu.com') + ' -X POST -H ' + (Q 'Content-Type: application/x-www-form-urlencoded') + ' --data-binary ' + (Q ('@' + $bf)) + ' ' + (Q $Url)
  $r = Invoke-Exe 'curl.exe' $a ($Timeout + 10)
  if($r.exit -ne 0){ throw ('百度接口请求失败(curl exit=' + $r.exit + ')：' + $r.err.Trim()) }
  try { return ($r.out | ConvertFrom-Json) } catch { throw ('百度返回非 JSON：' + $r.out.Substring(0, [Math]::Min(200, $r.out.Length))) }
}

# ------------------------------------------------------------------ 百度登录态
function Get-BaiduCredential {
  $base = Join-Path $env:APPDATA 'com.asterlink'
  $files = @()
  if(Test-Path -LiteralPath $base){
    $files = @(Get-ChildItem -LiteralPath $base -Recurse -Filter 'state-v2.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
  }
  if($files.Count -eq 0){ throw '未找到 AsterLink 状态文件（%APPDATA%\com.asterlink\...\state-v2.json）' }
  $f = $files[0].FullName
  $j = [IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json
  $baidu = $j.data.cloudAccounts.Baidu
  if($null -eq $baidu){ throw 'AsterLink 中没有百度网盘账号，请先在 AsterLink 登录百度网盘' }
  $id = $null
  $act = [string]$j.data.activeCloudAccounts.Baidu
  if($act -and ($baidu.PSObject.Properties.Name -contains $act)){ $id = $act }
  if(-not $id){ foreach($p in $baidu.PSObject.Properties){ $id = $p.Name; break } }
  $acc = $baidu.$id
  $cookie = [string]$acc.credential.fields.primary
  $nick = [string]$acc.credential.fields.nickname
  if(-not $cookie){ throw '百度账号 Cookie 为空，请在 AsterLink 重新登录百度网盘' }
  return @{ cookie = $cookie; nickname = $nick; file = $f }
}

function Initialize-BaiduSession {
  $info = Get-BaiduCredential
  $script:Cookie = $info.cookie
  [IO.File]::WriteAllText($script:CookieFile, $info.cookie, $Utf8)
  $m = [regex]::Match($info.cookie, '(?:^|;\s*)csrfToken=([^;]+)')
  if($m.Success){ $script:BdsToken = $m.Groups[1].Value.Trim() } else { $script:BdsToken = '' }
  return $info
}

function Test-BaiduLogin {
  $url = 'https://pan.baidu.com/api/quota?checkexpire=1&checkfree=1&channel=chunlei&web=1&app_id=250528&clienttype=0&bdstoken=' + $script:BdsToken
  $r = Invoke-BaiduGet $url 60
  if($r.errno -ne 0){ return @{ ok = $false; errno = [int]$r.errno } }
  $total = 0.0; $used = 0.0; $free = 0.0
  $names = $r.PSObject.Properties.Name
  if($names -contains 'total' -and $r.total){ $total = [double]$r.total }
  if($names -contains 'used' -and $r.used){ $used = [double]$r.used }
  # 百度 quota 接口的 free 字段实测等于 total（不是剩余空间），剩余空间必须用 total-used 计算
  $free = $total - $used
  if($free -lt 0){ $free = 0 }
  return @{ ok = $true; total = $total; used = $used; free = $free }
}

function Get-BaiduDirItems([string]$dir){
  $all = New-Object System.Collections.ArrayList
  $page = 1
  while($page -le 50){
    $u = 'https://pan.baidu.com/api/list?dir=' + [uri]::EscapeDataString($dir) + '&order=name&desc=0&showempty=0&web=1&page=' + $page + '&num=100&channel=chunlei&app_id=250528&clienttype=0&bdstoken=' + $script:BdsToken
    $j = Invoke-BaiduGet $u 60
    if($j.errno -ne 0){ throw ('列网盘目录失败 errno=' + $j.errno) }
    $names = $j.PSObject.Properties.Name
    if(($names -contains 'list') -and $j.list){
      $cur = @($j.list)
      foreach($x in $cur){ [void]$all.Add($x) }
      if($cur.Count -lt 100){ break }
    } else { break }
    $page++
  }
  return @($all.ToArray())
}

function Ensure-RemoteFolder([string]$folder){
  $items = @(Get-BaiduDirItems '/')
  foreach($x in $items){
    if(([int]$x.isdir -eq 1) -and ([string]$x.server_filename -eq $folder)){
      Write-Log ('网盘目录已存在：/' + $folder)
      return ('/' + $folder)
    }
  }
  $f = New-Object System.Collections.Specialized.OrderedDictionary
  $f['path'] = '/' + $folder
  $f['isdir'] = '1'
  $f['rtype'] = '1'
  $u = 'https://pan.baidu.com/api/create?a=commit&channel=chunlei&web=1&app_id=250528&clienttype=0&bdstoken=' + $script:BdsToken
  $r = Invoke-BaiduPost $u $f 60
  if($r.errno -ne 0){
    # 可能已存在（并发），再查一次
    $items2 = @(Get-BaiduDirItems '/')
    foreach($x in $items2){
      if(([int]$x.isdir -eq 1) -and ([string]$x.server_filename -eq $folder)){ return ('/' + $folder) }
    }
    throw ('创建网盘目录失败 errno=' + $r.errno + ' ' + $r.errmsg + '（请确认账号有根目录写入权限）')
  }
  Write-Log ('已在百度网盘根目录创建文件夹：' + $folder)
  return ('/' + $folder)
}

function Remove-BaiduFile([string]$remotePath){
  $f = New-Object System.Collections.Specialized.OrderedDictionary
  $f['filelist'] = '["' + $remotePath + '"]'
  $f['async'] = '0'
  $u = 'https://pan.baidu.com/api/filemanager?opera=delete&channel=chunlei&web=1&app_id=250528&clienttype=0&bdstoken=' + $script:BdsToken
  try {
    $r = Invoke-BaiduPost $u $f 60
    if($r.errno -ne 0){ Write-Log ('删除网盘旧文件失败 errno=' + $r.errno + '（继续）') 'WARN' }
  } catch { Write-Log ('删除网盘旧文件异常：' + $_.Exception.Message) 'WARN' }
}

function Move-BaiduFile([string]$srcPath, [string]$destDir){
  $f = New-Object System.Collections.Specialized.OrderedDictionary
  $f['filelist'] = '["' + $srcPath + '"]'
  $f['dest_dir'] = $destDir
  $f['async'] = '0'
  $u = 'https://pan.baidu.com/api/filemanager?opera=move&channel=chunlei&web=1&app_id=250528&clienttype=0&bdstoken=' + $script:BdsToken
  $r = Invoke-BaiduPost $u $f 60
  if($r.errno -ne 0){ throw ('移动网盘文件失败 errno=' + $r.errno + ' ' + $r.errmsg) }
  return $true
}

# ------------------------------------------------------------------ 上传
function Get-Md5Hex([byte[]]$buffer, [int]$offset, [int]$count){
  $md5 = [Security.Cryptography.MD5]::Create()
  try { $h = $md5.ComputeHash($buffer, $offset, $count) } finally { $md5.Dispose() }
  return ([BitConverter]::ToString($h) -replace '-', '').ToLowerInvariant()
}

function Get-BlockList([string]$path, [long]$size){
  $list = New-Object System.Collections.ArrayList
  $buf = New-Object byte[] $script:BlockSize
  $fs = [IO.File]::OpenRead($path)
  try {
    while($true){
      $read = $fs.Read($buf, 0, $script:BlockSize)
      if($read -le 0){ break }
      [void]$list.Add((Get-Md5Hex $buf 0 $read))
      if($fs.Position -ge $size){ break }
    }
  } finally { $fs.Dispose() }
  return @($list.ToArray())
}

function Send-BaiduSlice([string]$localPath, [long]$offset, [int]$count, [string]$chunkPath, [string]$remotePath, [string]$uploadid, [int]$seq){
  if($env:PCGAME_TEST_FORCE_CHUNK_FAIL -eq '1'){ return @{ exit = 0; err = ''; body = ''; http = 500; secs = 0.0 } }
  $buf = New-Object byte[] $count
  $fs = [IO.File]::OpenRead($localPath)
  $totalRead = 0
  try {
    [void]$fs.Seek($offset, 'Begin')
    while($totalRead -lt $count){
      $n = $fs.Read($buf, $totalRead, $count - $totalRead)
      if($n -le 0){ break }
      $totalRead += $n
    }
  } finally { $fs.Dispose() }
  if($totalRead -lt $count){ throw '读取分片失败（文件可能被改动）' }
  [IO.File]::WriteAllBytes($chunkPath, $buf)
  $u = 'https://d.pcs.baidu.com/rest/2.0/pcs/superfile2?method=upload&app_id=250528&channel=chunlei&web=1&clienttype=0&bdstoken=' + $script:BdsToken + '&path=' + [uri]::EscapeDataString($remotePath) + '&uploadid=' + [uri]::EscapeDataString($uploadid) + '&partseq=' + $seq
  $a = '-sS --connect-timeout 30 --max-time 300 -H ' + (Q ('Cookie: ' + $script:Cookie)) + ' -A ' + (Q $script:Ua) + ' -H ' + (Q 'Referer: https://pan.baidu.com/disk/main') + ' -H ' + (Q 'Origin: https://pan.baidu.com') + ' -H ' + (Q 'Expect:') + ' -X POST -F ' + (Q ('file=@' + $chunkPath + ';filename=chunk.bin')) + ' -w ' + (Q "`n__HTTP:%{http_code} __T:%{time_total}") + ' ' + (Q $u)
  $r = Invoke-Exe 'curl.exe' $a 310
  $body = [string]$r.out
  $http = 0; $secs = 0.0
  if($body){
    $m = [regex]::Match($body, '(?s)__HTTP:(\d+)\s+__T:([\d\.]+)\s*$')
    if($m.Success){
      $http = [int]$m.Groups[1].Value
      $secs = [double]$m.Groups[2].Value
      $body = $body.Substring(0, $m.Index).Trim()
    }
  }
  return @{ exit = $r.exit; err = [string]$r.err; body = $body; http = $http; secs = $secs }
}

function Open-BaiduUploadSession([string]$remotePath, [long]$size, [string]$blJson, [int]$blockCount, [string]$fname){
  for($try = 1; $try -le 4; $try++){
    $preErr = ''
    try {
      $f = New-Object System.Collections.Specialized.OrderedDictionary
      $f['path'] = $remotePath
      $f['size'] = [string]$size
      $f['isdir'] = '0'
      $f['autoinit'] = '1'
      $f['block_list'] = $blJson
      $u = 'https://pan.baidu.com/api/precreate?channel=chunlei&web=1&app_id=250528&clienttype=0&bdstoken=' + $script:BdsToken
      $r = Invoke-BaiduPost $u $f 120
      if($r.errno -eq 0){
        $upid = [string]$r.uploadid
        $names = $r.PSObject.Properties.Name
        if(($names -contains 'block_list') -and $null -ne $r.block_list){
          $need = @($r.block_list | ForEach-Object { [int]$_ })
        } else {
          $need = @(); for($i = 0; $i -lt $blockCount; $i++){ $need += $i }
        }
        return @{ upid = $upid; need = $need }
      }
      $preErr = ('errno=' + [string]$r.errno + ' ' + [string]$r.errmsg)
      Write-Log ('precreate 失败（第 {0}/4 次）{1}（{2}）' -f $try, $preErr, $fname) 'WARN'
    } catch {
      $preErr = $_.Exception.Message
      Write-Log ('precreate 异常（第 {0}/4 次）：{1}（{2}）' -f $try, $preErr, $fname) 'WARN'
    }
    Note-UploadFailure ('precreate：' + $preErr)
    Start-Sleep -Seconds (3 * $try + (Get-Random -Minimum 0 -Maximum 3))
  }
  throw ('precreate 失败，未获得 uploadid：' + $fname)
}

function Complete-BaiduUpload([string]$remotePath, [long]$size, [string]$uploadid, [string]$blJson, [string]$fname){
  for($try = 1; $try -le 4; $try++){
    $comErr = ''
    try {
      $f = New-Object System.Collections.Specialized.OrderedDictionary
      $f['path'] = $remotePath
      $f['size'] = [string]$size
      $f['isdir'] = '0'
      $f['uploadid'] = $uploadid
      $f['block_list'] = $blJson
      $f['rtype'] = '3'
      $u = 'https://pan.baidu.com/api/create?channel=chunlei&web=1&app_id=250528&clienttype=0&bdstoken=' + $script:BdsToken
      $r = Invoke-BaiduPost $u $f 120
      if($r.errno -eq 0){
        $rfs = ''
        if($r.PSObject.Properties.Name -contains 'fs_id'){ $rfs = [string]$r.fs_id }
        $rsize = $size
        if(($r.PSObject.Properties.Name -contains 'size') -and ($null -ne $r.size)){ $rsize = [long]$r.size }
        if($rsize -ne $size){ throw ('create 返回大小不一致：本地 {0}，网盘 {1}' -f $size, $rsize) }
        Write-Log ('  已在网盘创建文件：{0}（fs_id={1}，{2:N1} MB）' -f $fname, $rfs, ($size / 1MB))
        $script:FailStreakStart = $null
        return
      }
      $comErr = ('errno=' + [string]$r.errno + ' ' + [string]$r.errmsg)
      Write-Log ('create 失败（第 {0}/4 次）{1}（{2}）' -f $try, $comErr, $fname) 'WARN'
    } catch {
      $comErr = $_.Exception.Message
      Write-Log ('create 异常（第 {0}/4 次）：{1}（{2}）' -f $try, $comErr, $fname) 'WARN'
    }
    Note-UploadFailure ('create：' + $comErr)
    Start-Sleep -Seconds (3 * $try + (Get-Random -Minimum 0 -Maximum 3))
  }
  throw ('create 失败：' + $fname)
}

function Upload-BaiduPart([string]$localPath, [string]$remotePath, [long]$size, [string]$fname, $item){
  $list = @(Get-BlockList $localPath $size)
  $blJson = '[' + ((($list | ForEach-Object { '"' + $_ + '"' }) -join ',')) + ']'
  Write-Log ('  MD5 分片清单：{0} 块（{1}）' -f $list.Count, $fname)
  $chunkPath = Join-Path $StateDir 'chunk.bin'
  $baseDone = [double]$script:UpDone
  $prevBytes = 0.0
  $roundOk = $false
  for($round = 1; $round -le 4 -and -not $roundOk; $round++){
    if($round -gt 1){ Write-Log ('  {0}：重新建立上传会话续传（第 {1}/4 轮）' -f $fname, $round) 'WARN' }
    $sess = Open-BaiduUploadSession $remotePath $size $blJson $list.Count $fname
    $upid = [string]$sess.upid
    $need = @($sess.need)
    $totalNeed = $need.Count
    if($totalNeed -eq 0){
      try { Complete-BaiduUpload $remotePath $size $upid $blJson $fname; $roundOk = $true; break }
      catch { Write-Log ('  ' + $_.Exception.Message) 'WARN'; continue }
    }
    $doneInRound = 0; $bytesInRound = 0.0
    $roundOk = $true
    foreach($seq in $need){
      $off = [long]$seq * [long]$script:BlockSize
      $cnt = [int][Math]::Min([long]$script:BlockSize, ($size - $off))
      $ok = $false; $lastErr = ''
      for($try = 1; $try -le 5 -and -not $ok; $try++){
        try {
          $sr = Send-BaiduSlice $localPath $off $cnt $chunkPath $remotePath $upid $seq
          $out = [string]$sr.body
          $http = [int]$sr.http
          if($sr.exit -ne 0){
            $lastErr = ('curl exit={0} http={1} {2}' -f $sr.exit, $http, ([string]$sr.err).Trim())
          } elseif($http -ne 0 -and $http -ne 200){
            $lastErr = ('HTTP {0} 响应：{1}' -f $http, $out.Substring(0, [Math]::Min(120, $out.Length)))
          } elseif(-not $out.Trim()){
            $lastErr = ('响应为空（HTTP {0}，耗时 {1:N1}s）' -f $http, $sr.secs)
          } else {
            $resp = $null
            try { $resp = $out | ConvertFrom-Json } catch { $lastErr = '返回非 JSON：' + $out.Substring(0, [Math]::Min(160, $out.Length)) }
            if($resp -and $resp.md5 -and (([string]$resp.md5).ToLowerInvariant() -eq $list[$seq])){
              $ok = $true
            } elseif($resp -and ($resp.error_code -or $resp.errno)){
              $code = $resp.error_code; if($null -eq $code -or [string]$code -eq ''){ $code = $resp.errno }
              $lastErr = 'errno=' + $code + ' ' + $resp.error_msg
            } elseif($resp -and $resp.md5){
              $lastErr = 'md5 不匹配（服务端 ' + [string]$resp.md5 + '，本地 ' + $list[$seq] + '）'
            } else {
              $lastErr = '响应异常：' + $out.Substring(0, [Math]::Min(160, $out.Length))
            }
          }
        } catch { $lastErr = $_.Exception.Message }
        if(-not $ok){
          Note-UploadFailure ('分片 ' + $seq + '：' + $lastErr)
          if($try -lt 5){
            $wait = @(3, 8, 20, 40)[$try - 1] + (Get-Random -Minimum 0 -Maximum 4)
            Write-Log ('  分片 {0} 第 {1}/5 次上传失败：{2}，{3}s 后重试' -f $seq, $try, $lastErr, $wait) 'WARN'
            Start-Sleep -Seconds $wait
          }
        }
      }
      if(-not $ok){
        Write-Log ('  分片 {0} 连续 5 次失败：{1}，重新建立会话续传' -f $seq, $lastErr) 'WARN'
        $roundOk = $false
        $prevBytes += $bytesInRound
        break
      }
      $script:FailStreakStart = $null
      try { Add-UploadSpeedSample $cnt ([double]$sr.secs) } catch {}
      $doneInRound++; $bytesInRound += $cnt
      $script:UpDone = $baseDone + $prevBytes + $bytesInRound
      if($script:UpTotal -gt 0){
        $pct = [double]($script:ArchBasePct + $script:ArchSpan * $script:UpDone / $script:UpTotal)
        if($pct -gt 99.5){ $pct = 99.5 }
        $item.percent = $pct
      }
      $pctPart = 0
      if($totalNeed -gt 0){ $pctPart = [int][Math]::Round(($doneInRound * 100.0) / $totalNeed) }
      $item.note = ('{0} · 分片 {1}/{2}（{3}%）' -f [string]$script:PartNoText, $doneInRound, $totalNeed, $pctPart)
      Save-ProgressThrottled
    }
    if($roundOk){ Complete-BaiduUpload $remotePath $size $upid $blJson $fname }
  }
  if(-not $roundOk){ throw ('分片上传失败（已重试 4 轮仍失败）：' + $fname) }
}

function Send-BaiduArchive($entry, $item, [string]$remoteDir){
  $dirItems = @(Get-BaiduDirItems $remoteDir)
  $parts = @($entry.parts)
  $totalBytes = 0.0
  foreach($p in $parts){ $totalBytes += [double]$p.size }
  if($totalBytes -le 0){ $totalBytes = 1.0 }
  $script:UpTotal = $totalBytes
  $uploaded = @(); if($entry.uploadedParts){ $uploaded = @($entry.uploadedParts | ForEach-Object { [string]$_ }) }
  $doneBytes = 0.0
  $partNo = 0
  foreach($p in $parts){
    $partNo++
    $fname = [string]$p.file
    $psize = [long]$p.size
    $script:PartNoText = ('分卷 {0}/{1}' -f $partNo, $parts.Count)
    if($uploaded -contains $fname){ $doneBytes += $psize; continue }
    $lp = Join-Path ([string]$entry.archiveDir) $fname
    if(-not (Test-Path -LiteralPath $lp)){ throw ('压缩包分卷丢失：' + $lp) }
    $inList = $null
    foreach($x in $dirItems){
      if(([string]$x.server_filename -eq $fname) -and ([int]$x.isdir -eq 0)){ $inList = $x; break }
    }
    if($inList -and ([long]$inList.size -eq $psize)){
      Write-Log ('网盘已存在同大小文件，跳过：' + $fname)
      $uploaded += $fname
      $entry.uploadedParts = $uploaded
      Save-Manifest
      $doneBytes += $psize
      continue
    }
    if($inList){
      Write-Log ('网盘存在不同大小同名文件，先删除：' + $fname) 'WARN'
      Remove-BaiduFile ($remoteDir + '/' + $fname)
    }
    Write-Log ('上传 {0}：{1}（{2:N1} MB）' -f $script:PartNoText, $fname, ($psize / 1MB))
    $script:UpDone = $doneBytes
    $script:FailStreakStart = $null
    Reset-UploadSpeed
    $remotePath = $remoteDir + '/' + $fname
    try {
      Upload-BaiduPart $lp $remotePath $psize $fname $item
    } catch {
      $ckErr = $_.Exception.Message
      if($script:AutoStopped){ throw }
      $useGui = $true
      if($script:Config.PSObject.Properties.Name -contains 'guiFallback'){ $useGui = [bool]$script:Config.guiFallback }
      if(-not $useGui){ throw }
      Write-Log ('CK 直传失败：' + $ckErr) 'WARN'
      Write-Log '改用 AsterLink 界面保底上传（GUI 自动化）...'
      $script:FailStreakStart = $null
      Reset-UploadSpeed
      Invoke-GuiFallbackUpload $lp $remoteDir $fname $psize $item
    }
    # 校验
    $vlist = @(Get-BaiduDirItems $remoteDir)
    $found = $false
    foreach($x in $vlist){
      if(([string]$x.server_filename -eq $fname) -and ([int]$x.isdir -eq 0) -and ([long]$x.size -eq $psize)){ $found = $true; break }
    }
    if(-not $found){ throw ('上传后校验失败（网盘未找到同大小文件）：' + $fname) }
    Write-Log ('  校验通过：' + $fname)
    $uploaded += $fname
    $entry.uploadedParts = $uploaded
    Save-Manifest
    $doneBytes += $psize
    $script:UpDone = $doneBytes
    if($script:UpTotal -gt 0){ $item.percent = [double]($script:ArchBasePct + $script:ArchSpan * $script:UpDone / $script:UpTotal) }
    Save-ProgressThrottled
  }
}

function Invoke-GuiFallbackUpload([string]$localPath, [string]$remoteDir, [string]$fname, [long]$size, $item){
  $guiScript = Join-Path $ToolDir 'GuiUpload.ps1'
  if(-not (Test-Path -LiteralPath $guiScript)){ throw '缺少 GuiUpload.ps1，无法使用界面保底上传' }
  $folderName = ([string]$script:Config.remoteFolder).Trim().Trim('/')
  $asterExe = 'C:\APP\AsterLink\asterlink.exe'
  if($script:Config.PSObject.Properties.Name -contains 'asterExe' -and $script:Config.asterExe){ $asterExe = [string]$script:Config.asterExe }
  $argStr = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ' + (Q $guiScript) + ' -LocalPath ' + (Q $localPath) + ' -FolderName ' + (Q $folderName) + ' -RunLog ' + (Q $script:RunLog) + ' -AsterExe ' + (Q $asterExe)
  $item.note = '界面保底：正在提交到 AsterLink'
  Save-ProgressThrottled
  $r = Invoke-Exe 'powershell.exe' $argStr 180
  if($r.exit -ne 0){
    $detail = ([string]$r.out + ' ' + [string]$r.err).Trim()
    throw ('界面保底上传提交失败（exit=' + $r.exit + '）：' + $detail.Substring(0, [Math]::Min(300, $detail.Length)))
  }
  Write-Log '已提交给 AsterLink 界面，等待网盘出现文件（不重新下载，只查列表）...'
  $maxWaitSec = [int]([Math]::Max(600, ($size / 0.5MB) + 600))
  $deadline = (Get-Date).AddSeconds($maxWaitSec)
  $sleepSec = 8
  $movedChecked = $false
  $item.note = '界面保底：AsterLink 正在上传，等待完成'
  while((Get-Date) -lt $deadline){
    Start-Sleep -Seconds $sleepSec
    if($sleepSec -lt 30){ $sleepSec += 4 }
    $items = @()
    try { $items = @(Get-BaiduDirItems $remoteDir) } catch { continue }
    $hit = $false
    foreach($x in $items){
      if(([string]$x.server_filename -eq $fname) -and ([int]$x.isdir -eq 0) -and ([long]$x.size -eq $size)){ $hit = $true; break }
    }
    if($hit){ Write-Log ('  网盘已出现同名同大小文件（界面保底上传完成）：' + $fname); return }
    if(-not $movedChecked){
      try {
        $rootItems = @(Get-BaiduDirItems '/')
        foreach($x in $rootItems){
          if(([string]$x.server_filename -eq $fname) -and ([int]$x.isdir -eq 0) -and ([long]$x.size -eq $size)){
            Write-Log ('  在网盘根目录发现误传文件，移动到目标目录：' + $fname) 'WARN'
            $null = Move-BaiduFile ('/' + $fname) $remoteDir
            $movedChecked = $true
            break
          }
        }
      } catch { Write-Log ('  误传文件移动检查异常：' + $_.Exception.Message) 'WARN' }
    }
    Save-ProgressThrottled
  }
  throw ('界面保底上传等待超时（{0:N0} 分钟）：{1}' -f ($maxWaitSec / 60), $fname)
}

# ================================================================== 主流程
$exitCode = 0
try {
  if(-not (Test-Path -LiteralPath $ConfigPath)){ throw ('配置文件不存在：' + $ConfigPath) }
  $script:Config = [IO.File]::ReadAllText($ConfigPath, $Utf8) | ConvertFrom-Json
  $script:Password = [string]$env:PCGAME_PWD
  if(-not $script:Password){ throw '未收到解压密码（环境变量 PCGAME_PWD 为空）' }
  if($script:Config.PSObject.Properties.Name -contains 'autoStopMinutes'){
    $am = [double]$script:Config.autoStopMinutes
    if($am -le 0){ $script:FailLimitSec = 0 } else { $script:FailLimitSec = [int]($am * 60) }
  }
  $Mode = [string]$script:Config.mode
  $RemoteFolder = ([string]$script:Config.remoteFolder).Trim().Trim('/')
  if($Mode -eq 'upload' -and -not $RemoteFolder){ throw '网盘目录名不能为空' }

  $srcRoot = [string]$script:Config.source
  $outDir = [string]$script:Config.output
  if(-not (Test-Path -LiteralPath $srcRoot)){ throw ('源目录不存在：' + $srcRoot) }
  if(-not (Test-Path -LiteralPath $outDir)){ New-Item -ItemType Directory -Path $outDir -Force | Out-Null }

  Write-Log ('========== 新任务 模式={0} 源={1} 输出={2} ==========' -f $Mode, $srcRoot, $outDir)
  Write-Log ('压缩等级 -mx={0}，分卷上限={1} MB，上传后删除本地包={2}，连续失败自动停止={3} 分钟' -f [int]$script:Config.level, [int]$script:Config.volumeMB, [bool]$script:Config.deleteAfter, [math]::Round($script:FailLimitSec / 60.0, 1))

  $script:Manifest = Load-Manifest
  $dirs = @(Get-ChildItem -LiteralPath $srcRoot -Directory | Sort-Object Name)
  $selNames = @()
  if($script:Config.PSObject.Properties.Name -contains 'selectedGames'){
    $selNames = @($script:Config.selectedGames | ForEach-Object { [string]$_ } | Where-Object { $_ })
  }
  if($selNames.Count -gt 0){
    $picked = @($dirs | Where-Object { $selNames -contains $_.Name })
    if($picked.Count -eq 0){ throw '配置里勾选的游戏在源目录中都不存在（可能改名或删除）' }
    $dirs = $picked
  }
  if($dirs.Count -eq 0){ throw ('源目录下没有任何子文件夹：' + $srcRoot) }

  # 建立/复核清单
  $usedBases = @{}
  foreach($d in $dirs){
    $name = $d.Name
    $entry = $script:Manifest[$name]
    if($null -eq $entry){
      $base = Get-SafeArchiveBase $name
      if($usedBases.ContainsKey($base)){ $base = $base + '_' + (Get-ShortHash $name) }
      $usedBases[$base] = $true
      $entry = @{ folder = $name; archiveBase = $base; archiveDir = $outDir; state = 'pending'; parts = @(); uploadedParts = @(); updatedAt = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') }
      $script:Manifest[$name] = $entry
    } else {
      $entry.folder = $name
      $entry.archiveDir = $outDir
      if(-not $entry.archiveBase){ $entry.archiveBase = Get-SafeArchiveBase $name }
      if($entry.archiveBase -in @('pending')){ $entry.archiveBase = Get-SafeArchiveBase $name }
      if($usedBases.ContainsKey([string]$entry.archiveBase)){ $entry.archiveBase = [string]$entry.archiveBase + '_' + (Get-ShortHash $name) }
      $usedBases[[string]$entry.archiveBase] = $true
      if($entry.state -eq 'compressed' -and -not (Test-ArchiveExists $entry)){ $entry.state = 'pending' }
      $ps = @(); if($entry.parts){ $ps = @($entry.parts) }
      $entry.parts = $ps
      $up = @(); if($entry.uploadedParts){ $up = @($entry.uploadedParts | ForEach-Object { [string]$_ }) }
      $entry.uploadedParts = $up
    }
    $item = [pscustomobject]@{ name = $name; sizeBytes = [long]0; state = 'waiting'; percent = 0.0; note = '等待' }
    [void]$script:Items.Add($item)
  }
  Save-Manifest

  # 统计大小
  $script:RunMessage = '正在统计各游戏目录大小...'
  Save-Progress
  for($i = 0; $i -lt $dirs.Count; $i++){
    $item = $script:Items[$i]
    try {
      $sum = (@(Get-ChildItem -LiteralPath $dirs[$i].FullName -File -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum)
      if($sum){ $item.sizeBytes = [long]$sum }
    } catch {}
  }
  Write-Log ('共 {0} 个游戏目录，合计 {1:N2} GB' -f $dirs.Count, ((@($script:Items | ForEach-Object { $_.sizeBytes }) | Measure-Object -Sum).Sum / 1GB))

  # 上传模式：先检查登录态和目标目录
  $remoteDir = ''
  $Provider = 'Baidu'
  if($script:Config.PSObject.Properties.Name -contains 'provider' -and $script:Config.provider){ $Provider = [string]$script:Config.provider }
  $pMap = @{ Baidu = '百度网盘'; Quark = '夸克网盘'; Uc = 'UC网盘'; Xunlei = '迅雷网盘'; Pan123 = '123网盘'; Aliyun = '阿里云盘'; C139 = '移动网盘'; Tianyi = '天翼网盘'; ILanzou = '蓝奏云优享版'; Weiyun = '腾讯微云'; Wopan = '联通云盘'; Lanzou = '蓝奏云'; Guangya = '光鸭云盘' }
  $ProviderName = $Provider
  if($pMap.ContainsKey($Provider)){ $ProviderName = $pMap[$Provider] }
  if($Mode -eq 'upload'){ Write-Log ('上传网盘：{0}（{1}）' -f $ProviderName, $Provider) }
  if($Mode -eq 'upload'){
    if($Provider -ne 'Baidu'){
      $credOk = $false; $credNick = ''
      try {
        $base = Join-Path $env:APPDATA 'com.asterlink'
        $files = @(Get-ChildItem -LiteralPath $base -Recurse -Filter 'state-v2.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
        if($files.Count -gt 0){
          $j = [IO.File]::ReadAllText($files[0].FullName, $Utf8) | ConvertFrom-Json
          $accs = $j.data.cloudAccounts.$Provider
          if($accs){
            $act = ''; try { $act = [string]$j.data.activeCloudAccounts.$Provider } catch {}
            $acc = $null
            if($act -and ($accs.PSObject.Properties.Name -contains $act)){ $acc = $accs.$act }
            if(-not $acc){ foreach($q in $accs.PSObject.Properties){ $acc = $q.Value; break } }
            if($acc -and $acc.credential -and $acc.credential.fields){
              $fl = $acc.credential.fields
              foreach($fn in @('nickname', 'nickName', 'username', 'loginName', 'account')){ if($fl.PSObject.Properties.Name -contains $fn -and [string]$fl.$fn){ $credNick = [string]$fl.$fn; break } }
              foreach($fn in @('primary', 'accessToken', 'authorization')){ if($fl.PSObject.Properties.Name -contains $fn -and ([string]$fl.$fn).Length -gt 0){ $credOk = $true; break } }
            }
          }
        }
      } catch {}
      if(-not $credOk){
        Write-Log ('文析助手中未找到「' + $ProviderName + '」的有效登录信息，请先在文析助手登录该网盘') 'ERROR'
        $script:RunState = 'need_login'
        $script:RunMessage = '文析助手里没有「' + $ProviderName + '」的登录信息，请先在文析助手登录后再开始'
        Save-Progress
        exit 2
      }
      Write-Log ('已读取文析助手的「{0}」登录信息：{1}' -f $ProviderName, $credNick)
      throw ('「{0}」的直传接口尚未接入（已成功读取账号 {1} 的登录信息）。当前版本仅支持百度网盘直传；请切回百度网盘，或先在「上传方式」里选 B 仅压缩。' -f $ProviderName, $credNick)
    }
    $script:RunMessage = '正在检查 AsterLink 百度登录态...'
    Save-Progress
    $info = $null
    try { $info = Initialize-BaiduSession } catch { Write-Log $_.Exception.Message 'ERROR'; $script:RunState = 'need_login'; $script:RunMessage = '百度登录态不可用：' + $_.Exception.Message; Save-Progress; exit 2 }
    Write-Log ('读取到 AsterLink 百度账号：{0}' -f $info.nickname)
    $lg = $null
    try { $lg = Test-BaiduLogin } catch { Write-Log ('登录态检测异常：' + $_.Exception.Message) 'ERROR'; $script:RunState = 'need_login'; $script:RunMessage = '百度登录态检测失败：' + $_.Exception.Message; Save-Progress; exit 2 }
    if(-not $lg.ok){
      Write-Log ('百度登录态已失效 errno=' + $lg.errno + '，请到 AsterLink 重新登录百度网盘') 'ERROR'
      $script:RunState = 'need_login'
      $script:RunMessage = '百度登录态已失效，请在 AsterLink 重新登录百度网盘后再开始'
      Save-Progress
      exit 2
    }
    Write-Log ('百度登录态有效，已用 {0:N2} GB / 总额 {1:N2} GB / 可用 {2:N2} GB' -f ($lg.used / 1GB), ($lg.total / 1GB), ($lg.free / 1GB))
    $remoteDir = Ensure-RemoteFolder $RemoteFolder
    # 空间预检：已压缩待上传的体积
    $needBytes = 0.0
    foreach($k in $script:Manifest.Keys){
      $e = $script:Manifest[$k]
      if(([string]$e.state -in @('compressed', 'uploaded')) -and (Test-ArchiveExists $e)){
        $up = @($e.uploadedParts | ForEach-Object { [string]$_ })
        foreach($p in @($e.parts)){ if($up -notcontains [string]$p.file){ $needBytes += [double]$p.size } }
      }
    }
    if(($lg.free -gt 0) -and ($lg.free -lt $needBytes)){
      throw ('百度网盘可用空间不足：可用 {0:N2} GB，已有压缩包待上传 {1:N2} GB' -f ($lg.free / 1GB), ($needBytes / 1GB))
    }
  }

  $n = $dirs.Count
  for($i = 0; $i -lt $n; $i++){
    $item = $script:Items[$i]
    $entry = $script:Manifest[$item.name]
    $partsExist = Test-ArchiveExists $entry

    if([string]$entry.state -eq 'done'){
      $item.state = 'done'; $item.percent = 100; $item.note = '已完成（跳过）'
      $script:RunMessage = ('({0}/{1}) 已完成，跳过：{2}' -f ($i + 1), $n, $item.name)
      Save-Progress
      Write-Log ('跳过（已完成）：' + $item.name)
      continue
    }
    if(([string]$entry.state -eq 'uploaded') -and (-not $partsExist)){
      $entry.state = 'done'; Save-Manifest
      $item.state = 'done'; $item.percent = 100; $item.note = '已上传（跳过）'
      $script:RunMessage = ('({0}/{1}) 已上传，跳过：{2}' -f ($i + 1), $n, $item.name)
      Save-Progress
      continue
    }

    $skipCompress = $false
    if(([string]$entry.state -in @('compressed', 'uploaded')) -and $partsExist){ $skipCompress = $true }

    if(-not $skipCompress){
      $item.state = 'compressing'; $item.percent = 0; $item.note = '准备压缩'
      $script:RunMessage = ('({0}/{1}) 正在压缩：{2}' -f ($i + 1), $n, $item.name)
      Reset-UploadSpeed
      Save-Progress
      Write-Log ('开始压缩：' + $item.name)
      Compress-Game $entry $item $srcRoot
      $item.state = 'compressed'; $item.note = '已完成压缩'
      if($Mode -eq 'compress'){
        $item.percent = 100
        $script:RunMessage = ('({0}/{1}) 已压缩：{2}' -f ($i + 1), $n, $item.name)
        Save-Progress
        Write-Log ('完成（仅压缩）：' + $item.name)
        continue
      }
      $item.percent = 50
      Save-Progress
    } else {
      Write-Log ('已有压缩包，跳过压缩：' + $item.name)
      if($Mode -eq 'compress'){
        $item.state = 'compressed'; $item.percent = 100; $item.note = '已压缩（跳过）'
        $script:RunMessage = ('({0}/{1}) 已压缩，跳过：{2}' -f ($i + 1), $n, $item.name)
        Save-Progress
        continue
      }
      $item.percent = 50
      Save-Progress
    }

    # ---------- 上传 ----------
    $item.state = 'uploading'; $item.note = '准备上传'
    $script:ArchBasePct = 50.0; $script:ArchSpan = 50.0
    $script:RunMessage = ('({0}/{1}) 正在上传：{2}' -f ($i + 1), $n, $item.name)
    Save-Progress
    Write-Log ('开始上传：{0} -> {1}' -f $item.name, $remoteDir)
    Send-BaiduArchive $entry $item $remoteDir
    $entry.state = 'uploaded'
    Save-Manifest
    Reset-UploadSpeed

    if([bool]$script:Config.deleteAfter -eq $true){
      $item.state = 'deleting'; $item.note = '删除本地压缩包'
      Save-Progress
      foreach($p in @($entry.parts)){
        $lp = Join-Path ([string]$entry.archiveDir) ([string]$p.file)
        if(Test-Path -LiteralPath $lp){ Remove-Item -LiteralPath $lp -Force -ErrorAction SilentlyContinue }
      }
      Write-Log ('已删除本地压缩包：' + $item.name)
      $item.note = '已上传并删除本地包'
    } else {
      $item.note = '已上传'
    }
    $entry.state = 'done'
    Save-Manifest
    $item.state = 'done'; $item.percent = 100
    $script:RunMessage = ('({0}/{1}) 已上传：{2}' -f ($i + 1), $n, $item.name)
    Save-Progress
    Write-Log ('完成（已上传）：' + $item.name)

    # 任务间隔，降低风控
    $remain = $false
    for($j = $i + 1; $j -lt $n; $j++){
      $ej = $script:Manifest[$script:Items[$j].name]
      if(([string]$ej.state -ne 'done') -and ($script:Items[$j].state -ne 'done')){ $remain = $true; break }
    }
    if($remain){
      try {
        $mn = [int]$script:Config.intervalMinSec; $mx = [int]$script:Config.intervalMaxSec
        if($mx -lt $mn){ $mx = $mn }
        if($mx -gt 0){
          $wait = Get-Random -Minimum $mn -Maximum ($mx + 1)
          if($wait -gt 0){
            Write-Log ('等待 {0} 秒后继续（降低风控）' -f $wait)
            $script:RunMessage = ('等待 {0} 秒后继续下一个...' -f $wait)
            for($w = 0; $w -lt $wait; $w++){ Save-Progress; Start-Sleep -Seconds 1 }
          }
        }
      } catch {}
    }
  }

  $script:RunState = 'finished'
  $script:RunMessage = '全部完成'
  Save-Progress
  Write-Log '================ 全部任务完成 ================'
} catch {
  $msg = $_.Exception.Message
  if($script:AutoStopped){
    $script:RunState = 'autostop'
    Write-Log ('已自动停止：' + $msg) 'ERROR'
    $script:RunMessage = '已自动停止：' + $msg
  } else {
    Write-Log ('任务失败：' + $msg) 'ERROR'
    $script:RunState = 'failed'
    $script:RunMessage = '失败：' + $msg
  }
  try { if($script:Items.Count -gt 0){ foreach($it in $script:Items){ if($it.state -in @('compressing', 'uploading', 'deleting')){ $it.state = 'failed'; $it.note = $msg } } } } catch {}
  try {
    $rep = Write-FailureReport $msg
    if($rep){
      $script:ReportPath = $rep
      Write-Log ('失败报告已生成：' + $rep) 'ERROR'
      try { [IO.File]::WriteAllText((Join-Path $StateDir 'last_report.txt'), $rep, $Utf8) } catch {}
    }
  } catch { try { Write-Log ('生成失败报告异常：' + $_.Exception.Message) 'WARN' } catch {} }
  Save-Progress
  $exitCode = 1
} finally {
  try { if(Test-Path -LiteralPath $script:CookieFile){ Remove-Item -LiteralPath $script:CookieFile -Force -ErrorAction SilentlyContinue } } catch {}
}
exit $exitCode
