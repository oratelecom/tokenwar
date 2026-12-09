#!/usr/bin/env bash
# tokenwar install-source — which package manager owns the rtk / pxpipe on PATH.
#
# Sourced by check-updates.sh and upgrade.sh so both agree. tokenwar reports an
# update only for a source upgrade.sh can act on, and never installs a second
# copy beside one that another manager owns.

# True when the rtk that runs is Homebrew's. `brew list rtk` alone is not
# enough: another rtk (e.g. ~/.local/bin from the install script) may come first
# on PATH, and `brew upgrade` would then leave the one that runs untouched.
rtk_owned_by_brew() {
    command -v brew >/dev/null 2>&1 || return 1
    local rtk_path prefix
    rtk_path=$(command -v rtk 2>/dev/null) || return 1
    prefix=$(brew --prefix 2>/dev/null) || return 1
    [[ -n "$prefix" && "$rtk_path" == "$prefix/bin/rtk" ]] || return 1
    brew list --versions rtk >/dev/null 2>&1
}

# Homebrew's stable rtk version, i.e. what `brew upgrade rtk` can deliver.
rtk_brew_stable_version() {
    brew info --json=v2 rtk 2>/dev/null | node --input-type=module -e '
        let s = "";
        process.stdin.on("data", d => s += d).on("end", () => {
            let d; try { d = JSON.parse(s); } catch { return; }
            process.stdout.write(String(d?.formulae?.[0]?.versions?.stable || ""));
        });
    ' 2>/dev/null || echo ""
}

# True when the pxpipe that runs is mise's npm backend install
# (.../mise/installs/npm-pxpipe-proxy/<version>/...). A shim is resolved with
# `mise which`. An npm-global pxpipe under a mise-managed node lives in
# .../mise/installs/node/... and is NOT mise's: tokenwar still owns that one.
pxpipe_owned_by_mise() {
    local pxpipe_path
    pxpipe_path=$(command -v pxpipe 2>/dev/null) || return 1
    if [[ "$pxpipe_path" == */mise/shims/* ]] && command -v mise >/dev/null 2>&1; then
        pxpipe_path=$(mise which pxpipe 2>/dev/null) || return 1
    fi
    [[ "$pxpipe_path" == */mise/installs/npm-pxpipe-proxy/* ]]
}
