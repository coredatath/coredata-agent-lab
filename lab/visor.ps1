param([string]$V1Msi, [string]$V2Msi, [string]$V2Zip, [string]$SigOk, [string]$SigBad, [string]$Oficial, [string]$V1, [string]$V2)
$ErrorActionPreference = 'Stop'
$out = New-Item -ItemType Directory -Force (Join-Path $PWD 'out')
$results = [System.Collections.Generic.List[object]]::new()
$DIR = "$env:ProgramFiles\CoreData Viewer"; $EXE = "$DIR\coredata-viewer.exe"; $OLDDIR = "$env:ProgramFiles\Breeze Viewer"
$LOG = "$env:LOCALAPPDATA\pro.coredata.viewer\logs\updater.log"
function Check($scenario, $name, $ok, $detail = '') {
  $results.Add([pscustomobject]@{ Escenario = $scenario; Prueba = $name; Ok = [bool]$ok; Detalle = "$detail" })
  Write-Host ("[{0}] {1} :: {2} {3}" -f $(if ($ok) { 'PASA' } else { 'FALLA' }), $scenario, $name, $detail)
}
function Info($t) { Write-Host "[DATO] $t"; Add-Content (Join-Path $out 'datos.txt') $t }
function Msi($arguments, $log) { (Start-Process msiexec.exe -ArgumentList "$arguments /qn /norestart /l*v `"$out\$log`"" -Wait -PassThru).ExitCode }
function Arp { Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
  Where-Object { $_.DisplayName -like '*Viewer*' -and ($_.DisplayName -like 'Breeze*' -or $_.DisplayName -like 'CoreData*') } | Select-Object DisplayName, DisplayVersion, Publisher, PSChildName }
function Proto { try { (Get-ItemProperty 'HKLM:\SOFTWARE\Classes\breeze\shell\open\command' -ErrorAction Stop).'(default)' } catch { '' } }
function StopViewer { Get-Process coredata-viewer -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 2 }
function RunViewer($pattern, $sec = 150) {
  StopViewer; Remove-Item $LOG -ErrorAction SilentlyContinue
  $p = Start-Process $EXE -PassThru
  for ($i = 0; $i -lt $sec; $i += 3) {
    Start-Sleep 3
    if ((Test-Path $LOG) -and ((Get-Content $LOG -Raw) -match $pattern)) { break }
  }
  $alive = -not $p.HasExited
  $text = if (Test-Path $LOG) { Get-Content $LOG -Raw } else { '' }
  return @{ Log = $text; Alive = $alive; Seconds = $i }
}
try {
  # ---------- V1 instalacion nueva
  $sc = 'V1 instalacion nueva del visor'
  Check $sc 'el instalador termina bien' ((Msi "/i `"$V1Msi`"" 'v1-instalar.log') -eq 0)
  $a = @(Arp)
  Check $sc 'Programas muestra solo CoreData Viewer' ($a.Count -eq 1 -and $a[0].DisplayName -eq 'CoreData Viewer') (($a | ForEach-Object { "$($_.DisplayName) $($_.DisplayVersion)" }) -join '; ')
  Check $sc "version $V1" ($a[0].DisplayVersion -like "$V1*") $a[0].DisplayVersion
  Check $sc 'editor Coredata LLC' ($a[0].Publisher -eq 'Coredata LLC') $a[0].Publisher
  Check $sc 'existe Program Files\CoreData Viewer\coredata-viewer.exe' (Test-Path $EXE) ((Get-ChildItem $DIR -ErrorAction SilentlyContinue | ForEach-Object Name) -join ',')
  $bad = @(Get-ChildItem $DIR -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*breeze*' } | ForEach-Object Name)
  Check $sc 'ningun archivo instalado lleva breeze en el nombre' ($bad.Count -eq 0) ($bad -join ',')
  Check $sc 'no existe la carpeta Breeze Viewer' (-not (Test-Path $OLDDIR))
  $vi = (Get-Item $EXE).VersionInfo
  Check $sc 'propiedades del programa: nombre de producto CoreData Viewer' ($vi.ProductName -eq 'CoreData Viewer') "$($vi.ProductName) / $($vi.FileDescription) / $($vi.CompanyName)"
  Check $sc 'propiedades del programa sin la palabra Breeze' (-not ("$($vi.ProductName)$($vi.FileDescription)$($vi.CompanyName)$($vi.LegalCopyright)" -match 'Breeze')) "$($vi.LegalCopyright)"
  Check $sc 'el enlace breeze:// abre coredata-viewer.exe' ((Proto) -like '*CoreData Viewer\coredata-viewer.exe*') (Proto)
  try {
    Add-Type -AssemblyName System.Drawing
    $ic = [System.Drawing.Icon]::ExtractAssociatedIcon($EXE)
    $ic.ToBitmap().Save((Join-Path $out 'icono-visor.png'), [System.Drawing.Imaging.ImageFormat]::Png)
    $px = $ic.ToBitmap().GetPixel(2, 2)
    Check $sc 'el icono del programa es el de CoreData (fondo azul)' ($px.B -gt 200 -and $px.R -lt 80) "pixel R=$($px.R) G=$($px.G) B=$($px.B)"
  } catch { Check $sc 'se pudo leer el icono del programa' $false $_.Exception.Message }
  $lnk = @(Get-ChildItem "$env:ProgramData\Microsoft\Windows\Start Menu\Programs", "$env:PUBLIC\Desktop" -Recurse -Filter '*.lnk' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Viewer' } | ForEach-Object Name)
  Check $sc 'los accesos directos se llaman CoreData Viewer' ($lnk.Count -ge 1 -and -not ($lnk -match 'Breeze')) ($lnk -join ',')

  # ---------- V2 actualizacion automatica desde servidor propio
  $sc = 'V2 actualizacion automatica'
  $srv = New-Item -ItemType Directory -Force (Join-Path $env:RUNNER_TEMP 'srv')
  Copy-Item $V2Zip (Join-Path $srv 'coredata-viewer-windows.msi.zip')
  function Manifest($sigFile) {
    @{ version = $V2; notes = 'lab'; pub_date = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
       platforms = @{ 'windows-x86_64' = @{ signature = (Get-Content $sigFile -Raw).Trim(); url = 'http://127.0.0.1:8765/coredata-viewer-windows.msi.zip' } } } |
      ConvertTo-Json -Depth 5 | Set-Content (Join-Path $srv 'latest.json') -Encoding ascii
  }
  Manifest $SigOk
  $http = Start-Process python -ArgumentList "-m http.server 8765 --bind 127.0.0.1 --directory `"$srv`"" -PassThru -WindowStyle Hidden -RedirectStandardError (Join-Path $out 'http.log')
  Start-Sleep 3
  $r = RunViewer 'awaiting user choice|failed|Failed'
  Set-Content (Join-Path $out 'updater-ok.log') $r.Log
  Write-Host $r.Log
  Check $sc 'el visor arranca y sigue abierto' $r.Alive
  Check $sc "encuentra la version $V2 en el servidor propio" ($r.Log -match "Update $([regex]::Escape($V2)) available") "tras $($r.Seconds)s"
  Check $sc 'descarga desde la direccion propia, no desde LanternOps' ($r.Log -match '127\.0\.0\.1:8765' -and $r.Log -notmatch 'LanternOps')
  Check $sc 'verifica la firma con la clave propia' ($r.Log -match 'downloaded and signature verified')
  Check $sc 'queda lista y espera la decision del usuario' ($r.Log -match 'ready, awaiting user choice')
  Check $sc 'el servidor recibio la peticion de latest.json' ((Get-Content (Join-Path $out 'http.log') -Raw -ErrorAction SilentlyContinue) -match 'GET /latest.json')

  $sc = 'V3 actualizacion firmada con otra clave'
  Manifest $SigBad
  $r = RunViewer 'failed|Failed|awaiting user choice'
  Set-Content (Join-Path $out 'updater-mala.log') $r.Log
  Write-Host $r.Log
  Check $sc 'rechaza la actualizacion' ($r.Log -notmatch 'signature verified' -and $r.Log -match '(?i)fail')
  Check $sc 'el visor sigue abierto' $r.Alive
  Check $sc 'sigue instalada la version anterior' ((@(Arp))[0].DisplayVersion -like "$V1*")

  $sc = 'V4 servidor de actualizaciones caido'
  Stop-Process -Id $http.Id -Force -ErrorAction SilentlyContinue
  $r = RunViewer 'Update check failed|up to date|available' 60
  Set-Content (Join-Path $out 'updater-caido.log') $r.Log
  Check $sc 'registra el fallo y no se cierra' ($r.Alive -and $r.Log -match 'Update check failed') $r.Log.Trim()
  StopViewer

  # ---------- V5 aplicar la actualizacion (mismo MSI que descargo el visor)
  $sc = 'V5 instalar la version nueva'
  Check $sc 'el instalador termina bien' ((Msi "/i `"$V2Msi`"" 'v5-actualizar.log') -eq 0)
  $a = @(Arp)
  Check $sc 'queda una sola entrada, CoreData Viewer' ($a.Count -eq 1 -and $a[0].DisplayName -eq 'CoreData Viewer') (($a | ForEach-Object { "$($_.DisplayName) $($_.DisplayVersion)" }) -join '; ')
  Check $sc "version $V2" ($a[0].DisplayVersion -like "$V2*") $a[0].DisplayVersion
  Check $sc 'el enlace breeze:// sigue en coredata-viewer.exe' ((Proto) -like '*CoreData Viewer\coredata-viewer.exe*') (Proto)
  $r = RunViewer 'up to date|failed|Failed|available' 60
  StopViewer

  # ---------- V6 convivencia con el visor oficial de Breeze
  $sc = 'V6 convivencia con Breeze Viewer oficial'
  Check $sc 'el visor oficial se instala al lado' ((Msi "/i `"$Oficial`"" 'v6-oficial.log') -eq 0)
  $a = @(Arp)
  Info "Con los dos instalados: $(($a | ForEach-Object { "$($_.DisplayName) $($_.DisplayVersion)" }) -join '; ') | breeze:// -> $(Proto)"
  Check $sc 'no se reemplazan entre si (dos entradas)' ($a.Count -eq 2) (($a | ForEach-Object DisplayName) -join '; ')
  $of = $a | Where-Object { $_.DisplayName -like 'Breeze*' }
  Check $sc 'el visor oficial se desinstala' ((Msi "/x $($of.PSChildName)" 'v6-quitar-oficial.log') -eq 0)
  $p = Proto
  Info "Tras quitar el visor oficial: breeze:// -> '$p'"
  if ($p -notlike '*coredata-viewer.exe*') {
    Info 'El enlace breeze:// quedo roto al quitar el visor oficial; se repara reinstalando CoreData Viewer'
    $cd = @(Arp) | Where-Object { $_.DisplayName -eq 'CoreData Viewer' }
    Check $sc 'la reparacion de CoreData Viewer termina bien' ((Msi "/famus $($cd.PSChildName)" 'v6-reparar.log') -eq 0)
    Info "Tras reparar (msiexec /famus): breeze:// -> '$(Proto)'"
    if ((Proto) -notlike '*coredata-viewer.exe*') {
      Info 'La reparacion no basto; se desinstala y se instala de nuevo CoreData Viewer'
      [void](Msi "/x $($cd.PSChildName)" 'v6-quitar-cd.log'); [void](Msi "/i `"$V2Msi`"" 'v6-reinstalar-cd.log')
    }
  }
  Check $sc 'al final el enlace breeze:// abre coredata-viewer.exe' ((Proto) -like '*CoreData Viewer\coredata-viewer.exe*') (Proto)
  Check $sc 'no queda la carpeta Breeze Viewer' (-not (Test-Path "$OLDDIR\*.exe"))

  # ---------- V6b orden recomendado: quitar primero el visor oficial
  $sc = 'V6b orden recomendado'
  $cd = @(Arp) | Where-Object { $_.DisplayName -eq 'CoreData Viewer' }
  [void](Msi "/x $($cd.PSChildName)" 'v6b-quitar-cd.log')
  [void](Msi "/i `"$Oficial`"" 'v6b-oficial.log')
  $of = @(Arp) | Where-Object { $_.DisplayName -like 'Breeze*' }
  Check $sc 'se quita el visor oficial' ((Msi "/x $($of.PSChildName)" 'v6b-quitar-oficial.log') -eq 0)
  Check $sc 'se instala CoreData Viewer' ((Msi "/i `"$V2Msi`"" 'v6b-instalar-cd.log') -eq 0)
  $a = @(Arp)
  Check $sc 'queda solo CoreData Viewer' ($a.Count -eq 1 -and $a[0].DisplayName -eq 'CoreData Viewer') (($a | ForEach-Object DisplayName) -join '; ')
  Check $sc 'el enlace breeze:// abre coredata-viewer.exe' ((Proto) -like '*CoreData Viewer\coredata-viewer.exe*') (Proto)

  # ---------- V7 desinstalacion
  $sc = 'V7 desinstalacion'
  $cd = @(Arp) | Where-Object { $_.DisplayName -eq 'CoreData Viewer' }
  Check $sc 'la desinstalacion termina bien' ((Msi "/x $($cd.PSChildName)" 'v7-quitar.log') -eq 0)
  Check $sc 'no queda en Programas' (@(Arp).Count -eq 0)
  Check $sc 'no queda el programa' (-not (Test-Path $EXE))
  Check $sc 'no queda el enlace breeze://' ((Proto) -eq '') (Proto)
} catch {
  Check 'ERROR' 'la prueba del visor se detuvo' $false "$($_.Exception.Message) @ $($_.InvocationInfo.PositionMessage)"
} finally {
  if ($http) { Stop-Process -Id $http.Id -Force -ErrorAction SilentlyContinue }
  Get-Process coredata-viewer -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  $results | Export-Csv (Join-Path $out 'resultados-visor.csv') -NoTypeInformation -Encoding UTF8
  $fail = @($results | Where-Object { -not $_.Ok })
  $md = "## Visor: $($results.Count - $fail.Count) pasan, $($fail.Count) fallan`n`n| Escenario | Prueba | Resultado | Detalle |`n|---|---|---|---|`n"
  foreach ($r in $results) { $md += "| $($r.Escenario) | $($r.Prueba) | $(if ($r.Ok) { 'PASA' } else { '**FALLA**' }) | $(($r.Detalle -replace '\|','/' -replace "`r?`n",' ')) |`n" }
  if ($env:GITHUB_STEP_SUMMARY) { $md | Add-Content $env:GITHUB_STEP_SUMMARY }
  Write-Host "TOTAL: $($results.Count - $fail.Count) pasan, $($fail.Count) fallan"
  if ($fail.Count) { exit 1 }
}
