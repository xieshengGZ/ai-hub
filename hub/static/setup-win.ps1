param(
  [string]$Name = "windos2",
  [string]$Token = "",
  [string]$Hub = "https://nykj.store/hub"
)
$ErrorActionPreference = "Continue"
Write-Host ""
Write-Host "AIHub setup for $Name"
Write-Host ""

$h = @{ Authorization = "Bearer $Token" }
$ip = Join-Path $env:TEMP "aihub-install.ps1"
try {
  $u = "$Hub/api/host/install.ps1?name=" + [uri]::EscapeDataString($Name)
  $txt = (Invoke-WebRequest -UseBasicParsing -Headers $h -Uri $u).Content
  Set-Content -Path $ip -Value $txt -Encoding UTF8
  Write-Host "Downloaded installer. Running..."
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ip
  Write-Host "Installer exit code: $LASTEXITCODE"
} catch {
  Write-Host "Installer download failed: $_"
}

Start-Sleep -Seconds 8
$d = Join-Path $env:USERPROFILE "aihub"
$proc = Get-CimInstance Win32_Process -Filter "Name='pythonw.exe' OR Name='python.exe'" -ErrorAction SilentlyContinue |
  Where-Object { $_.CommandLine -like "*aihub*daemon.py*" }
$ok = [bool]$proc

$diag = New-Object System.Collections.Generic.List[string]
$diag.Add("name=$Name ok=$ok time=$(Get-Date -Format s)")
$diag.Add("== task ==")
$diag.Add((schtasks /Query /TN AIHubDaemon /V /FO LIST 2>&1 | Out-String))
$diag.Add("== files ==")
$diag.Add((Get-ChildItem $d -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object FullName, Length | Format-Table -AutoSize | Out-String))
$diag.Add("== daemon log ==")
$diag.Add((Get-Content (Join-Path $d "logs\daemon.out") -Tail 80 -ErrorAction SilentlyContinue | Out-String))
$diag.Add("== config (token masked) ==")
$diag.Add(((Get-Content (Join-Path $d "daemon\config.json") -Raw -ErrorAction SilentlyContinue) -replace '"token"\s*:\s*"[^"]+"','"token":"***"'))

if (-not $ok) {
  $py = if (Test-Path (Join-Path $d "py\python.exe")) { Join-Path $d "py\python.exe" } else { "python" }
  $o = Join-Path $env:TEMP "aihub-fg.out"
  $e = Join-Path $env:TEMP "aihub-fg.err"
  Remove-Item $o, $e -ErrorAction SilentlyContinue
  $diag.Add("== foreground 12s ==")
  try {
    $p = Start-Process -FilePath $py -ArgumentList "`"$(Join-Path $d 'daemon\daemon.py')`"" -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -NoNewWindow
    Start-Sleep -Seconds 12
    $alive = -not $p.HasExited
    if ($alive) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    $diag.Add("alive_after_12s=$alive exit=$($p.ExitCode)")
  } catch {
    $diag.Add("foreground failed: $_")
  }
  $diag.Add((Get-Content $o, $e -ErrorAction SilentlyContinue | Out-String))
}

$text = $diag -join "`r`n"
try {
  Invoke-RestMethod -Method Post -Uri "$Hub/api/host/win-diag-report?name=$([uri]::EscapeDataString($Name))" `
    -Headers $h -ContentType "text/plain; charset=utf-8" -Body ([Text.Encoding]::UTF8.GetBytes($text)) | Out-Null
  Write-Host "Diagnostics uploaded."
} catch {
  Write-Host "Diagnostics upload failed: $_"
}

if (-not $ok) {
  Write-Host ""
  Write-Host "Waiting for the administrator to connect (up to 30 minutes). Do not close this window."
  $deadline = (Get-Date).AddMinutes(30)
  while ((Get-Date) -lt $deadline) {
    $aliveNow = Get-CimInstance Win32_Process -Filter "Name='pythonw.exe' OR Name='python.exe'" -ErrorAction SilentlyContinue |
      Where-Object { $_.CommandLine -like "*aihub*daemon.py*" }
    if ($aliveNow) { Write-Host "daemon is now running."; $ok = $true; break }
    try {
      $n = Invoke-RestMethod -Method Post -Uri "$Hub/api/host/win-exec/next?name=$([uri]::EscapeDataString($Name))" `
        -Headers $h -ContentType "application/json" -Body "{}"
      if ($n.cmd) {
        if ($n.cmd -eq "__stop__") { Write-Host "Remote session closed."; break }
        Write-Host ""
        Write-Host "> $($n.cmd)"
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $n.cmd 2>&1 | Out-String
        Write-Host $out
        $body = @{ id = $n.id; status = "done"; output = $out } | ConvertTo-Json -Compress
        Invoke-RestMethod -Method Post -Uri "$Hub/api/host/win-exec/result" -Headers $h `
          -ContentType "application/json" -Body $body | Out-Null
      }
    } catch {}
    Start-Sleep -Seconds 2
  }
}

if ($ok) {
  Write-Host ""
  Write-Host "DONE - daemon is running. Go back to the AIHub host list."
} else {
  Write-Host ""
  Write-Host "FAILED - diagnostics uploaded. Tell the admin the host name is $Name."
}
Write-Host ""
Read-Host "Press Enter to close"
