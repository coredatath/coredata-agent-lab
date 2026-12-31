#!/usr/bin/env python3
"""Genera migrar-a-coredata.ps1 a partir del script oficial de Breeze (edition migration).
Uso: genmig.py RUTA/systemScriptLibrary.ts SALIDA.ps1"""
import sys, pathlib
src = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
a = src.index("const EDITION_MIGRATION_CONTENT = `") + len("const EDITION_MIGRATION_CONTENT = `")
b = src.index("`;\n", a)
s = src[a:b]
assert "${" not in s.replace("\\${", ""), "interpolacion inesperada"
s = s.replace("\\\\", "\x00").replace("\\`", "`").replace("\\${", "${").replace("\x00", "\\")
def rep(old, new):
    global s
    assert s.count(old) == 1, f"no encaja (x{s.count(old)}): {old[:70]!r}"
    s = s.replace(old, new)
rep("# Breeze Agent edition migration (Windows).",
    "# Migracion de 'Breeze Agent (Self-Hosted)' a 'CoreData Agent' (Windows).\n# Generado desde el script oficial 'edition migration' de Breeze; no editar a mano.")
rep("[string]::IsNullOrWhiteSpace($MsiUrl) -or [string]::IsNullOrWhiteSpace($MsiSha) -or [string]::IsNullOrWhiteSpace($TargetEdition)",
    "[string]::IsNullOrWhiteSpace($MsiUrl) -or [string]::IsNullOrWhiteSpace($MsiSha)")
rep("missing required parameter (msi_url, msi_sha256, target_edition)", "missing required parameter (msi_url, msi_sha256)")
i = s.index("  $hostedName = 'Breeze Agent'\n"); j = s.index("  }\n", s.index("  switch ($TargetEdition) {", i)) + 4
s = s[:i] + "  $targetName = 'CoreData Agent'\n  $sourceName = 'Breeze Agent (Self-Hosted)'\n" + s[j:]
rep("Where-Object { $_.DisplayName -like 'Breeze Agent*' }", "Where-Object { $_.DisplayName -like 'Breeze Agent*' -or $_.DisplayName -eq $targetName }")
n = s.count("BreezeAgent"); assert n >= 6, n
s = s.replace("BreezeAgent", "CoreDataAgent")
pathlib.Path(sys.argv[2]).write_text(s, encoding="utf-8")
print("ok", len(s.splitlines()), "lineas")
