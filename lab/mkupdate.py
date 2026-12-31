"""Empaqueta el MSI como lo espera el actualizador del visor: zip sin comprimir, con el .msi en la raiz."""
import sys, zipfile, os
msi, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_STORED) as z:
    z.write(msi, os.path.basename(msi))
with zipfile.ZipFile(out) as z:
    i = z.infolist()
    assert len(i) == 1 and i[0].compress_type == zipfile.ZIP_STORED
print("paquete de actualizacion:", out, os.path.getsize(out))
