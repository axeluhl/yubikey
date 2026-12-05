# Bash completion for yubi-key and yubi-check.
# SPDX-License-Identifier: Apache-2.0
# Source directly, or install using the instructions in README.md.

# Remove shell quoting from a partial word without evaluating any shell code.
_yubi_key_unquote() {
    local text=$1 quote= char next i
    REPLY=
    for ((i = 0; i < ${#text}; i++)); do
        char=${text:i:1}
        next=${text:i+1:1}
        if [[ $quote == "'" ]]; then
            if [[ $char == "'" ]]; then quote=; else REPLY+=$char; fi
        elif [[ $char == "$quote" && -n $quote ]]; then
            quote=
        elif [[ $char == \\ && ( -z $quote || $next == [\"\$\`\\] ) ]]; then
            REPLY+=$next
            i=$((i + 1))
        elif [[ -z $quote && ( $char == "'" || $char == '"' ) ]]; then
            quote=$char
        else
            REPLY+=$char
        fi
    done
    REPLY_QUOTE=$quote
}

_yubi_key_completion_words() {
    if declare -F _get_comp_words_by_ref >/dev/null; then
        # bash-completion can reassemble punctuation split by COMP_WORDBREAKS.
        _get_comp_words_by_ref -n '=:@' cur words cword
    else
        words=("${COMP_WORDS[@]}")
        cword=$COMP_CWORD
        cur=${words[cword]}
    fi
    _yubi_key_unquote "$cur"
    cur=$REPLY
    quote_context=$REPLY_QUOTE
}

_yubi_key_complete_names() {
    local store=$1 prefix=$2 quote=$3 path name quoted
    local single_quote_escape="'\\''"
    # COMP_WORDS preserves a typed ~/ prefix rather than expanding it.
    if [[ $store == '~/'* ]]; then store=$HOME/${store:2}; fi
    for path in "$store"/key-*; do
        if [[ -d $path && ! -L $path && -f $path/cred && -f $path/rp-id &&
              -f $path/name && ! -L $path/name ]]; then
            IFS= read -r name < "$path/name" || continue
            [[ $name == "$prefix"* ]] || continue
            case $quote in
                "'") quoted=${name//\'/$single_quote_escape} ;;
                '"')
                    quoted=${name//\\/\\\\}
                    quoted=${quoted//\"/\\\"}
                    quoted=${quoted//\$/\\$}
                    quoted=${quoted//\`/\\\`} ;;
                *) printf -v quoted '%q' "$name" ;;
            esac
            COMPREPLY+=("$quoted")
        fi
    done
    # Quote as shell arguments rather than filenames: filenames mode appends a
    # slash when a credential's name happens to match an existing directory.
    compopt +o filenames -o noquote 2>/dev/null || :
    return 0
}

_yubi_key_complete() {
    local cur word command= expecting= path cword REPLY REPLY_QUOTE quote_context
    local -a words=()
    local store=${YUBIKEY_STORE:-${XDG_DATA_HOME:-$HOME/.local/share}/yubikey}
    local i positional=0 options=1
    COMPREPLY=()
    _yubi_key_completion_words

    for ((i = 1; i < cword; i++)); do
        _yubi_key_unquote "${words[i]}"
        word=$REPLY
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
                'create set-display-name check list show delete forget devices on-device help' -- "$cur")
        fi
    elif (( positional == 0 )); then
        case $command in
            check|show|delete|forget|set-display-name) _yubi_key_complete_names "$store" "$cur" "$quote_context" ;;
        esac
    elif [[ $command == create && $positional == 1 ]]; then
        mapfile -t COMPREPLY < <(compgen -W '--display-name' -- "$cur")
    fi
    return 0
}

_yubi_check_complete() {
    local cur cword REPLY REPLY_QUOTE quote_context
    local -a words=()
    COMPREPLY=()
    _yubi_key_completion_words
    if (( cword == 1 )); then
        _yubi_key_complete_names \
            "${YUBIKEY_STORE:-${XDG_DATA_HOME:-$HOME/.local/share}/yubikey}" \
            "$cur" "$quote_context"
    fi
    return 0
}

complete -F _yubi_key_complete yubi-key
complete -F _yubi_check_complete yubi-check
