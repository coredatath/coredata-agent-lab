"""Pone la version en el visor igual que lo hace el flujo oficial de Breeze."""
import re, sys
repo, ver = sys.argv[1], sys.argv[2]
v = repo + "/apps/viewer/"
def sub(path, pat, new, flags=0):
    s = open(path, encoding="utf-8", newline="").read()
    s2, n = re.subn(pat, new, s, count=1, flags=flags)
    assert n == 1, (path, pat)
    open(path, "w", encoding="utf-8", newline="").write(s2)
sub(v + "src-tauri/tauri.conf.json", r'"version": "\d+\.\d+\.\d+"', f'"version": "{ver}"')
sub(v + "src-tauri/Cargo.toml", r'^version = "\d+\.\d+\.\d+"', f'version = "{ver}"', re.M)
sub(v + "package.json", r'"version": "\d+\.\d+\.\d+"', f'"version": "{ver}"')
print("version del visor:", ver)
