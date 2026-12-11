#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly PREFIX="${PREFIX:-/usr/local}"
readonly DESTDIR="${DESTDIR:-}"

BINDIR="$DESTDIR$PREFIX/bin"
MANDIR="$DESTDIR$PREFIX/share/man/man1"
BASHCOMPDIR="$DESTDIR$PREFIX/share/bash-completion/completions"
ZSHCOMPDIR="$DESTDIR$PREFIX/share/zsh/site-functions"

SUDO=""

usage() {
    cat <<EOF
Uso: ${0##*/} [install|uninstall]

Instala fast-ventoy en \$PREFIX (por defecto /usr/local):
  - binario:     $BINDIR/fast-ventoy
  - man page:    $MANDIR/fast-ventoy.1
  - autocompletado bash/zsh

Variables:
  PREFIX=/ruta   Cambia el prefijo de instalación.
  DESTDIR=/ruta  Instalación por etapas (staging) sin sudo.

Ejemplos:
  ./install.sh
  sudo PREFIX=/usr ./install.sh
  DESTDIR=/tmp/pkg PREFIX=/usr ./install.sh
  ./install.sh uninstall
EOF
}

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || {
        echo "Falta el comando requerido: $1" >&2
        exit 1
    }
}

run() {
    if [[ -n "$SUDO" ]]; then
        sudo "$@"
    else
        "$@"
    fi
}

prepare_sudo() {
    if [[ -n "$DESTDIR" ]]; then
        return 0
    fi

    if [[ "$EUID" -eq 0 ]]; then
        return 0
    fi

    if ! command -v sudo >/dev/null 2>&1; then
        echo "Se necesita sudo o ejecutar como root." >&2
        exit 1
    fi

    SUDO="sudo"
}

cmd_install() {
    prepare_sudo

    run install -d "$BINDIR" "$MANDIR" "$BASHCOMPDIR" "$ZSHCOMPDIR"
    run install -m 0755 "$SCRIPT_DIR/fast_ventoy.sh" "$BINDIR/fast-ventoy"
    run install -m 0644 "$SCRIPT_DIR/man/fast-ventoy.1" "$MANDIR/fast-ventoy.1"
    run install -m 0644 "$SCRIPT_DIR/completions/fast-ventoy.bash" "$BASHCOMPDIR/fast-ventoy"
    run install -m 0644 "$SCRIPT_DIR/completions/_fast-ventoy" "$ZSHCOMPDIR/_fast-ventoy"

    echo "fast-ventoy instalado en $BINDIR/fast-ventoy"
    echo "Prueba: fast-ventoy --help"
}

cmd_uninstall() {
    prepare_sudo

    run rm -f \
        "$BINDIR/fast-ventoy" \
        "$MANDIR/fast-ventoy.1" \
        "$BASHCOMPDIR/fast-ventoy" \
        "$ZSHCOMPDIR/_fast-ventoy"

    echo "fast-ventoy desinstalado de $PREFIX"
}

main() {
    need_cmd install
    need_cmd rm

    case "${1:-install}" in
        install)
            cmd_install
            ;;
        uninstall)
            cmd_uninstall
            ;;
        -h | --help)
            usage
            ;;
        *)
            echo "Acción desconocida: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
}

main "$@"
