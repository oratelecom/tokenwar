#!/usr/bin/env bats
# The statusline follows CLAUDE_CONFIG_DIR, like status.sh and copilot.sh.
#
# Claude Code runs the statusline with the session's environment. With a
# relocated profile (CLAUDE_CONFIG_DIR=~/.claude-work), the statusline used to
# read enabledPlugins and the ponytail flag from ~/.claude regardless, and to
# OR them with `claude plugin list` (which does follow the profile). A plugin
# disabled in the active profile but enabled in ~/.claude showed as active.
# The 30s `plugin list` cache was also shared by every profile.

setup() {
    SCRIPT="$BATS_TEST_DIRNAME/../scripts/tokenwar-statusline.sh"
    MOCK_BIN="$(mktemp -d)"
    export ORIG_PATH="$PATH"
    # Only the mocks and system tools: no host CLI (copilot, rtk…) runs here.
    ln -sf "$(command -v node)" "$MOCK_BIN/node"
    export PATH="$MOCK_BIN:/usr/bin:/bin"
    export HOME="$(mktemp -d)"
    export TMPDIR="$HOME/tmp"
    mkdir -p "$TMPDIR" "$HOME/.claude/tokenwar"
    # A fresh, empty update cache: no update markers and no background refresh.
    echo '{"refresh_ok":true,"tools":{}}' > "$HOME/.claude/tokenwar/upgrade-check.json"
    unset CLAUDE_CONFIG_DIR

    # `claude plugin list --json` answers for the profile it runs in: each plugin
    # is enabled only where that profile's settings.json says so.
    cat > "$MOCK_BIN/claude" <<'MOCK'
#!/usr/bin/env bash
if [[ "$1 $2" == "plugin list" ]]; then
    dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
    on() { grep -q "\"$1\": *true" "$dir/settings.json" 2>/dev/null && echo true || echo false; }
    echo "[{\"id\":\"ponytail@ponytail\",\"version\":\"5.3.3\",\"enabled\":$(on ponytail@ponytail)},{\"id\":\"caveman@caveman\",\"version\":\"5.1.0\",\"enabled\":$(on caveman@caveman)}]"
fi
exit 0
MOCK
    chmod +x "$MOCK_BIN/claude"
}

teardown() {
    export PATH="$ORIG_PATH"
    rm -rf "$MOCK_BIN" "$HOME"
}

# profile <dir> <true|false>: ponytail enabled or not there, with its live flag when enabled.
profile() {
    mkdir -p "$1"
    echo "{\"enabledPlugins\":{\"ponytail@ponytail\": $2}}" > "$1/settings.json"
    if [[ "$2" == true ]]; then echo full > "$1/.ponytail-active"; else rm -f "$1/.ponytail-active"; fi
}

GREEN=$'\033[32m'
RED=$'\033[31m'

render() { output=$(echo '{}' | bash "$SCRIPT" 2>/dev/null); }

@test "ponytail disabled in the active profile shows off, even if ~/.claude enables it" {
    profile "$HOME/.claude" true
    profile "$HOME/.claude-work" false
    CLAUDE_CONFIG_DIR="$HOME/.claude-work" render
    [[ "$output" == *"${RED}[ponytail off"* ]]
}

@test "ponytail enabled in the active profile reads that profile's live flag" {
    profile "$HOME/.claude" false
    profile "$HOME/.claude-work" true
    CLAUDE_CONFIG_DIR="$HOME/.claude-work" render
    [[ "$output" == *"${GREEN}[ponytail on"* ]]
}

# caveman's badge depends only on its enabled state, so a list cached for
# another profile shows directly.
@test "two profiles do not share the plugin list cache" {
    mkdir -p "$HOME/.claude-a" "$HOME/.claude-b"
    echo '{"enabledPlugins":{"caveman@caveman": true}}' > "$HOME/.claude-a/settings.json"
    echo '{"enabledPlugins":{"caveman@caveman": false}}' > "$HOME/.claude-b/settings.json"
    CLAUDE_CONFIG_DIR="$HOME/.claude-a" render
    [[ "$output" == *"${GREEN}[caveman 5.1.0"* ]]
    CLAUDE_CONFIG_DIR="$HOME/.claude-b" render
    [[ "$output" == *"${RED}[caveman 5.1.0"* ]]
}

@test "without CLAUDE_CONFIG_DIR the statusline still reads ~/.claude" {
    profile "$HOME/.claude" true
    render
    [[ "$output" == *"${GREEN}[ponytail on"* ]]
}
