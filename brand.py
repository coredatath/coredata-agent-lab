#!/usr/bin/env python3
"""Aplica la marca CoreData (nombre en Programas + carpeta) al codigo del agente Breeze.
Uso: brand.py RUTA_DEL_REPO   (la carpeta que contiene agent/)
Cada cambio exige encontrar su texto exacto: si Breeze lo movio, el script falla y no deja nada a medias."""
import re, sys, pathlib

BRAND = "CoreData"                      # carpeta en Program Files y nombre corto en avisos
PRODUCT = "CoreData Agent"              # nombre en Programas y titulos de avisos
UPGRADE_CODE = "{5AB04069-6E11-4824-A6E0-FF8227718F82}"   # permanente: identifica el linaje CoreData
OLD_SELFHOST_CODE = "{787838E2-1A3E-4B61-8514-75DD922A6B1B}"

root = pathlib.Path(sys.argv[1]) / "agent"
pending = {}          # ruta -> texto nuevo (se escribe solo si TODO encaja)
errors = []

def text(rel):
    p = root / rel
    if p not in pending:
        pending[p] = p.read_bytes().decode("utf-8")
    return p

def rep(rel, old, new, count=1):
    p = text(rel)
    n = pending[p].count(old)
    if n != count:
        errors.append(f"{rel}: esperaba {count} vez/veces {old[:60]!r}, hay {n}")
        return
    pending[p] = pending[p].replace(old, new)

def resub(rel, pattern, fn, minimum=1):
    p = text(rel)
    out, n = re.subn(pattern, fn, pending[p])
    if n < minimum:
        errors.append(f"{rel}: patron {pattern[:50]!r} solo {n} coincidencias")
        return
    pending[p] = out

# 1. Carpeta de instalacion, con respaldo para equipos que aun estan en \Breeze
rep("internal/serviceinstall/paths.go", 'const installDirName = "Breeze"\n',
'''const installDirName = "%s"

// legacyInstallDirName is the folder of installs made before the rebrand. A
// binary delivered there by auto-update keeps working in place until the
// device is moved by the installer.
const legacyInstallDirName = "Breeze"

func exeInLegacyDir(programFilesAbs string) bool {
	if runtime.GOOS != "windows" {
		return false
	}
	exe, err := os.Executable()
	if err != nil {
		return false
	}
	if resolved, err := filepath.EvalSymlinks(exe); err == nil {
		exe = resolved
	}
	dir := filepath.Dir(exe)
	return strings.EqualFold(filepath.Base(dir), legacyInstallDirName) &&
		strings.EqualFold(filepath.Clean(filepath.Dir(dir)), filepath.Clean(programFilesAbs))
}

// RunningFromLegacyDir reports whether this process runs from the pre-rebrand
// install folder.
func RunningFromLegacyDir() bool {
	pf := os.Getenv("ProgramFiles")
	if pf == "" {
		return false
	}
	return exeInLegacyDir(pf)
}
''' % BRAND)
rep("internal/serviceinstall/paths.go",
    "\treturn filepath.Join(programFilesAbs, installDirName, binaryName), nil\n",
    "\tif exeInLegacyDir(programFilesAbs) {\n\t\treturn filepath.Join(programFilesAbs, legacyInstallDirName, binaryName), nil\n\t}\n"
    "\treturn filepath.Join(programFilesAbs, installDirName, binaryName), nil\n")
rep("internal/serviceinstall/paths_test.go",
    'want := filepath.Join(programFiles, "Breeze", "breeze-agent.exe")',
    'want := filepath.Join(programFiles, "%s", "breeze-agent.exe")' % BRAND)

# 2. El vigilante busca al agente a su lado, no en una ruta fija
rep("cmd/breeze-watchdog/service_cmd_windows.go",
    "\treturn os.Getenv(\"ProgramFiles\") + `\\Breeze\\breeze-agent.exe`\n",
    "\tif p, err := serviceinstall.ProtectedBinaryPath(\"breeze-agent.exe\"); err == nil {\n\t\treturn p\n\t}\n"
    "\treturn os.Getenv(\"ProgramFiles\") + `\\%s\\breeze-agent.exe`\n" % BRAND)

# 3. Rutas fijas de respaldo y tarea programada
rep("internal/heartbeat/handlers_devupdate.go",
    "`C:\\Program Files\\Breeze\\breeze-user-helper.exe`", "`C:\\Program Files\\%s\\breeze-user-helper.exe`" % BRAND)
rep("service/windows/breeze-agent-user-task.xml",
    '"C:\\Program Files\\Breeze\\breeze-user-helper.exe"', '"C:\\Program Files\\%s\\breeze-user-helper.exe"' % BRAND)
rep("scripts/install/install-windows.ps1",
    '$BinaryPath = "C:\\Program Files\\Breeze\\breeze-agent.exe"', '$BinaryPath = "C:\\Program Files\\%s\\breeze-agent.exe"' % BRAND)
rep("scripts/install/install-windows.ps1",
    '$UserHelperBinaryPath = "C:\\Program Files\\Breeze\\breeze-user-helper.exe"',
    '$UserHelperBinaryPath = "C:\\Program Files\\%s\\breeze-user-helper.exe"' % BRAND)
rep("internal/userhelpertask/repair.go",
    "\treturn bytes.TrimPrefix(agentservice.WindowsUserHelperTaskXML, []byte{0xef, 0xbb, 0xbf})\n",
    "\tdoc := bytes.TrimPrefix(agentservice.WindowsUserHelperTaskXML, []byte{0xef, 0xbb, 0xbf})\n"
    "\tif serviceinstall.RunningFromLegacyDir() {\n"
    "\t\tdoc = bytes.ReplaceAll(doc, []byte(`\\Program Files\\%s\\`), []byte(`\\Program Files\\Breeze\\`))\n\t}\n\treturn doc\n" % BRAND)
resub("internal/userhelpertask/repair.go", r'import \(\n',
      lambda m: m.group(0) + '\t"github.com/breeze-rmm/agent/internal/serviceinstall"\n')

# 4. Instalador: carpeta, nombre del producto, linaje propio, textos visibles
rep("installer/breeze.wxs", '<Directory Id="INSTALLFOLDER" Name="Breeze">', '<Directory Id="INSTALLFOLDER" Name="%s">' % BRAND)
rep("installer/breeze.wxs", 'Title="Breeze Agent"', 'Title="%s"' % PRODUCT)
resub("installer/breeze.wxs", r'(?m)^.*(?:Message|DowngradeErrorMessage)="[^"\n]*Breeze[^"\n]*".*$',
      lambda m: m.group(0).replace("Breeze Agent", PRODUCT).replace("your Breeze console", "your console"), minimum=3)
rep("installer/build-msi.ps1", '$selfHostProductName = "Breeze Agent (Self-Hosted)"', '$selfHostProductName = "%s"' % PRODUCT)
rep("installer/build-msi.ps1",
    '    $editionUpgradeCode = $selfHostUpgradeCode\n    $editionOtherUpgradeCode = $hostedUpgradeCode\n',
    '    # %s: linaje propio. El instalador se niega a correr encima de "Breeze Agent\n'
    '    # (Self-Hosted)" porque moveria la carpeta y Windows borraria los servicios;\n'
    '    # esos equipos se pasan con el script de migracion.\n'
    '    $editionUpgradeCode = "%s"\n    $editionOtherUpgradeCode = $selfHostUpgradeCode\n' % (PRODUCT, UPGRADE_CODE))
rep("internal/selfuninstall/helper_options.go", "UpgradeCodes:          AgentUpgradeCodes,",
    'UpgradeCodes:          append(append([]string(nil), AgentUpgradeCodes...), "%s"),' % UPGRADE_CODE)

# 5. Avisos que ve el usuario
rep("internal/userhelper/notify_windows.go", 'SetStringValue("DisplayName", "Breeze")', 'SetStringValue("DisplayName", "%s")' % BRAND)
rep("internal/patching/reboot_prompt_desktop.go", 'desktopNotifyAppName = "Breeze"', 'desktopNotifyAppName = "%s"' % BRAND)
rep("internal/heartbeat/consent_gate.go", 'sendSessionNotifyTitled("Breeze Agent",', 'sendSessionNotifyTitled("%s",' % PRODUCT)
rep("internal/heartbeat/handlers_user.go", '"title", "Breeze Agent")', '"title", "%s")' % PRODUCT)
rep("internal/heartbeat/handlers_user.go", '"tooltip", "Breeze Agent")', '"tooltip", "%s")' % PRODUCT)
rep("internal/promptkinds/notice.go", 'Title: "Breeze Agent", Body: "Remote session ended"', 'Title: "%s", Body: "Remote session ended"' % PRODUCT)
rep("internal/userhelper/notify_prompt_windows.go", 'titleStr = "Breeze Agent"', 'titleStr = "%s"' % PRODUCT)

# 6. Nombres de programas, servicios y tarea programada (solo identificadores de Windows)
EXE = re.compile(r'breeze-(agent|watchdog|user-helper|backup|desktop-helper)\.exe')
SVC = re.compile(r'(?<![A-Za-z0-9_])Breeze(Agent|Watchdog)(?![A-Za-z0-9_])')
TASK = '\\Breeze\\AgentUserHelper'
KEEP_SVC = {root / "internal/branding/branding.go"}   # nombre que se informa al servidor: no cambia
counts = {"exe": 0, "svc": 0, "task": 0, "files": 0}
for p in sorted(root.rglob("*")):
    if not p.is_file() or p.suffix not in (".go", ".wxs", ".ps1", ".vbs", ".xml", ".cmd", ".json"):
        continue
    t = pending[p] if p in pending else p.read_bytes().decode("utf-8", errors="surrogateescape")
    n, a = EXE.subn(lambda m: "coredata-%s.exe" % m.group(1), t)
    b = 0
    if p not in KEEP_SVC:
        n, b = SVC.subn(lambda m: "CoreData" + m.group(1), n)
    c = n.count(TASK); n = n.replace(TASK, '\\CoreData\\AgentUserHelper')
    if p.suffix == ".ps1":
        c += n.count('"\\Breeze\\"'); n = n.replace('"\\Breeze\\"', '"\\CoreData\\"')
    if n != t:
        pending[p] = n; counts["exe"] += a; counts["svc"] += b; counts["task"] += c; counts["files"] += 1
for k, minimum in (("exe", 150), ("svc", 100), ("task", 10)):
    if counts[k] < minimum:
        errors.append(f"renombrado: solo {counts[k]} coincidencias de {k} (esperaba al menos {minimum})")
# 7. Nombres de proceso escritos sin ".exe" en codigo de Windows (listas que el actualizador cierra, rutas armadas)
rep("internal/updater/restart_windows.go", '[]string{"breeze-helper", "breeze-agent", "breeze-user-helper", "breeze-viewer"}',
    '[]string{"breeze-helper", "coredata-agent", "coredata-user-helper", "breeze-viewer"}')
rep("internal/updater/restart_windows.go", 'processNames = append(processNames, "breeze-backup")', 'processNames = append(processNames, "coredata-backup")')
rep("internal/updater/rollback_detached_script.go",
    "'breeze-agent','breeze-helper','breeze-user-helper','breeze-desktop-helper','breeze-viewer','breeze-watchdog','breeze-backup'",
    "'coredata-agent','breeze-helper','coredata-user-helper','coredata-desktop-helper','breeze-viewer','coredata-watchdog','coredata-backup'")
WINNAME = 'map[bool]string{true: "coredata-%s", false: "breeze-%s"}[suffix == ".exe"]+suffix'
rep("internal/heartbeat/rollback_component_versions.go", '"breeze-watchdog"+suffix', WINNAME % ("watchdog", "watchdog"))
rep("internal/heartbeat/handlers_rollback_backend.go", '"breeze-backup"+suffix', WINNAME % ("backup", "backup"))
rep("internal/heartbeat/handlers_rollback_backend.go", '"breeze-watchdog"+suffix', WINNAME % ("watchdog", "watchdog"))
rep("internal/sessionbroker/broker.go", 'strings.Contains(filepath.Base(candidate), "breeze-desktop-helper")', 'strings.Contains(filepath.Base(candidate), "-desktop-helper")')
rep("internal/remote/tools/services.go", "strings.EqualFold(name, branding.WatchdogServiceName)", 'strings.EqualFold(name, branding.Or("", "CoreDataWatchdog"))')
print("renombrado:", counts)

if errors:
    print("NO SE APLICO NADA. Breeze cambio estas partes:"); [print("  -", e) for e in errors]; sys.exit(1)
for p, t in pending.items():
    p.write_bytes(t.encode("utf-8", errors="surrogateescape"))
print(f"OK: {len(pending)} archivos modificados")
# Icono de los programas del agente (lo incrusta go-winres al compilar)
_ico = pathlib.Path(__file__).resolve().parent / "marca" / "icono.ico"
if _ico.is_file():
    (root / "resources" / "icon.ico").write_bytes(_ico.read_bytes())
    print("icono CoreData colocado en agent/resources/icon.ico")
