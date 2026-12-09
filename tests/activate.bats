#!/usr/bin/env bats
# Tests for activate.sh — `tokenwar activate`: install the missing and enable the
# disabled tools (the 4 plugins + RTK's hook), touching only what is broken.
# Mocks a stateful `claude` (installed/enabled lists in $HOME) and `rtk`.

setup() {
    SCRIPT="$BATS_TEST_DIRNAME/../scripts/activate.sh"
    MOCK_BIN="$(mktemp -d)"
    export ORIG_PATH="$PATH"
    ln -s "$(command -v node)" "$MOCK_BIN/node"
    # Mocks + system tools only: no host claude, rtk or opencode ever runs here.
    export PATH="$MOCK_BIN:/usr/bin:/bin"
    export HOME="$(mktemp -d)"
    unset CLAUDE_CONFIG_DIR
    export CLAUDE_LOG="$HOME/claude-calls.log"
    export RTK_LOG="$HOME/rtk-calls.log"
    export TW_TTY="$HOME/no-tty"   # never the real /dev/tty; absent = non-interactive

    cat > "$MOCK_BIN/claude" <<'MOCK'
#!/usr/bin/env bash
echo "$*" >> "$CLAUDE_LOG"
case "$1 $2" in
  "plugin list")
    out="["; first=1
    while IFS= read -r id; do
        [[ -z "$id" ]] && continue
        en=false; grep -qxF "$id" "$HOME/enabled" 2>/dev/null && en=true
        [[ $first == 1 ]] || out+=","; first=0
        out+="{\"id\":\"$id\",\"enabled\":$en,\"version\":\"1.0.0\"}"
    done < "$HOME/installed"
    echo "$out]" ;;
  "plugin install") echo "$3" >> "$HOME/installed" ;;
  "plugin enable")
    [[ -n "${NOOP_ENABLE:-}" ]] && exit 0
    echo "$3" >> "$HOME/enabled"
    # The documented enable-clobber: enabling one plugin drops $CLOBBER.
    [[ -n "${CLOBBER:-}" && "$3" != "$CLOBBER" ]] && { grep -vxF "$CLOBBER" "$HOME/enabled" > "$HOME/e.tmp"; mv "$HOME/e.tmp" "$HOME/enabled"; } ;;
esac
exit 0
MOCK
    cat > "$MOCK_BIN/rtk" <<'MOCK'
#!/usr/bin/env bash
echo "$*" >> "$RTK_LOG"
case "$1" in
  --version) echo "rtk 0.0.0-test" ;;
  gain) [[ -f "$HOME/rtk-hook-missing" ]] && echo "[warn] No hook installed"; echo "Total saved: 0" ;;
  init) rm -f "$HOME/rtk-hook-missing" ;;
esac
exit 0
MOCK
    chmod +x "$MOCK_BIN/claude" "$MOCK_BIN/rtk"
    : > "$HOME/installed"; : > "$HOME/enabled"
}

teardown() {
    export PATH="$ORIG_PATH"
    rm -rf "$MOCK_BIN" "$HOME"
}

ALL4="context-mode@context-mode claude-mem@thedotmack caveman@caveman ponytail@ponytail"

# give <id...>: installed AND enabled.
give() { local id; for id in "$@"; do echo "$id" >> "$HOME/installed"; echo "$id" >> "$HOME/enabled"; done; }
# give_disabled <id...>: installed but not enabled.
give_disabled() { local id; for id in "$@"; do echo "$id" >> "$HOME/installed"; done; }

@test "nothing to do when every plugin is enabled and the rtk hook is wired" {
    # shellcheck disable=SC2086
    give $ALL4
    run bash "$SCRIPT" --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"Nothing to activate"* ]]
    ! grep -qE '^plugin (install|enable)|marketplace' "$CLAUDE_LOG"
    ! grep -q '^init' "$RTK_LOG"
}

@test "a disabled plugin is enabled — only that one, no install, no marketplace add" {
    give context-mode@context-mode claude-mem@thedotmack ponytail@ponytail
    give_disabled caveman@caveman
    run bash "$SCRIPT" --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"caveman@caveman"* ]]
    [[ "$output" != *"context-mode@context-mode"* ]]
    grep -qx "plugin enable caveman@caveman" "$CLAUDE_LOG"
    ! grep -q 'plugin install' "$CLAUDE_LOG"
    ! grep -q 'marketplace add' "$CLAUDE_LOG"
    ! grep -qE 'plugin enable (context-mode|claude-mem|ponytail)' "$CLAUDE_LOG"
}

@test "a missing plugin gets its own marketplace added, then install + enable" {
    give context-mode@context-mode claude-mem@thedotmack caveman@caveman
    run bash "$SCRIPT" --yes
    [ "$status" -eq 0 ]
    grep -qx "plugin marketplace add DietrichGebert/ponytail" "$CLAUDE_LOG"
    grep -qx "plugin install ponytail@ponytail" "$CLAUDE_LOG"
    grep -qx "plugin enable ponytail@ponytail" "$CLAUDE_LOG"
    [ "$(grep -c 'marketplace add' "$CLAUDE_LOG")" -eq 1 ]
    ! grep -q 'plugin install context-mode' "$CLAUDE_LOG"
}

@test "enabling a plugin re-enables one the enable clobbered" {
    export CLOBBER=extern@mp
    give extern@mp context-mode@context-mode claude-mem@thedotmack ponytail@ponytail
    give_disabled caveman@caveman
    run bash "$SCRIPT" --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"re-enabling extern@mp"* ]]
    grep -qx "plugin enable extern@mp" "$CLAUDE_LOG"
}

@test "a missing rtk hook is wired with the non-interactive form, no opencode plugin without opencode" {
    # shellcheck disable=SC2086
    give $ALL4
    : > "$HOME/rtk-hook-missing"
    run bash "$SCRIPT" --yes
    [ "$status" -eq 0 ]
    grep -qx "init -g --auto-patch --hook-only" "$RTK_LOG"
    ! grep -q -- '--opencode' "$RTK_LOG"
}

@test "a missing rtk hook also installs the rtk opencode plugin when opencode is present" {
    # shellcheck disable=SC2086
    give $ALL4
    : > "$HOME/rtk-hook-missing"
    printf '#!/usr/bin/env bash\nexit 0\n' > "$MOCK_BIN/opencode"; chmod +x "$MOCK_BIN/opencode"
    run bash "$SCRIPT" --yes
    [ "$status" -eq 0 ]
    grep -qx "init -g --opencode" "$RTK_LOG"
}

@test "no rtk binary: noted, not an error, plugins untouched when healthy" {
    # shellcheck disable=SC2086
    give $ALL4
    rm -f "$MOCK_BIN/rtk"
    run bash "$SCRIPT" --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"rtk binary not found"* ]]
    [[ "$output" == *"Nothing to activate"* ]]
}

@test "without --yes and without a terminal: applies nothing and exits 1" {
    give context-mode@context-mode claude-mem@thedotmack ponytail@ponytail
    give_disabled caveman@caveman
    run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"--yes"* ]]
    ! grep -q 'plugin enable' "$CLAUDE_LOG"
}

@test "answering n at the prompt applies nothing and exits 0" {
    give context-mode@context-mode claude-mem@thedotmack ponytail@ponytail
    give_disabled caveman@caveman
    echo n > "$TW_TTY"
    run bash "$SCRIPT"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Skipped"* ]]
    ! grep -q 'plugin enable' "$CLAUDE_LOG"
}

@test "answering y at the prompt applies the plan" {
    give context-mode@context-mode claude-mem@thedotmack ponytail@ponytail
    give_disabled caveman@caveman
    echo y > "$TW_TTY"
    run bash "$SCRIPT"
    [ "$status" -eq 0 ]
    grep -qx "plugin enable caveman@caveman" "$CLAUDE_LOG"
}

@test "a fix that does not take effect is reported and exits 1, never claimed as done" {
    export NOOP_ENABLE=1
    give context-mode@context-mode claude-mem@thedotmack ponytail@ponytail
    give_disabled caveman@caveman
    run bash "$SCRIPT" --yes
    [ "$status" -eq 1 ]
    [[ "$output" == *"Still not active"* ]]
    [[ "$output" == *"caveman@caveman"* ]]
}

@test "--help exits 0, an unknown argument exits 2" {
    run bash "$SCRIPT" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage"* ]]
    run bash "$SCRIPT" --bogus
    [ "$status" -eq 2 ]
}

@test "the dispatcher routes 'activate' and lists it in help" {
    run bash "$BATS_TEST_DIRNAME/../scripts/tokenwar.sh" activate --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage"* ]]
    run bash "$BATS_TEST_DIRNAME/../scripts/tokenwar.sh" help
    [[ "$output" == *"activate"* ]]
}
