#!/usr/bin/env bash
# tokenwar activate — install the missing and enable the disabled tools.
#
# Covers the 4 Claude Code plugins and RTK's hook: what `install.sh` leaves to
# `/tokenwar activate` when run without --with-plugins. pxpipe, graphify and the
# Copilot wiring have their own steps (install.sh --with-pxpipe / --with-graphify
# / --with-copilot, `tokenwar copilot wire`).
#
# Touches only what is broken, after one confirmation; re-checks afterwards and
# exits 1 if something is still not active.
#
# Usage:
#   activate.sh          # ask for confirmation (needs a terminal)
#   activate.sh --yes    # apply without asking
#
# Exit: 0 nothing to do / applied / declined, 1 no terminal to ask on or still
# not active after applying, 2 bad argument.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR

readonly CLAUDE_BIN="claude"
readonly RTK_BIN="rtk"
# shellcheck disable=SC2034  # read by stack_wire_rtk_hook (lib/stack-install.sh)
readonly OPENCODE_BIN="opencode"
# Where the confirmation is read from; overridable so tests never touch a real tty.
readonly TTY_DEVICE="${TW_TTY:-/dev/tty}"

say()  { printf '%s %s\n' "==>" "$*"; }
warn() { printf '%s %s\n' "!!" "$*" >&2; }

# shellcheck source=lib/plugins.sh
source "${SCRIPT_DIR}/lib/plugins.sh"
# shellcheck source=lib/stack-install.sh
source "${SCRIPT_DIR}/lib/stack-install.sh"

assume_yes=false
for arg in "$@"; do
    case "$arg" in
        --yes|-y) assume_yes=true ;;
        -h|--help|help)
            cat <<'EOF'
tokenwar activate — install the missing and enable the disabled tools

Usage: tokenwar activate [--yes]

Covers context-mode, claude-mem, caveman, ponytail and RTK's hook. Touches only
what is broken, after one confirmation. --yes skips the confirmation.
EOF
            exit 0 ;;
        *) echo "unknown arg: $arg" >&2; exit 2 ;;
    esac
done

# plugin_state SLUG → ok | disabled | missing, from $PLUGIN_LIST_JSON.
plugin_state() {
    PLUGIN_QUERY="$1" PLUGIN_LIST_JSON="$PLUGIN_LIST_JSON" node --input-type=module -e '
        const entry = JSON.parse(process.env.PLUGIN_LIST_JSON || "[]").find(p => p.id === process.env.PLUGIN_QUERY);
        console.log(!entry ? "missing" : entry.enabled ? "ok" : "disabled");
    ' 2>/dev/null || echo missing
}

# rtk_state → ok | hook-missing | missing-binary. The "[warn] No hook installed"
# line of `rtk gain` signals a missing hook (same test as status.sh).
rtk_state() {
    command -v "$RTK_BIN" >/dev/null 2>&1 || { echo missing-binary; return; }
    local out
    out="$("$RTK_BIN" gain 2>/dev/null || true)"
    if [[ "$out" == *"No hook installed"* ]]; then echo hook-missing; else echo ok; fi
}

# detect: fill the lists of what needs fixing.
missing=()
disabled=()
rtk_status=ok
detect() {
    missing=(); disabled=()
    PLUGIN_LIST_JSON="$(TW_CLAUDE_BIN="$CLAUDE_BIN" tw_load_plugin_list)"
    local slug
    for slug in "${STACK_PLUGIN_SLUGS[@]}"; do
        case "$(plugin_state "$slug")" in
            missing)  missing+=("$slug") ;;
            disabled) disabled+=("$slug") ;;
        esac
    done
    rtk_status="$(rtk_state)"
}

detect
[[ "$rtk_status" != missing-binary ]] \
    || warn "rtk binary not found — install it with install.sh --with-rtk; its hook is not checked."

if [[ ${#missing[@]} -eq 0 && ${#disabled[@]} -eq 0 && "$rtk_status" != hook-missing ]]; then
    say "Nothing to activate: the plugins are enabled and RTK's hook is wired."
    exit 0
fi

echo "Not active:"
for slug in ${missing[@]+"${missing[@]}"}; do
    echo "  $slug  not installed: add its marketplace, install, enable"
done
for slug in ${disabled[@]+"${disabled[@]}"}; do
    echo "  $slug  installed but disabled: enable"
done
[[ "$rtk_status" != hook-missing ]] || echo "  rtk  hook missing: rtk init -g --auto-patch --hook-only"

if ! $assume_yes; then
    if ! { : <"$TTY_DEVICE"; } 2>/dev/null; then
        warn "No terminal to ask on — nothing changed. Re-run with --yes to apply."
        exit 1
    fi
    printf 'Apply? [y/N] '
    reply=""
    read -r reply <"$TTY_DEVICE" || reply=""
    case "$reply" in
        y|Y|yes|YES) ;;
        *) say "Skipped."; exit 0 ;;
    esac
fi

[[ ${#missing[@]} -eq 0 ]] || stack_install_plugins "${missing[@]}"
[[ ${#disabled[@]} -eq 0 ]] || stack_enable_plugins "${disabled[@]}"
[[ "$rtk_status" != hook-missing ]] || stack_wire_rtk_hook

detect
if [[ ${#missing[@]} -gt 0 || ${#disabled[@]} -gt 0 || "$rtk_status" == hook-missing ]]; then
    warn "Still not active:"
    for slug in ${missing[@]+"${missing[@]}"} ${disabled[@]+"${disabled[@]}"}; do echo "  $slug" >&2; done
    [[ "$rtk_status" != hook-missing ]] || echo "  rtk (hook)" >&2
    exit 1
fi
say "Activated. Restart Claude Code to load the plugins."
