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
- [Limitaciones](#limitaciones)
- [Solución de problemas](#solución-de-problemas)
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
  - rechaza discos con volúmenes LVM/RAID/cifrados activos;
  - desactiva swap y desmonta particiones antes de escribir;
  - exige que el dispositivo sea USB/removible salvo `--allow-internal`;
  - comprueba que no sea de solo lectura y avisa si es demasiado pequeño;
  - confirmación explícita escribiendo `SI BORRAR /dev/sdX`, mostrando el modo.
- **Descarga verificada**: obtiene el release desde la API de GitHub y valida el
  tarball contra `sha256.txt` del release (fail-closed).
- **HTTPS endurecido**: `--proto '=https'`, TLS 1.2+, reintentos y timeouts.
- **Tres modos**: instalar (`-i`), forzar instalación limpia (`-I`) y actualizar (`-u`).
- **Modo no interactivo** con `--device`, `--mode` y `--yes`, ideal para automatización.
- **`--dry-run`** para simular el flujo (incluida la disponibilidad de `sha256.txt`).
- **CLI completa**: `--help`, `--version`, `--log`, `--quiet`, `--opcion=valor`.
- **`--log` completo**: incluye la salida de `Ventoy2Disk.sh`; `--quiet` solo silencia
  información, no advertencias ni errores.
- **Manejo de señales** (`SIGINT`/`SIGTERM`) sin borrar el directorio temporal durante
  una escritura en curso.
- Colores ANSI solo en TTY, respetando `NO_COLOR` y `TERM=dumb`.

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
  VERIFY --> SAFE[validate_target_device<br/>raíz / montajes / holders LVM-RAID-crypt / removible]
  SAFE --> SELMODE[select_mode si falta --mode]
  SELMODE --> CONF[confirm_device<br/>SI BORRAR /dev/sdX + modo]
  CONF --> DL[download_ventoy<br/>GitHub API + sha256.txt]
  DL --> UMOUNT[unmount_partitions<br/>swapoff + umount]
  UMOUNT --> INSTALL[Ventoy2Disk.sh -i / -I / -u]
  INSTALL --> RESULT[show_result + verificación de labels]
```

## Requisitos

- Linux (probado en Debian/Ubuntu/Kali y derivados)
- Bash >= 4.0
- `sudo` (o ejecutar como root)
- Dependencias del sistema (util-linux + coreutils):
  `lsblk`, `findmnt`, `blockdev`, `umount`, `swapoff`, `readlink`, `awk`, `grep`,
  `sed`, `tar`, `sha256sum`, `jq`
- `curl` **o** `wget`

Instalación de dependencias en Debian/Ubuntu:

```bash
sudo apt update && sudo apt install -y curl wget tar jq util-linux coreutils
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

# Formato --opcion=valor
./fast_ventoy.sh --device=/dev/sdb --mode=update --yes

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
| `NO_COLOR` | — | Si está definida (aunque sea vacía), desactiva los colores ANSI. |
| `GITHUB_TOKEN` | — | Token opcional para la API de GitHub (evita límites de tasa). |
| `GH_TOKEN` | — | Alternativa a `GITHUB_TOKEN`. |

En automatización sin TTY, `sudo` debe poder ejecutarse sin contraseña (NOPASSWD) o
el script debe lanzarse como root. `--yes` también responde automáticamente la
confirmación interna de `Ventoy2Disk.sh`.

## Flujo interactivo

1. Lista todos los discos y detecta automáticamente USBs/removibles:

   ```
   Discos detectados:
   NAME    SIZE MODEL            TRAN  RM TYPE
   sda   238.5G WDC             sata   0 disk
   sdb    14.9G USB Flash Drive  usb   1 disk
   ```

2. Selecciona un dispositivo (o escribe la ruta manualmente).
3. Se validan las protecciones de seguridad (raíz, montajes, holders LVM/RAID/crypt,
   solo lectura y tamaño).
4. Elige el modo de instalación:
   - `[1]` Instalar Ventoy desde cero (borra el USB).
   - `[2]` Forzar instalación limpia (borra el USB).
   - `[3]` Actualizar Ventoy si ya existe.
5. Confirma escribiendo exactamente `SI BORRAR /dev/sdb` (se muestra el modo elegido).
6. Descarga Ventoy, verifica SHA256 y lo extrae.
7. Desactiva swap, desmonta las particiones y ejecuta `Ventoy2Disk.sh`.
8. Muestra el estado final y verifica que aparezcan las particiones de Ventoy.

### Timeout y señales

- Si no respondes un prompt en `PROMPT_TIMEOUT` segundos (120 por defecto), el script
  avisa y sale limpiamente.
- `Ctrl+C` / `SIGTERM` cancelan de forma segura. Si la señal llega **durante la
  escritura**, el script avisa y conserva el directorio temporal para no dejar el
  dispositivo en un estado peor.

## Seguridad

- **Protección contra el disco del sistema:** se compara el destino con el disco que
  contiene `/` (incluyendo LVM/RAID/subvolúmenes) y se rechazan montajes críticos.
- **Volúmenes activos:** se rechazan discos con LVM/RAID/cifrado activo.
- **Swap y montajes:** se desactiva el swap y se desmontan las particiones antes de escribir.
- **Solo lectura y tamaño:** se detecta un USB bloqueado y se avisa si es muy pequeño.
- **Confirmación destructiva:** se exige escribir el texto exacto `SI BORRAR /dev/sdX`.
- **Checksum fail-closed:** si el hash no coincide, se aborta siempre. `--insecure` solo
  permite continuar cuando **no se puede descargar** `sha256.txt`, nunca ante un hash
  incorrecto.
- **Descarga por HTTPS** con TLS 1.2+, reintentos y timeouts.
- **Directorio temporal** creado con `mktemp -d` y eliminado en el trap `EXIT`.
- **Log privado:** `--log` se crea con permisos `600` e incluye la salida de
  `Ventoy2Disk.sh`.
- **Validación de `sudo`** y renovación de credenciales antes de escribir.

## Limitaciones

- La detección del disco raíz cubre ext4/Btrfs/XFS, LVM, LUKS y MD RAID. **ZFS** y
  configuraciones exóticas requieren revisión manual.
- Algunos adaptadores USB-SATA se anuncian como `sata` y no como removibles; en ese
  caso hay que usar `--allow-internal` con cuidado.
- La API de GitHub sin token tiene límite de peticiones; usa `GITHUB_TOKEN` si haces
  ejecuciones frecuentes.
- Ventoy no publica firmas GPG; la integridad se basa en HTTPS + SHA256 del release.

## Solución de problemas

**No aparece mi USB**
Comprueba `lsblk` y escribe la ruta manualmente (`/dev/sdb`). Si el adaptador se anuncia
como `sata`, usa `--allow-internal`.

**`sha256.txt` no disponible**
El release podría no incluirlo. No continúes salvo que confíes en el origen; `--insecure`
omite esa comprobación, pero nunca acepta un hash incorrecto.

**`sudo` falla en automatización**
Configura NOPASSWD para el usuario o ejecuta el script como root.

**Ventoy falla con `-u`**
El USB no tiene Ventoy instalado. Usa `--mode install` o `--mode force`.

## Tests y CI

```bash
# ShellCheck
shellcheck -x -S warning fast_ventoy.sh install.sh tests/helpers/setup.bash completions/fast-ventoy.bash

# Formato
shfmt -d -i 4 -ci fast_ventoy.sh install.sh completions/fast-ventoy.bash tests/helpers/setup.bash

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
│   ├── PULL_REQUEST_TEMPLATE.md
│   └── dependabot.yml
├── Makefile                    # make check / format / install
├── .editorconfig
├── .pre-commit-config.yaml
├── .env.example
├── .gitignore
├── CHANGELOG.md
├── CONTRIBUTING.md
├── CODE_OF_CONDUCT.md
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
