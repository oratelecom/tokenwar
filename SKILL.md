---
name: tokenwar
description: Activate, upgrade, test, and benchmark the 7-tool token-saving stack (context-mode, claude-mem, RTK, pxpipe, graphify, caveman, ponytail). Reports per-tool + per-provider (Codex, Gemini, Kimi, opencode, GitHub Copilot CLI) token savings, wires the stack into Copilot, and detects conflicts that would erase the gains.
trigger: /tokenwar
---

# /tokenwar — token-saving stack manager

Manages the 7 complementary token-saving tools:

| Tool         | Layer                       | Plugin slug                       | CLI / hook        |
| ------------ | --------------------------- | --------------------------------- | ----------------- |
| context-mode | MCP — data offload + memory | `context-mode@context-mode`       | MCP only          |
| claude-mem   | session memory + compaction | `claude-mem@thedotmack`           | `claude-mem` CLI  |
| RTK          | bash output compression     | (CLI; Claude hook + opencode plugin) | `rtk` (Rust)   |
| pxpipe       | provider prompt payload proxy | (CLI only, npm package)         | `pxpipe`          |
| graphify     | repo/doc discovery — graph instead of grep sweeps | (CLI + skill, PyPI `graphifyy`) | `graphify` |
| caveman      | response-style compression  | `caveman@caveman`                 | hook              |
| ponytail     | the code the LLM writes     | `ponytail@ponytail`               | plugin (mode-gated) |

> ponytail and caveman are **presence-only** (a ruleset / a style nudge — no metered buffer): `status` and `activate` manage all seven, but `gain` only prints real telemetry where the tool exposes it. pxpipe is CLI/proxy-managed via the pinned npm package `pxpipe-proxy@0.10.0` and reports savings only from its native `~/.pxpipe/events.jsonl`. ponytail upgrades via `claude plugin update ponytail@ponytail`, and is toggled per-session with `/ponytail off|lite|full|ultra`.

> **graphify** is a CLI + skill, not a Claude Code plugin. Its PyPI package is `graphifyy` (the bare `graphify` name on PyPI is unaffiliated — see upstream's README) while the command stays `graphify`. `status` requires BOTH global halves: the CLI on `PATH` **and** a registered skill (`~/.claude/skills/graphify/SKILL.md`); a CLI with no skill is `installed-disabled`. Inside Git, it also requires a graph at `${GRAPHIFY_OUT:-graphify-out}/graph.json` relative to the current directory. A missing Claude hook is reported separately and does not fail status for other providers. `check-updates` reads its latest version live from the PyPI JSON API (no pinned constant — graphify ships weekly, so a hardcoded number would report phantom up-to-date), and `upgrade` routes through whichever installer owns the package (`uv tool` → `pipx` → `pip`) then re-runs `graphify install` so the skill files match the new version.

> **OpenWiki is the recommended shared project-memory layer**, not an eighth
> live compression lane. `install.sh --with-openwiki` installs the pinned CLI,
> and `--all` includes it. Never run `openwiki --init` implicitly: initialization
> writes generated documentation and invokes an LLM. Recommend it strongly for
> long-lived team repositories, where one reviewed wiki is reused by every human
> and agent. Use `graphify update .` after code changes and `openwiki --update`
> after merges or on a schedule. A clean OpenWiki update skips model work.

## Multi-provider support

tokenwar now tracks token usage across AI coding agents, each from its own
**native telemetry** — never fabricated:

| Provider     | Telemetry source                                | Token data            |
| ------------ | ----------------------------------------------- | --------------------- |
| Claude Code  | RTK (`rtk gain`) + context-mode + claude-mem    | per-command + monthly |
| Codex        | `~/.codex/state_5.sqlite` → `threads.tokens_used` | per-session + monthly |
| Gemini CLI   | N/A (server-side sessions — no local store)      | —                     |
| Kimi Code CLI | N/A (`~/.kimi-code` has no documented token store) | —                  |
| opencode     | `~/.local/share/opencode/opencode.db` → `session` token cols | per-session + monthly |
| GitHub Copilot CLI | `~/.copilot/session-store.db` → `assistant_usage_events` | per-call + monthly, plus the AI credits actually billed (`total_nano_aiu`) |

Each provider's token counts are valued at their own list prices (input-side).
Provider prices are defined in `scripts/lib/providers.sh` — verify against
official pricing pages.

> Copilot is the one provider that is **not** billed per token: it is a seat
> subscription plus AI credits (premium requests on the legacy plan), and GitHub
> publishes no per-token list price. Its `$` column is therefore an
> API-equivalent valuation at a GPT-5-class input rate, never an invoice — while
> the unit that IS billed, AI credits, is read from `total_nano_aiu` and printed
> in the telemetry note. Do not present the `$` figure as a Copilot bill.

## Cross-CLI status (Claude vs Codex/Gemini/Kimi/opencode/Copilot)

The persistent **status bar** is a Claude Code feature (its `statusLine` API).
Codex, Gemini, Kimi, opencode, and GitHub Copilot CLI do **not** expose a
status-bar API — their footers are hardcoded in their TUIs, and their hooks only
inject into the *model* context, never the screen. So tokenwar surfaces the stack
differently per CLI:

| CLI        | How the stack is surfaced                                              |
| ---------- | --------------------------------------------------------------------- |
| Claude Code | Native persistent bottom bar via `statusLine` (auto, always visible)  |
| Codex      | **Launch banner** + reminder + update status hint (via shell wrapper) |
| Gemini CLI | **Launch banner** + reminder + update status hint (via shell wrapper) |
| Kimi Code CLI | **Launch banner** + reminder + update status hint (via shell wrapper) |
| opencode   | **Launch banner** + reminder + update status hint (via shell wrapper) |
| GitHub Copilot CLI | **Launch banner** + reminder + update status hint (via shell wrapper) |

`install.sh` wires the shell functions (one-time, then zero effort):

- `tokenwar <cmd>` — the dispatcher; `tokenwar status` / `gain` / `check` /
  `upgrade` work in **any** shell (Codex, Gemini, Kimi, opencode, plain terminal).
- `codex` / `gemini` / `kimi` / `opencode` / `copilot` — wrapped so that launching any of
  them prints the tokenwar banner (`scripts/tokenwar-launch.sh`), reminds the
  user to run `tokenwar status`, and leaves pending updates as the statusline's
  informational **"⬆ N updates · /tokenwar upgrade"** hint. It never runs
  `scripts/upgrade.sh` automatically from provider launch. The banner is silent for
  non-interactive launches (`codex exec`, `gemini -p …`, `kimi -p …`,
  `opencode run …`, `copilot -p …`, `copilot --acp`, `copilot mcp|skill|plugin …`,
  pipes) so it never pollutes scripted output.

## Usage

```
/tokenwar            # default → status
/tokenwar status     # current state of the 7 tools (read-only)
/tokenwar activate   # install missing + enable disabled (asks confirmation)
/tokenwar upgrade    # bump each to latest (asks confirmation)
/tokenwar test       # ping each one-by-one, verify it actually responds
/tokenwar gain       # per-tool + global token-savings report
/tokenwar check      # conflict detector — verifies the 7 tools are complementary
/tokenwar copilot    # which tools reach GitHub Copilot CLI (`copilot wire` to fix)
/tokenwar doctor     # full pipeline: status → test → check → gain
/tokenwar disable X  # turn off one plugin (context-mode|claude-mem|caveman|ponytail)
/tokenwar enable X   # turn a disabled plugin back on
```

## Routing

Read the args after `/tokenwar`. If empty, treat as `status`. Always print a one-line header `# /tokenwar <subcommand>` before running so the user sees which path you took.

---

## Subcommand: status

Run `bash ~/.claude/skills/tokenwar/scripts/status.sh` and report its output verbatim. The script returns exit code `0` if all 7 are healthy, `1` if any is missing/disabled.

If exit code is `1`, end with a single line: `→ Run \`/tokenwar activate\` to fix.` (do not auto-fix from `status`).

## Subcommand: activate

From a shell, `tokenwar activate [--yes]` runs the same detect-then-fix for the 4 plugins and RTK's hook (what `install.sh` leaves to it without `--with-plugins`). It touches only what is broken, asks once, re-checks, and exits 1 if something is still not active. The steps below cover all 7 tools, including pxpipe and graphify.

Two phases — detect, then fix with confirmation.

**Phase 1 — detect.** Run `bash ~/.claude/skills/tokenwar/scripts/status.sh`. Parse which of the 7 are in state `not-installed` or `installed-disabled`.

**Phase 2 — fix.** If any are unhealthy, use `AskUserQuestion` to confirm the fix plan. Example phrasing:

> "claude-mem is installed but disabled, caveman is not installed. Apply the following fixes? [Yes / No / Show me commands first]"

On `Yes`, run for each tool:

- `claude-mem` disabled → `claude plugin enable claude-mem@thedotmack`
- `caveman` not installed → `claude plugin install caveman@caveman` then `claude plugin enable caveman@caveman`
- `ponytail` not installed → `claude plugin marketplace add DietrichGebert/ponytail` (upstream; `marketplace update` later to refresh), then `claude plugin install ponytail@ponytail` then `claude plugin enable ponytail@ponytail`. The install is SHA-locked in `~/.claude/plugins/installed_plugins.json` (same as caveman), so it is pinned to the resolved commit, not a floating ref. ponytail defaults to `full` mode; `/ponytail off` turns it off per-session.
- `context-mode` disabled → `claude plugin enable context-mode@context-mode`
- `rtk` hook missing → `rtk init -g --auto-patch` (only run this if `rtk gain` output said `[warn] No hook installed`). `--auto-patch` is non-interactive and writes the native `rtk hook claude` command straight into `~/.claude/settings.json` — do NOT hand-wire a `~/.claude/hooks/rtk-rewrite.sh` path (that file no longer exists; the old mechanism is dead). Verify with `rtk init --show` (expect `[ok] Hook: rtk hook claude`).
- `rtk` opencode plugin missing → `rtk init -g --opencode` **when opencode is installed**. RTK's Claude hook only rewrites bash inside Claude Code; opencode has a separate plugin runtime, so without this plugin (`~/.config/opencode/plugins/rtk.ts`) RTK saves zero tokens in opencode. Restart opencode after. Verify with `rtk init --show` (expect `[ok] OpenCode: plugin installed`).
- `pxpipe` not installed → `npm install -g pxpipe-proxy@0.10.0`. This is the current pinned package for teamchong/pxpipe; do not install a floating version.
- `graphify` not installed → `uv tool install graphifyy` (or `pipx install graphifyy`; plain `pip` only as a last resort — the skill resolves its interpreter at runtime and a shared env is what produces upstream's `ModuleNotFoundError: No module named 'graphify'`), then `graphify install` to register the skill.
- `graphify` installed-disabled (CLI present, skill missing) → `graphify install`. Do NOT reinstall the package; the CLI is already there, only the skill registration is absent.
- `graphify` installed-disabled with `repo: no graph` → the current Git working directory has no graph at `${GRAPHIFY_OUT:-graphify-out}/graph.json` (relative paths follow `graphify query`). Offer `graphify update .` in that directory, then re-run status; confirm before writing generated graph files. This missing graph makes text status, JSON `ok`, and the exit code unhealthy.
- `graphify` OK with `repo: graph; Claude hook missing` → the graph is usable by other providers. If Claude integration is wanted, offer `graphify claude install` with confirmation because it writes a `CLAUDE.md` section and `.claude/settings.json`.
- GitHub Copilot CLI present but tools not wired to it → `bash ~/.claude/skills/tokenwar/scripts/copilot.sh wire --yes` (see the `copilot` subcommand below).

**One-shot alternative**: `install.sh --all` (or `curl … | bash -s -- --all`) installs the whole stack at install time — the 4 plugins (marketplace-add + install + enable, with the anti-clobber re-enable), the RTK binary (via rtk's official prebuilt installer — no toolchain), pxpipe (`pxpipe-proxy@0.10.0`), graphify (`graphifyy` + `graphify install`), and the pinned OpenWiki CLI, then wires RTK's hook with `rtk init -g` (and, when opencode is present, RTK's opencode plugin with `rtk init -g --opencode`). Use `--with-plugins`, `--with-rtk`, `--with-pxpipe`, `--with-graphify`, `--with-openwiki`, or `--with-copilot` for just one part. OpenWiki repository initialization remains explicit. So a fresh machine needs no separate `activate`.

**Gotcha discovered 2026-05-18**: the *first* call to `claude plugin enable` on any plugin creates `enabledPlugins` in `~/.claude/settings.json` and **clobbers** plugins that were enabled implicitly at the marketplace level. Mitigation: after EVERY enable/install, snapshot the full `claude plugin list --json` and re-enable any plugin that flipped from `enabled:true` to `enabled:false`. The `activate` flow must do this snapshot-and-restore.

After every fix, re-run `status.sh` and report the new state. If anything is still red, surface it explicitly — do not pretend success.

## Subcommand: upgrade

Two phases: detect, then confirm + apply.

**Phase 1 — collect current vs latest.** Run `bash ~/.claude/skills/tokenwar/scripts/check-updates.sh --force` so the cache is fresh. The script:

- Refreshes Claude marketplaces (`claude plugin marketplace update`) — non-fatal on network failure.
- Reads installed plugin versions from `claude plugin list --json`.
- Reads latest plugin versions from each marketplace's `marketplace.json`. Falls back to the marketplace clone's short git SHA (12 chars) when no `version` field exists — caveman is SHA-versioned.
- For RTK: parses `cargo install --list` to detect path-installed dev builds; latest = `Cargo.toml` `version` on the tracked upstream branch (`git fetch` + `git show origin/<branch>:Cargo.toml`). Skips the public `cargo search rtk` registry — the public crate name belongs to a different project (Rust Type Kit) and gives wrong numbers.
- For graphify: installed = `graphify --version`; latest = the PyPI JSON API for `graphifyy`, piped straight into node (the payload lists every release file ever published and blows past the argv/env limit if staged in a variable). Any failure — no curl, no network, malformed payload — yields `unknown`, never a fabricated verdict.
- Writes `~/.claude/tokenwar/upgrade-check.json` and exits `0` if all up-to-date, `2` if any update available.

**Phase 2 — confirm + upgrade.** Read the cache, show a table `<tool>: <current> → <latest>` (skip tools already up-to-date), and use `AskUserQuestion` **once** to confirm. That single `AskUserQuestion` **is** the consent gate — do not ask again in any other form. On `Yes`, run the upgrade script exactly **once**:

```
bash ~/.claude/skills/tokenwar/scripts/upgrade.sh --yes
```

- One Bash call handles **every** tool that needs an update (plugin scope detection, RTK path build, pxpipe npm) in a single pass — do **not** run `claude plugin update <slug>` per tool yourself, and do **not** run the script a second time. Per-tool calls and re-runs are what caused the old repeat-prompt loop.
- `--yes` is required: without it the script prints its own `[y/N]` prompt, which finds no tty under the Bash tool, reads empty, and exits 0 with "Skipped" — nothing upgrades. Passing `--yes` suppresses only that redundant second prompt; consent is already captured by `AskUserQuestion`.
- **Ordering matters (cache dependency):** Phase 1's `check-updates.sh --force` MUST have run first so the cache is fresh. `upgrade.sh` trusts `~/.claude/tokenwar/upgrade-check.json` verbatim; on a stale/empty cache it silently no-ops with "All tools up-to-date". Always: `check-updates.sh --force` → show table → `AskUserQuestion` → `upgrade.sh --yes`.
- **On failure, stop — do not re-ask.** If `upgrade.sh` exits non-zero, surface its stderr to the user and stop. Never silently retry the flow.

After a successful upgrade, re-run `check-updates.sh --force` then `status` so the version columns reflect the new state. Restart the CLI for plugin changes to load.

**Passive surfacing.** `/tokenwar status` calls `check-updates.sh --quiet` at the end (uses the 24h cache, no network unless stale). If any update is available, status appends an `updates available (N):` block and a `→ Run /tokenwar upgrade to apply.` line. The user is never auto-upgraded — the trigger is always explicit. This matches the security principle of pinning versions: drift is reported, not silently applied.

## Subcommand: test

Run `bash ~/.claude/skills/tokenwar/scripts/status.sh --test`. For each of the 7 tools, the script issues a minimal end-to-end ping:

- **context-mode**: call the `ctx_stats` MCP tool. Alive iff it returns a JSON-shaped reply.
- **claude-mem**: `claude-mem --version` exits 0.
- **RTK**: `rtk --version` exits 0 AND `rtk gain` returns non-empty stats.
- **pxpipe**: `pxpipe --version` exits 0. Proxy savings are read separately from `~/.pxpipe/events.jsonl`.
- **caveman**: `test -d ~/.claude/plugins/cache/caveman/caveman/*/skills/caveman` AND the plugin appears in `claude plugin list`.
- **graphify**: `graphify --version` exits 0. That is the cheapest call proving the Python entrypoint still resolves — the common failure is a broken interpreter path after a pip/uv reinstall, which `--version` catches.

Report a table `<tool> | alive | version | latency_ms`. **Do not infer aliveness from "the plugin is enabled" — actually run the ping.**

`ctx_stats` for context-mode is the only one that requires an MCP tool call rather than shell — when you reach context-mode, invoke the `ctx_stats` MCP tool directly and inline the result.

## Subcommand: gain

This is the main report. Two parts: per-tool, then global.

Run `bash ~/.claude/skills/tokenwar/scripts/gain.sh`. It aggregates from:

| Tool         | Source of truth                                                |
| ------------ | -------------------------------------------------------------- |
| RTK          | `rtk gain` (parse `Tokens saved:` line + per-command table)    |
| context-mode | `ctx_stats` MCP tool (KB stored × 0.25 = approx tokens saved)  |
| claude-mem   | `~/.claude-mem/chroma-sync-state.json` — real per-project counts of stored observations + summaries, × `MEM_EST_TOKENS_PER_ITEM` (est.) |
| pxpipe       | `~/.pxpipe/events.jsonl` — real proxy events; parse explicit saved-token fields or baseline-minus-actual token fields |
| caveman      | none — a SessionStart style nudge with no buffer transform, so no measurable byte delta → honest `N/A` |
| graphify     | `graphify benchmark ~/.graphify/global-graph.json` — deterministic, offline, and REAL, but it reports a per-QUERY reduction ratio, not a cumulative saved-token counter. Print the ratio in the note, keep the token column `N/A`, and never add it to TOTAL |

For `context-mode`: invoke the `ctx_stats` MCP tool and parse the `total_size_kb` field, multiply by `1024 / TOKEN_CHARS_PER_TOKEN` (~4) to estimate tokens kept out of the context window.

**Monthly $ value.** After the per-tool table, `gain.sh` renders a per-month financial breakdown driven by `rtk gain --monthly` (RTK's `history.db` is the only timestamped source — claude-mem/caveman `gain.jsonl` has no history, context-mode reports a single total). Each month's saved tokens are valued at two providers' **input** list prices (savings are input-side context offload, so output price is not applied):

- `CLAUDE_INPUT_USD_PER_MTOK` — Claude Opus 4.8, `$5.00`/M (per the `claude-api` skill).
- `CODEX_INPUT_USD_PER_MTOK` — OpenAI Codex placeholder, `$1.25`/M — **verify and edit in `gain.sh`** against openai.com/pricing.

The `$` figure is the API-equivalent value of the savings (what those tokens would have cost at list price), not a subscription invoice. If `rtk` is absent or has no monthly rows, the section is omitted.

**Output format** (render in the response, do not write to a file):

```
# /tokenwar gain — token savings

  tool            saved       note
  ─────────────────────────────────────────────────────────────
  RTK             42.8M       16635 commands (72.0%)
  context-mode    X.XM        N entries indexed
  claude-mem      N/A         gain hook not installed
  caveman         N/A         gain hook not installed
  ─────────────────────────────────────────────────────────────
  TOTAL           42.8M       summed across tools with telemetry

Monthly value — API-equivalent $ saved (RTK)
  saved tokens × input list price · Claude Opus 4.8 $5.00/M · Codex (gpt-5-codex) $1.25/M
  month      saved       claude $      codex $
  ─────────────────────────────────────────────────────────────
  2026-03    18.4M       $92.00        $23.00
  2026-04    23.9M       $119.50       $29.88
  ─────────────────────────────────────────────────────────────
  TOTAL      42.8M       $214.36       $53.59
```

If the complementary check is `FAIL`, prefix the TOTAL line with `⚠️` and add `effective gain may be lower than reported — see /tokenwar check`. The user MUST not be told they're winning when two tools are double-processing the same buffer.

Each tool is read from its OWN native telemetry — never fabricate. If a source is missing (no `~/.claude-mem/chroma-sync-state.json`, no `CTX_STATS_JSON`, no `rtk`, no `~/.pxpipe/events.jsonl`), that tool shows `N/A`, never `0`. caveman is always `N/A` by design — it has no telemetry surface.

## Subcommand: check

Run `bash ~/.claude/skills/tokenwar/scripts/check.sh`. The script encodes the following conflict rules:

### Rule R1 — bash interception double-hook

Both RTK and context-mode want bash output. If RTK's hook is installed (`grep -l "rtk " ~/.claude/hooks/*.sh ~/.claude/settings.json 2>/dev/null`) AND context-mode's bash-redirect rule is active (CLAUDE.md mentions `ctx_batch_execute` as the bash override) → check the ordering documented in their respective configs. Conflict if both claim to wrap the same command (`git`, `grep`, etc.).

### Rule R2 — memory source overlap

context-mode session memory (`ctx_search(source: "compaction"|"user-prompt"|...)`) and claude-mem session compaction both fight for the same "recall after /clear" job. If both write to a project's memory and they don't share a registry, recall queries can miss data stored by the other. Conflict iff both are enabled AND `claude-mem` writes to a path other than `~/.claude/projects/<slug>/memory/`.

### Rule R3 — output compression layering

caveman compresses Claude's responses; RTK compresses tool outputs. They operate on different buffers and are complementary — no conflict expected. Verify by listing each tool's compression target. Flag if they ever overlap (e.g., if RTK ever rewrites the LLM response stream).

### Rule R4 — version drift

If any tracked tool is more than one minor version behind its latest, report as `WARN`. Old context-mode (< 1.0.107) lacks the `ctx_search` source filter; old RTK (< 0.29) double-counted some commands; etc.

Output format:

```
# /tokenwar check

R1 bash double-hook       : <PASS|WARN|FAIL>  <evidence>
R2 memory source overlap  : <PASS|WARN|FAIL>  <evidence>
R3 output compression     : <PASS|WARN|FAIL>  <evidence>
R4 version drift          : <PASS|WARN|FAIL>  <evidence>

Verdict: <COMPLEMENTARY|DEGRADED|CONFLICT>
```

`<evidence>` must cite an actual path or value (e.g., `~/.claude/settings.json:hooks[0]` or `claude-mem v12.1.4 vs latest 12.1.4`). No vague "looks fine" — show the bytes.

## Subcommand: copilot

Copilot CLI is a tracked provider, but the TOOLS do not reach it for free — they
are published for Claude Code, and Copilot exposes exactly three extension
points of its own: hooks (`~/.copilot/hooks/*.json`), skills
(`~/.copilot/skills/<name>/SKILL.md`), and MCP (`~/.copilot/mcp-config.json`).

Run `bash ~/.claude/skills/tokenwar/scripts/copilot.sh` (read-only) to report the
mapping, and `… copilot.sh wire --yes` to apply the missing parts. Exit `0` when
every installed tool is wired, `1` otherwise.

| Tool | Via | Wiring command |
| ---- | --- | -------------- |
| rtk | hook | `rtk init -g --copilot --auto-patch` |
| graphify | skill | `graphify copilot install` |
| caveman | skill | `copilot skill add <plugin cache>/skills/caveman/SKILL.md` |
| ponytail | skill | `copilot skill add <plugin cache>/skills/ponytail/SKILL.md` |
| claude-mem | MCP | `copilot mcp add claude-mem -- <its own .mcp.json command+args>` |

Rules for this subcommand:

- **Never hand-write the claude-mem MCP command.** Read it from the plugin's own
  `.mcp.json`: that definition wraps a locator which resolves the current plugin
  version at runtime, so the registration survives `claude plugin update`. A
  hardcoded `.../claude-mem/<version>/scripts/mcp-server.cjs` breaks on the next
  upgrade.
- **Never write into `~/.copilot/skills/` directly.** Go through
  `copilot skill add <file>`; Copilot owns that directory's layout and derives
  the skill name from the SKILL.md frontmatter.
- **The timeouts are not optional.** claude-mem's MCP server calls a local worker
  and aborts at `CLAUDE_MEM_API_TIMEOUT_MS` (30s default). The first search after
  a cold worker path indexes the whole memory DB — measured 2m02s. With the
  defaults, the first Copilot call always fails and looks like a broken
  integration. The wiring raises both that variable and Copilot's own per-tool
  timeout.
- `context-mode` and `pxpipe` are reported `n/a` with a reason and are NOT
  wired. Do not "fix" that: context-mode's manifest pins an absolute,
  version-specific interpreter path, and pxpipe proxies the Anthropic-compatible
  API path, which Copilot does not use.

## Subcommand: doctor

Run, in order: `status` → `test` → `check` → `gain`. Print each section's header, run the corresponding subcommand, collect the result, and end with a one-line verdict:

```
Verdict: <ALL GREEN | ATTENTION NEEDED — see <section>>
```

Stop at the first `FAIL` if the user typed `/tokenwar doctor --strict`; otherwise run all four sections regardless.

## Subcommand: disable / enable

Let a user turn ONE managed tool off (or back on) without uninstalling it. Run:

```
bash ~/.claude/skills/tokenwar/scripts/toggle.sh <enable|disable> <tool>
```

Only the four Claude Code plugins are toggleable — `context-mode`, `claude-mem`, `caveman`, `ponytail` — driven by the native `claude plugin enable|disable <slug>` (reversible, keeps the plugin installed). `rtk`, `pxpipe`, and `graphify` are standalone binaries, not plugins: the script refuses them (exit 3) and prints the correct per-tool mechanism instead (`graphify install` / `graphify uninstall` for graphify — which adds and removes the skill while leaving the CLI and any built graphs alone). Unknown tool/action exits 2. Remind the user to restart the CLI for the change to take effect. This is the safe alternative to hand-editing `enabledPlugins` in `~/.claude/settings.json`.

---

## Telemetry sources (per tool)

Each tool is read from its own native telemetry — `gain.sh` never fabricates:

- **RTK** — `rtk gain` / `rtk gain --monthly` (from its `history.db`).
- **context-mode** — the `ctx_stats` MCP tool (caller injects `CTX_STATS_JSON`).
- **claude-mem** — `~/.claude-mem/chroma-sync-state.json` (real stored-memory counts).
- **pxpipe** — `~/.pxpipe/events.jsonl` (real proxy-side savings from teamchong/pxpipe).
- **caveman** — none. It's a SessionStart prompt-style nudge with no buffer transform, so there is no before/after byte delta to measure. It is always `N/A` — do not wire a byte-logging hook for it; that would only fabricate numbers.
- **graphify** — `graphify benchmark` on `~/.graphify/global-graph.json` (per-repo graphs live in `<repo>/graphify-out/` and are not host-level). Real and deterministic, but a per-query ratio: report `45.3x fewer tokens per query vs naive corpus read`, never a summed token figure.

---

## Self-check before reporting back

After any subcommand:

1. Did every CLI call return exit code 0? If not, surface the failure — do not silently swallow.
2. Did you actually call `ctx_stats` (MCP tool), or did you skip context-mode because shell scripts can't reach it? Calling it is mandatory whenever the subcommand needs context-mode numbers.
3. Are the numbers you printed derived from real telemetry, or fabricated? If a tool's native source is missing, say `N/A`, not `0`.
4. Did you propose any auto-fix without asking via `AskUserQuestion`? That's a bug — every fix path goes through confirmation.
