# 08-Events：按钮事件绑定、主轮询定时器、窗口初始化与关闭保护
# 本文件由主入口 PcGameTool.ps1 以 dot-source（.）方式在同一脚本作用域内加载。

# ============================================================ 事件
$chkShow.Add_CheckedChanged({ $txtPwd.UseSystemPasswordChar = -not $chkShow.Checked })
$btnGen.Add_Click({
  $txtPwd.Text = New-RandomPassword 16
  $chkShow.Checked = $true
})
$btnBrowseSource.Add_Click({
  $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
  $dlg.Description = '选择存放游戏文件夹的根目录'
  if($txtSource.Text.Trim() -and (Test-Path -LiteralPath $txtSource.Text.Trim())){ $dlg.SelectedPath = $txtSource.Text.Trim() }
  if($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK){
    $txtSource.Text = $dlg.SelectedPath
    $script:HasSavedSelection = $false
    $script:CheckedMap = @{}
    if(-not $txtOutput.Text.Trim()){
      $parentDir = Split-Path -Parent $dlg.SelectedPath
      $txtOutput.Text = Join-Path $parentDir 'PcGame_Archives'
    }
    Start-ScanAsync
    Save-Settings
  }
})
$btnBrowseOutput.Add_Click({
  $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
  $dlg.Description = '选择压缩包存放目录'
  if($txtOutput.Text.Trim() -and (Test-Path -LiteralPath $txtOutput.Text.Trim())){ $dlg.SelectedPath = $txtOutput.Text.Trim() }
  if($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK){
    $txtOutput.Text = $dlg.SelectedPath
    Save-Settings
  }
})
$btnBrowseAsterExe.Add_Click({
  $dlg = New-Object System.Windows.Forms.OpenFileDialog
  $dlg.Title = '选择文析助手可执行文件（asterlink.exe）'
  $dlg.Filter = '可执行文件 (*.exe)|*.exe|所有文件 (*.*)|*.*'
  $cur = $txtAsterExe.Text.Trim()
  if($cur -and (Test-Path -LiteralPath $cur)){ try { $dlg.InitialDirectory = Split-Path -Parent $cur; $dlg.FileName = Split-Path -Leaf $cur } catch {} }
  if($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK){
    $txtAsterExe.Text = $dlg.FileName
    Save-Settings
  }
})
$btnCheckLogin.Add_Click({ Test-AsterLogin })
$btnOpenAster.Add_Click({
  $exe = $txtAsterExe.Text.Trim()
  if(-not $exe -or -not (Test-Path -LiteralPath $exe)){
    [System.Windows.Forms.MessageBox]::Show('请先在「目标路径」卡片里设置有效的文析助手程序路径。', '提示') | Out-Null
    return
  }
  try { Start-Process -FilePath $exe } catch { [System.Windows.Forms.MessageBox]::Show('无法启动文析助手：' + $_.Exception.Message, '提示') | Out-Null }
})
$cboProvider.Add_SelectedIndexChanged({
  if($script:SuppressProviderEvent){ return }
  $txt = [string]$cboProvider.SelectedItem
  if($txt -and $script:ProviderMap.ContainsKey($txt)){
    $script:SelectedProvider = [string]$script:ProviderMap[$txt]
    Test-AsterLogin
  }
})
$btnSelAll.Add_Click({
  $lv.BeginUpdate()
  try {
    foreach($it in $lv.Items){ $it.Checked = $true; $script:CheckedMap[[string]$it.Text] = $true }
  } finally { $lv.EndUpdate() }
  $lv.Invalidate()
})
$btnSelNone.Add_Click({
  $lv.BeginUpdate()
  try {
    foreach($it in $lv.Items){ $it.Checked = $false; $script:CheckedMap[[string]$it.Text] = $false }
  } finally { $lv.EndUpdate() }
  $lv.Invalidate()
})
$btnRefresh.Add_Click({
  # 手动刷新：仅在点击（或启动/更换目录）时重新扫描目录，用于检测移动硬盘临时插拔
  # 1. 记住当前已显示游戏的勾选状态，插回硬盘后原状态保留；新出现的文件夹默认勾选
  foreach($it in $lv.Items){ $script:CheckedMap[[string]$it.Text] = [bool]$it.Checked }
  $script:HasSavedSelection = $true
  # 2. 重新扫描（源目录不可访问时 Fill-NamesOnly 会清空列表并给出插拔提示）
  Start-ScanAsync
  Save-Settings
})

$btnStart.Add_Click({
  if($script:Running){ return }
  $src = $txtSource.Text.Trim()
  $out = $txtOutput.Text.Trim()
  if(-not $src -or -not (Test-Path -LiteralPath $src)){ [System.Windows.Forms.MessageBox]::Show('请先选择有效的游戏根目录。', '提示') | Out-Null; return }
  $dirs = @(Get-ChildItem -LiteralPath $src -Directory -ErrorAction SilentlyContinue)
  if($dirs.Count -eq 0){ [System.Windows.Forms.MessageBox]::Show('所选目录下没有任何游戏子文件夹。', '提示') | Out-Null; return }
  if($lv.Items.Count -gt 0){
    $selCount = 0
    foreach($it in $lv.Items){ if($it.Checked){ $selCount++ } }
    if($selCount -eq 0){ [System.Windows.Forms.MessageBox]::Show('请先在游戏列表里勾选至少一个要处理的文件夹。', '提示') | Out-Null; return }
  }
  if(-not $out){ [System.Windows.Forms.MessageBox]::Show('请设置压缩包存放目录。', '提示') | Out-Null; return }
  $fullSrc = [IO.Path]::GetFullPath($src).TrimEnd('\')
  $fullOut = [IO.Path]::GetFullPath($out).TrimEnd('\')
  if(($fullOut -eq $fullSrc) -or $fullOut.StartsWith($fullSrc + '\', [StringComparison]::OrdinalIgnoreCase)){
    [System.Windows.Forms.MessageBox]::Show('压缩包存放目录不能位于游戏根目录内部（会被误当成一个新游戏）。请换一个目录。', '提示') | Out-Null
    return
  }
  $pwdText = $txtPwd.Text
  if($pwdText.Length -lt 6){ [System.Windows.Forms.MessageBox]::Show('解压密码至少 6 位。', '提示') | Out-Null; return }
  if($pwdText.Contains('"')){ [System.Windows.Forms.MessageBox]::Show('密码不能包含英文双引号。', '提示') | Out-Null; return }
  $mode = 'compress'
  if($radioA.Checked){ $mode = 'upload' }
  if(($mode -eq 'upload') -and (-not $txtRemote.Text.Trim())){ [System.Windows.Forms.MessageBox]::Show('请填写网盘目录名。', '提示') | Out-Null; return }
  try {
    if(-not (Test-Path -LiteralPath $out)){ New-Item -ItemType Directory -Path $out -Force | Out-Null }
  } catch {
    [System.Windows.Forms.MessageBox]::Show('无法创建压缩包存放目录：' + $_.Exception.Message, '提示') | Out-Null
    return
  }
  Save-Settings

  $lv.BeginUpdate()
  try {
    foreach($it in $lv.Items){
      if($it.Checked){ $it.SubItems[2].Text = '等待' }
      else { $it.SubItems[2].Text = '未勾选（本次跳过）' }
    }
  } finally { $lv.EndUpdate() }
  $logBox.Clear()
  $script:LogPos = 0
  if(Test-Path -LiteralPath $EventsPath){ try { $script:LogPos = (Get-Item -LiteralPath $EventsPath).Length } catch {} }
  Set-Progress 0
  $lblStatus.Text = '启动中...'

  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = 'powershell.exe'
  $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $WorkerPath + '" -ConfigPath "' + $ConfigPath + '"'
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.WorkingDirectory = $ToolDir
  $psi.EnvironmentVariables['PCGAME_PWD'] = $pwdText
  try {
    $script:Worker = [System.Diagnostics.Process]::Start($psi)
  } catch {
    [System.Windows.Forms.MessageBox]::Show('启动工作进程失败：' + $_.Exception.Message, '提示') | Out-Null
    return
  }
  $script:Running = $true
  $btnStart.Enabled = $false
  $btnStop.Enabled = $true
  $script:Timer.Start()
})

$btnStop.Add_Click({
  if(-not $script:Running){ return }
  try {
    if($script:Worker -and (-not $script:Worker.HasExited)){ & taskkill.exe /PID $script:Worker.Id /T /F | Out-Null }
  } catch {}
  Start-Sleep -Milliseconds 400
  try {
    $pg = Read-ProgressFile
    if($pg){
      $obj = @{ state = 'stopped'; message = '已手动停止（重新点开始可从断点继续）'; updatedAt = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); items = @($pg.items) }
      $tmp = $ProgressPath + '.tmp'
      [IO.File]::WriteAllText($tmp, ($obj | ConvertTo-Json -Depth 4 -Compress), $Utf8)
      if(Test-Path -LiteralPath $ProgressPath){ [IO.File]::Delete($ProgressPath) }
      [IO.File]::Move($tmp, $ProgressPath)
    }
  } catch {}
  $script:Timer.Start()
  $lblStatus.Text = '已手动停止（重新点「开始执行」可从断点继续）'
  Append-LogTail
  $logBox.AppendText("[已手动停止，可重新开始断点续传]`r`n")
})

$script:Timer = New-Object System.Windows.Forms.Timer
$script:Timer.Interval = 700
$script:Timer.Add_Tick({
  Check-ScanResult
  $pg = Read-ProgressFile
  if($pg){ Update-FromProgress $pg }
  Append-LogTail
  Update-Scrollbars
  if(($script:Running -and $script:Worker)){
    $exited = $true
    try { $exited = $script:Worker.HasExited } catch { $exited = $true }
    if($exited){
      $pg2 = Read-ProgressFile
      if($pg2){ $pg = $pg2; Update-FromProgress $pg }
      $st = ''
      if($pg){ $st = [string]$pg.state }
      if($st -in @('finished', 'failed', 'need_login', 'autostop')){
        $script:Running = $false
        $btnStart.Enabled = $true
        $btnStop.Enabled = $false
        if($pg.message){ $lblStatus.Text = [string]$pg.message }
        if($st -eq 'finished'){
          Set-Progress 100
          [System.Windows.Forms.MessageBox]::Show('全部任务完成。', '完成') | Out-Null
        } elseif($st -eq 'need_login'){
          [System.Windows.Forms.MessageBox]::Show("百度网盘登录态已失效。`n`n请打开 AsterLink，重新登录百度网盘（登录后等几秒让它保存状态），再回到本工具点「检测登录态」确认，然后点「开始执行」继续。`n`n已完成的压缩/上传会自动跳过，不会重做。", '需要重新登录百度网盘') | Out-Null
        } elseif($st -eq 'autostop'){
          $rep = ''
          if($pg.PSObject.Properties.Name -contains 'reportFile'){ $rep = [string]$pg.reportFile }
          $info = '任务已自动停止：' + "`n" + [string]$pg.message
          if($rep){
            $info += "`n`n失败报告已生成并打开：`n" + $rep
            if(Test-Path -LiteralPath $rep){
              try { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $rep + '"') | Out-Null } catch {}
            }
          }
          [System.Windows.Forms.MessageBox]::Show($info, '已自动停止（失败时间过长）') | Out-Null
        } else {
          $rep = ''
          if($pg.PSObject.Properties.Name -contains 'reportFile'){ $rep = [string]$pg.reportFile }
          $info = '任务失败：' + "`n" + [string]$pg.message + "`n`n详细日志见 logs 目录。"
          if($rep){
            $info += "`n`n失败报告：`n" + $rep
            if(Test-Path -LiteralPath $rep){
              try { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $rep + '"') | Out-Null } catch {}
            }
          }
          [System.Windows.Forms.MessageBox]::Show($info, '失败') | Out-Null
        }
      } else {
        # 进程意外退出
        $script:Running = $false
        $btnStart.Enabled = $true
        $btnStop.Enabled = $false
        $lblStatus.Text = '工作进程已退出'
        [System.Windows.Forms.MessageBox]::Show('工作进程意外退出（可能被终止）。请查看 logs 目录中的日志。', '提示') | Out-Null
      }
    }
  }
})

$form.Add_Shown({
  $script:InitTimer = New-Object System.Windows.Forms.Timer
  $script:InitTimer.Interval = 250
  $script:InitTimer.Add_Tick({
    $script:InitTimer.Stop()
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    try {
      Load-Settings
      Refresh-ProviderList
      if($txtSource.Text.Trim() -and (Test-Path -LiteralPath $txtSource.Text.Trim())){ Start-ScanAsync }
      Test-AsterLogin
      try { [DarkTitleBar]::Apply($form.Handle) } catch {}
      # 注意：ListView 应用 DarkMode_Explorer 会让它内部自带一套细白滚动条，与自绘滚动条重叠，故不应用主题
      try {
        [CtlStyle]::StripScrollbars($lv.Handle)
        [NativeScroll]::ShowScrollBar($lv.Handle, 1, $false)
        [NativeScroll]::ShowScrollBar($lv.Handle, 0, $false)
        $lv.Refresh()
        $sbList.Invalidate(); $sbLog.Invalidate()
      } catch {}
    } catch {} finally { $form.Cursor = [System.Windows.Forms.Cursors]::Default }
    $script:Timer.Start()
  })
  $script:InitTimer.Start()
})

$form.Add_FormClosing({
  param($sender, $e)
  if($script:Running -and $script:Worker){
    $exited = $true
    try { $exited = $script:Worker.HasExited } catch { $exited = $true }
    if(-not $exited){
      $dlgRes = [System.Windows.Forms.MessageBox]::Show($form, "任务正在执行中。`n`n直接退出将中止当前任务（已完成的压缩/上传和断点记录会保留，下次开始可继续）。`n`n是否仍要退出？", '确认退出', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
      if($dlgRes -ne [System.Windows.Forms.DialogResult]::Yes){
        $e.Cancel = $true
        return
      }
    }
  }
  if($script:Running -and $script:Worker){
    try { if(-not $script:Worker.HasExited){ & taskkill.exe /PID $script:Worker.Id /T /F | Out-Null } } catch {}
  }
  try { if($script:ScanProc -and (-not $script:ScanProc.HasExited)){ $script:ScanProc.Kill() } } catch {}
  try { $script:Timer.Stop() } catch {}
  try { if($script:InitTimer){ $script:InitTimer.Stop() } } catch {}
})
