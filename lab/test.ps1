param([string]$Dist, [string]$NewVer, [string]$NextVer)
$ErrorActionPreference = 'Stop'
$out = New-Item -ItemType Directory -Force (Join-Path $PWD 'out')
$results = [System.Collections.Generic.List[object]]::new()
$PF = $env:ProgramFiles; $OLD = "$PF\Breeze"; $NEW = "$PF\CoreData"; $CFG = "$env:ProgramData\Breeze"
function Check($scenario, $name, $ok, $detail = '') {
  $results.Add([pscustomobject]@{ Escenario = $scenario; Prueba = $name; Ok = [bool]$ok; Detalle = "$detail" })
  Write-Host ("[{0}] {1} :: {2} {3}" -f $(if ($ok) { 'PASA' } else { 'FALLA' }), $scenario, $name, $detail)
}
function Msi($arguments, $log) {
  $p = Start-Process msiexec.exe -ArgumentList "$arguments /qn /norestart /l*v `"$out\$log`"" -Wait -PassThru
  return $p.ExitCode
}
function Arp { Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
  Where-Object { $_.DisplayName -like 'Breeze Agent*' -or $_.DisplayName -like 'CoreData*' } | Select-Object DisplayName, DisplayVersion, Publisher, PSChildName }
function Svc($n) { Get-CimInstance Win32_Service -Filter "Name='$n'" -ErrorAction SilentlyContinue }
function TaskExe { try { (Get-ScheduledTask -TaskPath '\Breeze\' -TaskName AgentUserHelper -ErrorAction Stop).Actions[0].Execute } catch { '' } }
function Snapshot($label) {
  $s = [ordered]@{ etiqueta = $label; programas = @(Arp); agente = (Svc BreezeAgent | Select-Object Name, DisplayName, State, StartMode, PathName)
    vigilante = (Svc BreezeWatchdog | Select-Object Name, DisplayName, State, StartMode, PathName); tarea = (TaskExe)
    carpetaVieja = @(Get-ChildItem $OLD -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    carpetaNueva = @(Get-ChildItem $NEW -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }) }
  $s | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $out "estado-$label.json")
  Write-Host "--- estado $label ---"; Write-Host ($s | ConvertTo-Json -Depth 5)
}
function WaitRunning($n, $sec = 60) { for ($i = 0; $i -lt $sec; $i += 2) { if ((Svc $n).State -eq 'Running') { return $true }; Start-Sleep 2 }; return $false }
function IdHash { (Get-FileHash "$CFG\agent.yaml").Hash + (Get-FileHash "$CFG\secrets.yaml").Hash }
function FakeIdentity {
  Stop-Service BreezeWatchdog, BreezeAgent -Force -ErrorAction SilentlyContinue
  Start-Sleep 3
  $existing = if (Test-Path "$CFG\agent.yaml") { Get-Content "$CFG\agent.yaml" -Raw } else { '' }
  Set-Content (Join-Path $out 'agent-yaml-original.txt') $existing
  @"
agent_id: "11111111-2222-3333-4444-555555555555"
org_id: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
site_id: "99999999-8888-7777-6666-555555555555"
server_url: https://rmm.laboratorio.invalid
heartbeat_interval_seconds: 60
metrics_interval_seconds: 30
"@ | Set-Content "$CFG\agent.yaml" -Encoding ascii
  "auth_token: `"brz_laboratorio_$([guid]::NewGuid().ToString('N'))`"" | Set-Content "$CFG\secrets.yaml" -Encoding ascii
  Start-Service BreezeAgent -ErrorAction SilentlyContinue; Start-Service BreezeWatchdog -ErrorAction SilentlyContinue
}
function CommonNewChecks($sc, $ver) {
  $a = @(Arp)
  Check $sc 'Programas muestra solo CoreData Agent' ($a.Count -eq 1 -and $a[0].DisplayName -eq 'CoreData Agent') (($a | ForEach-Object { "$($_.DisplayName) $($_.DisplayVersion)" }) -join '; ')
  Check $sc "version $ver" ($a.Count -ge 1 -and $a[0].DisplayVersion -like "$ver*") $a[0].DisplayVersion
  Check $sc 'editor Coredata LLC' ($a.Count -ge 1 -and $a[0].Publisher -eq 'Coredata LLC') $a[0].Publisher
  foreach ($f in 'breeze-agent.exe', 'breeze-watchdog.exe', 'breeze-user-helper.exe', 'breeze-backup.exe') { Check $sc "existe CoreData\$f" (Test-Path "$NEW\$f") }
  Check $sc 'no queda la carpeta Program Files\Breeze' (-not (Test-Path $OLD)) ((Get-ChildItem $OLD -Recurse -ErrorAction SilentlyContinue | ForEach-Object Name) -join ',')
  $ag = Svc BreezeAgent; $wd = Svc BreezeWatchdog
  Check $sc 'servicio del agente apunta a CoreData' ($ag -and $ag.PathName -like "*\CoreData\breeze-agent.exe*") $ag.PathName
  Check $sc 'servicio del vigilante apunta a CoreData' ($wd -and $wd.PathName -like "*\CoreData\breeze-watchdog.exe*") $wd.PathName
  Check $sc 'nombre visible del servicio = CoreData Agent' ($ag.DisplayName -eq 'CoreData Agent') $ag.DisplayName
  Check $sc 'nombre visible del vigilante = CoreData Watchdog' ($wd.DisplayName -eq 'CoreData Watchdog') $wd.DisplayName
  Check $sc 'tarea programada apunta a CoreData' ((TaskExe) -like "*\CoreData\breeze-user-helper.exe*") (TaskExe)
  $vi = (Get-Item "$NEW\breeze-agent.exe").VersionInfo
  Check $sc 'propiedades del programa dicen CoreData' ($vi.ProductName -eq 'CoreData Agent') $vi.ProductName
}
function RunMigration($sc) {
  $work = "$env:ProgramData\BreezeMigration"
  if (Test-Path $work) { Remove-Item $work -Recurse -Force }
  New-Item -ItemType Directory $work | Out-Null
  Copy-Item "$Dist\coredata-$NewVer.msi" "$work\breeze-agent.msi"
  $env:BREEZE_PARAM_MSI_URL = 'https://descarga.laboratorio.invalid/coredata.msi'
  $env:BREEZE_PARAM_MSI_SHA256 = (Get-FileHash "$work\breeze-agent.msi").Hash
  & icacls.exe $work /setowner 'BUILTIN\Administrators' /T /C | Out-Null
  # Windows PowerShell 5.1 lanzado desde pwsh 7 hereda rutas de modulos incompatibles; el agente real no pasa por pwsh.
  $savedModulePath = $env:PSModulePath
  $env:PSModulePath = [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine')
  $p = Start-Process powershell.exe -ArgumentList "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$PWD\migrar-a-coredata.ps1`"" -Wait -PassThru -RedirectStandardOutput "$out\$sc-etapa1.txt"
  $env:PSModulePath = $savedModulePath
  Check $sc 'etapa 1 termina bien (codigo 0)' ($p.ExitCode -eq 0) $p.ExitCode
  Write-Host (Get-Content "$out\$sc-etapa1.txt" -Raw)
  $done = $false
  for ($i = 0; $i -lt 150; $i++) {
    Start-Sleep 4
    $l = Get-Content "$work\migration.log" -Raw -ErrorAction SilentlyContinue
    if (-not $l -and $i -gt 5) { break }
    if ($l -match 'edition migration complete|already installed') { $done = $true; break }
    if ($l -match 'FATAL|FAILED|NOT running|aborting|uninstall failed') { break }
  }
  Copy-Item "$work\migration.log" "$out\$sc-migration.log" -ErrorAction SilentlyContinue
  Copy-Item "$work\install.log" "$out\$sc-install.log" -ErrorAction SilentlyContinue
  Copy-Item "$work\uninstall.log" "$out\$sc-uninstall.log" -ErrorAction SilentlyContinue
  Write-Host (Get-Content "$work\migration.log" -Raw -ErrorAction SilentlyContinue)
  Check $sc 'la migracion llega al final' $done
  Check $sc 'no quedan copias de credenciales en la carpeta de trabajo' (-not (Test-Path "$work\cfg-backup"))
}

try {
  # ---------- A. instalacion nueva ----------
  $rc = Msi "/i `"$Dist\coredata-$NewVer.msi`"" 'A-install.log'
  Check 'A instalacion nueva' 'msiexec termina bien' ($rc -in 0, 3010) $rc
  Snapshot 'A'
  CommonNewChecks 'A instalacion nueva' $NewVer
  FakeIdentity; $h0 = IdHash
  Check 'A instalacion nueva' 'el agente queda en ejecucion' (WaitRunning BreezeAgent) (Svc BreezeAgent).State
  Check 'A instalacion nueva' 'el vigilante queda en ejecucion' (WaitRunning BreezeWatchdog) (Svc BreezeWatchdog).State

  # ---------- B. actualizacion CoreData -> CoreData ----------
  $rc = Msi "/i `"$Dist\coredata-$NextVer.msi`"" 'B-upgrade.log'
  Check 'B actualizacion por instalador' 'msiexec termina bien' ($rc -in 0, 3010) $rc
  Snapshot 'B'
  CommonNewChecks 'B actualizacion por instalador' $NextVer
  Check 'B actualizacion por instalador' 'conserva el registro del equipo' ((IdHash) -eq $h0)
  Check 'B actualizacion por instalador' 'el agente vuelve a ejecutarse' (WaitRunning BreezeAgent) (Svc BreezeAgent).State
  Check 'B actualizacion por instalador' 'el vigilante vuelve a ejecutarse' (WaitRunning BreezeWatchdog) (Svc BreezeWatchdog).State

  # ---------- C. desinstalacion ----------
  $code = (Arp | Select-Object -First 1).PSChildName
  $rc = Msi "/x $code" 'C-uninstall.log'
  Check 'C desinstalacion' 'msiexec termina bien' ($rc -in 0, 3010) $rc
  Snapshot 'C'
  Check 'C desinstalacion' 'desaparece de Programas' (@(Arp).Count -eq 0)
  Check 'C desinstalacion' 'servicios eliminados' (-not (Svc BreezeAgent) -and -not (Svc BreezeWatchdog))
  Check 'C desinstalacion' 'carpeta CoreData eliminada' (-not (Test-Path $NEW)) ((Get-ChildItem $NEW -Recurse -ErrorAction SilentlyContinue | ForEach-Object Name) -join ',')
  Check 'C desinstalacion' 'credenciales eliminadas' (-not (Test-Path "$CFG\secrets.yaml"))

  foreach ($round in 'D', 'J') {
    $withSwap = ($round -eq 'D')
    $sc = if ($withSwap) { 'D-G equipo Breeze: actualizacion automatica y luego migracion' } else { 'J equipo Breeze: migracion directa' }
    # ---------- instalar el agente oficial sin marca ----------
    $rc = Msi "/i `"$Dist\oficial.msi`"" "$round-oficial.log"
    Check $sc 'instala el agente oficial 0.134.0' ($rc -in 0, 3010) $rc
    FakeIdentity; $h0 = IdHash
    Snapshot "$round-oficial"
    $a = @(Arp)
    Check $sc 'punto de partida: Breeze Agent (Self-Hosted) en carpeta Breeze' ($a.Count -eq 1 -and $a[0].DisplayName -eq 'Breeze Agent (Self-Hosted)' -and (Test-Path "$OLD\breeze-agent.exe")) $a[0].DisplayName
    Check $sc 'agente oficial en ejecucion' (WaitRunning BreezeAgent) (Svc BreezeAgent).State

    if ($withSwap) {
      # ---------- E. el instalador CoreData directo debe negarse ----------
      $rc = Msi "/i `"$Dist\coredata-$NewVer.msi`"" 'E-directo.log'
      Check 'E instalador directo sobre Breeze' 'se niega a instalar (no rompe nada)' ($rc -notin 0, 3010) $rc
      Check 'E instalador directo sobre Breeze' 'el equipo queda como estaba' ((@(Arp).Count -eq 1) -and (Test-Path "$OLD\breeze-agent.exe") -and -not (Test-Path $NEW) -and ((IdHash) -eq $h0))
      Start-Service BreezeAgent, BreezeWatchdog -ErrorAction SilentlyContinue
      Check 'E instalador directo sobre Breeze' 'el agente sigue en ejecucion' (WaitRunning BreezeAgent) (Svc BreezeAgent).State

      # ---------- F. simular la actualizacion automatica (cambia los .exe en la carpeta vieja) ----------
      $scF = 'F programas CoreData dentro de la carpeta Breeze'
      & sc.exe failure BreezeAgent reset= 0 actions= '""' | Out-Null; & sc.exe failure BreezeWatchdog reset= 0 actions= '""' | Out-Null
      Stop-Service BreezeWatchdog, BreezeAgent -Force -ErrorAction SilentlyContinue; Start-Sleep 3
      Get-Process breeze-agent, breeze-watchdog, breeze-user-helper, breeze-backup -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 2
      foreach ($f in 'agent', 'watchdog', 'user-helper', 'backup') { Copy-Item "$Dist\breeze-$f.exe" "$OLD\breeze-$f.exe" -Force }
      Start-Service BreezeAgent; Start-Service BreezeWatchdog
      Check $scF 'el agente arranca desde la carpeta vieja' (WaitRunning BreezeAgent) (Svc BreezeAgent).PathName
      Check $scF 'el vigilante arranca desde la carpeta vieja' (WaitRunning BreezeWatchdog) (Svc BreezeWatchdog).PathName
      $o = & "$OLD\breeze-watchdog.exe" service install 2>&1 | Out-String
      Set-Content "$out\F-watchdog-service-install.txt" $o; Write-Host $o
      Check $scF 'el vigilante reconoce la carpeta vieja (no crea Program Files\CoreData)' (-not (Test-Path $NEW)) $o.Trim().Split("`n")[-1]
      Check $scF 'el servicio del vigilante sigue apuntando a Breeze' ((Svc BreezeWatchdog).PathName -like "*\Breeze\breeze-watchdog.exe*") (Svc BreezeWatchdog).PathName
      Start-Service BreezeWatchdog -ErrorAction SilentlyContinue
      Start-Sleep 45
      Check $scF 'tras 45 s el agente sigue en ejecucion' ((Svc BreezeAgent).State -eq 'Running') (Svc BreezeAgent).State
      Check $scF 'tras 45 s el vigilante sigue en ejecucion' ((Svc BreezeWatchdog).State -eq 'Running') (Svc BreezeWatchdog).State
      Check $scF 'conserva el registro del equipo' ((IdHash) -eq $h0)
      Copy-Item "$CFG\logs" "$out\F-logs" -Recurse -ErrorAction SilentlyContinue
      Snapshot 'F'
    }

    # ---------- G / J. migracion con el script ----------
    RunMigration $round
    Snapshot "$round-migrado"
    CommonNewChecks $sc $NewVer
    Check $sc 'conserva el registro del equipo (agent.yaml y secrets.yaml identicos)' ((Test-Path "$CFG\secrets.yaml") -and ((IdHash) -eq $h0))
    Check $sc 'el agente queda en ejecucion' (WaitRunning BreezeAgent) (Svc BreezeAgent).State
    Check $sc 'el vigilante queda en ejecucion' (WaitRunning BreezeWatchdog) (Svc BreezeWatchdog).State

    if ($withSwap) {
      # ---------- H. repetir la migracion no hace dano ----------
      $before = (Svc BreezeAgent).ProcessId
      RunMigration 'H'
      Check 'H repetir la migracion' 'no toca nada (mismo proceso del agente)' ((Svc BreezeAgent).ProcessId -eq $before -and (IdHash) -eq $h0)
    }
    Copy-Item "$CFG\logs" "$out\$round-logs" -Recurse -ErrorAction SilentlyContinue
    $code = (Arp | Select-Object -First 1).PSChildName
    $rc = Msi "/x $code" "$round-limpieza.log"
    Check $sc 'desinstalacion final limpia' (($rc -in 0, 3010) -and @(Arp).Count -eq 0 -and -not (Svc BreezeAgent) -and -not (Test-Path $NEW)) $rc
  }
} catch {
  Check 'ERROR' 'el laboratorio se detuvo' $false "$($_.Exception.Message) @ $($_.InvocationInfo.PositionMessage)"
  Snapshot 'error'
} finally {
  $results | Export-Csv (Join-Path $out 'resultados.csv') -NoTypeInformation -Encoding UTF8
  $fail = @($results | Where-Object { -not $_.Ok })
  $md = "## Resultados: $($results.Count - $fail.Count) pasan, $($fail.Count) fallan`n`n| Escenario | Prueba | Resultado | Detalle |`n|---|---|---|---|`n"
  foreach ($r in $results) { $md += "| $($r.Escenario) | $($r.Prueba) | $(if ($r.Ok) { 'PASA' } else { '**FALLA**' }) | $(($r.Detalle -replace '\|','/' -replace "`r?`n",' ')) |`n" }
  if ($env:GITHUB_STEP_SUMMARY) { $md | Add-Content $env:GITHUB_STEP_SUMMARY }
  Write-Host "TOTAL: $($results.Count - $fail.Count) pasan, $($fail.Count) fallan"
  if ($fail.Count) { exit 1 }
}
