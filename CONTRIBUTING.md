# Contribuir

¡Gracias por tu interés en `fast-ventoy`!

## Flujo de ramas

- `dev`: rama de desarrollo. Todos los cambios se integran aquí primero.
- `main`: rama estable. Solo recibe merges desde `dev` cuando el trabajo está completo
  y la CI está en verde.

## Cómo proponer cambios

1. Haz fork del repositorio o crea una rama desde `dev`.
2. Realiza cambios pequeños y enfocados.
3. Ejecuta las comprobaciones locales.
4. Abre un Pull Request hacia `dev` describiendo el cambio y cómo probarlo.

## Comprobaciones locales

```bash
make check
```

O manualmente:

```bash
bash -n fast_ventoy.sh install.sh
shellcheck -x -S warning fast_ventoy.sh install.sh tests/helpers/setup.bash completions/fast-ventoy.bash
shfmt -d -i 4 -ci fast_ventoy.sh install.sh completions/fast-ventoy.bash
bats tests/
```

Si no tienes `shfmt`:

```bash
go install mvdan.cc/sh/v3/cmd/shfmt@latest
```

Si no tienes `bats`:

```bash
sudo apt install -y bats
# o
git clone https://github.com/bats-core/bats-core.git
./bats-core/bin/bats tests/
```

## Estilo de commits

Se usa [Conventional Commits](https://www.conventionalcommits.org/es/v1.0.0/):

```
fix: corrige X
feat: añade Y
test: cubre Z
docs: actualiza README
ci: ajusta pipeline
chore: limpia archivos
```

## Requisitos para un PR

- [ ] La CI pasa (lint + tests).
- [ ] Se añaden o actualizan tests si cambia la lógica.
- [ ] Se actualiza `CHANGELOG.md` si el cambio es relevante.
- [ ] No se incluyen rutas o datos personales.
- [ ] Se respeta el [Código de conducta](CODE_OF_CONDUCT.md).

## Release

Los cambios se integran en `dev`. Cuando el trabajo está completo y la CI está verde:

1. Se hace merge de `dev` a `main`.
2. Se actualiza `VERSION` en `fast_ventoy.sh` y el `CHANGELOG.md`.
3. Se crea y empuja un tag `vX.Y.Z`; el workflow de release valida versión y tests,
   y publica el tarball con su SHA256.
