# 02-Layout：主窗体、四张设置卡片、操作按钮、进度条与日志框
# 本文件由主入口 PcGameTool.ps1 以 dot-source（.）方式在同一脚本作用域内加载。

$form = New-Object System.Windows.Forms.Form
$form.Text = 'PC游戏 · 加密压缩与百度网盘上传工具'
$form.ClientSize = New-Object System.Drawing.Size(1040, 960)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.BackColor = C $Theme.FormBg
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)

# ---- 组1 目标路径
$gbPath = New-Group '1  目标路径' 16 18 1008 166
[void](New-Lbl $gbPath '游戏目录根路径（每个子文件夹 = 一个游戏）' 24 31)
$txtSource = New-Txt $gbPath 376 27 504 26
$btnBrowseSource = New-Btn $gbPath '浏览...' 890 26 100 28
[void](New-Lbl $gbPath '压缩包存放目录' 24 67)
$txtOutput = New-Txt $gbPath 376 63 504 26
$btnBrowseOutput = New-Btn $gbPath '浏览...' 890 62 100 28
[void](New-Lbl $gbPath '文析助手程序路径' 24 103)
$txtAsterExe = New-Txt $gbPath 376 99 460 26
$txtAsterExe.Text = 'C:\APP\AsterLink\asterlink.exe'
$btnBrowseAsterExe = New-Btn $gbPath '浏览...' 842 98 74 28
$btnOpenAster = New-Btn $gbPath '打开' 920 98 70 28
$lblScan = New-Lbl $gbPath '尚未选择游戏根目录' 24 136 724 20 8.5 '#6B7280'
$btnRefresh = New-Btn $gbPath '刷新列表' 756 130 84 26
$btnSelAll = New-Btn $gbPath '全选' 846 130 68 26
$btnSelNone = New-Btn $gbPath '全不选' 920 130 68 26

# ---- 组2 上传方式
$gbUpload = New-Group '2  上传方式' 16 192 1008 136
$radioA = New-Object System.Windows.Forms.RadioButton
$radioA.Text = 'A. 复用文析助手登录态，直传网盘（推荐）'
$radioA.Location = New-Object System.Drawing.Point(24, 26)
$radioA.AutoSize = $true
$radioA.Checked = $true
Set-Normal $radioA
Set-DarkToggle $radioA
$gbUpload.Controls.Add($radioA)
$radioB = New-Object System.Windows.Forms.RadioButton
$radioB.Text = 'B. 仅压缩，不上传（之后可切回 A 继续上传）'
$radioB.Location = New-Object System.Drawing.Point(24, 58)
$radioB.AutoSize = $true
Set-Normal $radioB
Set-DarkToggle $radioB
$gbUpload.Controls.Add($radioB)
$chkGuiFallback = New-Object System.Windows.Forms.CheckBox
$chkGuiFallback.Text = 'CK 失败时改用文析助手界面保底上传（仅百度网盘）'
$chkGuiFallback.Location = New-Object System.Drawing.Point(24, 92)
$chkGuiFallback.AutoSize = $true
$chkGuiFallback.Checked = $true
Set-Normal $chkGuiFallback
Set-DarkToggle $chkGuiFallback
$gbUpload.Controls.Add($chkGuiFallback)
[void](New-Lbl $gbUpload '网盘' 404 34)
$cboProvider = New-Object System.Windows.Forms.ComboBox
$cboProvider.Location = New-Object System.Drawing.Point(446, 30)
$cboProvider.Size = New-Object System.Drawing.Size(190, 26)
$cboProvider.DropDownStyle = 'DropDownList'
Set-Normal $cboProvider
Set-DarkCombo $cboProvider
$gbUpload.Controls.Add($cboProvider)
$btnCheckLogin = New-Btn $gbUpload '刷新登录态' 644 29 100 28
[void](New-Lbl $gbUpload '网盘目录' 404 66)
$txtRemote = New-Txt $gbUpload 472 62 280 26
$txtRemote.Text = 'PC游戏（值得游玩的）'
$lblLoginStatus = New-Lbl $gbUpload '● 未检测登录态' 404 94 592 20 8.5 '#6B7280'

# ---- 组3 压缩密码
$gbZip = New-Group '3  压缩密码设置' 16 336 1008 104
[void](New-Lbl $gbZip '解压密码' 24 34)
$txtPwd = New-Txt $gbZip 98 30 220 26
$txtPwd.UseSystemPasswordChar = $true
$chkShow = New-Object System.Windows.Forms.CheckBox
$chkShow.Text = '显示'
$chkShow.Location = New-Object System.Drawing.Point(326, 33)
$chkShow.AutoSize = $true
Set-Normal $chkShow
Set-DarkToggle $chkShow
$gbZip.Controls.Add($chkShow)
$btnGen = New-Btn $gbZip '随机生成' 386 29 88 28
[void](New-Lbl $gbZip '压缩等级' 496 34)
$cboLevel = New-Object System.Windows.Forms.ComboBox
$cboLevel.Location = New-Object System.Drawing.Point(566, 30)
$cboLevel.Size = New-Object System.Drawing.Size(122, 26)
$cboLevel.DropDownStyle = 'DropDownList'
Set-Normal $cboLevel
Set-DarkCombo $cboLevel
[void]$cboLevel.Items.AddRange([string[]]@('快速 (推荐)', '存储 (最快)', '标准 (较慢)'))
$cboLevel.SelectedIndex = 0
$gbZip.Controls.Add($cboLevel)
[void](New-Lbl $gbZip '分卷大小' 702 34)
$cboVol = New-Object System.Windows.Forms.ComboBox
$cboVol.Location = New-Object System.Drawing.Point(772, 30)
$cboVol.Size = New-Object System.Drawing.Size(216, 26)
$cboVol.DropDownStyle = 'DropDownList'
Set-Normal $cboVol
Set-DarkCombo $cboVol
[void]$cboVol.Items.AddRange([string[]]@('3900 MB (推荐)', '1900 MB', '不限制 (不推荐)'))
$cboVol.SelectedIndex = 0
$gbZip.Controls.Add($cboVol)
[void](New-Lbl $gbZip '7z AES-256 加密且加密文件名；密码作用于全部压缩包，请务必牢记（忘记无法恢复）。允许符号，不能含英文双引号。' 24 74 960 20 8.5 '#6B7280')

# ---- 组4 上传后处理
$gbAfter = New-Group '4  上传后处理' 16 446 1008 100
$chkDelete = New-Object System.Windows.Forms.CheckBox
$chkDelete.Text = '上传并校验成功后，自动删除本地压缩包'
$chkDelete.Location = New-Object System.Drawing.Point(24, 30)
$chkDelete.AutoSize = $true
Set-Normal $chkDelete
Set-DarkToggle $chkDelete
$gbAfter.Controls.Add($chkDelete)
[void](New-Lbl $gbAfter '（源游戏目录始终不会被改动；已压缩/已上传的游戏重启会自动跳过）' 380 33 600 20 8.5 '#6B7280')
[void](New-Lbl $gbAfter '校验方式：每个 4MB 分片上传时与百度返回 MD5 逐块比对，完成后核对网盘文件名/大小/路径，全程不重新下载。' 24 64 960 22 8.5 '#6B7280')

# ---- 操作区
$btnStart = New-Btn $form '开始执行' 16 556 150 42 $true
$btnStart.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10, [System.Drawing.FontStyle]::Bold)
$btnStop = New-Btn $form '停止' 178 556 110 42
$btnStop.Enabled = $false
$lblStatus = New-Lbl $form '就绪' 310 568 520 24 9.5 '#2B2F36' $true
$lblSpeed = New-Lbl $form '上传速度：--' 840 570 184 22 9 '#9AA3B2' $true
$lblSpeed.TextAlign = 'MiddleRight'
$script:ProgValue = 0
$prog = New-Object System.Windows.Forms.Panel
$prog.Location = New-Object System.Drawing.Point(16, 610)
$prog.Size = New-Object System.Drawing.Size(1008, 26)
$prog.BackColor = C '#0E1117'
try {
  $pdb = [System.Windows.Forms.Control].GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'NonPublic,Instance')
  if($pdb){ $pdb.SetValue($prog, $true, $null) }
} catch {}
$prog.Add_Paint({
  param($sender, $e)
  $g = $e.Graphics
  $w = $sender.ClientSize.Width; $h = $sender.ClientSize.Height
  $val = [double]$script:ProgValue
  if($val -lt 0){ $val = 0 }
  if($val -gt 100){ $val = 100 }
  $fillW = [int]($w * $val / 100.0)
  if($fillW -gt 0){
    $rect = New-Object System.Drawing.Rectangle(0, 0, $fillW, $h)
    $br = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, (C '#2F6BFF'), (C '#38BDF8'), 0)
    $g.FillRectangle($br, $rect)
    $br.Dispose()
  }
  $pen = New-Object System.Drawing.Pen((C '#2A3140'), 1)
  $g.DrawRectangle($pen, 0, 0, $w - 1, $h - 1)
  $pen.Dispose()
  $font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
  $txt = ('{0}%' -f [int][Math]::Round($val))
  $flags = [System.Windows.Forms.TextFormatFlags]::HorizontalCenter -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter
  [System.Windows.Forms.TextRenderer]::DrawText($g, $txt, $font, (New-Object System.Drawing.Rectangle(0, 0, $w, $h)), (C '#FFFFFF'), $flags)
  $font.Dispose()
})
$form.Controls.Add($prog)
function Set-Progress([double]$v){
  if($v -lt 0){ $v = 0 }
  if($v -gt 100){ $v = 100 }
  $iv = [int][Math]::Round($v)
  if($script:ProgValue -ne $iv){ $script:ProgValue = $iv; $prog.Invalidate() }
}

$logBox = New-Object System.Windows.Forms.TextBox
$logBox.Location = New-Object System.Drawing.Point(644, 642)
$logBox.Size = New-Object System.Drawing.Size(368, 300)
$logBox.Multiline = $true
$logBox.ReadOnly = $true
$logBox.BackColor = C '#0F1116'
$logBox.ForeColor = C '#D6DAE2'
$logBox.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)
$logBox.BorderStyle = 'FixedSingle'
$logBox.WordWrap = $true
$logBox.ScrollBars = 'None'
$form.Controls.Add($logBox)
