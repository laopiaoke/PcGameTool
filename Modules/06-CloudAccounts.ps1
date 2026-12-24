# 06-CloudAccounts：文析助手多网盘登录信息读取与登录态检测
# 本文件由主入口 PcGameTool.ps1 以 dot-source（.）方式在同一脚本作用域内加载。

# ============================================================ 登录态检测
function Set-LoginStatus([string]$text, [string]$color){
  $lblLoginStatus.Text = $text
  $lblLoginStatus.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($color)
}
function Find-StateFile {
  $base = Join-Path $env:APPDATA 'com.asterlink'
  if(Test-Path -LiteralPath $base){
    $f = @(Get-ChildItem -LiteralPath $base -Recurse -Filter 'state-v2.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1)
    if($f.Count -gt 0){ return $f[0].FullName }
  }
  return $null
}
function Get-ProviderDisplay([string]$key){
  switch($key){
    'Baidu'   { return '百度网盘' }
    'Quark'   { return '夸克网盘' }
    'Uc'      { return 'UC网盘' }
    'Xunlei'  { return '迅雷网盘' }
    'Pan123'  { return '123网盘' }
    'Aliyun'  { return '阿里云盘' }
    'C139'    { return '移动网盘' }
    'Tianyi'  { return '天翼网盘' }
    'ILanzou' { return '蓝奏云优享版' }
    'Weiyun'  { return '腾讯微云' }
    'Wopan'   { return '联通云盘' }
    'Lanzou'  { return '蓝奏云' }
    'Guangya' { return '光鸭云盘' }
    default   { return $key }
  }
}
function Get-ProviderNickname($fields){
  foreach($fn in @('nickname', 'nickName', 'username', 'loginName', 'account')){
    if($fields.PSObject.Properties.Name -contains $fn -and ([string]$fields.$fn).Length -gt 0){ return [string]$fields.$fn }
  }
  return ''
}
function Test-ProviderCredential($fields){
  foreach($fn in @('primary', 'accessToken', 'authorization')){
    if($fields.PSObject.Properties.Name -contains $fn -and ([string]$fields.$fn).Length -gt 0){ return $true }
  }
  return $false
}
function Get-CloudAccountsInfo {
  $res = @()
  $f = Find-StateFile
  if(-not $f){ return $res }
  try { $j = [IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json } catch { return $res }
  $ca = $j.data.cloudAccounts
  if($null -eq $ca){ return $res }
  foreach($p in $ca.PSObject.Properties){
    $prov = $p.Name
    $accs = $p.Value
    $nick = ''; $ok = $false
    if($accs){
      $act = ''
      try { $act = [string]$j.data.activeCloudAccounts.$prov } catch {}
      $acc = $null
      if($act -and ($accs.PSObject.Properties.Name -contains $act)){ $acc = $accs.$act }
      if(-not $acc){ foreach($q in $accs.PSObject.Properties){ $acc = $q.Value; break } }
      if($acc -and $acc.credential -and $acc.credential.fields){
        $fl = $acc.credential.fields
        $nick = Get-ProviderNickname $fl
        $ok = Test-ProviderCredential $fl
      }
    }
    $res += @{ key = $prov; name = (Get-ProviderDisplay $prov); nickname = $nick; ok = $ok }
  }
  return $res
}
function Refresh-ProviderList {
  $list = @(Get-CloudAccountsInfo)
  $baidu = @($list | Where-Object { $_.key -eq 'Baidu' })
  $others = @($list | Where-Object { $_.key -ne 'Baidu' } | Sort-Object @{ Expression = { [string]$_.name } })
  $ordered = @($baidu + $others)
  if($ordered.Count -eq 0){ $ordered = @(@{ key = 'Baidu'; name = '百度网盘'; nickname = ''; ok = $false }) }
  $script:ProviderMap = @{}
  $script:SuppressProviderEvent = $true
  $cboProvider.Items.Clear()
  $selIdx = 0; $i = 0
  foreach($it in $ordered){
    $label = [string]$it.name
    if($it.ok){ $label += '  ·  ' + [string]$it.nickname } else { $label += '  （未登录）' }
    [void]$cboProvider.Items.Add($label)
    $script:ProviderMap[$label] = [string]$it.key
    if($it.key -eq $script:SelectedProvider){ $selIdx = $i }
    $i++
  }
  if($cboProvider.Items.Count -gt 0){ $cboProvider.SelectedIndex = $selIdx }
  $script:SuppressProviderEvent = $false
}
function Test-AsterLogin {
  try {
    $prov = [string]$script:SelectedProvider
    if(-not $prov){ $prov = 'Baidu' }
    $pname = Get-ProviderDisplay $prov
    $f = Find-StateFile
    if(-not $f){ Set-LoginStatus '● 未找到文析助手登录状态文件，请先运行文析助手并登录网盘' '#DC2626'; return }
    $j = [IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json
    $accs = $j.data.cloudAccounts.$prov
    if($null -eq $accs){ Set-LoginStatus ('● 文析助手里没有「' + $pname + '」账号，请先在文析助手中登录') '#DC2626'; return }
    $act = ''
    try { $act = [string]$j.data.activeCloudAccounts.$prov } catch {}
    $acc = $null
    if($act -and ($accs.PSObject.Properties.Name -contains $act)){ $acc = $accs.$act }
    if(-not $acc){ foreach($p in $accs.PSObject.Properties){ $acc = $p.Value; break } }
    if($null -eq $acc){ Set-LoginStatus ('● 文析助手里没有「' + $pname + '」账号') '#DC2626'; return }
    $fields = $acc.credential.fields
    $nick = Get-ProviderNickname $fields
    if(-not (Test-ProviderCredential $fields)){ Set-LoginStatus ('● 「' + $pname + '」登录信息为空，请在文析助手中重新登录') '#DC2626'; return }
    if($prov -ne 'Baidu'){
      Set-LoginStatus ('● 已读取「' + $pname + '」登录信息：' + $nick + '（当前直传仅支持百度网盘，其他网盘接口待接入）') '#16A34A'
      return
    }
    $cookie = [string]$fields.primary
    if(-not $cookie){ Set-LoginStatus '● 百度账号 Cookie 为空，请在文析助手中重新登录' '#DC2626'; return }
    $cf = Join-Path $StateDir 'gui_cookie.txt'
    [IO.File]::WriteAllText($cf, $cookie, $Utf8)
    $m = [regex]::Match($cookie, '(?:^|;\s*)csrfToken=([^;]+)')
    $bd = ''
    if($m.Success){ $bd = $m.Groups[1].Value.Trim() }
    $ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
    $url = 'https://pan.baidu.com/api/quota?checkexpire=1&checkfree=1&channel=chunlei&web=1&app_id=250528&clienttype=0&bdstoken=' + $bd
    $of = Join-Path $StateDir 'gui_login_out.tmp'
    $ef = Join-Path $StateDir 'gui_login_err.tmp'
    $argStr = '-sS --max-time 30 -H "' + ('Cookie: ' + $cookie) + '" -A "' + $ua + '" -H "Referer: https://pan.baidu.com/disk/main" "' + $url + '"'
    $p = Start-Process -FilePath 'curl.exe' -ArgumentList $argStr -RedirectStandardOutput $of -RedirectStandardError $ef -PassThru -WindowStyle Hidden
    $null = $p.WaitForExit(35000)
    $out = ''
    if(Test-Path -LiteralPath $of){ try { $out = [IO.File]::ReadAllText($of, $Utf8) } catch {} }
    try { Remove-Item -LiteralPath $cf -Force -ErrorAction SilentlyContinue } catch {}
    $r = $null
    try { $r = $out | ConvertFrom-Json } catch {}
    if($r -and $r.errno -eq 0){
      $free = 0.0; $total = 0.0; $used = 0.0
      $names = $r.PSObject.Properties.Name
      if(($names -contains 'total') -and $r.total){ $total = [double]$r.total }
      if(($names -contains 'used') -and $r.used){ $used = [double]$r.used }
      # 百度 quota 接口的 free 字段实测等于 total（不是剩余空间），剩余空间必须用 total-used 计算
      $free = $total - $used
      if($free -lt 0){ $free = 0 }
      Set-LoginStatus ('● 已登录：{0} · 已用 {3:N2} GB / 总 {1:N2} GB · 可用 {2:N2} GB' -f $nick, ($total / 1GB), ($free / 1GB), ($used / 1GB)) '#16A34A'
    } elseif($r){
      Set-LoginStatus ('● 登录态已失效（errno={0}）：请在 AsterLink 重新登录百度网盘' -f $r.errno) '#DC2626'
    } else {
      $msg = '无返回（网络异常）'
      if($out){ $msg = $out.Substring(0, [Math]::Min(120, $out.Length)) }
      Set-LoginStatus ('● 检测失败：' + $msg) '#DC2626'
    }
  } catch {
    Set-LoginStatus ('● 检测异常：' + $_.Exception.Message) '#DC2626'
  }
}
