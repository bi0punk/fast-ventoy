# Changelog

Todos los cambios relevantes de este proyecto se documentan en este archivo.

El formato está basado en [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/)
y este proyecto sigue [Semantic Versioning](https://semver.org/lang/es/).

## [2.1.0] - 2026-12-11

### Corregido

- `unmount_partitions` falla cerrado si no puede determinar el estado de los
  montajes, en lugar de asumir que no hay particiones montadas.
- Se desactiva el swap activo del USB antes de escribir.
- Se rechazan discos con volúmenes LVM/RAID/cifrados activos.
- La detección de RAID también revisa las particiones que forman parte de un array.
- La confirmación final muestra el modo elegido y se solicita antes de descargar
  y desmontar; el modo se elige antes de confirmar.
- `--quiet` solo silencia información; las advertencias y errores siguen visibles.
- `--log` registra también la salida de `Ventoy2Disk.sh` y la información silenciada
  por `--quiet`, con permisos 600.
- `NO_COLOR` (incluido vacío) y `TERM=dumb` desactivan los colores.
- `header` no aborta si `clear` no está disponible o `TERM` no está definido.
- La consulta a la API de GitHub usa HTTPS/TLS 1.2+, reintentos y timeout, y admite
  `GITHUB_TOKEN`/`GH_TOKEN` para evitar límites de tasa.

### Añadido

- Soporte de `--opcion=valor` (por ejemplo `--device=/dev/sdb`).
- Detección de Ventoy ya instalado para recomendar `update` o `install`.
- Comprobación de dispositivo de solo lectura y aviso de tamaño insuficiente.
- Los menús de dispositivo y modo reintentan ante una opción inválida.
- `--dry-run` comprueba si `sha256.txt` está disponible en el release.
- Documentación de limitaciones, solución de problemas y variables de entorno.
- `CODE_OF_CONDUCT.md` y flujo de release documentado en `CONTRIBUTING.md`.
- CI: verificación previa al release, timeouts, `persist-credentials: false` y checksum
  de `shfmt`.

### Cambiado

- Versión `2.1.0`.
- `--help` documenta `--device`/`--mode` y las variables de entorno.
- El árbol del README y la página man reflejan el flujo actual.

## [2.0.0] - 2026-12-11

### Corregido

- `read_timed` usaba mal las opciones de `read`, lo que rompía todos los prompts.
- La regex de la API de GitHub no encontraba el tarball (`ventoy-1.1.19-linux.tar.gz`).
- La detección automática de USB nunca se ejecutaba porque el array estaba vacío.
- El parseo de `lsblk` con `awk` se rompía cuando `TRAN` venía vacío.
- La verificación SHA256 descargaba una URL inexistente (`*.tar.gz.sha256`); ahora usa
  `sha256.txt` del release y es fail-closed.
- El mensaje de error de `Ventoy2Disk.sh` ahora informa el código de salida real.
- `Ventoy2Disk.sh` recibe respuestas automáticas a su confirmación `Continue? (y/n)`,
  lo que permite el modo `--yes` no interactivo.
- `read_timed` distingue entre timeout y fin de entrada (EOF).
- El archivo de `--log` se guarda sin códigos ANSI y se valida su ruta.
- La detección del disco raíz resuelve cadenas LVM/RAID y notación de subvolúmenes.
- Los puntos de montaje múltiples (por ejemplo Btrfs) se evalúan uno a uno.
- Compatibilidad con util-linux antiguo que solo expone `MOUNTPOINT`.

### Añadido

- CLI: `--help`, `--version`, `--device`, `--mode`, `--yes`, `--dry-run`,
  `--ventoy-version`, `--allow-internal`, `--insecure`, `--quiet`, `--log`.
- Modo no interactivo para automatización.
- Validaciones de seguridad: disco raíz, montajes críticos y removibilidad.
- Renovación de credenciales de `sudo` antes de escribir.
- Descargas HTTPS endurecidas (TLS 1.2+, reintentos, timeouts).
- Suite de tests con `bats` y mocks de `lsblk`.
- CI con `bash -n`, ShellCheck, `shfmt` y tests.
- `CHANGELOG.md`, `CONTRIBUTING.md`, `SECURITY.md` y plantillas de GitHub.
- `install.sh` con soporte `PREFIX`/`DESTDIR`, página man y autocompletado Bash/Zsh.
- `Makefile`, `.editorconfig` y `.pre-commit-config.yaml` para desarrollo local.
- Workflow de release automático al publicar un tag `vX.Y.Z`.

### Cambiado

- El script puede ejecutarse sin `sudo`; pide permisos cuando los necesita.
- `header` ya no usa `clear` cuando la salida no es un TTY.
- Colores respetan `NO_COLOR`.

## [1.0.0] - 2025

- Versión inicial: detección de USB, descarga de Ventoy e instalación interactiva.
