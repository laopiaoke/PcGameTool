# 05-Settings：配置的保存与读取（DPAPI 密码加解密）
# 本文件由主入口 PcGameTool.ps1 以 dot-source（.）方式在同一脚本作用域内加载。

function Save-Settings {
  $oldMin = 30; $oldMax = 120
  $oldAutoStop = 10
  if(Test-Path -LiteralPath $ConfigPath){
    try {
      $old = [IO.File]::ReadAllText($ConfigPath, $Utf8) | ConvertFrom-Json
      if($null -ne $old.intervalMinSec){ $oldMin = [int]$old.intervalMinSec }
      if($null -ne $old.intervalMaxSec){ $oldMax = [int]$old.intervalMaxSec }
      if($old.PSObject.Properties.Name -contains 'autoStopMinutes'){ $oldAutoStop = $old.autoStopMinutes }
    } catch {}
  }
  $lvl = 1
  if($cboLevel.SelectedIndex -eq 1){ $lvl = 0 } elseif($cboLevel.SelectedIndex -eq 2){ $lvl = 5 }
  $vol = 3900
  if($cboVol.SelectedIndex -eq 1){ $vol = 1900 } elseif($cboVol.SelectedIndex -eq 2){ $vol = 0 }
  $mode = 'compress'
  if($radioA.Checked){ $mode = 'upload' }
  $checkedGames = @()
  foreach($it in $lv.Items){ if($it.Checked){ $checkedGames += [string]$it.Text } }
  $obj = [ordered]@{
    source         = $txtSource.Text.Trim()
    output         = $txtOutput.Text.Trim()
    asterExe       = $txtAsterExe.Text.Trim()
    provider       = $script:SelectedProvider
    mode           = $mode
    remoteFolder   = $txtRemote.Text.Trim()
    level          = $lvl
    volumeMB       = $vol
    deleteAfter    = [bool]$chkDelete.Checked
    guiFallback    = [bool]$chkGuiFallback.Checked
    selectedGames  = @($checkedGames)
    sortMode       = $script:SortMode
    passwordEnc    = (Protect-Text $txtPwd.Text)
    intervalMinSec = $oldMin
    intervalMaxSec = $oldMax
    autoStopMinutes = $oldAutoStop
  }
  try { [IO.File]::WriteAllText($ConfigPath, ($obj | ConvertTo-Json -Depth 3), $Utf8) } catch {}
}
function Load-Settings {
  if(-not (Test-Path -LiteralPath $ConfigPath)){ return }
  try {
    $c = [IO.File]::ReadAllText($ConfigPath, $Utf8) | ConvertFrom-Json
    if($c.source){ $txtSource.Text = [string]$c.source }
    if($c.output){ $txtOutput.Text = [string]$c.output }
    if($c.PSObject.Properties.Name -contains 'asterExe' -and $c.asterExe){ $txtAsterExe.Text = [string]$c.asterExe }
    if($c.PSObject.Properties.Name -contains 'provider' -and $c.provider){ $script:SelectedProvider = [string]$c.provider }
    if($c.remoteFolder){ $txtRemote.Text = [string]$c.remoteFolder }
    if([string]$c.mode -eq 'compress'){ $radioB.Checked = $true } else { $radioA.Checked = $true }
    if($null -ne $c.level){
      if([int]$c.level -eq 0){ $cboLevel.SelectedIndex = 1 } elseif([int]$c.level -eq 5){ $cboLevel.SelectedIndex = 2 } else { $cboLevel.SelectedIndex = 0 }
    }
    if($null -ne $c.volumeMB){
      if([int]$c.volumeMB -eq 0){ $cboVol.SelectedIndex = 2 } elseif([int]$c.volumeMB -le 2000){ $cboVol.SelectedIndex = 1 } else { $cboVol.SelectedIndex = 0 }
    }
    $chkDelete.Checked = [bool]$c.deleteAfter
    $chkGuiFallback.Checked = $true
    if($c.PSObject.Properties.Name -contains 'guiFallback'){ $chkGuiFallback.Checked = [bool]$c.guiFallback }
    if($c.PSObject.Properties.Name -contains 'sortMode'){
      $sm = [string]$c.sortMode
      if($sm -eq 'asc'){ $sm = 'size_asc' } elseif($sm -eq 'desc'){ $sm = 'size_desc' }
      if($sm -in @('name_asc', 'name_desc', 'size_asc', 'size_desc')){ $script:SortMode = $sm }
    }
    if($c.PSObject.Properties.Name -contains 'selectedGames'){
      $sg = @($c.selectedGames | ForEach-Object { [string]$_ } | Where-Object { $_ })
      if($sg.Count -gt 0){
        $script:HasSavedSelection = $true
        $script:CheckedMap = @{}
        foreach($n in $sg){ $script:CheckedMap[$n] = $true }
      }
    }
    if($c.passwordEnc){ $p = Unprotect-Text ([string]$c.passwordEnc); if($p){ $txtPwd.Text = $p } }
  } catch {}
}
