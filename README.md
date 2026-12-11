# fast-ventoy

Script Bash interactivo (y también no interactivo) para crear un USB booteable con
[Ventoy](https://www.ventoy.net/) en Linux. Detecta dispositivos USB, descarga la
versión de Ventoy que elijas, verifica su integridad con SHA256 y la instala de forma
segura.

[![Bash](https://img.shields.io/badge/Bash-4.0%2B-4EAA25?logo=gnubash)](https://www.gnu.org/software/bash/)
[![CI](https://github.com/bi0punk/fast-ventoy/actions/workflows/ci.yml/badge.svg)](https://github.com/bi0punk/fast-ventoy/actions/workflows/ci.yml)
[![Licencia](https://img.shields.io/badge/Licencia-MIT-blue)](LICENSE)

## Contenido

- [Características](#características)
- [Arquitectura](#arquitectura)
- [Requisitos](#requisitos)
- [Instalación](#instalación)
- [Uso](#uso)
- [Opciones de CLI](#opciones-de-cli)
- [Flujo interactivo](#flujo-interactivo)
- [Seguridad](#seguridad)
- [Tests y CI](#tests-y-ci)
- [Estructura del repositorio](#estructura-del-repositorio)
- [Roadmap](#roadmap)
- [Licencia](#licencia)

## Características

- **Detección automática** de discos USB/removibles mediante `lsblk --json` + `jq`
  (robusta ante columnas vacías).
- **Selección interactiva** del dispositivo con timeout configurable.
- **Protecciones de seguridad** antes de escribir:
  - rechaza el disco que contiene la raíz `/`;
  - rechaza discos con montajes críticos (`/`, `/boot`, `/home`, `/usr`, …);
  - exige que el dispositivo sea USB/removible salvo `--allow-internal`;
  - confirmación explícita escribiendo `SI BORRAR /dev/sdX`.
- **Descarga verificada**: obtiene el release desde la API de GitHub y valida el
  tarball contra `sha256.txt` del release (fail-closed).
- **HTTPS endurecido**: `--proto '=https'`, TLS 1.2+, reintentos y timeouts.
- **Tres modos**: instalar (`-i`), forzar instalación limpia (`-I`) y actualizar (`-u`).
- **Modo no interactivo** con `--device`, `--mode` y `--yes`, ideal para automatización.
- **`--dry-run`** para simular todo el flujo sin escribir en el disco.
- **CLI completa**: `--help`, `--version`, `--log`, `--quiet`.
- **Manejo de señales** (`SIGINT`/`SIGTERM`) sin borrar el directorio temporal durante
  una escritura en curso.
- Colores ANSI solo en TTY y respeto de `NO_COLOR`.

## Arquitectura

```mermaid
flowchart TD
  START[./fast_ventoy.sh] --> PARSE[parse_args / --help / --version]
  PARSE --> DEPS[check_dependencies]
  DEPS --> MODE[normalize_mode]
  MODE --> DEV{--device?}
  DEV -- sí --> VERIFY[verify_target_device]
  DEV -- no --> SHOW[show_all_disks + select_device]
  SHOW --> VERIFY
  VERIFY --> SAFE[validate_target_device<br/>raíz / montajes críticos / removible]
  SAFE --> CONF[confirm_device<br/>SI BORRAR /dev/sdX]
  CONF --> UMOUNT[unmount_partitions]
  UMOUNT --> SELMODE[select_mode si falta --mode]
  SELMODE --> DL[download_ventoy<br/>GitHub API + jq]
  DL --> SHA[verify_sha256 con sha256.txt]
  SHA --> EXTRA[extraer tarball]
  EXTRA --> INSTALL[Ventoy2Disk.sh -i / -I / -u]
  INSTALL --> RESULT[show_result + verificación de labels]
```

## Requisitos

- Linux (probado en Debian/Ubuntu/Kali y derivados)
- Bash >= 4.0
- `sudo` (o ejecutar como root)
- Dependencias del sistema:
  `lsblk`, `findmnt`, `readlink`, `awk`, `grep`, `sed`, `tar`, `sha256sum`, `jq`
- `curl` **o** `wget`

Instalación de dependencias en Debian/Ubuntu:

```bash
sudo apt update && sudo apt install -y curl wget tar jq util-linux
```

## Instalación

```bash
git clone https://github.com/bi0punk/fast-ventoy.git
cd fast-ventoy
chmod +x fast_ventoy.sh
```

### Instalar como comando del sistema

```bash
./install.sh          # instala fast-ventoy en /usr/local/bin
sudo PREFIX=/usr ./install.sh
man fast-ventoy
```

Incluye página man y autocompletado para Bash y Zsh. Para desinstalar:

```bash
./install.sh uninstall
```

## Uso

Modo interactivo (recomendado):

```bash
./fast_ventoy.sh
```

El script pide permisos con `sudo` cuando los necesita. No es necesario lanzarlo con
`sudo`; si lo haces, también funciona.

Modo no interactivo:

```bash
# Instalar Ventoy borrando el USB
./fast_ventoy.sh --device /dev/sdb --mode install --yes

# Actualizar un USB que ya tiene Ventoy
./fast_ventoy.sh --device /dev/sdb --mode update --yes

# Simular sin escribir nada
./fast_ventoy.sh --dry-run --device /dev/sdb --mode force

# Instalar una versión concreta
./fast_ventoy.sh --device /dev/sdb --mode install --ventoy-version 1.1.19
```

## Opciones de CLI

| Opción | Descripción |
|---|---|
| `-d, --device DEV` | Dispositivo destino (ej. `/dev/sdb`). |
| `-m, --mode MODE` | `install`, `force` o `update` (también `-i`, `-I`, `-u`). |
| `-y, --yes` | Omite la confirmación destructiva. Requiere `--device` y `--mode`. |
| `--ventoy-version V` | Instala una versión concreta (ej. `1.1.19`). |
| `--allow-internal` | Permite discos no marcados como removibles (bajo tu responsabilidad). |
| `--insecure` | Permite continuar si no se puede descargar `sha256.txt`. |
| `-n, --dry-run` | Muestra lo que se haría sin escribir en el disco. |
| `-q, --quiet` | Reduce la salida informativa. |
| `--log FILE` | Guarda la salida en un archivo de log. |
| `-V, --version` | Muestra la versión. |
| `-h, --help` | Muestra la ayuda. |

### Variables de entorno

| Variable | Por defecto | Descripción |
|---|---|---|
| `PROMPT_TIMEOUT` | `120` | Segundos de espera máxima en cada prompt. |
| `NO_COLOR` | — | Si está definida, desactiva los colores ANSI. |

En automatización sin TTY, `sudo` debe poder ejecutarse sin contraseña (NOPASSWD) o
el script debe lanzarse como root.

## Flujo interactivo

1. Lista todos los discos y detecta automáticamente USBs/removibles:

   ```
   Discos detectados:
   NAME    SIZE MODEL            TRAN  RM TYPE
   sda   238.5G WDC             sata   0 disk
   sdb    14.9G USB Flash Drive  usb   1 disk
   ```

2. Selecciona un dispositivo (o escribe la ruta manualmente).
3. Se validan las protecciones de seguridad (raíz, montajes críticos, removibilidad).
4. Confirma escribiendo exactamente `SI BORRAR /dev/sdb`.
5. Elige el modo de instalación:
   - `[1]` Instalar Ventoy desde cero (borra el USB).
   - `[2]` Forzar instalación limpia (borra el USB).
   - `[3]` Actualizar Ventoy si ya existe.
6. Descarga Ventoy, verifica SHA256, lo extrae y ejecuta `Ventoy2Disk.sh`.
7. Muestra el estado final y verifica que aparezcan las particiones de Ventoy.

### Timeout y señales

- Si no respondes un prompt en `PROMPT_TIMEOUT` segundos (120 por defecto), el script
  avisa y sale limpiamente.
- `Ctrl+C` / `SIGTERM` cancelan de forma segura. Si la señal llega **durante la
  escritura**, el script avisa y conserva el directorio temporal para no dejar el
  dispositivo en un estado peor.

## Seguridad

- **Protección contra el disco del sistema:** se compara el destino con el disco que
  contiene `/` y se rechazan montajes críticos.
- **Confirmación destructiva:** se exige escribir el texto exacto `SI BORRAR /dev/sdX`.
- **Checksum fail-closed:** si no se puede descargar `sha256.txt` o el hash no coincide,
  se aborta salvo `--insecure`.
- **Descarga por HTTPS** con TLS 1.2+, reintentos y timeouts.
- **Directorio temporal** creado con `mktemp -d` y eliminado en el trap `EXIT`.
- **Validación de `sudo`** y renovación de credenciales antes de escribir.

## Tests y CI

```bash
# ShellCheck
shellcheck -x -S warning fast_ventoy.sh tests/helpers/setup.bash

# Formato
shfmt -d -i 4 -ci fast_ventoy.sh

# Tests
bats tests/
```

CI (GitHub Actions) ejecuta en cada push a `dev`/`main` y en cada PR:

- `bash -n`
- ShellCheck
- `shfmt -d`
- suite de tests con `bats`
- smoke test de `--version` y `--help`

### Desarrollo rápido

```bash
make check    # lint + tests
make format   # aplica shfmt
make install  # instala con ./install.sh
```

Los tags `vX.Y.Z` disparan el workflow de release, que publica un tarball y su SHA256.

## Estructura del repositorio

```
fast-ventoy/
├── fast_ventoy.sh              # Script principal
├── install.sh                  # Instalador local (bin, man, completions)
├── man/
│   └── fast-ventoy.1           # Página man
├── completions/
│   ├── fast-ventoy.bash        # Autocompletado Bash
│   └── _fast-ventoy            # Autocompletado Zsh
├── tests/
│   ├── fast_ventoy.bats        # Suite de tests
│   ├── helpers/setup.bash      # Helpers y mocks
│   └── fixtures/               # JSON de lsblk para tests
├── .github/
│   ├── workflows/ci.yml        # CI
│   ├── workflows/release.yml   # Release por tag
│   ├── ISSUE_TEMPLATE/
│   └── PULL_REQUEST_TEMPLATE.md
├── Makefile                    # make check / format / install
├── .editorconfig
├── .pre-commit-config.yaml
├── CHANGELOG.md
├── CONTRIBUTING.md
├── SECURITY.md
├── LICENSE
└── README.md
```

## Roadmap

- [x] Instalación/actualización interactiva de Ventoy en USB
- [x] Verificación SHA256 fail-closed
- [x] Selección de versión específica
- [x] Modo no interactivo
- [x] `--dry-run`
- [x] Instalador local, página man y autocompletado
- [ ] Soporte experimental para múltiples USBs en lote
- [ ] Paquetes AUR y `.deb`

## Licencia

MIT — ver [LICENSE](LICENSE).
