# Seguridad

## Reportar una vulnerabilidad

No abras un issue público para vulnerabilidades. Usa
[GitHub Security Advisories](https://github.com/bi0punk/fast-ventoy/security/advisories/new)
para reportar de forma privada.

Incluye, si es posible:

- Versión del script (`./fast_ventoy.sh --version`).
- Distribución y versión de Bash / util-linux.
- Pasos para reproducir.
- Impacto esperado (por ejemplo, pérdida de datos, ejecución de código, bypass de
  validaciones).

## Modelo de amenaza

`fast-ventoy` escribe en dispositivos de bloque, por lo que los riesgos principales son:

1. **Escritura accidental en el disco del sistema.** Mitigado comparando el destino con
   el disco que contiene `/` (incluyendo LVM/RAID/subvolúmenes), rechazando montajes
   críticos, volúmenes activos y exigiendo confirmación explícita.
2. **Descarga manipulada.** Mitigado con HTTPS, TLS 1.2+ y verificación SHA256
   fail-closed contra `sha256.txt` del release.
3. **Ejecución de código de terceros.** El script ejecuta `Ventoy2Disk.sh` del release
   oficial de Ventoy. La integridad del tarball se verifica antes de extraerlo.
4. **Fugas en logs.** `--log` se crea con permisos `600`; evita compartir logs con
   seriales o rutas personales.

## Recomendaciones de uso

- Descarga el script desde este repositorio y revisa el código.
- No uses `--insecure`: solo omite la verificación cuando `sha256.txt` no se puede
  descargar; un hash incorrecto aborta siempre.
- No uses `--allow-internal` sobre discos que contengan datos.
- Haz copia de seguridad del USB antes de instalar o actualizar Ventoy.
- Revisa el dispositivo dos veces antes de confirmar `SI BORRAR`.
- En automatización, usa `GITHUB_TOKEN` para evitar límites de la API.

## Versiones soportadas

Se da soporte a la última release publicada en `main` (actualmente `2.1.x`).
