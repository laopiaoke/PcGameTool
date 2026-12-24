# 01-Helpers：密码加解密/随机密码与基础控件工厂函数
# 本文件由主入口 PcGameTool.ps1 以 dot-source（.）方式在同一脚本作用域内加载。

function Protect-Text([string]$s){
  if(-not $s){ return '' }
  try {
    $b = [Text.Encoding]::UTF8.GetBytes($s)
    $p = [Security.Cryptography.ProtectedData]::Protect($b, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
    return [Convert]::ToBase64String($p)
  } catch { return '' }
}
function Unprotect-Text([string]$s){
  if(-not $s){ return '' }
  try {
    $b = [Convert]::FromBase64String($s)
    $p = [Security.Cryptography.ProtectedData]::Unprotect($b, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
    return [Text.Encoding]::UTF8.GetString($p)
  } catch { return '' }
}
function New-RandomPassword([int]$len = 16){
  $chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789'
  $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
  $bytes = New-Object byte[] $len
  $rng.GetBytes($bytes); $rng.Dispose()
  $sb = New-Object System.Text.StringBuilder
  for($i = 0; $i -lt $len; $i++){ [void]$sb.Append($chars[$bytes[$i] % $chars.Length]) }
  return $sb.ToString()
}

function New-Group([string]$title, $x, $y, $w, $h){
  $g = New-Object System.Windows.Forms.GroupBox
  $g.Text = $title
  $g.Location = New-Object System.Drawing.Point($x, $y)
  $g.Size = New-Object System.Drawing.Size($w, $h)
  $g.BackColor = C $Theme.PanelBg
  $g.ForeColor = C $Theme.GroupFg
  $g.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9, [System.Drawing.FontStyle]::Bold)
  $form.Controls.Add($g)
  return $g
}
function Set-Normal($c){
  $c.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
}
function New-Lbl($parent, [string]$text, $x, $y, $w = 0, $h = 20, $size = 9, $color = '#2B2F36', $bold = $false){
  $l = New-Object System.Windows.Forms.Label
  $l.Text = $text
  $l.Location = New-Object System.Drawing.Point($x, $y)
  if($w -le 0){ $l.AutoSize = $true } else { $l.Size = New-Object System.Drawing.Size($w, $h) }
  $style = [System.Drawing.FontStyle]::Regular
  if($bold){ $style = [System.Drawing.FontStyle]::Bold }
  $l.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', $size, $style)
  $l.ForeColor = C (Map-TextColor $color)
  $l.BackColor = [System.Drawing.Color]::Transparent
  $parent.Controls.Add($l)
  return $l
}
function New-Txt($parent, $x, $y, $w, $h = 26){
  $t = New-Object System.Windows.Forms.TextBox
  $t.Location = New-Object System.Drawing.Point($x, $y)
  $t.Size = New-Object System.Drawing.Size($w, $h)
  $t.BorderStyle = 'FixedSingle'
  $t.BackColor = C $Theme.InputBg
  $t.ForeColor = C $Theme.Text
  Set-Normal $t
  $parent.Controls.Add($t)
  return $t
}
function New-Btn($parent, [string]$text, $x, $y, $w, $h = 28, $accent = $false){
  $b = New-Object System.Windows.Forms.Button
  $b.Text = $text
  $b.Location = New-Object System.Drawing.Point($x, $y)
  $b.Size = New-Object System.Drawing.Size($w, $h)
  Set-Normal $b
  $b.FlatStyle = 'Flat'
  $b.UseVisualStyleBackColor = $false
  if($accent){
    $b.BackColor = C $Theme.Accent
    $b.ForeColor = C '#FFFFFF'
    $b.FlatAppearance.BorderSize = 0
    $b.FlatAppearance.MouseOverBackColor = C $Theme.Accent2
    $b.FlatAppearance.MouseDownBackColor = C $Theme.Accent2
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
  } else {
    $b.BackColor = C $Theme.BtnBg
    $b.ForeColor = C $Theme.Text
    $b.FlatAppearance.BorderColor = C $Theme.Border
    $b.FlatAppearance.MouseOverBackColor = C $Theme.BtnHover
    $b.FlatAppearance.MouseDownBackColor = C $Theme.BtnHover
    $b.FlatAppearance.BorderSize = 1
  }
  $b.UseVisualStyleBackColor = $false
  $parent.Controls.Add($b)
  return $b
}
