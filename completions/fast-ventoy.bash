# bash completion for fast-ventoy

_fast_ventoy() {
    local cur prev opts
    COMPREPLY=()
    cur="${COMP_WORDS[COMP_CWORD]}"
    prev="${COMP_WORDS[COMP_CWORD - 1]}"

    opts="-d --device -m --mode -y --yes -n --dry-run -q --quiet -V --version -h --help --ventoy-version --allow-internal --insecure --log"

    case "$prev" in
        -d | --device)
            # shellcheck disable=SC2207
            COMPREPLY=($(compgen -f /dev/))
            return 0
            ;;
        -m | --mode)
            # shellcheck disable=SC2207
            COMPREPLY=($(compgen -W "install force update" -- "$cur"))
            return 0
            ;;
        --log)
            # shellcheck disable=SC2207
            COMPREPLY=($(compgen -f -- "$cur"))
            return 0
            ;;
    esac

    if [[ "$cur" == -* ]]; then
        # shellcheck disable=SC2207
        COMPREPLY=($(compgen -W "$opts" -- "$cur"))
    fi

    return 0
}

complete -F _fast_ventoy fast-ventoy
