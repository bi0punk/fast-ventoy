## Descripción

<!-- Qué cambia y por qué. -->

## Tipo de cambio

- [ ] Bug fix
- [ ] Nueva funcionalidad
- [ ] Refactor
- [ ] Documentación
- [ ] CI / tooling

## Cómo se ha probado

<!-- Comandos ejecutados y resultado. -->

```bash
bash -n fast_ventoy.sh
shellcheck -x -S warning fast_ventoy.sh tests/helpers/setup.bash
shfmt -d -i 4 -ci fast_ventoy.sh
bats tests/
```

## Checklist

- [ ] La CI pasa.
- [ ] Añadí/actualicé tests si cambió la lógica.
- [ ] Actualicé `CHANGELOG.md` si aplica.
- [ ] No incluí datos personales ni rutas privadas.
- [ ] El PR apunta a `dev`.
