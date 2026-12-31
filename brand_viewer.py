#!/usr/bin/env python3
"""Aplica la marca CoreData al visor de escritorio remoto de Breeze (apps/viewer).

Uso: python3 -I brand_viewer.py REPO --pubkey CLAVE_PUBLICA_TAURI --endpoint URL_latest.json [--lab-http]

Cada cambio exige encontrar su texto exacto; si falta uno no se escribe nada.
No se cambia el esquema de enlace breeze:// porque el panel web lo usa para abrir el visor.
"""
import argparse, os, sys

PRODUCT = "CoreData Viewer"
BINARY = "coredata-viewer"
IDENT = "pro.coredata.viewer"
PUBLISHER = "Coredata LLC"
UPGRADE_CODE = "7c1f0e52-3b8a-4d6e-9f41-2a6c5d8e1b07"   # linaje permanente del visor CoreData

ap = argparse.ArgumentParser()
ap.add_argument("repo"); ap.add_argument("--pubkey", required=True); ap.add_argument("--endpoint", required=True)
ap.add_argument("--lab-http", action="store_true", help="solo laboratorio: permite un servidor de actualizaciones http local")
a = ap.parse_args()
V = os.path.join(a.repo, "apps", "viewer")
if not a.lab_http and not a.endpoint.startswith("https://"):
    sys.exit("el servidor de actualizaciones debe ser https")

files, errors = {}, []
def load(rel):
    p = os.path.join(V, rel)
    if p not in files:
        with open(p, encoding="utf-8", newline="") as f: files[p] = f.read()
    return p
def rep(rel, old, new, count=1):
    p = load(rel); n = files[p].count(old)
    if n != count: errors.append(f"{rel}: esperaba {count} vez/veces, hay {n}: {old[:70]!r}"); return
    files[p] = files[p].replace(old, new)

C = "src-tauri/tauri.conf.json"
if PRODUCT in files[load(C)]: sys.exit("NO SE APLICO NADA: el visor ya tiene la marca")
rep(C, '"productName": "Breeze Viewer",', f'"productName": "{PRODUCT}",\n  "mainBinaryName": "{BINARY}",')
rep(C, '"identifier": "com.breeze.viewer"', f'"identifier": "{IDENT}"')
rep(C, '"title": "Breeze Remote Desktop"', '"title": "CoreData Remote Desktop"')
rep(C, '"bundle": {\n    "active": true,', f'"bundle": {{\n    "publisher": "{PUBLISHER}",\n    "active": true,')
rep(C, '"wix": {\n        "template": "wix/main.wxs"', f'"wix": {{\n        "upgradeCode": "{UPGRADE_CODE}",\n        "template": "wix/main.wxs"')
rep(C, '"pubkey": "dW50cnVzdGVkIGNvbW1lbnQ6IG1pbmlzaWduIHB1YmxpYyBrZXk6IDM5RTExMzM0MEQ1ODA3QUQKUldTdEIxZ05OQlBoT1dOK1hYQ1F0Sys0ckppTnZWV0RUUEF0aEZtYXgzMlB6RXRXaUNBMTkwbXAK"',
    f'"pubkey": "{a.pubkey.strip()}"' + (',\n      "dangerousInsecureTransportProtocol": true' if a.lab_http else ''))
rep(C, '"https://github.com/LanternOps/breeze/releases/latest/download/latest.json"', f'"{a.endpoint}"')

rep("index.html", "<title>Breeze Remote Desktop</title>", "<title>CoreData Remote Desktop</title>")
rep("src/App.tsx", "Breeze links aren't registered", "CoreData links aren't registered")
rep("src/App.tsx", "Breeze Viewer is ready", "CoreData Viewer is ready")
rep("src/App.tsx", "in the Breeze console.", "in the CoreData console.")
rep("src/App.tsx", "Breeze reopens the viewer", "CoreData reopens the viewer")
rep("src/components/QuitConfirm.tsx", "Quit Breeze Viewer?", "Quit CoreData Viewer?")
rep("src-tauri/src/lib.rs", 'format!("{} — Breeze Viewer", hostname)', 'format!("{} — CoreData Viewer", hostname)')
rep("src-tauri/src/known_servers.rs", '"Connect to a new Breeze server?"', '"Connect to a new CoreData server?"')
rep("src-tauri/src/session_menu.rs", 'label: "Breeze Viewer",', 'label: "CoreData Viewer",')
rep("src-tauri/src/session_menu.rs", 'label: "Hide Breeze Viewer"', 'label: "Hide CoreData Viewer"')
rep("src-tauri/src/session_menu.rs", 'label: "Quit Breeze Viewer"', 'label: "Quit CoreData Viewer"')

if errors:
    print("NO SE APLICO NADA:"); [print("  -", e) for e in errors]; sys.exit(1)
for p, s in files.items():
    with open(p, "w", encoding="utf-8", newline="") as f: f.write(s)
print(f"OK: {len(files)} archivos del visor modificados")
