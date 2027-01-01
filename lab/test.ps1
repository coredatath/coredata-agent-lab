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
function TaskExe($folder = 'CoreData') { try { (Get-ScheduledTask -TaskPath "\$folder\" -TaskName AgentUserHelper -ErrorAction Stop).Actions[0].Execute } catch { '' } }
function Snapshot($label) {
  $s = [ordered]@{ etiqueta = $label; programas = @(Arp)
    servicios = @('CoreDataAgent', 'CoreDataWatchdog', 'BreezeAgent', 'BreezeWatchdog' | ForEach-Object { Svc $_ } | Select-Object Name, DisplayName, State, StartMode, PathName)
    tarea = (TaskExe); tareaVieja = (TaskExe 'Breeze')
    procesos = @(Get-Process | Where-Object { $_.Name -like 'breeze-*' -or $_.Name -like 'coredata-*' } | ForEach-Object { $_.Name })
    carpetaVieja = @(Get-ChildItem $OLD -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    carpetaNueva = @(Get-ChildItem $NEW -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }) }
  $s | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $out "estado-$label.json")
  Write-Host "--- estado $label ---"; Write-Host ($s | ConvertTo-Json -Depth 5)
}
function WaitRunning($n, $sec = 60) { for ($i = 0; $i -lt $sec; $i += 2) { if ((Svc $n).State -eq 'Running') { return $true }; Start-Sleep 2 }; return $false }
function IdHash { (Get-FileHash "$CFG\agent.yaml").Hash + (Get-FileHash "$CFG\secrets.yaml").Hash }
function FakeIdentity($pre = 'CoreData') {
  Stop-Service "${pre}Watchdog", "${pre}Agent" -Force -ErrorAction SilentlyContinue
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
  Start-Service "${pre}Agent" -ErrorAction SilentlyContinue; Start-Service "${pre}Watchdog" -ErrorAction SilentlyContinue
}
function CommonNewChecks($sc, $ver) {
  $a = @(Arp)
  Check $sc 'Programas muestra solo CoreData RMM' ($a.Count -eq 1 -and $a[0].DisplayName -eq 'CoreData RMM') (($a | ForEach-Object { "$($_.DisplayName) $($_.DisplayVersion)" }) -join '; ')
  Check $sc "version $ver" ($a.Count -ge 1 -and $a[0].DisplayVersion -like "$ver*") $a[0].DisplayVersion
  Check $sc 'editor Coredata LLC' ($a.Count -ge 1 -and $a[0].Publisher -eq 'Coredata LLC') $a[0].Publisher
  foreach ($f in 'coredata-agent.exe', 'coredata-watchdog.exe', 'coredata-user-helper.exe', 'coredata-backup.exe') { Check $sc "existe CoreData\$f" (Test-Path "$NEW\$f") }
  $viejos = @(Get-ChildItem $NEW -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'breeze-*.exe' } | ForEach-Object Name)
  Check $sc 'ningun programa se llama breeze-*.exe' ($viejos.Count -eq 0) ($viejos -join ',')
  Check $sc 'no queda la carpeta Program Files\Breeze' (-not (Test-Path $OLD)) ((Get-ChildItem $OLD -Recurse -ErrorAction SilentlyContinue | ForEach-Object Name) -join ',')
  $ag = Svc CoreDataAgent; $wd = Svc CoreDataWatchdog
  Check $sc 'servicio CoreDataAgent apunta a coredata-agent.exe' ($ag -and $ag.PathName -like "*\CoreData\coredata-agent.exe*") $ag.PathName
  Check $sc 'servicio CoreDataWatchdog apunta a coredata-watchdog.exe' ($wd -and $wd.PathName -like "*\CoreData\coredata-watchdog.exe*") $wd.PathName
  Check $sc 'no quedan servicios BreezeAgent ni BreezeWatchdog' (-not (Svc BreezeAgent) -and -not (Svc BreezeWatchdog))
  Check $sc 'nombre visible del servicio = CoreData RMM' ($ag.DisplayName -eq 'CoreData RMM') $ag.DisplayName
  Check $sc 'nombre visible del vigilante = CoreData RMM Watchdog' ($wd.DisplayName -eq 'CoreData RMM Watchdog') $wd.DisplayName
  Check $sc 'tarea programada en \CoreData\ apunta a coredata-user-helper.exe' ((TaskExe) -like "*\CoreData\coredata-user-helper.exe*") (TaskExe)
  Check $sc 'no queda la tarea vieja en \Breeze\' ((TaskExe 'Breeze') -eq '') (TaskExe 'Breeze')
  $vi = (Get-Item "$NEW\coredata-agent.exe").VersionInfo
  Check $sc 'propiedades del programa dicen CoreData' ($vi.ProductName -eq 'CoreData RMM') $vi.ProductName
  try {
    Add-Type -AssemblyName System.Drawing
    $ic = [System.Drawing.Icon]::ExtractAssociatedIcon("$NEW\coredata-agent.exe")
    $ic.ToBitmap().Save((Join-Path $out 'icono-agente.png'), [System.Drawing.Imaging.ImageFormat]::Png)
    $px = $ic.ToBitmap().GetPixel(2, 2)
    Check $sc 'el icono del programa es el de CoreData (fondo azul)' ($px.B -gt 200 -and $px.R -lt 80) "pixel R=$($px.R) G=$($px.G) B=$($px.B)"
  } catch { Check $sc 'se pudo leer el icono del programa' $false $_.Exception.Message }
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
  Check 'A instalacion nueva' 'el agente queda en ejecucion' (WaitRunning CoreDataAgent) (Svc CoreDataAgent).State
  Check 'A instalacion nueva' 'el vigilante queda en ejecucion' (WaitRunning CoreDataWatchdog) (Svc CoreDataWatchdog).State
  Start-Sleep 20
  $procs = @(Get-Process | Where-Object { $_.Name -like 'breeze-*' -or $_.Name -like 'coredata-*' } | ForEach-Object Name | Sort-Object -Unique)
  Check 'A instalacion nueva' 'los procesos en ejecucion se llaman coredata-*' (($procs -contains 'coredata-agent') -and ($procs -contains 'coredata-watchdog') -and -not ($procs | Where-Object { $_ -like 'breeze-*' })) ($procs -join ',')

  # ---------- A2. recuperacion: cerrar el agente a la fuerza ----------
  $scR = 'A2 recuperacion del agente'
  $pidBefore = (Svc CoreDataAgent).ProcessId
  Stop-Process -Id $pidBefore -Force
  $back = $false
  for ($i = 0; $i -lt 60; $i++) { Start-Sleep 3; $x = Svc CoreDataAgent; if ($x.State -eq 'Running' -and $x.ProcessId -ne $pidBefore -and $x.ProcessId -ne 0) { $back = $true; break } }
  Check $scR 'tras cerrarlo a la fuerza vuelve a ejecutarse solo' $back "antes=$pidBefore ahora=$((Svc CoreDataAgent).ProcessId) tras $($i*3)s"
  Check $scR 'el vigilante sigue en ejecucion' ((Svc CoreDataWatchdog).State -eq 'Running') (Svc CoreDataWatchdog).State
  # el vigilante solo, con el reinicio automatico de Windows desactivado
  & sc.exe failure CoreDataAgent reset= 0 actions= '""' | Out-Null
  $pidBefore = (Svc CoreDataAgent).ProcessId
  Stop-Process -Id $pidBefore -Force
  $back = $false
  for ($i = 0; $i -lt 100; $i++) { Start-Sleep 3; $x = Svc CoreDataAgent; if ($x.State -eq 'Running' -and $x.ProcessId -ne $pidBefore -and $x.ProcessId -ne 0) { $back = $true; break } }
  Check $scR 'sin ayuda de Windows, el vigilante lo revive (hasta 5 min)' $back "tras $($i*3)s"
  Copy-Item "$CFG\logs" "$out\A2-logs" -Recurse -ErrorAction SilentlyContinue
  if (-not $back) { Start-Service CoreDataAgent -ErrorAction SilentlyContinue }

  # ---------- B. actualizacion CoreData -> CoreData ----------
  $rc = Msi "/i `"$Dist\coredata-$NextVer.msi`"" 'B-upgrade.log'
  Check 'B actualizacion por instalador' 'msiexec termina bien' ($rc -in 0, 3010) $rc
  Snapshot 'B'
  CommonNewChecks 'B actualizacion por instalador' $NextVer
  Check 'B actualizacion por instalador' 'conserva el registro del equipo' ((IdHash) -eq $h0)
  Check 'B actualizacion por instalador' 'el agente vuelve a ejecutarse' (WaitRunning CoreDataAgent) (Svc CoreDataAgent).State
  Check 'B actualizacion por instalador' 'el vigilante vuelve a ejecutarse' (WaitRunning CoreDataWatchdog) (Svc CoreDataWatchdog).State

  # ---------- C. desinstalacion ----------
  $code = (Arp | Select-Object -First 1).PSChildName
  $rc = Msi "/x $code" 'C-uninstall.log'
  Check 'C desinstalacion' 'msiexec termina bien' ($rc -in 0, 3010) $rc
  Snapshot 'C'
  Check 'C desinstalacion' 'desaparece de Programas' (@(Arp).Count -eq 0)
  Check 'C desinstalacion' 'servicios eliminados' (-not (Svc CoreDataAgent) -and -not (Svc CoreDataWatchdog))
  Check 'C desinstalacion' 'carpeta CoreData eliminada' (-not (Test-Path $NEW)) ((Get-ChildItem $NEW -Recurse -ErrorAction SilentlyContinue | ForEach-Object Name) -join ',')
  Check 'C desinstalacion' 'tarea programada eliminada' ((TaskExe) -eq '')
  Check 'C desinstalacion' 'credenciales eliminadas' (-not (Test-Path "$CFG\secrets.yaml"))

  foreach ($round in 'J', 'D') {
    $accident = ($round -eq 'D')
    $sc = if ($accident) { 'D-G accidente: programas CoreData llegan a un equipo Breeze, luego migracion' } else { 'J equipo Breeze: migracion directa' }
    $rc = Msi "/i `"$Dist\oficial.msi`"" "$round-oficial.log"
    Check $sc 'instala el agente oficial 0.134.0' ($rc -in 0, 3010) $rc
    FakeIdentity 'Breeze'; $h0 = IdHash
    Snapshot "$round-oficial"
    $a = @(Arp)
    Check $sc 'punto de partida: Breeze Agent (Self-Hosted) en carpeta Breeze' ($a.Count -eq 1 -and $a[0].DisplayName -eq 'Breeze Agent (Self-Hosted)' -and (Test-Path "$OLD\breeze-agent.exe")) $a[0].DisplayName
    Check $sc 'agente oficial en ejecucion' (WaitRunning BreezeAgent) (Svc BreezeAgent).State

    if ($accident) {
      # ---------- E. el instalador CoreData directo debe negarse ----------
      $rc = Msi "/i `"$Dist\coredata-$NewVer.msi`"" 'E-directo.log'
      Check 'E instalador directo sobre Breeze' 'se niega a instalar (no rompe nada)' ($rc -notin 0, 3010) $rc
      Check 'E instalador directo sobre Breeze' 'el equipo queda como estaba' ((@(Arp).Count -eq 1) -and (Test-Path "$OLD\breeze-agent.exe") -and -not (Test-Path $NEW) -and -not (Svc CoreDataAgent) -and ((IdHash) -eq $h0))
      Start-Service BreezeAgent, BreezeWatchdog -ErrorAction SilentlyContinue
      Check 'E instalador directo sobre Breeze' 'el agente sigue en ejecucion' (WaitRunning BreezeAgent) (Svc BreezeAgent).State

      # ---------- F. accidente: la actualizacion automatica entrega programas CoreData a un equipo Breeze ----------
      $scF = 'F accidente: programas CoreData con nombres viejos'
      & sc.exe failure BreezeAgent reset= 0 actions= '""' | Out-Null; & sc.exe failure BreezeWatchdog reset= 0 actions= '""' | Out-Null
      Stop-Service BreezeWatchdog, BreezeAgent -Force -ErrorAction SilentlyContinue; Start-Sleep 3
      Get-Process breeze-agent, breeze-watchdog, breeze-user-helper, breeze-backup -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 2
      foreach ($f in 'agent', 'watchdog', 'user-helper', 'backup') { Copy-Item "$Dist\coredata-$f.exe" "$OLD\breeze-$f.exe" -Force }
      Start-Service BreezeAgent -ErrorAction SilentlyContinue; Start-Service BreezeWatchdog -ErrorAction SilentlyContinue
      Check $scF 'el agente arranca aun con el nombre viejo' (WaitRunning BreezeAgent) (Svc BreezeAgent).State
      Start-Sleep 60
      Check $scF 'tras 60 s el agente sigue en ejecucion (se puede migrar a distancia)' ((Svc BreezeAgent).State -eq 'Running') (Svc BreezeAgent).State
      Check $scF 'conserva el registro del equipo' ((IdHash) -eq $h0)
      Check $scF 'no crea servicios duplicados con nombre CoreData' (-not (Svc CoreDataAgent) -and -not (Svc CoreDataWatchdog)) ((@('CoreDataAgent','CoreDataWatchdog') | ForEach-Object { Svc $_ } | ForEach-Object { "$($_.Name)=$($_.State)" }) -join ',')
      Check $scF 'no crea la carpeta CoreData por su cuenta' (-not (Test-Path $NEW)) ((Get-ChildItem $NEW -Recurse -ErrorAction SilentlyContinue | ForEach-Object Name) -join ',')
      Copy-Item "$CFG\logs" "$out\F-logs" -Recurse -ErrorAction SilentlyContinue
      Snapshot 'F'
    }

    # ---------- migracion con el script ----------
    RunMigration $round
    Snapshot "$round-migrado"
    CommonNewChecks $sc $NewVer
    Check $sc 'conserva el registro del equipo (agent.yaml y secrets.yaml identicos)' ((Test-Path "$CFG\secrets.yaml") -and ((IdHash) -eq $h0))
    Check $sc 'el agente queda en ejecucion' (WaitRunning CoreDataAgent) (Svc CoreDataAgent).State
    Check $sc 'el vigilante queda en ejecucion' (WaitRunning CoreDataWatchdog) (Svc CoreDataWatchdog).State

    if (-not $accident) {
      # ---------- H. repetir la migracion no hace dano ----------
      $before = (Svc CoreDataAgent).ProcessId
      RunMigration 'H'
      Check 'H repetir la migracion' 'no toca nada (mismo proceso del agente)' ((Svc CoreDataAgent).ProcessId -eq $before -and (IdHash) -eq $h0)
    }
    Copy-Item "$CFG\logs" "$out\$round-logs" -Recurse -ErrorAction SilentlyContinue
    $code = (Arp | Select-Object -First 1).PSChildName
    $rc = Msi "/x $code" "$round-limpieza.log"
    Check $sc 'desinstalacion final limpia' (($rc -in 0, 3010) -and @(Arp).Count -eq 0 -and -not (Svc CoreDataAgent) -and -not (Svc BreezeAgent) -and -not (Test-Path $NEW) -and -not (Test-Path $OLD)) $rc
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
