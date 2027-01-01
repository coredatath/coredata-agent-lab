# CoreData RMM: agente y visor

Compila, prueba, firma y publica el agente y el visor de escritorio remoto de
[Breeze RMM](https://github.com/lanternops/breeze) con marca CoreData, una vez por cada versión de Breeze.

El código de Breeze es AGPL-3.0. Este repositorio contiene los parches que se le aplican
(`brand.py`, `brand_viewer.py`); junto con la versión de Breeze indicada en cada publicación,
son el código fuente completo de lo que se distribuye.

## Qué hace cada flujo

| Flujo | Cuándo corre | Qué hace |
|---|---|---|
| **Vigilar versiones de Breeze** | Cada día | Si Breeze publicó una versión nueva, hace un ensayo completo sin firmar ni publicar y deja un aviso (issue) con el resultado |
| **Publicar CoreData** | A mano | Compila con marca, corre el laboratorio, firma con Azure y publica la versión. Por defecto corre como ensayo (`dry-run`) |
| **lab** | Al cambiar los parches o las pruebas | Laboratorio en Windows: agente (117 comprobaciones) y visor (39) |

## Qué publica una versión

Los archivos conservan los nombres que el servidor Breeze pide; por dentro llevan la marca CoreData.

- Compilados aquí con marca: `breeze-agent.msi`, los cuatro programas del agente para Windows,
  `breeze-viewer-windows.msi`, su paquete de actualización y `latest.json`.
- Copiados tal cual de Breeze (verificados contra su manifiesto firmado): agente para Linux,
  visor para macOS y Linux, asistente de bandeja. Siguen con marca Breeze.
- No incluidos: agente para macOS (exige certificados de Apple).
- `release-artifact-manifest.json` firmado con la clave propia.

## Secretos necesarios para una publicación real

Se guardan en el entorno `signing` del repositorio. El ensayo no usa ninguno.

| Nombre | Tipo | Qué es |
|---|---|---|
| `RELEASE_MANIFEST_ED25519_PRIVATE_KEY` | secreto | Clave del manifiesto. Se crea con `scripts/generate-manifest-key.sh` |
| `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SIGNING_ENDPOINT`, `AZURE_SIGNING_ACCOUNT_NAME`, `AZURE_CERT_PROFILE` | secretos | Firma de Azure Artifact Signing |
| `VIEWER_UPDATE_PRIVATE_KEY` | secreto | Clave de actualización del visor (`pnpm tauri signer generate`) |
| `VIEWER_UPDATE_PRIVATE_KEY_PASSWORD` | secreto | Su contraseña, si tiene |
| `VIEWER_UPDATE_PUBLIC_KEY` | variable | Parte pública de esa clave |

La clave de actualización del visor no se puede cambiar después: los visores ya instalados
solo aceptan actualizaciones firmadas con ella. Hay que guardar copia fuera de GitHub.

## Cómo publicar una versión

1. Esperar el aviso "Breeze X.Y.Z: ensayo success".
2. Actions → **Publicar CoreData** → versión `X.Y.Z`, `dry-run` desmarcado.
3. Al terminar, el resumen de la ejecución muestra las variables para el servidor:
   `BINARY_GITHUB_REPOSITORY`, `BINARY_VERSION`, `RELEASE_ARTIFACT_MANIFEST_PUBLIC_KEYS`, `AGENT_AUTO_PROMOTE=false`.
4. Actualizar el servidor a esa versión, probar en un equipo piloto y promover el agente.

Cada versión se publica una sola vez; el flujo se niega a sobrescribirla.

## Si el ensayo falla

Casi siempre es que Breeze cambió un texto que un parche espera. El parche no escribe nada
y dice qué texto no encontró. Se ajusta el parche, el laboratorio vuelve a correr solo y se repite el ensayo.

## Reglas

- Los equipos con el agente Breeze oficial pasan a CoreData solo con `migrar-a-coredata.ps1`.
- No promover versiones CoreData en el servidor mientras queden equipos con el agente Breeze.
- Un técnico con el visor Breeze debe desinstalarlo antes de instalar CoreData Viewer.
