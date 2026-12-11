#!/usr/bin/env bats

load 'helpers/setup'

@test "read_timed asigna el valor introducido" {
    run bash -c "source '$PROJECT_ROOT/fast_ventoy.sh'; read_timed 'P: ' value 2 <<< 'hola'; echo \"\$value\""
    [ "$status" -eq 0 ]
    [ "$output" = "hola" ]
}

@test "verify_sha256 acepta un hash correcto" {
    local file="$BATS_TEST_TMPDIR/ventoy-1.0-test-linux.tar.gz"
    printf 'contenido de prueba' >"$file"
    local hash
    hash="$(sha256sum "$file" | awk '{ print $1 }')"
    printf '%s  %s\n' "$hash" "$(basename "$file")" >"$BATS_TEST_TMPDIR/sha256.txt"

    run verify_sha256 "$file" "$BATS_TEST_TMPDIR/sha256.txt"
    [ "$status" -eq 0 ]
    [[ "$output" == *"verificado"* ]]
}

@test "verify_sha256 rechaza un hash que no coincide" {
    local file="$BATS_TEST_TMPDIR/ventoy-1.0-test-linux.tar.gz"
    printf 'contenido de prueba' >"$file"
    printf 'deadbeef  %s\n' "$(basename "$file")" >"$BATS_TEST_TMPDIR/sha256.txt"

    run verify_sha256 "$file" "$BATS_TEST_TMPDIR/sha256.txt"
    [ "$status" -ne 0 ]
    [[ "$output" == *"no coincide"* ]]
}

@test "verify_sha256 falla si falta el hash del archivo" {
    local file="$BATS_TEST_TMPDIR/ventoy-1.0-test-linux.tar.gz"
    printf 'contenido de prueba' >"$file"
    printf 'deadbeef  otro-archivo.tar.gz\n' >"$BATS_TEST_TMPDIR/sha256.txt"

    run verify_sha256 "$file" "$BATS_TEST_TMPDIR/sha256.txt"
    [ "$status" -ne 0 ]
    [[ "$output" == *"no contiene un hash"* ]]
}

@test "verify_sha256 acepta el marcador binario (*) de sha256sum" {
    local file="$BATS_TEST_TMPDIR/ventoy-1.0-test-linux.tar.gz"
    printf 'contenido de prueba' >"$file"
    local hash
    hash="$(sha256sum "$file" | awk '{ print $1 }')"
    printf '%s *%s\n' "$hash" "$(basename "$file")" >"$BATS_TEST_TMPDIR/sha256.txt"

    run verify_sha256 "$file" "$BATS_TEST_TMPDIR/sha256.txt"
    [ "$status" -eq 0 ]
}

@test "validate_target_device rechaza el disco raiz" {
    make_mock findmnt 'echo /dev/sda2'
    make_mock lsblk 'case "$*" in
        *"NAME,TYPE"*) printf "{\"blockdevices\":[]}" ;;
        *"-sno NAME"*) printf "sda2\nsda\n" ;;
        *PKNAME*) echo sda ;;
        *TYPE*) case "$*" in *"/dev/sda2"*) echo part ;; *) echo disk ;; esac ;;
        *) printf "{\"blockdevices\":[]}" ;;
    esac'

    run validate_target_device /dev/sda
    [ "$status" -eq 1 ]
    [[ "$output" == *"sistema de archivos raiz"* ]]
}

@test "validate_target_device rechaza holders LVM activos" {
    make_mock findmnt 'echo /dev/sda2'
    make_mock lsblk 'case "$*" in
        *"NAME,TYPE"*) printf "{\"blockdevices\":[{\"name\":\"sdb\",\"type\":\"disk\",\"children\":[{\"name\":\"sdb1\",\"type\":\"lvm\"}]}]}" ;;
        *"-sno NAME"*) printf "sda2\nsda\n" ;;
        *PKNAME*) echo sda ;;
        *TYPE*) case "$*" in *"/dev/sda2"*) echo part ;; *) echo disk ;; esac ;;
        *) echo "" ;;
    esac'

    run validate_target_device /dev/sdb
    [ "$status" -eq 1 ]
    [[ "$output" == *"LVM/RAID/cifrados activos"* ]]
}

@test "validate_target_device detecta RAID activo en una particion" {
    make_mock findmnt 'echo /dev/sda2'
    make_mock lsblk 'case "$*" in
        *"NAME,TYPE"*) printf "{\"blockdevices\":[{\"name\":\"sdb\",\"type\":\"disk\",\"children\":[{\"name\":\"sdb1\",\"type\":\"part\"}]}]}" ;;
        *"-sno NAME"*) printf "sda2\nsda\n" ;;
        *"-sno TYPE"*"/dev/sdb1"*) printf "part\nraid1\n" ;;
        *PKNAME*) echo sda ;;
        *TYPE*) case "$*" in *"/dev/sda2"*) echo part ;; *) echo disk ;; esac ;;
        *) echo "" ;;
    esac'

    run validate_target_device /dev/sdb
    [ "$status" -eq 1 ]
    [[ "$output" == *"participa en un volumen"* ]]
}

@test "validate_target_device rechaza montajes criticos anidados" {
    make_mock findmnt 'echo /dev/sda2'
    make_mock lsblk 'case "$*" in
        *"NAME,TYPE"*) printf "{\"blockdevices\":[]}" ;;
        *"-sno NAME"*) printf "sda2\nsda\n" ;;
        *MOUNTPOINTS*) printf "{\"blockdevices\":[{\"name\":\"sdb\",\"path\":\"/dev/sdb\",\"type\":\"disk\",\"mountpoints\":[\"/home/usuario\",\"/\"]}]}" ;;
        *PKNAME*) echo sda ;;
        *TYPE*) case "$*" in *"/dev/sda2"*) echo part ;; *) echo disk ;; esac ;;
        *) echo "" ;;
    esac'

    run validate_target_device /dev/sdb
    [ "$status" -eq 1 ]
    [[ "$output" == *"punto critico"* ]]
}

@test "validate_target_device detecta discos que forman parte de un RAID raiz" {
    make_mock findmnt 'echo /dev/md0'
    make_mock lsblk 'case "$*" in
        *"NAME,TYPE"*) printf "{\"blockdevices\":[]}" ;;
        *"-sno NAME"*) printf "md0\nsda1\nsdb1\n" ;;
        *PKNAME*)
            case "$*" in
                *"/dev/sda1"*) echo sda ;;
                *"/dev/sdb1"*) echo sdb ;;
                *) echo "" ;;
            esac
            ;;
        *TYPE*)
            case "$*" in
                *"/dev/md0"*) echo raid1 ;;
                *"/dev/sda1"* | *"/dev/sdb1"*) echo part ;;
                *) echo disk ;;
            esac
            ;;
        *) echo "" ;;
    esac'

    run validate_target_device /dev/sda
    [ "$status" -eq 1 ]
    [[ "$output" == *"participa en el sistema de archivos raiz"* ]]
}

@test "validate_target_device soporta util-linux antiguo (MOUNTPOINT)" {
    make_mock findmnt 'echo /dev/sda2'
    make_mock lsblk 'case "$*" in
        *"NAME,TYPE"*) printf "{\"blockdevices\":[]}" ;;
        *MOUNTPOINTS*) exit 1 ;;
        *MOUNTPOINT*) printf "{\"blockdevices\":[{\"name\":\"sdb\",\"path\":\"/dev/sdb\",\"type\":\"disk\",\"mountpoint\":\"/home/usuario\"}]}" ;;
        *"-sno NAME"*) echo "" ;;
        *PKNAME*) echo sda ;;
        *TYPE*) case "$*" in *"/dev/sda2"*) echo part ;; *) echo disk ;; esac ;;
        *) echo "" ;;
    esac'

    run validate_target_device /dev/sdb
    [ "$status" -eq 1 ]
    [[ "$output" == *"punto critico"* ]]
}

@test "get_usb_devices detecta USB y removibles y descarta SATA" {
    export LSBLK_JSON="$FIXTURES/lsblk_mixed.json"
    make_mock lsblk 'cat "$LSBLK_JSON"'

    run get_usb_devices
    [ "$status" -eq 0 ]
    [ "$output" = $'/dev/sdb\n/dev/sdc' ]
}

@test "is_removable_device es verdadero para un USB" {
    export LSBLK_JSON="$FIXTURES/lsblk_removable.json"
    make_mock lsblk 'cat "$LSBLK_JSON"'

    run is_removable_device /dev/sdb
    [ "$status" -eq 0 ]
}

@test "is_removable_device es falso para un disco interno" {
    export LSBLK_JSON="$FIXTURES/lsblk_internal.json"
    make_mock lsblk 'cat "$LSBLK_JSON"'

    run is_removable_device /dev/sda
    [ "$status" -ne 0 ]
}

@test "is_readonly_device detecta el modo solo lectura" {
    make_mock blockdev 'echo 1'
    run is_readonly_device /dev/sdb
    [ "$status" -eq 0 ]
}

@test "is_readonly_device es falso en modo escritura" {
    make_mock blockdev 'echo 0'
    run is_readonly_device /dev/sdb
    [ "$status" -ne 0 ]
}

@test "check_device_size advierte con dispositivos pequenos" {
    make_mock lsblk 'echo 536870912'
    run check_device_size /dev/sdb
    [ "$status" -eq 0 ]
    [[ "$output" == *"muy pequeño"* ]]
}

@test "check_device_size no advierte con dispositivos grandes" {
    make_mock lsblk 'echo 17179869184'
    run check_device_size /dev/sdb
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "get_parent_disk resuelve una particion a su disco" {
    make_mock lsblk 'case "$*" in
        *PKNAME*) echo sda ;;
        *TYPE*) case "$*" in *"/dev/sda1"*) echo part ;; *) echo disk ;; esac ;;
        *) echo "" ;;
    esac'

    run get_parent_disk /dev/sda1
    [ "$status" -eq 0 ]
    [ "$output" = "/dev/sda" ]
}

@test "get_parent_disk sube por LVM hasta el disco fisico" {
    make_mock lsblk 'case "$*" in
        *PKNAME*)
            case "$*" in
                *"/dev/mapper/vg-root"*) echo nvme0n1p3 ;;
                *"/dev/nvme0n1p3"*) echo nvme0n1 ;;
                *) echo "" ;;
            esac
            ;;
        *TYPE*)
            case "$*" in
                *"/dev/mapper/vg-root"*) echo lvm ;;
                *"/dev/nvme0n1p3"*) echo part ;;
                *) echo disk ;;
            esac
            ;;
        *) echo "" ;;
    esac'

    run get_parent_disk /dev/mapper/vg-root
    [ "$status" -eq 0 ]
    [ "$output" = "/dev/nvme0n1" ]
}

@test "normalize_mode traduce install, force y update" {
    REQUESTED_MODE=install
    normalize_mode
    [ "$VENTOY_MODE" = "-i" ]

    REQUESTED_MODE=force
    normalize_mode
    [ "$VENTOY_MODE" = "-I" ]

    REQUESTED_MODE=update
    normalize_mode
    [ "$VENTOY_MODE" = "-u" ]
}

@test "normalize_mode rechaza un modo invalido" {
    REQUESTED_MODE="destruir"
    run normalize_mode
    [ "$status" -eq 2 ]
}

@test "install_ventoy responde las confirmaciones de Ventoy2Disk" {
    cat >"$BATS_TEST_TMPDIR/Ventoy2Disk.sh" <<'MOCK'
#!/usr/bin/env bash
read -r first
read -r second
[[ "$first" == "y" && "$second" == "y" ]]
MOCK
    chmod +x "$BATS_TEST_TMPDIR/Ventoy2Disk.sh"

    WORKDIR="$BATS_TEST_TMPDIR"
    VENTOY_DIR="$BATS_TEST_TMPDIR"
    TARGET_DEV="/dev/fake"
    SUDO=""
    VENTOY_MODE="-i"

    run install_ventoy
    [ "$status" -eq 0 ]
}

@test "install_ventoy propaga el codigo de salida de Ventoy2Disk" {
    cat >"$BATS_TEST_TMPDIR/Ventoy2Disk.sh" <<'MOCK'
#!/usr/bin/env bash
exit 7
MOCK
    chmod +x "$BATS_TEST_TMPDIR/Ventoy2Disk.sh"

    WORKDIR="$BATS_TEST_TMPDIR"
    VENTOY_DIR="$BATS_TEST_TMPDIR"
    TARGET_DEV="/dev/fake"
    SUDO=""
    VENTOY_MODE="-i"

    run install_ventoy
    [ "$status" -eq 1 ]
    [[ "$output" == *"código de salida 7"* ]]
}

@test "read_timed distingue EOF de timeout" {
    run bash -c "source '$PROJECT_ROOT/fast_ventoy.sh'; read_timed 'P: ' value 2 </dev/null"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Entrada cerrada (EOF)"* ]]
}

@test "_emit escribe el log sin codigos ANSI" {
    LOG_FILE="$BATS_TEST_TMPDIR/run.log"
    _emit $'\033[32mhola\033[0m'

    run cat "$LOG_FILE"
    [ "$output" = "hola" ]
}

@test "init_log rechaza una ruta no escribible" {
    LOG_FILE="/ruta/que/no/existe/run.log"
    run init_log
    [ "$status" -eq 2 ]
    [[ "$output" == *"No se puede escribir"* ]]
}

@test "unmount_partitions falla si no puede leer los montajes" {
    make_mock lsblk 'exit 1'
    TARGET_DEV="/dev/sdb"

    run unmount_partitions
    [ "$status" -eq 1 ]
    [[ "$output" == *"No se pudo determinar"* ]]
}

@test "unmount_partitions no hace nada si no hay montajes" {
    make_mock lsblk 'printf "{\"blockdevices\":[]}"'
    TARGET_DEV="/dev/sdb"

    run unmount_partitions
    [ "$status" -eq 0 ]
    [[ "$output" == *"No hay particiones montadas"* ]]
}

@test "unmount_partitions desmonta las particiones montadas" {
    export LSBLK_JSON="$BATS_TEST_TMPDIR/mounted.json"
    cat >"$LSBLK_JSON" <<'JSON'
{
  "blockdevices": [
    {
      "name": "sdb",
      "path": "/dev/sdb",
      "type": "disk",
      "mountpoints": [],
      "children": [
        { "name": "sdb1", "path": "/dev/sdb1", "type": "part", "mountpoints": ["/media/usb"] }
      ]
    }
  ]
}
JSON
    make_mock lsblk 'cat "$LSBLK_JSON"'
    make_mock umount 'echo "UMOUNT $*"'
    TARGET_DEV="/dev/sdb"
    SUDO=""

    run unmount_partitions
    [ "$status" -eq 0 ]
    [[ "$output" == *"UMOUNT /dev/sdb1"* ]]
}

@test "unmount_partitions desactiva swap activo" {
    export LSBLK_JSON="$BATS_TEST_TMPDIR/swap.json"
    cat >"$LSBLK_JSON" <<'JSON'
{
  "blockdevices": [
    {
      "name": "sdb",
      "path": "/dev/sdb",
      "type": "disk",
      "fstype": null,
      "mountpoints": [],
      "children": [
        { "name": "sdb2", "path": "/dev/sdb2", "type": "part", "fstype": "swap", "mountpoints": [] }
      ]
    }
  ]
}
JSON
    make_mock lsblk 'cat "$LSBLK_JSON"'
    make_mock swapoff 'echo "SWAPOFF $*"'
    make_mock umount 'echo "UMOUNT $*"'
    TARGET_DEV="/dev/sdb"
    SUDO=""

    run unmount_partitions
    [ "$status" -eq 0 ]
    [[ "$output" == *"SWAPOFF /dev/sdb2"* ]]
    [[ "$output" != *"UMOUNT"* ]]
}

@test "warn se muestra aunque QUIET=1" {
    QUIET=1
    run warn "ADVERTENCIA-VISIBLE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"ADVERTENCIA-VISIBLE"* ]]
}

@test "info con QUIET=1 no se muestra pero si se registra" {
    LOG_FILE="$BATS_TEST_TMPDIR/quiet.log"
    : >"$LOG_FILE"
    QUIET=1

    run info "INFO-REGISTRADA"
    [ -z "$output" ]
    run grep -q "INFO-REGISTRADA" "$LOG_FILE"
    [ "$status" -eq 0 ]
}

@test "install_ventoy registra la salida de Ventoy2Disk en el log" {
    cat >"$BATS_TEST_TMPDIR/Ventoy2Disk.sh" <<'MOCK'
#!/usr/bin/env bash
read -r _ || true
echo "SALIDA-VENTOY"
MOCK
    chmod +x "$BATS_TEST_TMPDIR/Ventoy2Disk.sh"

    LOG_FILE="$BATS_TEST_TMPDIR/ventoy.log"
    : >"$LOG_FILE"
    WORKDIR="$BATS_TEST_TMPDIR"
    VENTOY_DIR="$BATS_TEST_TMPDIR"
    TARGET_DEV="/dev/fake"
    SUDO=""
    VENTOY_MODE="-i"

    run install_ventoy
    [ "$status" -eq 0 ]
    run grep -q "SALIDA-VENTOY" "$LOG_FILE"
    [ "$status" -eq 0 ]
}

@test "mode_description describe el modo de operacion" {
    VENTOY_MODE="-u"
    [ "$(mode_description)" = "actualizar Ventoy (conserva los datos)" ]

    VENTOY_MODE="-I"
    [[ "$(mode_description)" == *"forzar instalación limpia"* ]]
}

@test "select_mode reintenta tras una opcion invalida" {
    make_mock lsblk 'echo ""'
    run bash -c "source '$PROJECT_ROOT/fast_ventoy.sh'; TARGET_DEV=/dev/sdb; printf 'x\nq\n' | select_mode"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Opción inválida"* ]]
}

@test "confirm_device se omite con --yes y muestra el modo" {
    make_mock lsblk 'echo fake'
    TARGET_DEV="/dev/sdb"
    VENTOY_MODE="-u"
    ASSUME_YES=1

    run confirm_device
    [ "$status" -eq 0 ]
    [[ "$output" == *"omitida por --yes"* ]]
    [[ "$output" == *"actualizar"* ]]
}

@test "confirm_device acepta la frase exacta" {
    make_mock lsblk 'echo fake'
    run bash -c "source '$PROJECT_ROOT/fast_ventoy.sh'; TARGET_DEV=/dev/sdb; VENTOY_MODE=-i; printf 'SI BORRAR /dev/sdb\n' | confirm_device"
    [ "$status" -eq 0 ]
}

@test "confirm_device rechaza una frase incorrecta" {
    make_mock lsblk 'echo fake'
    run bash -c "source '$PROJECT_ROOT/fast_ventoy.sh'; TARGET_DEV=/dev/sdb; VENTOY_MODE=-i; printf 'no\n' | confirm_device"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Confirmación incorrecta"* ]]
}

@test "download_ventoy en dry-run comprueba sha256.txt" {
    export RELEASE_JSON="$BATS_TEST_TMPDIR/release.json"
    cat >"$RELEASE_JSON" <<'JSON'
{
  "tag_name": "v9.9.9",
  "assets": [
    {
      "name": "ventoy-9.9.9-linux.tar.gz",
      "browser_download_url": "https://github.com/ventoy/Ventoy/releases/download/v9.9.9/ventoy-9.9.9-linux.tar.gz"
    }
  ]
}
JSON
    make_mock curl 'case "$*" in *sha256.txt*) exit 0 ;; *) cat "$RELEASE_JSON" ;; esac'
    DRY_RUN=1

    run download_ventoy
    [ "$status" -eq 0 ]
    [[ "$output" == *"sha256.txt disponible"* ]]
}

@test "download_ventoy en dry-run avisa si falta sha256.txt" {
    export RELEASE_JSON="$BATS_TEST_TMPDIR/release-missing.json"
    cat >"$RELEASE_JSON" <<'JSON'
{
  "tag_name": "v9.9.9",
  "assets": [
    {
      "name": "ventoy-9.9.9-linux.tar.gz",
      "browser_download_url": "https://github.com/ventoy/Ventoy/releases/download/v9.9.9/ventoy-9.9.9-linux.tar.gz"
    }
  ]
}
JSON
    make_mock curl 'case "$*" in *sha256.txt*) exit 1 ;; *) cat "$RELEASE_JSON" ;; esac'
    DRY_RUN=1

    run download_ventoy
    [ "$status" -eq 0 ]
    [[ "$output" == *"sha256.txt no disponible"* ]]
}

@test "has_ventoy_installed detecta las particiones de Ventoy" {
    make_mock lsblk 'printf "VTOYEFI\nVentoy\n"'
    TARGET_DEV="/dev/sdb"

    run has_ventoy_installed
    [ "$status" -eq 0 ]
}

@test "has_ventoy_installed es falso sin labels de Ventoy" {
    make_mock lsblk 'printf "Datos\n"'
    TARGET_DEV="/dev/sdb"

    run has_ventoy_installed
    [ "$status" -ne 0 ]
}

@test "http_get envia Authorization si GITHUB_TOKEN esta definido" {
    export ARGS_FILE="$BATS_TEST_TMPDIR/curl.args"
    make_mock curl 'printf "%s\n" "$*" > "$ARGS_FILE"; printf "{}"'
    GITHUB_TOKEN="token-demo"

    run http_get "https://api.github.com/test"
    [ "$status" -eq 0 ]

    run cat "$ARGS_FILE"
    [[ "$output" == *"Authorization: Bearer token-demo"* ]]
    [[ "$output" == *"Accept: application/vnd.github+json"* ]]
}

@test "http_get no envia Authorization sin token" {
    export ARGS_FILE="$BATS_TEST_TMPDIR/curl-notoken.args"
    make_mock curl 'printf "%s\n" "$*" > "$ARGS_FILE"; printf "{}"'
    GITHUB_TOKEN=""
    GH_TOKEN=""

    run http_get "https://api.github.com/test"
    [ "$status" -eq 0 ]

    run cat "$ARGS_FILE"
    [[ "$output" != *"Authorization"* ]]
}

@test "install.sh instala y desinstala en DESTDIR" {
    local pkg="$BATS_TEST_TMPDIR/pkg"

    run env DESTDIR="$pkg" PREFIX=/usr bash "$PROJECT_ROOT/install.sh"
    [ "$status" -eq 0 ]
    [ -x "$pkg/usr/bin/fast-ventoy" ]
    [ -f "$pkg/usr/share/man/man1/fast-ventoy.1" ]

    run env DESTDIR="$pkg" PREFIX=/usr bash "$PROJECT_ROOT/install.sh" uninstall
    [ "$status" -eq 0 ]
    [ ! -e "$pkg/usr/bin/fast-ventoy" ]
}

@test "--version imprime la version" {
    run bash "$PROJECT_ROOT/fast_ventoy.sh" --version
    [ "$status" -eq 0 ]
    [[ "$output" =~ fast_ventoy\.sh\ [0-9]+\.[0-9]+\.[0-9]+ ]]
}

@test "--help describe las opciones principales" {
    run bash "$PROJECT_ROOT/fast_ventoy.sh" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--device"* ]]
    [[ "$output" == *"--dry-run"* ]]
    [[ "$output" == *"--mode"* ]]
}

@test "acepta opciones con formato --opcion=valor" {
    run bash "$PROJECT_ROOT/fast_ventoy.sh" --device=/dev/null --mode=nope
    [ "$status" -eq 2 ]
    [[ "$output" == *"Modo inválido"* ]]
    [[ "$output" != *"Opción desconocida"* ]]
}

@test "rechaza --device= vacio" {
    run bash "$PROJECT_ROOT/fast_ventoy.sh" --device=
    [ "$status" -eq 2 ]
    [[ "$output" == *"Falta el valor de --device"* ]]
}

@test "--yes sin --device es rechazado" {
    run bash "$PROJECT_ROOT/fast_ventoy.sh" --yes --mode install
    [ "$status" -eq 2 ]
    [[ "$output" == *"--yes requiere indicar --device"* ]]
}

@test "entrada no interactiva sin --device es rechazada" {
    run bash -c "echo | bash '$PROJECT_ROOT/fast_ventoy.sh'"
    [ "$status" -eq 2 ]
    [[ "$output" == *"Entrada no interactiva"* ]]
}
