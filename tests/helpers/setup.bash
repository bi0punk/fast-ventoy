#!/usr/bin/env bash

setup() {
    PROJECT_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    # shellcheck disable=SC2034 # se usa desde los tests
    FIXTURES="$BATS_TEST_DIRNAME/fixtures"
    MOCK_BIN="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$MOCK_BIN"
    export PATH="$MOCK_BIN:$PATH"

    # Cargar funciones sin ejecutar main (guarda BASH_SOURCE == $0).
    # shellcheck source=../fast_ventoy.sh
    source "$PROJECT_ROOT/fast_ventoy.sh"
    # El script activa errexit; Bats necesita gestionar los fallos por sí mismo.
    set +e
}

make_mock() {
    local name="$1"
    shift
    printf '#!/usr/bin/env bash\n%s\n' "$*" >"$MOCK_BIN/$name"
    chmod +x "$MOCK_BIN/$name"
}
