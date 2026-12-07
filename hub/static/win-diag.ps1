$ErrorActionPreference = "Continue"
$d = Join-Path $env:USERPROFILE "aihub"
$rep = Join-Path ([Environment]::GetFolderPath("Desktop")) "aihub-diag.txt"
"AIHub Windows 诊断  $(Get-Date -Format s)" | Out-File $rep -Encoding UTF8
"== 系统 ==" | Out-File $rep -Append -Encoding UTF8
(Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, BuildNumber | Format-List | Out-String) | Out-File $rep -Append -Encoding UTF8
"== 文件 ==" | Out-File $rep -Append -Encoding UTF8
(Get-ChildItem $d -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object FullName, Length | Format-Table -AutoSize | Out-String) | Out-File $rep -Append -Encoding UTF8
"== 任务 ==" | Out-File $rep -Append -Encoding UTF8
(schtasks /Query /TN AIHubDaemon /V /FO LIST 2>&1 | Out-String) | Out-File $rep -Append -Encoding UTF8
"== 日志 ==" | Out-File $rep -Append -Encoding UTF8
(Get-Content (Join-Path $d "logs\daemon.out") -Tail 60 -ErrorAction SilentlyContinue | Out-String) | Out-File $rep -Append -Encoding UTF8
"== config（token 已打码）==" | Out-File $rep -Append -Encoding UTF8
((Get-Content (Join-Path $d "daemon\config.json") -Raw -ErrorAction SilentlyContinue) -replace '"token"\s*:\s*"[^"]+"','"token":"***"') | Out-File $rep -Append -Encoding UTF8

schtasks /End /TN AIHubDaemon 2>$null | Out-Null
Get-CimInstance Win32_Process -Filter "Name='python.exe' OR Name='pythonw.exe'" -ErrorAction SilentlyContinue |
  Where-Object { $_.CommandLine -like "*aihub*daemon.py*" } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 2

$py = if (Test-Path (Join-Path $d "py\python.exe")) { Join-Path $d "py\python.exe" } else { "python" }
"== python ==" | Out-File $rep -Append -Encoding UTF8
(& $py --version 2>&1 | Out-String) | Out-File $rep -Append -Encoding UTF8
"== 前台运行 15 秒 ==" | Out-File $rep -Append -Encoding UTF8
$o = Join-Path $env:TEMP "aihub-fg.out"
$e = Join-Path $env:TEMP "aihub-fg.err"
Remove-Item $o, $e -ErrorAction SilentlyContinue
$p = Start-Process -FilePath $py -ArgumentList "`"$(Join-Path $d 'daemon\daemon.py')`"" -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -NoNewWindow
Start-Sleep -Seconds 15
$alive = -not $p.HasExited
if ($alive) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
"alive_after_15s=$alive exit=$($p.ExitCode)" | Out-File $rep -Append -Encoding UTF8
(Get-Content $o, $e -ErrorAction SilentlyContinue | Out-String) | Out-File $rep -Append -Encoding UTF8
Start-Process notepad.exe $rep
