#!/usr/bin/env bash
set -Eeuo pipefail
export LC_ALL=C

# ============================================================
# Ventoy USB Interactivo
# Autor: systec / ChatGPT
# Objetivo:
#   - Detectar pendrives USB
#   - Descargar la última versión de Ventoy para Linux
#   - Instalar o actualizar Ventoy
#   - Dejar el pendrive listo para copiar ISOs
#
# Probado para Linux.
# ADVERTENCIA:
#   Instalar Ventoy en modo instalación BORRA el dispositivo elegido.
# ============================================================

if [[ -t 1 ]]; then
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

cleanup() {
    if [[ -n "${WORKDIR:-}" && -d "$WORKDIR" ]]; then
        rm -rf "$WORKDIR"
    fi
}
trap cleanup EXIT
trap 'warn "Interrumpido por el usuario (SIGINT)."; cleanup; exit 130' SIGINT
trap 'warn "Señal recibida (SIGTERM)."; cleanup; exit 143' SIGTERM

log() {
    echo -e "${GREEN}[OK]${RESET} $*"
}

info() {
    echo -e "${CYAN}[INFO]${RESET} $*"
}

warn() {
    echo -e "${YELLOW}[WARN]${RESET} $*"
}

err() {
    echo -e "${RED}[ERROR]${RESET} $*" >&2
}

pause() {
    echo
    read -rp "Presiona ENTER para continuar..." || true
}

read_timed() {
    local prompt="$1"
    local varname="$2"
    local timeout="${3:-120}"
    local input=""

    if ! IFS= read -r -t "$timeout" -p "$prompt" input; then
        echo
        warn "Tiempo de espera agotado (${timeout}s). Saliendo."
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

    if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
        err "Necesitas curl o wget instalado."
        echo "Debian/Ubuntu/Kali:"
        echo "  sudo apt update && sudo apt install -y curl wget tar"
        exit 1
    fi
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
    expected="$(awk -v f="$base" '$2 == f { print $1; exit }' "$sums")"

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
    clear
    echo -e "${BOLD}${BLUE}"
    echo "============================================================"
    echo "        VENTOY USB INTERACTIVO - LINUX"
    echo "============================================================"
    echo -e "${RESET}"
    echo "Este script dejará un pendrive listo para copiar ISOs."
    echo
    echo -e "${RED}${BOLD}IMPORTANTE:${RESET} instalar Ventoy puede borrar el USB completo."
    echo "Nunca selecciones tu disco interno."
    echo
}

show_all_disks() {
    echo -e "${BOLD}Discos detectados:${RESET}"
    echo
    lsblk -d -o NAME,SIZE,MODEL,SERIAL,TRAN,RM,TYPE
    echo
}

get_usb_devices() {
    # Devuelve rutas de discos USB o removibles usando JSON (robusto ante columnas vacías).
    lsblk -J -o NAME,PATH,TYPE,TRAN,RM 2>/dev/null \
        | jq -r '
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
        ' 2>/dev/null \
        | sort -u
}

is_removable_device() {
    local dev="$1"
    lsblk -J -o NAME,PATH,TYPE,TRAN,RM "$dev" 2>/dev/null \
        | jq -e '
            .blockdevices[0]?
            | ((.tran // "" | ascii_downcase) == "usb")
              or (.rm == true)
              or (.rm == 1)
              or (.rm == "1")
        ' >/dev/null 2>&1
}

get_parent_disk() {
    local src="$1"
    local parent=""
    parent="$(lsblk -no PKNAME "$src" 2>/dev/null | head -n 1 | tr -d '[:space:]')"

    if [[ -n "$parent" ]]; then
        printf '/dev/%s\n' "$parent"
    else
        readlink -f "$src"
    fi
}

validate_target_device() {
    local dev="$1"
    local root_src root_disk dev_real root_real
    local critical_mounts=(/ /boot /boot/efi /home /usr /var /opt /srv)

    dev_real="$(readlink -f "$dev")"

    root_src="$(findmnt -n -o SOURCE / 2>/dev/null || true)"
    if [[ -n "$root_src" ]]; then
        root_disk="$(get_parent_disk "$root_src")"
        root_real="$(readlink -f "$root_disk" 2>/dev/null || true)"
        if [[ -n "$root_real" && "$dev_real" == "$root_real" ]]; then
            err "El dispositivo $dev contiene el sistema de archivos raiz (/). Abortando."
            exit 1
        fi
    fi

    local mountpoint
    while IFS= read -r mountpoint; do
        mountpoint="${mountpoint#"${mountpoint%%[![:space:]]*}"}"
        mountpoint="${mountpoint%"${mountpoint##*[![:space:]]}"}"
        [[ -z "$mountpoint" ]] && continue
        for critical in "${critical_mounts[@]}"; do
            if [[ "$mountpoint" == "$critical" ]]; then
                err "El dispositivo tiene montado un punto critico ($mountpoint). Abortando."
                exit 1
            fi
        done
    done < <(lsblk -lnpo MOUNTPOINTS "$dev" 2>/dev/null || true)

    if ! is_removable_device "$dev"; then
        if (( ALLOW_INTERNAL )); then
            warn "Dispositivo no marcado como USB/removible; continuando por --allow-internal."
        else
            err "El dispositivo $dev no parece USB/removible."
            echo "Si estas completamente seguro, usa --allow-internal."
            exit 1
        fi
    fi
}

select_device() {
    local devices=() opt i dev

    mapfile -t devices < <(get_usb_devices)

    echo -e "${BOLD}Pendrives / discos removibles detectados:${RESET}"
    echo

    if [[ "${#devices[@]}" -eq 0 ]]; then
        warn "No se detectaron dispositivos USB/removibles automáticamente."
        show_all_disks
        echo "Puedes escribir manualmente el dispositivo, por ejemplo: /dev/sdb"
        read_timed "Dispositivo destino: " TARGET_DEV
    else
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
            q|Q)
                exit 0
                ;;
            m|M)
                read_timed "Dispositivo destino, ejemplo /dev/sdb: " TARGET_DEV
                ;;
            *)
                if ! [[ "$opt" =~ ^[0-9]+$ ]]; then
                    err "Opción inválida."
                    exit 1
                fi

                if (( opt < 1 || opt > ${#devices[@]} )); then
                    err "Número fuera de rango."
                    exit 1
                fi

                TARGET_DEV="${devices[$((opt-1))]}"
                ;;
        esac
    fi

    TARGET_DEV="$(readlink -f "$TARGET_DEV" 2>/dev/null || printf '%s' "$TARGET_DEV")"

    if [[ ! -b "$TARGET_DEV" ]]; then
        err "El dispositivo no existe: $TARGET_DEV"
        exit 1
    fi

    local dev_type
    dev_type="$(lsblk -dno TYPE "$TARGET_DEV" | head -n 1 | tr -d '[:space:]')"

    if [[ "$dev_type" != "disk" ]]; then
        err "Debes seleccionar el disco completo, no una partición."
        echo "Ejemplo correcto: /dev/sdb"
        echo "Ejemplo incorrecto: /dev/sdb1"
        exit 1
    fi

    validate_target_device "$TARGET_DEV"

    echo
    echo -e "${BOLD}${YELLOW}Dispositivo seleccionado:${RESET}"
    lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS,MODEL,SERIAL,TRAN,RM "$TARGET_DEV"
    echo
}

confirm_device() {
    local confirmation
    echo -e "${RED}${BOLD}ADVERTENCIA FINAL:${RESET}"
    echo "El dispositivo seleccionado es:"
    echo
    echo "  $TARGET_DEV"
    echo
    lsblk -dnpo NAME,SIZE,MODEL,SERIAL,TRAN,RM "$TARGET_DEV"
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
    info "Revisando particiones montadas..."

    local mounted_parts=()
    mapfile -t mounted_parts < <(
        lsblk -J -o NAME,PATH,MOUNTPOINTS "$TARGET_DEV" 2>/dev/null \
            | jq -r '
                .blockdevices[]?
                | ..
                | objects
                | select([.mountpoints[]? | select(. != null and . != "")] | length > 0)
                | (.path // ("/dev/" + .name))
            '
    )

    if [[ "${#mounted_parts[@]}" -eq 0 ]]; then
        log "No hay particiones montadas."
        return
    fi

    warn "Hay particiones montadas. Se intentarán desmontar."
    for part in "${mounted_parts[@]}"; do
        echo "Desmontando $part ..."
        if ! run_sudo umount "$part"; then
            err "No se pudo desmontar $part"
            echo "Cierra ventanas del explorador de archivos o terminales usando el USB."
            exit 1
        fi
    done

    sync
    log "Particiones desmontadas."
}

download_ventoy() {
    WORKDIR="$(mktemp -d)"

    info "Consultando última versión de Ventoy desde GitHub..."

    local api_url="https://api.github.com/repos/ventoy/Ventoy/releases/latest"
    local api_json

    if command -v curl >/dev/null 2>&1; then
        if ! api_json="$(curl -fsSL "$api_url")"; then
            err "No pude consultar la API de GitHub (¿sin conexión?)."
            exit 1
        fi
    else
        if ! api_json="$(wget -qO- "$api_url")"; then
            err "No pude consultar la API de GitHub (¿sin conexión?)."
            exit 1
        fi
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

    local file
    file="${WORKDIR}/$(basename "$url")"

    info "Descargando: $file"
    download_file "$url" "$file"

    log "Descarga completada."

    info "Verificando checksum SHA256..."
    if [[ -z "$RELEASE_TAG" ]]; then
        err "No pude determinar el tag del release de Ventoy."
        exit 1
    fi

    local sha256_url="https://github.com/ventoy/Ventoy/releases/download/${RELEASE_TAG}/sha256.txt"
    local sha256_file="${WORKDIR}/sha256.txt"

    if download_file "$sha256_url" "$sha256_file"; then
        verify_sha256 "$file" "$sha256_file" || {
            err "La verificación de integridad falló. Abortando por seguridad."
            exit 1
        }
    elif (( INSECURE )); then
        warn "No se pudo descargar sha256.txt; verificación omitida por --insecure."
    else
        err "No se pudo descargar sha256.txt y no se permite continuar sin verificar."
        echo "Usa --insecure solo si confías en la red y el origen."
        exit 1
    fi

    info "Extrayendo Ventoy..."
    tar --no-same-owner -xzf "$file" -C "$WORKDIR"

    VENTOY_DIR="$(find "$WORKDIR" -maxdepth 1 -type d -name 'ventoy-*' | head -n 1)"

    if [[ -z "$VENTOY_DIR" || ! -f "$VENTOY_DIR/Ventoy2Disk.sh" ]]; then
        err "No se encontró Ventoy2Disk.sh después de extraer."
        exit 1
    fi

    chmod +x "$VENTOY_DIR/Ventoy2Disk.sh"

    log "Ventoy preparado en: $VENTOY_DIR"
}

select_mode() {
    local mode
    echo
    echo -e "${BOLD}Modo de operación:${RESET}"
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
            ;;
        2)
            VENTOY_MODE="-I"
            ;;
        3)
            VENTOY_MODE="-u"
            ;;
        q|Q)
            exit 0
            ;;
        *)
            err "Opción inválida."
            exit 1
            ;;
    esac
}

install_ventoy() {
    echo
    info "Ejecutando Ventoy2Disk.sh $VENTOY_MODE $TARGET_DEV"
    echo

    refresh_sudo

    local rc=0
    run_sudo "$VENTOY_DIR/Ventoy2Disk.sh" "$VENTOY_MODE" "$TARGET_DEV" || rc=$?

    if (( rc != 0 )); then
        err "Ventoy2Disk.sh falló con código de salida $rc"
        echo "El dispositivo podría estar en un estado inconsistente."
        exit 1
    fi

    sync
    sleep 2

    log "Proceso de Ventoy terminado."
}

show_result() {
    echo
    echo -e "${BOLD}${GREEN}Estado final del dispositivo:${RESET}"
    echo
    lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS,MODEL "$TARGET_DEV"
    echo

    echo -e "${BOLD}Siguiente paso:${RESET}"
    echo "1. Desconecta y conecta nuevamente el pendrive si tu sistema no lo monta solo."
    echo "2. Copia tus archivos ISO directamente a la partición grande del USB."
    echo "3. Arranca el equipo desde USB y Ventoy mostrará el menú de ISOs."
    echo

    echo "Ejemplo para copiar una ISO:"
    echo
    echo "  cp ~/Descargas/ubuntu.iso /media/\$USER/Ventoy/"
    echo
}

main() {
    header
    check_dependencies
    require_root_or_sudo
    show_all_disks
    select_device
    confirm_device
    unmount_partitions
    select_mode
    download_ventoy
    install_ventoy
    show_result
}

main "$@"
