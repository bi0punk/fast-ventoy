#!/usr/bin/env bash
set -Eeuo pipefail
export LC_ALL=C

# ============================================================
# fast-ventoy - Instalador interactivo de Ventoy para Linux
# Repositorio: https://github.com/bi0punk/fast-ventoy
# Licencia: MIT
#
# ADVERTENCIA:
#   Instalar Ventoy puede BORRAR el dispositivo elegido.
# ============================================================

readonly SCRIPT_NAME="${BASH_SOURCE[0]##*/}"
readonly VERSION="2.1.0"
readonly PROMPT_TIMEOUT="${PROMPT_TIMEOUT:-120}"

if [[ -t 1 && -z "${NO_COLOR+x}" && "${TERM:-}" != "dumb" ]]; then
    RED="\033[31m"
    GREEN="\033[32m"
    YELLOW="\033[33m"
    BLUE="\033[34m"
    CYAN="\033[36m"
    BOLD="\033[1m"
    RESET="\033[0m"
else
    RED=""
    GREEN=""
    YELLOW=""
    BLUE=""
    CYAN=""
    BOLD=""
    RESET=""
fi

WORKDIR=""
VENTOY_DIR=""
SUDO=""
RELEASE_TAG=""
INSECURE=0
ALLOW_INTERNAL=0
DRY_RUN=0
ASSUME_YES=0
QUIET=0
LOG_FILE=""
INSTALLING=0
TARGET_DEV=""
VENTOY_MODE=""
REQUESTED_MODE=""
REQUESTED_VENTOY_VERSION=""

cleanup() {
    if ((INSTALLING)); then
        warn "Instalación en curso: se conserva $WORKDIR por seguridad."
        return 0
    fi

    if [[ -n "${WORKDIR:-}" && -d "$WORKDIR" ]]; then
        rm -rf "$WORKDIR"
    fi
}

on_signal() {
    local name="$1"
    local code="$2"
    echo
    if ((INSTALLING)); then
        warn "Señal $name durante la escritura. NO desconectes el USB."
        exit "$code"
    fi
    warn "Interrumpido ($name)."
    exit "$code"
}

trap cleanup EXIT
trap 'on_signal SIGINT 130' SIGINT
trap 'on_signal SIGTERM 143' SIGTERM

_emit() {
    local message="$1"
    local fd="${2:-1}"

    if ((!QUIET)) || ((fd == 2)); then
        printf '%s\n' "$message" >&"$fd"
    fi

    if [[ -n "$LOG_FILE" ]]; then
        printf '%s\n' "$message" | sed -E 's/\x1B\[[0-9;]*m//g' >>"$LOG_FILE"
    fi
}

log() { _emit "${GREEN}[OK]${RESET} $*"; }
info() { _emit "${CYAN}[INFO]${RESET} $*"; }
warn() { _emit "${YELLOW}[WARN]${RESET} $*" 2; }
err() { _emit "${RED}[ERROR]${RESET} $*" 2; }

read_timed() {
    local prompt="$1"
    local varname="$2"
    local timeout="${3:-$PROMPT_TIMEOUT}"
    local input=""
    local rc=0

    IFS= read -r -t "$timeout" -p "$prompt" input || rc=$?

    if ((rc > 128)); then
        echo
        warn "Tiempo de espera agotado (${timeout}s). Saliendo."
        exit 1
    fi

    if ((rc != 0)); then
        echo
        warn "Entrada cerrada (EOF). Saliendo."
        exit 1
    fi

    printf -v "$varname" '%s' "$input"
}

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || {
        err "Falta el comando requerido: $1"
        exit 1
    }
}

check_dependencies() {
    need_cmd lsblk
    need_cmd findmnt
    need_cmd readlink
    need_cmd awk
    need_cmd grep
    need_cmd sed
    need_cmd tar
    need_cmd sha256sum
    need_cmd jq
    need_cmd mktemp
    need_cmd find
    need_cmd sort
    need_cmd basename
    need_cmd sync
    need_cmd umount
    need_cmd chmod
    need_cmd tee

    if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
        err "Necesitas curl o wget instalado."
        echo "Debian/Ubuntu/Kali:"
        echo "  sudo apt update && sudo apt install -y curl wget tar"
        exit 1
    fi
}

init_log() {
    [[ -n "$LOG_FILE" ]] || return 0

    if ! : >"$LOG_FILE" 2>/dev/null; then
        LOG_FILE=""
        err "No se puede escribir el archivo de log indicado."
        exit 2
    fi

    chmod 600 "$LOG_FILE" 2>/dev/null || true
}

download_file() {
    local url="$1"
    local output="$2"
    local -a curl_opts=(
        --fail
        --location
        --proto '=https'
        --proto-redir '=https'
        --tlsv1.2
        --retry 3
        --retry-delay 2
        --connect-timeout 15
    )

    if [[ -t 1 ]]; then
        curl_opts+=(--progress-bar)
    else
        curl_opts+=(--silent --show-error)
    fi

    if command -v curl >/dev/null 2>&1; then
        curl "${curl_opts[@]}" "$url" --output "$output"
    else
        wget --https-only --tries=3 --timeout=15 --show-progress -O "$output" "$url"
    fi
}

http_get() {
    local url="$1"
    local token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"

    if command -v curl >/dev/null 2>&1; then
        local -a headers=(-H 'Accept: application/vnd.github+json')
        if [[ -n "$token" ]]; then
            headers+=(-H "Authorization: Bearer $token")
        fi

        curl --fail --silent --show-error --location \
            --proto '=https' --proto-redir '=https' --tlsv1.2 \
            --retry 3 --retry-delay 2 --connect-timeout 15 \
            "${headers[@]}" "$url"
    else
        local -a wget_opts=(
            --https-only
            --tries=3
            --timeout=15
            --header='Accept: application/vnd.github+json'
        )
        if [[ -n "$token" ]]; then
            wget_opts+=(--header="Authorization: Bearer $token")
        fi

        wget -qO- "${wget_opts[@]}" "$url"
    fi
}

http_exists() {
    local url="$1"
    local token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"

    if command -v curl >/dev/null 2>&1; then
        local -a headers=(-H 'Accept: application/vnd.github+json')
        if [[ -n "$token" ]]; then
            headers+=(-H "Authorization: Bearer $token")
        fi

        curl --fail --silent --show-error --location --head \
            --proto '=https' --proto-redir '=https' --tlsv1.2 \
            --retry 2 --retry-delay 1 --connect-timeout 10 \
            "${headers[@]}" --output /dev/null "$url"
    else
        local -a wget_opts=(--https-only --tries=2 --timeout=10 --spider)
        if [[ -n "$token" ]]; then
            wget_opts+=(--header="Authorization: Bearer $token")
        fi

        wget -q "${wget_opts[@]}" "$url"
    fi
}

refresh_sudo() {
    if [[ -z "$SUDO" ]]; then
        return 0
    fi

    if sudo -n -v >/dev/null 2>&1; then
        return 0
    fi

    info "Renovando credenciales de sudo..."
    if ! sudo -v; then
        err "Las credenciales de sudo caducaron o no son válidas."
        exit 1
    fi
}

run_sudo() {
    if [[ -n "$SUDO" ]]; then
        sudo "$@"
    else
        "$@"
    fi
}

verify_sha256() {
    local file="$1"
    local sums="$2"
    local base expected actual

    base="$(basename "$file")"
    expected="$(awk -v f="$base" '
        {
            name = $2
            sub(/^\*/, "", name)
            if (name == f) {
                print $1
                exit
            }
        }
    ' "$sums")"

    if [[ -z "$expected" ]]; then
        err "El archivo sha256.txt no contiene un hash para $base."
        return 1
    fi

    actual="$(sha256sum "$file" | awk '{ print $1 }')"

    if [[ "$actual" != "$expected" ]]; then
        err "SHA256 no coincide para $base"
        echo "  esperado: $expected"
        echo "  obtenido: $actual"
        return 1
    fi

    log "Checksum SHA256 verificado."
}

require_root_or_sudo() {
    if [[ "$EUID" -eq 0 ]]; then
        SUDO=""
    else
        if ! command -v sudo >/dev/null 2>&1; then
            err "Este script necesita sudo o ejecutarse como root."
            exit 1
        fi
        if ! sudo -v >/dev/null 2>&1; then
            err "sudo no funciona. Verifica que tu usuario tenga permisos de sudo."
            exit 1
        fi
        SUDO="sudo"
    fi
}

header() {
    if [[ -t 1 ]] && ((!QUIET)) && [[ "${TERM:-}" != "dumb" ]]; then
        clear 2>/dev/null || true
    fi
    echo -e "${BOLD}${BLUE}"
    echo "============================================================"
    echo "        VENTOY USB INTERACTIVO - LINUX (v${VERSION})"
    echo "============================================================"
    echo -e "${RESET}"
    echo "Este script dejará un pendrive listo para copiar ISOs."
    echo
    echo -e "${RED}${BOLD}IMPORTANTE:${RESET} instalar Ventoy puede borrar el USB completo."
    echo "Nunca selecciones tu disco interno."
    echo
}

usage() {
    cat <<EOF
${SCRIPT_NAME} ${VERSION} - Instalador interactivo de Ventoy para Linux

Uso: ${SCRIPT_NAME} [opciones]

Opciones:
  -d, --device DEV         Dispositivo destino (ej. /dev/sdb)
  -m, --mode MODE          Modo: install, force o update
  -y, --yes                No pedir confirmación (requiere --device y --mode)
      --ventoy-version V   Instalar una versión concreta (ej. 1.1.19)
      --allow-internal     Permitir discos no marcados como removibles
      --insecure           Omitir SHA256 si no se puede descargar sha256.txt
  -n, --dry-run            Mostrar acciones sin escribir en el dispositivo
  -q, --quiet              Menos salida
      --log FILE           Guardar un log en FILE
  -V, --version            Mostrar la versión
  -h, --help               Mostrar esta ayuda

Ejemplos:
  ${SCRIPT_NAME}
  ${SCRIPT_NAME} --device /dev/sdb --mode install
  ${SCRIPT_NAME} --device=/dev/sdb --mode=update --yes
  ${SCRIPT_NAME} --dry-run --device /dev/sdb --mode force

Variables de entorno:
  PROMPT_TIMEOUT   Segundos de espera en prompts (120 por defecto)
  NO_COLOR         Desactiva los colores ANSI
  GITHUB_TOKEN     Token opcional para la API de GitHub
  GH_TOKEN         Alternativa a GITHUB_TOKEN
EOF
}

parse_args() {
    while (($#)); do
        case "$1" in
            -h | --help)
                usage
                exit 0
                ;;
            -V | --version)
                printf '%s %s\n' "$SCRIPT_NAME" "$VERSION"
                exit 0
                ;;
            -d | --device)
                [[ $# -ge 2 ]] || {
                    err "Falta el valor de $1"
                    exit 2
                }
                TARGET_DEV="$2"
                shift
                ;;
            -m | --mode)
                [[ $# -ge 2 ]] || {
                    err "Falta el valor de $1"
                    exit 2
                }
                REQUESTED_MODE="$2"
                shift
                ;;
            --ventoy-version)
                [[ $# -ge 2 ]] || {
                    err "Falta el valor de $1"
                    exit 2
                }
                REQUESTED_VENTOY_VERSION="$2"
                shift
                ;;
            --log)
                [[ $# -ge 2 ]] || {
                    err "Falta el valor de $1"
                    exit 2
                }
                LOG_FILE="$2"
                shift
                ;;
            --device=*)
                TARGET_DEV="${1#*=}"
                if [[ -z "$TARGET_DEV" ]]; then
                    err "Falta el valor de --device"
                    exit 2
                fi
                ;;
            --mode=*)
                REQUESTED_MODE="${1#*=}"
                if [[ -z "$REQUESTED_MODE" ]]; then
                    err "Falta el valor de --mode"
                    exit 2
                fi
                ;;
            --ventoy-version=*)
                REQUESTED_VENTOY_VERSION="${1#*=}"
                if [[ -z "$REQUESTED_VENTOY_VERSION" ]]; then
                    err "Falta el valor de --ventoy-version"
                    exit 2
                fi
                ;;
            --log=*)
                LOG_FILE="${1#*=}"
                if [[ -z "$LOG_FILE" ]]; then
                    err "Falta el valor de --log"
                    exit 2
                fi
                ;;
            -y | --yes)
                ASSUME_YES=1
                ;;
            -n | --dry-run)
                DRY_RUN=1
                ;;
            -q | --quiet)
                QUIET=1
                ;;
            --allow-internal)
                ALLOW_INTERNAL=1
                ;;
            --insecure)
                INSECURE=1
                ;;
            --)
                shift
                break
                ;;
            -*)
                err "Opción desconocida: $1"
                usage >&2
                exit 2
                ;;
            *)
                err "Argumento inesperado: $1"
                usage >&2
                exit 2
                ;;
        esac
        shift
    done
}

normalize_mode() {
    case "${REQUESTED_MODE:-}" in
        "")
            return 0
            ;;
        install | i | -i | 1)
            VENTOY_MODE="-i"
            ;;
        force | force-install | I | -I | 2)
            VENTOY_MODE="-I"
            ;;
        update | u | -u | 3)
            VENTOY_MODE="-u"
            ;;
        *)
            err "Modo inválido: $REQUESTED_MODE (usa install, force o update)"
            exit 2
            ;;
    esac
}

mode_description() {
    case "${VENTOY_MODE:-}" in
        -i)
            printf 'instalar desde cero (borra el disco)\n'
            ;;
        -I)
            printf 'forzar instalación limpia (borra el disco)\n'
            ;;
        -u)
            printf 'actualizar Ventoy (conserva los datos)\n'
            ;;
        *)
            printf 'sin definir\n'
            ;;
    esac
}

show_all_disks() {
    echo -e "${BOLD}Discos detectados:${RESET}"
    echo
    lsblk -d -o NAME,SIZE,MODEL,SERIAL,TRAN,RM,TYPE
    echo
}

get_usb_devices() {
    # Devuelve rutas de discos USB o removibles usando JSON (robusto ante columnas vacías).
    lsblk -J -o NAME,PATH,TYPE,TRAN,RM 2>/dev/null |
        jq -r '
            .blockdevices[]?
            | ..
            | objects
            | select(.type == "disk")
            | select(
                ((.tran // "" | ascii_downcase) == "usb")
                or (.rm == true)
                or (.rm == 1)
                or (.rm == "1")
              )
            | (.path // ("/dev/" + .name))
        ' 2>/dev/null |
        sort -u
}

is_removable_device() {
    local dev="$1"
    lsblk -J -o NAME,PATH,TYPE,TRAN,RM "$dev" 2>/dev/null |
        jq -e '
            .blockdevices[0]?
            | ((.tran // "" | ascii_downcase) == "usb")
              or (.rm == true)
              or (.rm == 1)
              or (.rm == "1")
        ' >/dev/null 2>&1
}

is_readonly_device() {
    local dev="$1"

    command -v blockdev >/dev/null 2>&1 || return 1
    [[ "$(blockdev --getro "$dev" 2>/dev/null || printf '0')" == "1" ]]
}

check_device_size() {
    local dev="$1"
    local size_bytes

    size_bytes="$(lsblk -bno SIZE "$dev" 2>/dev/null | sed -n '1p')"
    [[ -n "$size_bytes" ]] || return 0

    if ((size_bytes < 1073741824)); then
        warn "El dispositivo $dev es muy pequeño ($((size_bytes / 1024 / 1024)) MiB); Ventoy podría no funcionar."
    fi
}

lsblk_mountpoints_json() {
    local dev="$1"

    if lsblk -J -o NAME,PATH,MOUNTPOINTS "$dev" 2>/dev/null; then
        return 0
    fi

    # util-linux antiguo solo soporta el campo singular MOUNTPOINT.
    lsblk -J -o NAME,PATH,MOUNTPOINT "$dev" 2>/dev/null
}

get_swap_devices() {
    local dev="$1"

    lsblk -J -o NAME,PATH,FSTYPE "$dev" 2>/dev/null |
        jq -r '
            .blockdevices[]?
            | ..
            | objects
            | select(.fstype == "swap")
            | (.path // ("/dev/" + .name))
        '
}

has_ventoy_installed() {
    local labels
    labels="$(lsblk -no LABEL "$TARGET_DEV" 2>/dev/null || true)"

    grep -qE '^(VTOYEFI|Ventoy)$' <<<"$labels"
}

get_parent_disk() {
    local src="$1"
    local cur parent type i

    cur="$(readlink -f "$src" 2>/dev/null || printf '%s' "$src")"

    for i in 1 2 3 4 5; do
        type="$(lsblk -dno TYPE "$cur" 2>/dev/null | sed -n '1s/[[:space:]]//gp')"

        if [[ -z "$type" || "$type" == "disk" ]]; then
            printf '%s\n' "$cur"
            return 0
        fi

        parent="$(lsblk -no PKNAME "$cur" 2>/dev/null | sed -n '1s/[[:space:]]//gp')"

        if [[ -z "$parent" ]]; then
            printf '%s\n' "$cur"
            return 0
        fi

        cur="/dev/$parent"
    done

    printf '%s\n' "$cur"
}

validate_target_device() {
    local dev="$1"
    local root_src root_disk dev_real root_real
    local critical_mounts=(/ /boot /boot/efi /home /usr /var /opt /srv)

    dev_real="$(readlink -f "$dev")"

    root_src="$(findmnt -n -o SOURCE -T / 2>/dev/null | sed 's/\[.*//' || true)"
    if [[ -n "$root_src" ]]; then
        root_disk="$(get_parent_disk "$root_src")"
        root_real="$(readlink -f "$root_disk" 2>/dev/null || true)"
        if [[ -n "$root_real" && "$dev_real" == "$root_real" ]]; then
            err "El dispositivo $dev contiene el sistema de archivos raiz (/). Abortando."
            exit 1
        fi

        # Cubre RAID/LVM: cualquier dispositivo subyacente de la raíz.
        local dep dep_disk dep_real
        while IFS= read -r dep; do
            dep="${dep#/dev/}"
            [[ -z "$dep" ]] && continue
            dep_disk="$(get_parent_disk "/dev/$dep")"
            dep_real="$(readlink -f "$dep_disk" 2>/dev/null || printf '%s' "$dep_disk")"
            if [[ -n "$dep_real" && "$dev_real" == "$dep_real" ]]; then
                err "El dispositivo $dev participa en el sistema de archivos raiz (/). Abortando."
                exit 1
            fi
        done < <(lsblk -sno NAME "$root_src" 2>/dev/null || true)
    fi

    local holder_json
    if ! holder_json="$(lsblk -J -o NAME,TYPE "$dev" 2>/dev/null)"; then
        err "No se pudo inspeccionar el estado de $dev."
        exit 1
    fi

    if jq -e '
        .. | objects
        | select(
            .type == "lvm"
            or .type == "crypt"
            or ((.type // "") | startswith("raid"))
          )
    ' >/dev/null 2>&1 <<<"$holder_json"; then
        err "El dispositivo $dev tiene volúmenes LVM/RAID/cifrados activos. Abortando."
        echo "Desactívalos (vgchange -an, cryptsetup luksClose, mdadm --stop) antes de continuar."
        exit 1
    fi

    if lsblk -sno TYPE "$dev" 2>/dev/null | grep -qE '^(raid|lvm|crypt)$'; then
        err "El dispositivo $dev participa en un volumen LVM/RAID/cifrado activo. Abortando."
        exit 1
    fi

    local part_name
    while IFS= read -r part_name; do
        [[ -z "$part_name" ]] && continue
        if lsblk -sno TYPE "/dev/$part_name" 2>/dev/null | grep -qE '^(raid|lvm|crypt)$'; then
            err "El dispositivo $dev participa en un volumen LVM/RAID/cifrado activo (partición $part_name). Abortando."
            exit 1
        fi
    done < <(jq -r '.. | objects | select(.type == "part") | .name // empty' <<<"$holder_json")

    local mountpoint critical critical_hit
    while IFS= read -r mountpoint; do
        [[ -z "$mountpoint" ]] && continue

        critical_hit=""
        for critical in "${critical_mounts[@]}"; do
            if [[ "$mountpoint" == "$critical" ]] ||
                [[ "$critical" != "/" && "$mountpoint" == "$critical/"* ]]; then
                critical_hit="$critical"
                break
            fi
        done

        if [[ -n "$critical_hit" ]]; then
            err "El dispositivo tiene montado un punto critico ($mountpoint). Abortando."
            exit 1
        fi
    done < <(
        lsblk_mountpoints_json "$dev" |
            jq -r '
                .blockdevices[]?
                | ..
                | objects
                | ((.mountpoints[]?) // (.mountpoint?))
                | select(. != null and . != "")
            ' 2>/dev/null || true
    )

    if ! is_removable_device "$dev"; then
        if ((ALLOW_INTERNAL)); then
            warn "Dispositivo no marcado como USB/removible; continuando por --allow-internal."
        else
            err "El dispositivo $dev no parece USB/removible."
            echo "Si estas completamente seguro, usa --allow-internal."
            exit 1
        fi
    fi
}

verify_target_device() {
    TARGET_DEV="$(readlink -f "$TARGET_DEV" 2>/dev/null || printf '%s' "$TARGET_DEV")"

    if [[ ! -b "$TARGET_DEV" ]]; then
        err "El dispositivo no existe: $TARGET_DEV"
        exit 1
    fi

    local dev_type
    dev_type="$(lsblk -dno TYPE "$TARGET_DEV" 2>/dev/null | sed -n '1s/[[:space:]]//gp')"

    if [[ "$dev_type" != "disk" ]]; then
        err "Debes seleccionar el disco completo, no una partición."
        echo "Ejemplo correcto: /dev/sdb"
        echo "Ejemplo incorrecto: /dev/sdb1"
        exit 1
    fi

    if is_readonly_device "$TARGET_DEV"; then
        err "El dispositivo $TARGET_DEV está en modo solo lectura."
        echo "Revisa el interruptor físico o el adaptador antes de continuar."
        exit 1
    fi

    check_device_size "$TARGET_DEV"
    validate_target_device "$TARGET_DEV"

    echo
    echo -e "${BOLD}${YELLOW}Dispositivo seleccionado:${RESET}"
    lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS,MODEL,SERIAL,TRAN,RM "$TARGET_DEV"
    echo
}

select_device() {
    local devices=() opt i dev

    if [[ -n "$TARGET_DEV" ]]; then
        info "Usando dispositivo indicado por parámetro: $TARGET_DEV"
        verify_target_device
        return 0
    fi

    mapfile -t devices < <(get_usb_devices)

    echo -e "${BOLD}Pendrives / discos removibles detectados:${RESET}"
    echo

    if [[ "${#devices[@]}" -eq 0 ]]; then
        warn "No se detectaron dispositivos USB/removibles automáticamente."
        show_all_disks
        echo "Puedes escribir manualmente el dispositivo, por ejemplo: /dev/sdb"
        read_timed "Dispositivo destino: " TARGET_DEV
    else
        while true; do
            for i in "${!devices[@]}"; do
                dev="${devices[$i]}"
                echo "[$((i + 1))] $(lsblk -dnpo NAME,SIZE,MODEL,SERIAL,TRAN,RM "$dev" | sed -E 's/[[:space:]]+/ /g')"
            done

            echo
            echo "[m] Escribir manualmente otro dispositivo"
            echo "[q] Salir"
            echo
            read_timed "Selecciona una opción: " opt

            case "$opt" in
                q | Q)
                    exit 0
                    ;;
                m | M)
                    read_timed "Dispositivo destino, ejemplo /dev/sdb: " TARGET_DEV
                    break
                    ;;
                *)
                    if ! [[ "$opt" =~ ^[0-9]+$ ]]; then
                        warn "Opción inválida."
                        echo
                        continue
                    fi

                    if ((opt < 1 || opt > ${#devices[@]})); then
                        warn "Número fuera de rango."
                        echo
                        continue
                    fi

                    TARGET_DEV="${devices[$((opt - 1))]}"
                    break
                    ;;
            esac
        done
    fi

    verify_target_device
}

confirm_device() {
    local confirmation

    if ((DRY_RUN)); then
        info "[dry-run] Confirmación destructiva omitida (modo: $(mode_description))."
        return 0
    fi

    if ((ASSUME_YES)); then
        warn "Confirmación destructiva omitida por --yes sobre $TARGET_DEV (modo: $(mode_description))."
        return 0
    fi

    echo -e "${RED}${BOLD}ADVERTENCIA FINAL:${RESET}"
    echo "El dispositivo seleccionado es:"
    echo
    echo "  $TARGET_DEV"
    echo
    lsblk -dnpo NAME,SIZE,MODEL,SERIAL,TRAN,RM "$TARGET_DEV"
    echo
    echo "Modo: $(mode_description)"
    echo
    echo "Para confirmar, escribe exactamente:"
    echo -e "  ${BOLD}SI BORRAR $TARGET_DEV${RESET}"
    echo
    read_timed "> " confirmation

    if [[ "$confirmation" != "SI BORRAR $TARGET_DEV" ]]; then
        err "Confirmación incorrecta. No se hizo ningún cambio."
        exit 1
    fi
}

unmount_partitions() {
    info "Revisando particiones montadas y swap activo..."

    local mounted_parts=()
    local swap_parts=()
    local output=""
    local swap_output=""

    if ! output="$(lsblk_mountpoints_json "$TARGET_DEV" | jq -r '
        .blockdevices[]?
        | ..
        | objects
        | select([((.mountpoints[]?) // (.mountpoint?)) | select(. != null and . != "")] | length > 0)
        | (.path // ("/dev/" + .name))
    ')"; then
        err "No se pudo determinar si hay particiones montadas en $TARGET_DEV."
        exit 1
    fi

    if ! swap_output="$(get_swap_devices "$TARGET_DEV")"; then
        err "No se pudo determinar si hay swap activo en $TARGET_DEV."
        exit 1
    fi

    if [[ -n "$output" ]]; then
        mapfile -t mounted_parts <<<"$output"
    fi

    if [[ -n "$swap_output" ]]; then
        mapfile -t swap_parts <<<"$swap_output"
    fi

    if [[ "${#mounted_parts[@]}" -eq 0 && "${#swap_parts[@]}" -eq 0 ]]; then
        log "No hay particiones montadas ni swap activo."
        return
    fi

    if ((DRY_RUN)); then
        if [[ "${#swap_parts[@]}" -gt 0 ]]; then
            info "[dry-run] Se desactivaría swap: ${swap_parts[*]}"
        fi
        if [[ "${#mounted_parts[@]}" -gt 0 ]]; then
            info "[dry-run] Se desmontarían: ${mounted_parts[*]}"
        fi
        return 0
    fi

    if [[ "${#swap_parts[@]}" -gt 0 ]]; then
        need_cmd swapoff
        warn "Hay swap activo en el dispositivo. Se intentará desactivar."
        for part in "${swap_parts[@]}"; do
            [[ -z "$part" ]] && continue
            echo "Desactivando swap $part ..."
            if ! run_sudo swapoff "$part"; then
                err "No se pudo desactivar swap en $part"
                exit 1
            fi
        done
    fi

    if [[ "${#mounted_parts[@]}" -gt 0 ]]; then
        warn "Hay particiones montadas. Se intentarán desmontar."
        for part in "${mounted_parts[@]}"; do
            [[ -z "$part" ]] && continue
            echo "Desmontando $part ..."
            if ! run_sudo umount "$part"; then
                err "No se pudo desmontar $part"
                echo "Cierra ventanas del explorador de archivos o terminales usando el USB."
                exit 1
            fi
        done
    fi

    sync
    log "Particiones desmontadas y swap desactivado."
}

download_ventoy() {
    WORKDIR="$(mktemp -d)"

    local api_url
    local version_label="última versión"

    if [[ -n "$REQUESTED_VENTOY_VERSION" ]]; then
        local requested="${REQUESTED_VENTOY_VERSION#v}"
        api_url="https://api.github.com/repos/ventoy/Ventoy/releases/tags/v${requested}"
        version_label="versión ${requested}"
    else
        api_url="https://api.github.com/repos/ventoy/Ventoy/releases/latest"
    fi

    info "Consultando ${version_label} de Ventoy desde GitHub..."

    local api_json
    local fetch_error="No pude consultar la API de GitHub (¿sin conexión?)."

    if [[ -n "$REQUESTED_VENTOY_VERSION" ]]; then
        fetch_error="No se encontró la versión ${REQUESTED_VENTOY_VERSION} de Ventoy."
    fi

    if ! api_json="$(http_get "$api_url")"; then
        err "$fetch_error"
        exit 1
    fi

    if ! jq -e . >/dev/null 2>&1 <<<"$api_json"; then
        err "Respuesta inválida de la API de GitHub."
        exit 1
    fi

    local url
    url="$(jq -r '[.assets[]? | select(.name | test("^ventoy-[0-9.]+-linux\\.tar\\.gz$"))][0].browser_download_url // empty' <<<"$api_json")"
    RELEASE_TAG="$(jq -r '.tag_name // empty' <<<"$api_json")"

    if [[ -z "$url" ]]; then
        err "No pude obtener automáticamente el enlace de Ventoy."
        echo "Puedes descargarlo manualmente desde:"
        echo "  https://www.ventoy.net/en/download.html"
        exit 1
    fi

    local sha256_url=""
    local sha256_file=""
    if [[ -n "$RELEASE_TAG" ]]; then
        sha256_url="https://github.com/ventoy/Ventoy/releases/download/${RELEASE_TAG}/sha256.txt"
        sha256_file="${WORKDIR}/sha256.txt"
    fi

    if ((DRY_RUN)); then
        info "[dry-run] Release: ${RELEASE_TAG:-desconocido}"
        info "[dry-run] Descargaría: $url"
        if [[ -n "$sha256_url" ]]; then
            info "[dry-run] Verificaría SHA256 con: $sha256_url"
            if http_exists "$sha256_url"; then
                info "[dry-run] sha256.txt disponible."
            elif ((INSECURE)); then
                warn "[dry-run] sha256.txt no disponible; se omitiría por --insecure."
            else
                warn "[dry-run] sha256.txt no disponible; la ejecución real fallaría (usa --insecure para omitir)."
            fi
        else
            warn "[dry-run] No se pudo determinar el tag del release; no se puede comprobar sha256.txt."
        fi
        return 0
    fi

    local file
    file="${WORKDIR}/$(basename "$url")"

    info "Descargando: $file"
    if ! download_file "$url" "$file"; then
        err "Falló la descarga de Ventoy."
        exit 1
    fi

    log "Descarga completada."

    info "Verificando checksum SHA256..."
    if [[ -z "$RELEASE_TAG" || -z "$sha256_url" ]]; then
        err "No pude determinar el tag del release de Ventoy."
        exit 1
    fi

    if download_file "$sha256_url" "$sha256_file"; then
        verify_sha256 "$file" "$sha256_file" || {
            err "La verificación de integridad falló. Abortando por seguridad."
            exit 1
        }
    elif ((INSECURE)); then
        warn "No se pudo descargar sha256.txt; verificación omitida por --insecure."
    else
        err "No se pudo descargar sha256.txt y no se permite continuar sin verificar."
        echo "Usa --insecure solo si confías en la red y el origen."
        exit 1
    fi

    info "Extrayendo Ventoy..."
    tar --no-same-owner -xzf "$file" -C "$WORKDIR"

    VENTOY_DIR="$(find "$WORKDIR" -maxdepth 1 -type d -name 'ventoy-*' -print -quit)"

    if [[ -z "$VENTOY_DIR" || ! -f "$VENTOY_DIR/Ventoy2Disk.sh" ]]; then
        err "No se encontró Ventoy2Disk.sh después de extraer."
        exit 1
    fi

    chmod +x "$VENTOY_DIR/Ventoy2Disk.sh"

    log "Ventoy preparado en: $VENTOY_DIR"
}

select_mode() {
    local mode

    if [[ -n "$VENTOY_MODE" ]]; then
        if [[ "$VENTOY_MODE" == "-u" ]] && ! has_ventoy_installed; then
            warn "No se detectó Ventoy en $TARGET_DEV; la actualización (-u) podría fallar."
        elif [[ "$VENTOY_MODE" != "-u" ]] && has_ventoy_installed; then
            warn "Ya hay Ventoy en $TARGET_DEV; se sobrescribirá."
        fi
        info "Modo seleccionado por parámetro: $VENTOY_MODE"
        return 0
    fi

    if ((ASSUME_YES)); then
        err "--yes requiere indicar --mode (install, force o update)."
        exit 2
    fi

    echo
    echo -e "${BOLD}Modo de operación:${RESET}"
    echo

    if has_ventoy_installed; then
        info "Se detectó Ventoy en $TARGET_DEV; se recomienda actualizar ([3])."
    else
        info "No se detectó Ventoy en $TARGET_DEV; se recomienda instalar ([1])."
    fi

    while true; do
        echo
        echo "[1] Instalar Ventoy desde cero BORRANDO el USB"
        echo "[2] Forzar instalación limpia BORRANDO el USB"
        echo "[3] Actualizar Ventoy si ya existe en el USB"
        echo "[q] Salir"
        echo
        read_timed "Selecciona una opción: " mode

        case "$mode" in
            1)
                VENTOY_MODE="-i"
                break
                ;;
            2)
                VENTOY_MODE="-I"
                break
                ;;
            3)
                VENTOY_MODE="-u"
                break
                ;;
            q | Q)
                exit 0
                ;;
            *)
                warn "Opción inválida."
                ;;
        esac
    done
}

install_ventoy() {
    echo
    info "Ejecutando Ventoy2Disk.sh $VENTOY_MODE $TARGET_DEV"
    echo

    if ((DRY_RUN)); then
        info "[dry-run] Comando que se ejecutaría:"
        echo "  ${SUDO:+sudo }$VENTOY_DIR/Ventoy2Disk.sh $VENTOY_MODE $TARGET_DEV"
        return 0
    fi

    refresh_sudo

    # Ventoy2Disk.sh pide su propia confirmación "Continue? (y/n)".
    # La respondemos automáticamente porque este script ya confirmó antes.
    local answers="$WORKDIR/ventoy_answers.txt"
    printf 'y\ny\ny\ny\ny\n' >"$answers"

    INSTALLING=1
    local rc=0

    if [[ -n "$LOG_FILE" ]]; then
        set +e
        run_sudo "$VENTOY_DIR/Ventoy2Disk.sh" "$VENTOY_MODE" "$TARGET_DEV" <"$answers" 2>&1 | tee -a "$LOG_FILE"
        rc=${PIPESTATUS[0]}
        set -e
    else
        run_sudo "$VENTOY_DIR/Ventoy2Disk.sh" "$VENTOY_MODE" "$TARGET_DEV" <"$answers" || rc=$?
    fi

    INSTALLING=0

    if ((rc != 0)); then
        err "Ventoy2Disk.sh falló con código de salida $rc"
        echo "El dispositivo podría estar en un estado inconsistente."
        exit 1
    fi

    sync
    sleep 2

    log "Proceso de Ventoy terminado."
}

show_result() {
    if ((DRY_RUN)); then
        echo
        info "[dry-run] Simulación completada. No se modificó ningún dispositivo."
        return 0
    fi

    echo
    echo -e "${BOLD}${GREEN}Estado final del dispositivo:${RESET}"
    echo
    lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS,MODEL "$TARGET_DEV"
    echo

    if has_ventoy_installed; then
        log "Particiones de Ventoy detectadas en $TARGET_DEV."
    else
        warn "No se detectaron labels de Ventoy; verifica el estado del dispositivo."
    fi
    echo

    echo -e "${BOLD}Siguiente paso:${RESET}"
    echo "1. Desconecta y conecta nuevamente el pendrive si tu sistema no lo monta solo."
    echo "2. Copia tus archivos ISO directamente a la partición grande del USB."
    echo "3. Arranca el equipo desde USB y Ventoy mostrará el menú de ISOs."
    echo "4. Expulsa el USB de forma segura antes de desconectarlo."
    echo

    echo "Ejemplo para copiar una ISO:"
    echo
    echo "  cp ~/Descargas/ubuntu.iso /media/\$USER/Ventoy/"
    echo
}

main() {
    parse_args "$@"
    init_log

    header

    if ((ASSUME_YES)) && [[ -z "$TARGET_DEV" ]]; then
        err "--yes requiere indicar --device."
        exit 2
    fi

    if [[ ! -t 0 && -z "$TARGET_DEV" ]]; then
        err "Entrada no interactiva detectada. Usa --device y --mode."
        exit 2
    fi

    check_dependencies
    normalize_mode

    if ((DRY_RUN)); then
        warn "Modo dry-run: no se escribirá en ningún dispositivo."
    else
        require_root_or_sudo
    fi

    if [[ -z "$TARGET_DEV" ]]; then
        show_all_disks
    fi

    select_device
    select_mode
    confirm_device
    download_ventoy
    unmount_partitions
    install_ventoy
    show_result
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
