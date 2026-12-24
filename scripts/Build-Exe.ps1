# Build-Exe.ps1 — 将 PcGameTool 源码与模块一键打包为单文件 PcGameTool.exe
# 使用 .NET Framework 自带的 csc.exe 编译，无需安装 Visual Studio。
# 用法：powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Build-Exe.ps1

$ErrorActionPreference = 'Stop'
$ProjectDir = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$BuildDir   = Join-Path $env:TEMP ('pcgt_build_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path "$BuildDir\Modules" -Force | Out-Null

try {
  # 收集要内嵌的文件（主脚本、模块、后台脚本、7zr 等；排除 config.json/state/logs）
  $relFiles  = New-Object System.Collections.ArrayList
  $resArgs   = New-Object System.Collections.ArrayList

  $topCandidates = @('PcGameTool.ps1', 'Worker.ps1', 'GuiUpload.ps1', 'DebugPanel.ps1', '7zr.exe', 'README.txt')
  foreach($f in $topCandidates){
    $p = Join-Path $ProjectDir $f
    if(Test-Path -LiteralPath $p){
      Copy-Item -LiteralPath $p -Destination "$BuildDir\$f" -Force
      [void]$relFiles.Add($f)
      [void]$resArgs.Add(('/resource:"' + "$BuildDir\$f" + '",' + $f))
    }
  }
  $mods = @(Get-ChildItem -Path "$ProjectDir\Modules\*.ps1" | Sort-Object Name)
  foreach($m in $mods){
    $rel = 'Modules/' + $m.Name
    $dst = "$BuildDir\Modules\" + $m.Name
    Copy-Item -LiteralPath $m.FullName -Destination $dst -Force
    [void]$relFiles.Add($rel)
    [void]$resArgs.Add(('/resource:"' + $dst + '",' + $rel))
  }

  $arrStr = ($relFiles | ForEach-Object { '"' + $_ + '"' }) -join ', '
  $cs = @"
using System; using System.IO; using System.Diagnostics; using System.Reflection; using System.Windows.Forms;
static class Program {
  static readonly string[] RelFiles = { $arrStr };
  [STAThread] static void Main() {
    try {
      string exeDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
      string sub = Path.Combine(exeDir, "PcGameTool"); string baseDir = exeDir;
      if (Directory.Exists(sub) && (File.Exists(Path.Combine(sub, "PcGameTool.ps1")) || File.Exists(Path.Combine(sub, "config.json")))) baseDir = sub;
      Directory.CreateDirectory(baseDir);
      foreach (string rel in RelFiles) Extract(rel, Path.Combine(baseDir, rel.Replace('/', '\\')));
      string ps = Path.Combine(baseDir, "PcGameTool.ps1");
      ProcessStartInfo psi = new ProcessStartInfo("powershell.exe", "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + ps + "\"");
      psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.WorkingDirectory = baseDir; Process.Start(psi);
    } catch (Exception ex) { MessageBox.Show("启动失败：" + ex.Message, "PcGameTool"); }
  }
  static void Extract(string logicalName, string dest) {
    try {
      string dir = Path.GetDirectoryName(dest);
      if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
      Assembly asm = Assembly.GetExecutingAssembly();
      using (Stream rs = asm.GetManifestResourceStream(logicalName)) {
        if (rs == null) return; byte[] data;
        using (MemoryStream ms = new MemoryStream()) { rs.CopyTo(ms); data = ms.ToArray(); }
        bool needWrite = true;
        try { if (File.Exists(dest)) { byte[] old = File.ReadAllBytes(dest); if (old.Length == data.Length) { bool same = true; for (int i = 0; i < data.Length; i++) { if (old[i] != data[i]) { same = false; break; } } needWrite = !same; } } } catch { needWrite = true; }
        if (needWrite) { string tmp = dest + ".new"; File.WriteAllBytes(tmp, data); try { if (File.Exists(dest)) File.Delete(dest); File.Move(tmp, dest); } catch { try { File.Copy(tmp, dest, true); } catch {} try { if (File.Exists(tmp)) File.Delete(tmp); } catch {} } }
      }
    } catch {}
  }
}
"@
  [IO.File]::WriteAllText("$BuildDir\Launcher.cs", $cs, (New-Object System.Text.UTF8Encoding($true)))

  $csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  if(-not (Test-Path -LiteralPath $csc)){ $csc = 'C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe' }
  if(-not (Test-Path -LiteralPath $csc)){ throw '未找到系统自带的 .NET Framework csc.exe 编译器' }

  $allArgs = @('/nologo', '/target:winexe', '/optimize+', '/platform:anycpu', "/out:$BuildDir\PcGameTool.exe", '/r:System.dll', '/r:System.Windows.Forms.dll', '/r:System.Drawing.dll') + $resArgs + @("$BuildDir\Launcher.cs")
  Push-Location $BuildDir
  try { & $csc $allArgs; $code = $LASTEXITCODE } finally { Pop-Location }
  if($code -ne 0){ throw "csc.exe 编译失败，退出码 $code" }

  $outExe = Join-Path $ProjectDir 'PcGameTool.exe'
  Copy-Item -LiteralPath "$BuildDir\PcGameTool.exe" -Destination $outExe -Force
  Write-Output ("Build succeeded: " + $outExe + " (" + (Get-Item -LiteralPath $outExe).Length + " bytes)")
} finally {
  Remove-Item -LiteralPath $BuildDir -Recurse -Force -ErrorAction SilentlyContinue
}
