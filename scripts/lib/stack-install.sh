#!/usr/bin/env bash
# Install/enable steps for the stack's Claude Code plugins and RTK's hook.
# Sourced by install.sh (--with-plugins / --all) and by activate.sh, so the
# two share one copy of the anti-clobber logic.
#
# The caller defines say() and warn(), and CLAUDE_BIN, RTK_BIN, OPENCODE_BIN.
# Compatible with bash 3.2 (stock macOS): no associative arrays.

# The 4 Claude Code plugins, each paired (same index) with the upstream
# marketplace repo it is published from. RTK is absent: it is a Rust binary
# plus a settings hook, not a plugin.
STACK_PLUGIN_SLUGS=(
    "context-mode@context-mode"
    "claude-mem@thedotmack"
    "caveman@caveman"
    "ponytail@ponytail"
)
STACK_PLUGIN_MARKETPLACES=(
    "mksglu/context-mode"
    "thedotmack/claude-mem"
    "JuliusBrussee/caveman"
    "DietrichGebert/ponytail"
)

# Print the ids of every currently-enabled plugin, one per line (from
# `claude plugin list --json`). Empty on any failure.
stack_enabled_ids() {
    "$CLAUDE_BIN" plugin list --json 2>/dev/null | node --input-type=module -e '
        let s = "";
        process.stdin.on("data", d => s += d).on("end", () => {
            let arr = [];
            try { arr = JSON.parse(s || "[]"); } catch {}
            for (const p of arr) if (p && p.enabled) console.log(p.id);
        });
    ' 2>/dev/null || true
}

# stack_enable_plugins SLUG... — enable the given (installed) plugins.
# Anti-clobber (gotcha 2026-05-18): the first `claude plugin enable` materialises
# enabledPlugins in settings.json and can flip implicitly-enabled plugins to
# disabled — so snapshot the enabled set first and re-enable any that drop.
stack_enable_plugins() {
    local before_enabled now_enabled slug id
    before_enabled="$(stack_enabled_ids)"

    for slug in "$@"; do
        "$CLAUDE_BIN" plugin enable "$slug" >/dev/null 2>&1 || true
    done

    now_enabled="$(stack_enabled_ids)"
    while IFS= read -r id; do
        [[ -z "$id" ]] && continue
        if ! grep -qxF "$id" <<<"$now_enabled"; then
            warn "re-enabling $id (clobbered by plugin enable)"
            "$CLAUDE_BIN" plugin enable "$id" >/dev/null 2>&1 || true
        fi
    done <<<"$before_enabled"
}

# stack_install_plugins [SLUG...] — marketplace add + install + enable the given
# plugins (default: all 4). Only the marketplaces of the given plugins are added.
stack_install_plugins() {
    if ! command -v "$CLAUDE_BIN" >/dev/null 2>&1; then
        warn "claude CLI not found — skipping plugin install. Install Claude Code, then re-run."
        return 0
    fi
    local slugs=("$@") i slug
    [[ ${#slugs[@]} -gt 0 ]] || slugs=("${STACK_PLUGIN_SLUGS[@]}")

    for slug in "${slugs[@]}"; do
        for i in "${!STACK_PLUGIN_SLUGS[@]}"; do
            [[ "${STACK_PLUGIN_SLUGS[$i]}" == "$slug" ]] || continue
            "$CLAUDE_BIN" plugin marketplace add "${STACK_PLUGIN_MARKETPLACES[$i]}" >/dev/null 2>&1 \
                || warn "marketplace add ${STACK_PLUGIN_MARKETPLACES[$i]} failed (may already be registered)"
        done
    done
    for slug in "${slugs[@]}"; do
        "$CLAUDE_BIN" plugin install "$slug" >/dev/null 2>&1 || warn "install $slug failed"
    done
    stack_enable_plugins "${slugs[@]}"
}

# Wire RTK's hook. `rtk init -g --auto-patch --hook-only` is non-interactive
# (the bare `rtk init -g` is interactive and blocks waiting for input, which
# `>/dev/null 2>&1` makes invisible — the install silently exited without
# writing the hook). --hook-only skips the RTK.md file; --auto-patch patches
# ~/.claude/settings.json without prompting. No-op when rtk isn't installed.
#
# RTK's Claude Code hook only rewrites bash INSIDE Claude Code — opencode uses a
# separate plugin runtime and never sees it. So when opencode is present we also
# install RTK's native opencode plugin, otherwise RTK saves zero tokens there.
stack_wire_rtk_hook() {
    if command -v "$RTK_BIN" >/dev/null 2>&1; then
        say "Wiring RTK hook (rtk init -g --auto-patch --hook-only)"
        "$RTK_BIN" init -g --auto-patch --hook-only >/dev/null 2>&1 || warn "rtk init -g --auto-patch --hook-only failed — run it manually"
        if command -v "$OPENCODE_BIN" >/dev/null 2>&1; then
            say "Installing RTK opencode plugin (rtk init -g --opencode)"
            "$RTK_BIN" init -g --opencode >/dev/null 2>&1 \
                || warn "rtk init -g --opencode failed — run it manually (restart opencode after)"
        fi
    else
        warn "rtk binary not found — install it with install.sh --with-rtk (or run \`rtk init -g\` after installing the RTK CLI)."
    fi
}
