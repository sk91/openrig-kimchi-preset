# Kimchi community-harness seat: test protocol and results

Run against disposable throwaway rigs (`kimchi-harness-test`, then `kimchi-harness-test2` after
the startup-delivery fix below), 2026-11-20, kimchi 1.34.3, OpenRig daemon live at time of test.
Kept here (not in the project repo) since it documents the `community-harnesses/kimchi-tui.yaml`
preset and `openrig-kimchi-launch` launcher living in this same directory, not a
dashi/pkb/cast-specific decision.

## Scope

Covers managing **new** kimchi-backed seats under OpenRig (declared `runtime: kimchi-tui` from
launch). Does **not** cover adopting kimchi's already-running sessions - that's a different,
explicitly descoped problem (the original runtime-misidentification bug during `rig
discover`/`rig adopt`, which this mechanism sidesteps for fresh launches but does not fix).

## Mechanism summary

kimchi auto-generates a session id with no caller-supplied name (unlike Hermes/OpenClaw's
`names_conversation`). The preset declares `launch_result: true`: on a fresh launch, the launcher
runs kimchi non-interactively once (`kimchi -p "<first input>" --mode json`) to prime a session,
diffs `~/.config/kimchi/harness/sessions/` (recursively - kimchi's cwd-to-subfolder encoding
wraps the path in double dashes and isn't worth reverse-engineering) to find the new session file,
reports its UUID as `nativeRef`, then execs `kimchi --session <uuid>` for the real interactive
pane. On resume, it skips priming and execs straight to `--session "$OPENRIG_RESUME_REF"`.

Key fact that shaped the design: **`KIMCHI_CODING_AGENT_DIR` does not affect session storage** -
sessions are namespaced purely by the process's cwd. Per-seat isolation is therefore done by `cd`
into a dedicated per-seat directory before exec, not by that env var.

**Startup/guidance delivery (added 2026-11-20, after the initial run below):** kimchi is built
directly on the `@earendil-works/pi-coding-agent` library, which walks from the process's cwd up
to the filesystem root reading `AGENTS.md`/`CLAUDE.md` (+ `.local.md` variants) into its system
prompt on **every** launch - not a one-time thing. The launcher now writes
`OPENRIG_FIRST_INPUT`'s content (OpenRig's already-merged startup/guidance turn, when
`first_input` is declared) to `$SEAT_DIR/AGENTS.md` before priming/exec. This makes guidance
persistent and reloaded on every future launch and resume, instead of a single conversational turn
that's easy to lose in scrollback. This is a launcher-side fix with no OpenRig-side dependency -
revises the original check #5 result below from "correctly unsupported" to "now supported."

## Protocol and results

| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | Launch succeeds, lands in a real running harness, not a shell | **PASS** (after one launcher bug-fix) | `rig capture` showed kimchi's live TUI (`ask anything`, model/context line), not a shell prompt |
| 2 | `rig ps` shows correct runtime label | **PASS** | `runtime: "kimchi-tui"`, `communityHarness` block populated with the preset's declared fields |
| 3 | `rig capture` reads real harness output | **PASS** | Captured kimchi's rendered pane content throughout the run |
| 4 | `rig send` delivery is received and actually answered, not just typed | **PASS** | Sent "What color is the sky... one word", kimchi answered "Blue" (content-correct, not an echo) |
| 5 | Startup/guidance file delivery | **PASS (after the launcher fix)** | Initial run: OpenRig's own launch warning ("5 not delivered") looked like a hard limit. Re-tested with a real role.md containing a marker ("PINEAPPLE-42") and the AGENTS.md launcher fix: fresh turn (not the priming turn) recalled the marker unprompted, and its own thinking trace cited "my instructions say to answer with exactly that string" - confirming it's reading AGENTS.md as system-prompt context, not just remembering the priming turn. OpenRig's launch-time warning about undelivered startup *files* still fires (it's about OpenRig's own file-projection mechanism, which this bypasses entirely) but the actual guidance content now reaches the seat and persists. |
| 6 | Session identity reported | **PASS, with a caveat** | `identity: "reported by its launcher, not observed"`, `resumeTokenPresent: true` - but see Finding 2 below: timing-flaky on a loaded launch |
| 7a | Resume reopens the *same* session (not a new one) | **PASS** | Told it a secret word pre-teardown; after `rig down` + `rig up --existing` -> `fully_restored` / `probe.seat: resumed`; asked for the word back, got it correctly (`ZEBRA-7`) |
| 7c | Resume after the AGENTS.md fix: no regression | **PASS** | Re-ran the resume round-trip against `kimchi-harness-test2` after adding the AGENTS.md write - `fully_restored`/`resumed`, AGENTS.md on disk unchanged, re-asked for the role.md marker post-resume, still answered correctly (`PINEAPPLE-42`) |
| 7b | A bad/missing resume ref is refused, never silently replaces the session | **PASS** | Raw kimchi test: `kimchi --session 00000000-...` -> "No session found matching..." exit 1, no new file created |
| 8 | Teardown actually kills the harness process, not just the pane | **PASS** | Confirmed via `ps` that the specific session's `kimchi --session <uuid>` process was gone after `rig down` (had to filter out dozens of unrelated live kimchi sessions elsewhere on the machine by PID/session-id, not just `pgrep kimchi`) |

## Findings worth keeping for next time

1. **The barebones preset that already existed here (`kimchi-tui.yaml`, written 2026-11-18 for a
   since-abandoned adoption test) had no launcher and declared neither `launch_result` nor
   `names_conversation`.** That's why identity/resume never worked for it - not a kimchi
   limitation, just an unfinished preset. This run upgraded it in place.
2. **`launch_result` capture is timing-flaky on a cold/loaded kimchi launch.** The priming call's
   own context assembly (observed: a ~65K-char system prompt, 100+ skills loaded) plus the LLM
   round-trip occasionally exceeds OpenRig's 20-second launch_result wait window. One launch in
   this run reported "its launch identity is unavailable ... wasn't written" even though the
   launcher's record was written moments later with correct content - just too late for OpenRig
   to see it. The mechanism is correct; it's a race against kimchi's own startup cost. Worth
   re-checking after a kimchi update, or lightening the priming call's context if this recurs.
   Same root cause nearly produced a false failure in check #1's first attempt (unrelated
   directory-encoding bug, since fixed - see #3 below).
3. **Don't try to reverse-engineer kimchi's cwd->session-subfolder encoding.** First launcher
   version guessed a plain `/` -> `-` replace and failed silently (diffed an empty, wrong
   directory every time). Observed real encoding wraps the path in double dashes at both ends
   (e.g. `/Users/sk91/.openrig/workspace/kernel` -> `--Users-sk91-.openrig-workspace-kernel--`),
   which isn't worth depending on. Fixed by diffing the whole sessions tree recursively instead -
   simpler and robust to any future encoding change.
4. **The `launch_result` JSON's `"harness"` field must exactly match the preset's `name:` field**
   (`kimchi-tui`, not the underlying binary name `kimchi`) - OpenRig checks it and reports
   "launch identity is unavailable ... names harness X, not Y" otherwise. Easy copy-paste mistake
   from the Cursor example (which happens to share its preset name and command name).
5. **`$TMPDIR` resolved to two different real paths in this session depending on whether the
   sandbox override was active** (`/tmp/claude-501` sandboxed vs. the real macOS
   `/var/folders/.../T/` with the override) - cost real time chasing a phantom "schema validation
   bug" in `rig spec validate` that was actually just validating a nonexistent file at the wrong
   path. Not a kimchi or OpenRig finding, but worth remembering for future throwaway-rig work:
   pin one hardcoded absolute path for the whole test, don't rely on `$TMPDIR` resolving
   consistently across sandboxed and unsandboxed tool calls in the same session.
6. **A disposable test seat's own internal tool-permission prompts (inside kimchi itself, e.g.
   "allow bash?") are fine to drive directly as the test operator** - unlike a real production
   peer's interactive prompt, this isn't a decision that needs to stay someone else's to make.
7. **`protocol: pi-rpc` does not apply to kimchi, despite kimchi being built on the same
   `@earendil-works/pi-coding-agent` library Pi uses.** Checked `~/cast/kimchi`'s source: its
   `--mode rpc` is kimchi's own ACP server (`src/modes/acp/server.ts`) with a flag set, not Pi's
   bespoke CLI/JSONL RPC contract - and `kimchi --help` has no `--session-dir`/`--name` flags,
   which `protocol: pi-rpc` requires (it spawns the fork under OpenRig's own Pi runner with Pi's
   exact core CLI arguments). An ACP-based integration might be a real future alternative to the
   `launch_result`/screen-scraping approach here, but that's a separately-scoped, more involved
   piece of work, not a drop-in swap.
8. **The AGENTS.md startup-delivery mechanism was found by reading kimchi's own source**
   (`~/cast/kimchi/src/extensions/prompt-construction/context-files.ts`:
   `loadGlobalContextFiles()` + `loadProjectContextFiles(cwd)`, called from
   `prompt-enrichment.ts`), not from kimchi's public docs or `--help` - worth checking that file
   again after a kimchi version bump in case the discovery mechanism changes.
9. **Moving an EXISTING live seat to kimchi-tui needs a pod remove+re-add, not `set-runtime`.**
   Confirmed on `castai-orchestrator@kernel` (2026-11-20). `rig seat set-runtime --runtime <x>`
   only accepts `codex`/`claude-code`/`pi` on every released OpenRig version checked (0.7.18-20) -
   the community-harness-target extension is PR #3585, still open/unmerged upstream. Editing the
   on-disk pod fragment alone doesn't reach the daemon's live record (`rig export` still showed
   the old runtime after the edit). `rig import --workspace-only` is unrelated (needs a
   `workspace:` field, a different concept). `rig import --materialize-only --target-rig <id>`
   correctly updates topology from a spec but refuses outright if the pod id already exists
   ("Pod id 'castai' already exists") - no update-in-place, add-only, same as `rig expand`. And a
   materialize-only node can't `rig seat launch --fresh` afterward ("fresh launch refuses to
   invent an empty startup policy" - no persisted startup context for a node that's never
   actually launched).
   **What works:** `rig shrink <rig> <podNamespace>` (remove the pod - check
   `rig queue list --destination <seat> --state pending,in-progress,blocked` is empty first, or
   pass `--fallback <seat>` to reroute), then `rig expand <rig> <pod-fragment-path> --rig-root
   <dir>` with the fragment already declaring the new runtime - this both re-creates the topology
   AND launches it in one step, unlike materialize-only. Then `rig edge add <rig> <from> <to>
   --kind <kind>` to restore any edges the pod's own `edges: []` didn't carry (external,
   cross-pod edges like a `delegates_to` from another pod aren't part of the removed pod's own
   fragment and don't survive the shrink). Take a `rig snapshot <rig>` before starting, and
   confirm the target seat has no live/pending queue obligations before shrinking it - this is a
   real removal, not a soft operation.

## What's NOT covered by this run

- The full "promotion test" checklist from `community-harness-presets.md` (that's an
  OpenRig-maintainer decision, out of scope here).
- Multiple concurrent kimchi seats (only one was ever tested at a time).
- Any resume across a daemon restart, a host reboot, or a kimchi version upgrade.
- Whether `approvals`/dialogs kimchi itself raises are recognized correctly by OpenRig's
  `needsAttention` logic in a long-running (not throwaway) seat.

## Files

- `kimchi-tui.yaml` - the preset (`launch_result: true`, `first_input: true`, `resume: true`, with
  limits reflecting everything above).
- `openrig-kimchi-launch` - the launcher script.

Both live in `$OPENRIG_HOME/community-harnesses/` alongside this doc.
