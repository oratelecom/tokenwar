#!/usr/bin/env bats
# rtk and pxpipe installed by another package manager than tokenwar's install.sh.
# tokenwar reports an update only for a source upgrade.sh can act on, and never
# installs a second copy beside the one that manager owns:
#   - rtk owned by Homebrew (the rtk on PATH is brew's): compared with Homebrew's
#     stable version, upgraded with `brew upgrade rtk`.
#   - pxpipe owned by mise: left to mise, like the self-updating provider CLIs.
# Every other install keeps its previous behaviour (pinned pxpipe, cargo rtk).

setup() {
    CHECK_UPDATES="$BATS_TEST_DIRNAME/../scripts/check-updates.sh"
    UPGRADE="$BATS_TEST_DIRNAME/../scripts/upgrade.sh"
    MOCK_BIN="$(mktemp -d)"
    export ORIG_PATH="$PATH"
    export HOME="$(mktemp -d)"
    mkdir -p "$HOME/.claude/tokenwar"
    export CALL_LOG="$HOME/calls.log"
    export TW_GRAPHIFY_PYPI_URL="file://$HOME/none.json"
    BREW_PREFIX="$HOME/homebrew"
    MISE_PXPIPE_BIN="$HOME/.local/share/mise/installs/npm-pxpipe-proxy/0.18.4/bin"
    mkdir -p "$BREW_PREFIX/bin" "$HOME/.local/bin"
}

teardown() {
    export PATH="$ORIG_PATH"
    rm -rf "$MOCK_BIN" "$HOME"
}

# The status line of one tool, so a pattern never spills over onto another tool's line.
line() { grep -E "^[[:space:]]+$1[[:space:]]" <<<"$output"; }

isolate_path() {
    ln -sf "$(command -v node)" "$MOCK_BIN/node"
    # A logging curl that always fails: proves no rtk or pxpipe registry is queried.
    printf '#!/usr/bin/env bash\necho "curl $*" >> "%s"\nexit 22\n' "$CALL_LOG" > "$MOCK_BIN/curl"
    chmod +x "$MOCK_BIN/curl"
    PATH="$MOCK_BIN:/usr/bin:/bin"
}

# fake <path> <version line>: an executable that prints its version.
fake() {
    mkdir -p "$(dirname "$1")"
    printf '#!/usr/bin/env bash\n[[ "$1" == "--version" ]] && echo "%s"\nexit 0\n' "$2" > "$1"
    chmod +x "$1"
}

# brew owning rtk 1.3.0 with stable 1.4.0; `upgrade` exits with BREW_UPGRADE_RC.
mock_brew() {
    cat > "$MOCK_BIN/brew" <<MOCK
#!/usr/bin/env bash
echo "brew \$*" >> "$CALL_LOG"
case "\$1" in
    --prefix) echo "$BREW_PREFIX" ;;
    list) echo "rtk 1.3.0" ;;
    info) echo '{"formulae":[{"name":"rtk","versions":{"stable":"1.4.0"}}]}' ;;
    upgrade) exit \${BREW_UPGRADE_RC:-0} ;;
esac
exit 0
MOCK
    chmod +x "$MOCK_BIN/brew"
}

# cache <tool>: that tool flagged update-available, every other one up-to-date.
cache() {
    node -e '
        const t = {};
        for (const k of ["context-mode","claude-mem","caveman","rtk","pxpipe","graphify"]) t[k] = {state: "up-to-date"};
        t[process.argv[1]].state = "update-available";
        process.stdout.write(JSON.stringify({tools: t}));
    ' "$1" > "$HOME/.claude/tokenwar/upgrade-check.json"
}

# ── check-updates ─────────────────────────────────────────────────

@test "check-updates: rtk owned by Homebrew is compared with Homebrew's stable version" {
    fake "$BREW_PREFIX/bin/rtk" "rtk 1.3.0"; mock_brew; isolate_path
    PATH="$BREW_PREFIX/bin:$PATH" run bash "$CHECK_UPDATES" --force
    [[ "$(line rtk)" == *"1.3.0"*"1.4.0"*"update-available"* ]]
}

@test "check-updates: brew has rtk but another rtk comes first on PATH → unknown, as before" {
    fake "$HOME/.local/bin/rtk" "rtk 1.2.0"; mock_brew; isolate_path
    PATH="$HOME/.local/bin:$PATH" run bash "$CHECK_UPDATES" --force
    [[ "$(line rtk)" == *"1.2.0"*"unknown"* ]]
}

@test "check-updates: pxpipe owned by mise is reported as found, not ahead of the pin" {
    fake "$MISE_PXPIPE_BIN/pxpipe" "pxpipe 0.18.4"; isolate_path
    PATH="$MISE_PXPIPE_BIN:$PATH" run bash "$CHECK_UPDATES" --force
    [[ "$(line pxpipe)" == *"0.18.4"*"0.18.4"*"up-to-date"* ]]
}

@test "check-updates: npm-global pxpipe under a mise-managed node still follows the pin" {
    fake "$HOME/.local/share/mise/installs/node/22.1.0/bin/pxpipe" "pxpipe 0.9.0"; isolate_path
    PATH="$HOME/.local/share/mise/installs/node/22.1.0/bin:$PATH" run bash "$CHECK_UPDATES" --force
    [[ "$(line pxpipe)" == *"0.9.0"*"0.10.0"*"update-available"* ]]
}

@test "check-updates: no registry is queried for rtk or pxpipe" {
    fake "$BREW_PREFIX/bin/rtk" "rtk 1.3.0"; mock_brew
    fake "$MISE_PXPIPE_BIN/pxpipe" "pxpipe 0.18.4"; isolate_path
    PATH="$BREW_PREFIX/bin:$MISE_PXPIPE_BIN:$PATH" run bash "$CHECK_UPDATES" --force
    run grep -E 'github|npmjs' "$CALL_LOG"
    [ "$status" -ne 0 ]
}

# ── upgrade ───────────────────────────────────────────────────────

@test "upgrade: rtk owned by Homebrew is upgraded with brew, cargo not needed" {
    fake "$BREW_PREFIX/bin/rtk" "rtk 1.3.0"; mock_brew; cache rtk; isolate_path
    PATH="$BREW_PREFIX/bin:$PATH" run bash "$UPGRADE" --yes </dev/null
    [ "$status" -eq 0 ]
    grep -qx "brew upgrade rtk" "$CALL_LOG"
}

@test "upgrade: a failed brew upgrade fails the run" {
    fake "$BREW_PREFIX/bin/rtk" "rtk 1.3.0"; mock_brew; cache rtk; isolate_path
    BREW_UPGRADE_RC=1 PATH="$BREW_PREFIX/bin:$PATH" run bash "$UPGRADE" --yes </dev/null
    [ "$status" -eq 1 ]
    grep -qx "brew upgrade rtk" "$CALL_LOG"
}

@test "upgrade --all: pxpipe owned by mise is left to mise, no second npm copy" {
    fake "$MISE_PXPIPE_BIN/pxpipe" "pxpipe 0.18.4"
    printf '#!/usr/bin/env bash\necho "npm $*" >> "%s"\n' "$CALL_LOG" > "$MOCK_BIN/npm"
    chmod +x "$MOCK_BIN/npm"
    isolate_path
    PATH="$MISE_PXPIPE_BIN:$PATH" run bash "$UPGRADE" --all --yes </dev/null
    [[ "$output" == *"pxpipe is managed by mise"* ]]
    run grep -q '^npm install' "$CALL_LOG"
    [ "$status" -ne 0 ]
}
