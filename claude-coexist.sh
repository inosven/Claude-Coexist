#!/usr/bin/env bash
set -euo pipefail

trap 'echo "Error on line $LINENO. Exiting." >&2' ERR

BLOCK_START="# >>> claude-coexist managed block >>> DO NOT EDIT"
BLOCK_END="# <<< claude-coexist managed block <<<"
BLOCK_HEADER_COMMENT="# Added by claude-coexist (https://github.com/inosven/Claude-Coexist)"

FORCE=0

usage() {
    cat <<'EOF'
claude-coexist - Manage multiple Claude Code accounts with shell aliases

USAGE:
  claude-coexist.sh <command> [args] [flags]

COMMANDS:
  add <n>          Add a new account alias (creates ~/.claude-<n>)
  remove <n>       Remove an account alias (keeps config directory)
  list             List all managed accounts
  uninstall        Remove all managed aliases from your rc file
  help             Show this help

FLAGS:
  -y, --force      Skip interactive confirmations
  -h, --help       Show this help

EXAMPLES:
  ./claude-coexist.sh add work
  ./claude-coexist.sh add personal
  source ~/.zshrc
  claude-work        # launches Claude Code with work account
  claude-personal    # launches Claude Code with personal account

LEARN MORE:
  https://github.com/inosven/Claude-Coexist
EOF
}

display_path() {
    local p="$1"
    if [[ "$p" == "$HOME"* ]]; then
        echo "~${p#$HOME}"
    else
        echo "$p"
    fi
}

validate_name() {
    local name="$1"
    if [[ -z "$name" ]]; then
        echo 'Error: account name must be lowercase letters, digits, and hyphens only (e.g., "work", "personal", "client-acme").' >&2
        exit 1
    fi
    if [[ ! "$name" =~ ^[a-z0-9][a-z0-9-]*[a-z0-9]$|^[a-z0-9]$ ]]; then
        echo 'Error: account name must be lowercase letters, digits, and hyphens only (e.g., "work", "personal", "client-acme").' >&2
        exit 1
    fi
}

detect_platform() {
    local os
    os="$(uname -s)"
    case "$os" in
        MINGW*|MSYS*|CYGWIN*)
            cat >&2 <<'EOF'
Error: native Windows shells (Git Bash, MSYS, Cygwin) are not supported due to
Claude Code's ~/.claude.json global state conflict on Windows. Please use WSL.
EOF
            exit 1
            ;;
    esac
}

detect_rc_file() {
    local shell_path="${SHELL:-}"
    local shell_base
    shell_base="$(basename "$shell_path")"
    case "$shell_base" in
        bash)
            if [[ "$(uname -s)" == "Darwin" && ! -f "$HOME/.bashrc" && -f "$HOME/.bash_profile" ]]; then
                echo "$HOME/.bash_profile"
            else
                echo "$HOME/.bashrc"
            fi
            ;;
        zsh)
            echo "$HOME/.zshrc"
            ;;
        *)
            echo "Error: unsupported shell \"${shell_path}\". Only bash and zsh are supported." >&2
            exit 1
            ;;
    esac
}

find_block_range() {
    local rc="$1"
    if [[ ! -f "$rc" ]]; then
        return 0
    fi
    local start end
    start="$(grep -n -F "$BLOCK_START" "$rc" | head -n1 | cut -d: -f1 || true)"
    end="$(grep -n -F "$BLOCK_END" "$rc" | head -n1 | cut -d: -f1 || true)"
    if [[ -n "$start" && -n "$end" ]]; then
        echo "$start $end"
    fi
}

block_contains_alias() {
    local rc="$1"
    local name="$2"
    [[ -f "$rc" ]] || return 1
    local range
    range="$(find_block_range "$rc")"
    [[ -z "$range" ]] && return 1
    local start end
    start="${range% *}"
    end="${range#* }"
    if sed -n "${start},${end}p" "$rc" | grep -qE "^alias[[:space:]]+claude-${name}="; then
        return 0
    fi
    return 1
}

external_alias_info() {
    local rc="$1"
    local name="$2"
    [[ -f "$rc" ]] || return 1
    local range start end
    range="$(find_block_range "$rc")"
    if [[ -n "$range" ]]; then
        start="${range% *}"
        end="${range#* }"
    else
        start=0
        end=0
    fi

    local matches
    matches="$(grep -nE "^[[:space:]]*alias[[:space:]]+claude-${name}=|^[[:space:]]*claude-${name}[[:space:]]*\(\)" "$rc" || true)"
    [[ -z "$matches" ]] && return 1

    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        local lnum="${line%%:*}"
        if (( lnum < start || lnum > end )); then
            echo "$line"
            return 0
        fi
    done <<< "$matches"
    return 1
}

ensure_rc_exists() {
    local rc="$1"
    if [[ ! -f "$rc" ]]; then
        local rc_dir
        rc_dir="$(dirname "$rc")"
        if [[ ! -d "$rc_dir" ]]; then
            if ! mkdir -p "$rc_dir" 2>/dev/null; then
                echo "Error: cannot create directory $(display_path "$rc_dir")" >&2
                exit 2
            fi
        fi
        if ! : > "$rc" 2>/dev/null; then
            echo "Error: cannot write to $(display_path "$rc")" >&2
            exit 2
        fi
    fi
}

add_alias_to_rc() {
    local rc="$1"
    local name="$2"
    local alias_line="alias claude-${name}='CLAUDE_CONFIG_DIR=\$HOME/.claude-${name} claude'"
    local tmp="${rc}.tmp.$$"

    ensure_rc_exists "$rc"

    local range
    range="$(find_block_range "$rc")"

    if [[ -z "$range" ]]; then
        {
            cat "$rc"
            local last_char
            if [[ -s "$rc" ]]; then
                last_char="$(tail -c 1 "$rc" || true)"
                if [[ "$last_char" != $'\n' ]]; then
                    echo ""
                fi
                echo ""
            fi
            echo "$BLOCK_START"
            echo "$BLOCK_HEADER_COMMENT"
            echo "$alias_line"
            echo "$BLOCK_END"
        } > "$tmp"
        mv "$tmp" "$rc"
        return 0
    fi

    local end
    end="${range#* }"
    awk -v end="$end" -v line="$alias_line" '
        NR == end { print line }
        { print }
    ' "$rc" > "$tmp"
    mv "$tmp" "$rc"
}

remove_alias_line() {
    local rc="$1"
    local name="$2"
    local tmp="${rc}.tmp.$$"
    local range
    range="$(find_block_range "$rc")"
    [[ -z "$range" ]] && return 1
    local start end
    start="${range% *}"
    end="${range#* }"

    awk -v start="$start" -v end="$end" -v name="$name" '
        {
            if (NR >= start && NR <= end) {
                pat = "^alias[[:space:]]+claude-" name "="
                if ($0 ~ pat) { next }
            }
            print
        }
    ' "$rc" > "$tmp"
    mv "$tmp" "$rc"
}

block_has_any_alias() {
    local rc="$1"
    local range
    range="$(find_block_range "$rc")"
    [[ -z "$range" ]] && return 1
    local start end
    start="${range% *}"
    end="${range#* }"
    if sed -n "${start},${end}p" "$rc" | grep -qE "^alias[[:space:]]+claude-"; then
        return 0
    fi
    return 1
}

remove_entire_block() {
    local rc="$1"
    local tmp="${rc}.tmp.$$"
    local range
    range="$(find_block_range "$rc")"
    [[ -z "$range" ]] && return 0
    local start end
    start="${range% *}"
    end="${range#* }"

    awk -v start="$start" -v end="$end" '
        NR >= start && NR <= end { next }
        { print }
    ' "$rc" > "$tmp"
    mv "$tmp" "$rc"
}

list_managed_aliases() {
    local rc="$1"
    local range
    range="$(find_block_range "$rc")"
    [[ -z "$range" ]] && return 0
    local start end
    start="${range% *}"
    end="${range#* }"
    sed -n "${start},${end}p" "$rc" | grep -oE "^alias[[:space:]]+claude-[a-z0-9][a-z0-9-]*" | awk '{print $2}' || true
}

cmd_add() {
    local name="${1:-}"
    if [[ -z "$name" ]]; then
        echo "Error: 'add' requires an account name." >&2
        usage >&2
        exit 1
    fi
    validate_name "$name"
    detect_platform
    local rc
    rc="$(detect_rc_file)"
    local rc_display
    rc_display="$(display_path "$rc")"

    if ! command -v claude >/dev/null 2>&1; then
        cat <<'EOF'
Warning: 'claude' command not found in PATH.
Install Claude Code first: https://docs.claude.com/en/docs/claude-code/overview
The alias will be added, but won't work until Claude Code is installed.
EOF
        if (( FORCE == 0 )); then
            local ans=""
            read -r -p "Continue anyway? [y/N]: " ans || true
            case "${ans:-}" in
                y|Y|yes|YES) ;;
                *) echo "Aborted."; exit 0 ;;
            esac
        fi
    fi

    local dir="$HOME/.claude-$name"
    local dir_display
    dir_display="$(display_path "$dir")"
    if [[ -d "$dir" ]]; then
        if (( FORCE == 0 )); then
            echo "Config directory ${dir_display} already exists."
            echo "[1] Keep existing directory (use as-is)"
            echo "[2] Abort"
            local ans=""
            read -r -p "Choice [1]: " ans || true
            case "${ans:-1}" in
                1|"") ;;
                2) echo "Aborted."; exit 0 ;;
                *) echo "Invalid choice. Aborted." >&2; exit 1 ;;
            esac
        fi
    else
        if ! mkdir -p "$dir" 2>/dev/null; then
            echo "Error: failed to create ${dir_display}" >&2
            exit 2
        fi
    fi

    if [[ -f "$rc" ]]; then
        if block_contains_alias "$rc" "$name"; then
            if (( FORCE == 0 )); then
                echo "Alias 'claude-$name' already managed by this tool."
                echo "[1] Skip (no changes)"
                echo "[2] Abort"
                local ans=""
                read -r -p "Choice [1]: " ans || true
                case "${ans:-1}" in
                    1|"") echo "Skipped. No changes made."; exit 0 ;;
                    2) echo "Aborted."; exit 0 ;;
                    *) echo "Invalid choice. Aborted." >&2; exit 1 ;;
                esac
            else
                echo "Alias 'claude-$name' already managed by this tool. Skipping."
                exit 0
            fi
        fi

        local external
        external="$(external_alias_info "$rc" "$name" || true)"
        if [[ -n "$external" ]]; then
            local lnum content
            lnum="${external%%:*}"
            content="${external#*:}"
            if (( FORCE == 1 )); then
                echo "Error: found existing 'claude-$name' alias/function in ${rc_display} NOT managed by this tool:" >&2
                echo "  ${lnum}: ${content}" >&2
                echo "Aborting (use interactive mode to override)." >&2
                exit 1
            fi
            echo "Found an existing 'claude-$name' alias/function in ${rc_display} NOT managed by this tool:"
            echo "  ${lnum}: ${content}"
            echo ""
            echo "What would you like to do?"
            echo "[1] Abort (recommended; review the existing definition first)"
            echo "[2] Add ours anyway (yours may shadow theirs depending on order)"
            local ans=""
            read -r -p "Choice [1]: " ans || true
            case "${ans:-1}" in
                1|"") echo "Aborted."; exit 0 ;;
                2) ;;
                *) echo "Invalid choice. Aborted." >&2; exit 1 ;;
            esac
        fi
    fi

    add_alias_to_rc "$rc" "$name"

    cat <<EOF
✓ Added alias 'claude-$name' to ${rc_display}
✓ Config directory: ${dir_display}

Next steps:
  1. Reload your shell:      source ${rc_display}
  2. Launch this account:    claude-$name
  3. Log in when prompted (browser will open)

To list all accounts:   ./claude-coexist.sh list
To remove this account: ./claude-coexist.sh remove $name
EOF
}

cmd_remove() {
    local name="${1:-}"
    if [[ -z "$name" ]]; then
        echo "Error: 'remove' requires an account name." >&2
        usage >&2
        exit 1
    fi
    validate_name "$name"
    local rc
    rc="$(detect_rc_file)"
    local rc_display
    rc_display="$(display_path "$rc")"
    local dir_display
    dir_display="$(display_path "$HOME/.claude-$name")"

    if [[ ! -f "$rc" ]] || ! block_contains_alias "$rc" "$name"; then
        echo "No alias 'claude-$name' managed by this tool."
        exit 1
    fi

    if (( FORCE == 0 )); then
        echo "Remove alias 'claude-$name' from ${rc_display}?"
        echo "Note: the config directory ${dir_display} will be preserved."
        local ans=""
        read -r -p "[y/N]: " ans || true
        case "${ans:-}" in
            y|Y|yes|YES) ;;
            *) echo "Aborted."; exit 0 ;;
        esac
    fi

    remove_alias_line "$rc" "$name"
    if ! block_has_any_alias "$rc"; then
        remove_entire_block "$rc"
    fi

    echo "✓ Removed alias 'claude-$name'. Config directory preserved at ${dir_display}."
}

cmd_list() {
    local rc
    rc="$(detect_rc_file)"

    if [[ ! -f "$rc" ]]; then
        echo "No accounts currently managed by claude-coexist."
        return 0
    fi

    local range
    range="$(find_block_range "$rc")"
    if [[ -z "$range" ]]; then
        echo "No accounts currently managed by claude-coexist."
        return 0
    fi

    local aliases
    aliases="$(list_managed_aliases "$rc")"
    if [[ -z "$aliases" ]]; then
        echo "No accounts currently managed by claude-coexist."
        return 0
    fi

    while IFS= read -r alias_name; do
        [[ -z "$alias_name" ]] && continue
        local n="${alias_name#claude-}"
        local dir="$HOME/.claude-$n"
        local dir_display
        dir_display="$(display_path "$dir")"
        local status
        if [[ -d "$dir" ]]; then
            status="exists"
        else
            status="missing"
        fi
        printf '%s   ->   %s   (%s)\n' "$alias_name" "$dir_display" "$status"
    done <<< "$aliases"
}

cmd_uninstall() {
    local rc
    rc="$(detect_rc_file)"
    local rc_display
    rc_display="$(display_path "$rc")"

    if [[ ! -f "$rc" ]]; then
        echo "Nothing to uninstall."
        return 0
    fi

    local range
    range="$(find_block_range "$rc")"
    if [[ -z "$range" ]]; then
        echo "Nothing to uninstall."
        return 0
    fi

    local aliases
    aliases="$(list_managed_aliases "$rc")"

    if (( FORCE == 0 )); then
        echo "This will remove the claude-coexist managed block from ${rc_display}, removing these aliases:"
        if [[ -n "$aliases" ]]; then
            while IFS= read -r a; do
                [[ -z "$a" ]] && continue
                echo "  - $a"
            done <<< "$aliases"
        else
            echo "  (no aliases currently in block)"
        fi
        echo ""
        echo "Config directories (~/.claude-*) will be PRESERVED so your account data is safe."
        echo ""
        local ans=""
        read -r -p "Continue? [y/N]: " ans || true
        case "${ans:-}" in
            y|Y|yes|YES) ;;
            *) echo "Aborted."; exit 0 ;;
        esac
    fi

    remove_entire_block "$rc"
    echo "✓ Uninstalled. You can safely delete this script now. To also remove config data, manually rm -rf ~/.claude-<n>."
}

main() {
    local cmd=""
    local positional=()

    if [[ $# -eq 0 ]]; then
        usage
        exit 1
    fi

    while [[ $# -gt 0 ]]; do
        local arg="$1"
        case "$arg" in
            -y|--force)
                FORCE=1
                shift
                ;;
            -h|--help)
                if [[ -z "$cmd" ]]; then
                    usage
                    exit 0
                fi
                usage
                exit 0
                ;;
            help)
                usage
                exit 0
                ;;
            add|remove|list|uninstall)
                if [[ -z "$cmd" ]]; then
                    cmd="$arg"
                else
                    positional+=("$arg")
                fi
                shift
                ;;
            --)
                shift
                while [[ $# -gt 0 ]]; do
                    positional+=("$1")
                    shift
                done
                ;;
            -*)
                echo "Error: unknown flag '$arg'" >&2
                usage >&2
                exit 1
                ;;
            *)
                if [[ -z "$cmd" ]]; then
                    echo "Error: unknown command '$arg'" >&2
                    usage >&2
                    exit 1
                fi
                positional+=("$arg")
                shift
                ;;
        esac
    done

    case "$cmd" in
        add)
            cmd_add "${positional[@]:-}"
            ;;
        remove)
            cmd_remove "${positional[@]:-}"
            ;;
        list)
            cmd_list
            ;;
        uninstall)
            cmd_uninstall
            ;;
        "")
            usage
            exit 1
            ;;
    esac
}

main "$@"
