#!/usr/bin/env bats
# Portability on the stock macOS userland (BSD stat, BSD awk) and on mawk.
#   - The statusline reads file ages with `stat`. GNU-only `stat -c %Y` fails on
#     macOS; without a BSD fallback the age reads as "since 1970", so every
#     render spawned a background check-updates, ignoring both the 24h cache
#     and the 10-minute lock.
#   - The cargo dev-build lookup used gawk's three-argument match(), which BSD
#     awk and mawk reject: a path-installed rtk was never found there.

setup() {
    MOCK_BIN="$(mktemp -d)"
    export ORIG_PATH="$PATH"
    export HOME="$(mktemp -d)"
    mkdir -p "$HOME/.claude/tokenwar"
    export TMPDIR="$HOME/tmp"
    mkdir -p "$TMPDIR"
    export CALL_LOG="$HOME/calls.log"
    export TW_GRAPHIFY_PYPI_URL="file://$HOME/none.json"
    UPDATE_CACHE="$HOME/.claude/tokenwar/upgrade-check.json"
}

teardown() {
    export PATH="$ORIG_PATH"
    rm -rf "$MOCK_BIN" "$HOME"
}

# A copy of the scripts whose check-updates.sh only records that it was spawned.
statusline_with_logging_check() {
    SCRIPTS="$HOME/scripts"
    cp -R "$BATS_TEST_DIRNAME/../scripts" "$SCRIPTS"
    printf '#!/usr/bin/env bash\necho spawned >> "%s"\n' "$CALL_LOG" > "$SCRIPTS/check-updates.sh"
    echo '{"refresh_ok":true,"tools":{}}' > "$UPDATE_CACHE"
}

render() {
    echo '{}' | bash "$SCRIPTS/tokenwar-statusline.sh" >/dev/null 2>&1 || true
}

# The refresh is detached: give it up to 2s to show up before concluding.
spawned() {
    local i
    for i in 1 2 3 4 5 6 7 8 9 10; do
        [[ -s "$CALL_LOG" ]] && return 0
        sleep 0.2
    done
    return 1
}

@test "statusline: a fresh update cache spawns no background check" {
    statusline_with_logging_check
    render
    ! spawned
}

@test "statusline: a stale update cache spawns one background check" {
    statusline_with_logging_check
    touch -t 202001010000 "$UPDATE_CACHE"
    render
    spawned
}

@test "statusline: a recent refresh lock stops a second check while the cache is stale" {
    statusline_with_logging_check
    touch -t 202001010000 "$UPDATE_CACHE"
    : > "$UPDATE_CACHE.refresh.lock"
    render
    ! spawned
}

# A path-installed rtk: a git clone whose Cargo.toml is ahead of the installed binary.
cargo_dev_build() {
    ORIGIN="$HOME/rtk-origin"
    CLONE="$HOME/rtk-src"
    git init -q "$ORIGIN"
    printf '[package]\nname = "rtk"\nversion = "0.43.0"\n' > "$ORIGIN/Cargo.toml"
    git -C "$ORIGIN" add Cargo.toml
    git -C "$ORIGIN" -c user.name=t -c user.email=t@example.org commit -qm init
    git clone -q "$ORIGIN" "$CLONE"
    cat > "$MOCK_BIN/cargo" <<MOCK
#!/usr/bin/env bash
echo "cargo \$*" >> "$CALL_LOG"
[[ "\$1 \$2" == "install --list" ]] && printf 'rtk v0.42.4 (%s):\n    rtk\n' "$CLONE"
exit 0
MOCK
    printf '#!/usr/bin/env bash\n[[ "$1" == "--version" ]] && echo "rtk 0.42.4"\nexit 0\n' > "$MOCK_BIN/rtk"
    chmod +x "$MOCK_BIN/cargo" "$MOCK_BIN/rtk"
    ln -sf "$(command -v node)" "$MOCK_BIN/node"
    ln -sf "$(command -v git)" "$MOCK_BIN/git"
    # The system awk (BSD on macOS, mawk on Debian/Ubuntu), never a gawk from PATH.
    PATH="$MOCK_BIN:/usr/bin:/bin"
}

@test "check-updates: a cargo path-installed rtk is found with the system awk" {
    cargo_dev_build
    run bash "$BATS_TEST_DIRNAME/../scripts/check-updates.sh" --force
    rtk_line=$(grep -E '^[[:space:]]+rtk[[:space:]]' <<<"$output")
    [[ "$rtk_line" == *"0.42.4"*"0.43.0"*"update-available"* ]]
}

@test "upgrade: a cargo path-installed rtk is rebuilt from its clone with the system awk" {
    cargo_dev_build
    echo '{"tools":{"rtk":{"state":"update-available"}}}' > "$UPDATE_CACHE"
    run bash "$BATS_TEST_DIRNAME/../scripts/upgrade.sh" --yes </dev/null
    [ "$status" -eq 0 ]
    grep -qx "cargo install --path $CLONE --force" "$CALL_LOG"
}
