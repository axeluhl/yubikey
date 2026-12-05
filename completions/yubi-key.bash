# Bash completion for yubi-key and yubi-check.
# SPDX-License-Identifier: Apache-2.0
# Source directly, or install using the instructions in README.md.

_yubi_key_complete_names() {
    local store=$1 prefix=$2 path name
    # COMP_WORDS preserves a typed ~/ prefix rather than expanding it.
    if [[ $store == '~/'* ]]; then store=$HOME/${store:2}; fi
    for path in "$store"/*; do
        if [[ -d $path && ! -L $path && -f $path/cred && -f $path/rp-id ]]; then
            name=${path##*/}
            [[ $name != "$prefix"* ]] || COMPREPLY+=("$name")
        fi
    done
    return 0
}

_yubi_key_complete() {
    local cur=${COMP_WORDS[COMP_CWORD]} word command= expecting= path
    local store=${YUBIKEY_STORE:-${XDG_DATA_HOME:-$HOME/.local/share}/yubikey}
    local i positional=0 options=1
    COMPREPLY=()

    for ((i = 1; i < COMP_CWORD; i++)); do
        word=${COMP_WORDS[i]}
        if [[ -n $expecting ]]; then
            if [[ $expecting == store ]]; then store=$word; fi
            expecting=
        elif [[ -z $command ]]; then
            if (( options )); then
                case $word in
                    --store) expecting=store; continue ;;
                    --device) expecting=device; continue ;;
                    --) options=0; continue ;;
                    --help|-h) return 0 ;;
                esac
            fi
            command=$word
        else
            positional=$((positional + 1))
        fi
    done

    case $expecting in
        store)
            mapfile -t COMPREPLY < <(compgen -d -- "$cur")
            compopt -o filenames
            return 0 ;;
        device)
            for path in /dev/hidraw*; do
                if [[ -e $path && $path == "$cur"* ]]; then COMPREPLY+=("$path"); fi
            done
            compopt -o filenames
            return 0 ;;
    esac

    if [[ -z $command ]]; then
        if (( options )) && [[ $cur == -* ]]; then
            mapfile -t COMPREPLY < <(compgen -W '--device --store --help' -- "$cur")
        else
            mapfile -t COMPREPLY < <(compgen -W \
                'create check list show delete forget devices on-device help' -- "$cur")
        fi
    elif (( positional == 0 )); then
        case $command in
            check|show|delete|forget) _yubi_key_complete_names "$store" "$cur" ;;
        esac
    fi
    return 0
}

_yubi_check_complete() {
    COMPREPLY=()
    if (( COMP_CWORD == 1 )); then
        _yubi_key_complete_names \
            "${YUBIKEY_STORE:-${XDG_DATA_HOME:-$HOME/.local/share}/yubikey}" \
            "${COMP_WORDS[COMP_CWORD]}"
    fi
    return 0
}

complete -F _yubi_key_complete yubi-key
complete -F _yubi_check_complete yubi-check
