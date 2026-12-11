# kimchi-tui protocol: mechanism and verification

## Scope

This document describes launching **new** kimchi-backed OpenRig seats declared
with `runtime: kimchi-tui`. It covers the preset and launcher in this
repository, not an OpenRig built-in runtime.

It does **not** cover adopting an already-running kimchi session. The runtime
misidentification encountered during `rig discover` or `rig adopt` is a
separate problem, explicitly descoped here: declaring a new seat with this
preset avoids that path but does not fix adoption.

The mechanism below is current as of **2026-12-10**. Verification used the
[`sk91/kimchi` `local` branch](https://github.com/sk91/kimchi/tree/local),
which contains fixes not yet all available upstream, rather than upstream
kimchi as a whole. Agent-directory isolation itself now uses upstream kimchi's
`KIMCHI_CODING_AGENT_DIR` mechanism (#1892). This preset has not completed the
full OpenRig community-harness promotion-test checklist.

## Current mechanism

The launcher performs the following steps in order. It uses Bash with
`set -euo pipefail`; `python3`, `kimchi`, and the `rig`-provided OpenRig
environment are hard requirements of the running preset.

1. **Preserve the seat cwd and derive its state paths.** OpenRig has already
   placed the pane at the member spec's required `cwd`; the launcher never
   changes it. kimchi namespaces session files by cwd, so distinct seat cwds
   provide session isolation independently of the agent-state directory.
   `OPENRIG_SESSION_NAME` normally has the form `<logical-id>@<rig>` and is
   defaulted once to `default` for `set -u` safety. The launcher creates:

   ```bash
   SESSION_NAME="${OPENRIG_SESSION_NAME:-default}"
   SEAT_DIR="${OPENRIG_SEAT_STATE_DIR:-$HOME/.openrig/state/kimchi/$SESSION_NAME}"
   ```

   A helper writes a named error to `OPENRIG_LAUNCH_RESULT` when launch setup
   can fail before kimchi starts. The launcher checks for `python3` up front
   and exits with a clear error if it is unavailable.

2. **Isolate kimchi's agent state with an environment variable.** The launcher
   exports `KIMCHI_CODING_AGENT_DIR="$SEAT_DIR"`; it does not pass
   `--agent-dir`. This isolates settings, skills, agents, extensions, and
   credential paths under the seat directory while retaining shared links
   where explicitly configured below.

3. **Link shared credentials and model metadata.** When absent from the seat
   directory, both `auth.json` and `models.json` are symlinked, never copied,
   from `~/.config/kimchi/harness/`. Existing seat entries are not replaced.
   Sharing `auth.json` keeps login and token refreshes visible across seats.
   By contrast, `settings.json` is deliberately per-seat and is never
   symlinked to the global settings file.

4. **Install only the seat's declared skills.** From `SESSION_NAME`, the
   launcher derives `<logical-id>` and `<rig>`, then looks for:

   ```text
   ${OPENRIG_HOME:-$HOME/.openrig}/workspace/<rig>/.openrig/agents/<logical-id>/agent.yaml
   ```

   It reads `profiles.default.uses.skills`, accepting the inline-list and
   block-list forms used by OpenRig, and symlinks only those skill directories
   from `~/.config/kimchi/harness/skills/` into `$SEAT_DIR/skills/`. A missing
   source skill is warned about and skipped. An absent agent file or empty
   list produces no seat `skills/` directory rather than exposing the whole
   global catalog. The parser is intentionally narrow, not a general YAML
   parser. The logical-ID-to-directory match is also an OpenRig convention
   relied on by the launcher, not a separately supplied path; investigate that
   mapping if a declared loadout unexpectedly resolves to zero skills.

5. **Pre-seed project trust without overwriting later decisions.** If
   `$SEAT_DIR/trust.json` does not exist, the launcher writes a JSON object
   mapping the seat's current absolute cwd to `true`. It also adds paths from
   the optional `kimchi-trusted-folders.json` beside `agent.yaml`, which must
   contain an array of absolute paths. This prevents a fresh seat from
   blocking on kimchi's interactive trust prompt. An existing `trust.json` is
   left untouched so interactive or manual trust decisions survive relaunch.

6. **Apply the per-seat ferment default.** The launcher merges
   `resources["extensions.ferment"]` into `$SEAT_DIR/settings.json`. Unless
   that exact key already exists, it is set to `false`; the optional sibling
   `kimchi-ferment-enabled.json` can instead supply a bare JSON boolean or an
   object such as `{"enabled": true}`. Other settings keys and the global
   `settings.json` are not modified, and an existing explicit per-seat choice
   is preserved.

7. **Link the herdr status extension when available.** If
   `~/.config/kimchi/harness/extensions/herdr-agent-state.ts` exists, it is
   symlinked into `$SEAT_DIR/extensions/` without replacing an existing entry.
   The extension gates itself on `HERDR_ENV`, `HERDR_SOCKET_PATH`, and
   `HERDR_PANE_ID`. Those variables are not present for the currently tested
   OpenRig-managed plain-tmux seats, so the extension is a no-op there. This
   needs re-checking if OpenRig seats move into herdr-managed panes.

8. **Resolve and identify the exact kimchi binary.** The first executable wins
   from `$HOME/.local/bin/kimchi`, `/opt/homebrew/bin/kimchi`,
   `/usr/local/bin/kimchi`, then `command -v kimchi`. This avoids relying on
   the daemon's spawn `PATH`, which need not match an interactive shell. No
   binary produces a named launch-result error and a nonzero exit. The
   launcher records the resolved binary's SHA-256 digest as
   `kimchiBinarySha256` in `OPENRIG_LAUNCH_RESULT`, making a later binary
   replacement attributable to a particular launch.

9. **Deliver role and culture through kimchi's `context/` directory.** When
   `OPENRIG_FIRST_INPUT` names a readable file, its contents are copied to the
   per-seat `$SEAT_DIR/context/role.md`. If the rig has
   `workspace/<rig>/culture/CULTURE.md` under `${OPENRIG_HOME:-$HOME/.openrig}`,
   that file is symlinked as `$SEAT_DIR/context/culture.md`. kimchi reloads
   context files while rebuilding the prompt, so shared culture edits do not
   require copying another file into each seat.

10. **Build an optional launch overlay.** If the seat cwd contains
    `.mcp.json`, its contents become the overlay's `mcp` field. If
    `kimchi-permissions.json` exists beside `agent.yaml`, its contents become
    the `permissions` field; this is the source for per-seat permission rules,
    not the maintainer's global interactive permission list. With either
    input, the launcher writes `$SEAT_DIR/launch-overlay.json` and passes it as
    `--launch-overlay`. With neither input, it creates no overlay and passes
    no overlay flag, leaving kimchi's normal configuration resolution intact.
    The project worktree is not modified.

11. **Translate optional per-seat model selection into CLI arguments.** A
    `kimchi-models.json` beside `agent.yaml` may contain `model` and `models`,
    independently or together:

    ```json
    {
      "model": "provider/model-id",
      "models": ["provider/model-a", "provider/model-b"]
    }
    ```

    `model` produces `--model <id>`; `models` produces a comma-joined
    `--models <a,b>` argument. No file, or empty values, produces no
    corresponding model argument and leaves kimchi's default in effect. Model
    selection is not part of `--launch-overlay`, which has no models field.
    The retired `settings.json` multi-model pairing is not used.

12. **Record identity and exec kimchi once.** On a fresh launch, the launcher
    reuses `OPENRIG_LAUNCH_ATTEMPT` as the session ID, falling back to a
    lowercase `uuidgen` value only if that variable is absent. On resume, it
    uses `OPENRIG_RESUME_REF` verbatim. The effective commands are:

    ```bash
    # Fresh launch
    kimchi --session-id "$OPENRIG_LAUNCH_ATTEMPT" \
      --mode text --no-auto-update \
      [--launch-overlay "$SEAT_DIR/launch-overlay.json"] \
      [--model "$MODEL_ID"] [--models "$MODELS_LIST"]

    # Resume
    kimchi --session "$OPENRIG_RESUME_REF" \
      --mode text --no-auto-update \
      [--launch-overlay "$SEAT_DIR/launch-overlay.json"] \
      [--model "$MODEL_ID"] [--models "$MODELS_LIST"]
    ```

    Before either exec, `OPENRIG_LAUNCH_RESULT` records format, attempt,
    `harness: "kimchi-tui"`, the selected native reference, binary digest, and
    producer identity when that output path is supplied. Resume lets kimchi
    reject a missing session cleanly; it never replaces one with a fresh
    session. There is no priming invocation or filesystem diff. Neither path
    passes `--yolo` or `--auto`, because OpenRig currently supplies no
    `permission_policy` data to community-harness launchers.

## Verification

The following evidence came from real kimchi or launcher executions during
development, rather than source inspection alone.

- **Caller-selected session IDs reached the real session manager.** A
  `kimchi -p x --mode json --session-id <uuid>` run produced a session with
  exactly that ID. The traced path went through
  `@earendil-works/pi-coding-agent`'s `createSessionManager()` and
  `SessionManager.create(..., {id})`, shared by interactive, print, and RPC
  modes, rather than only the separate ACP session-creation path. This
  enabled the current single-exec fresh launch without a priming call.

- **Role and culture context reached the model.** Real runs used unique
  markers in an isolated `context/role.md` and a symlinked
  `context/culture.md`. The system prompt visible in the JSON event stream
  contained both markers as `### Global: role` and `### Global: culture`,
  confirming delivery of both files and transparent culture-symlink handling.

- **`--launch-overlay` worked after flag registration was fixed.** A real
  binary accepted and used the overlay after kimchi registered the option via
  `pi.registerFlag()`. Before that fix it was rejected as an unknown option
  regardless of agent-directory contents. The investigation exonerated the
  earlier suspected `models.json` symlink; the current launcher therefore
  links both credential files.

- **Selective skill loading behaved as declared.** A real orchestrator
  `agent.yaml` with `skills: []` resolved to no `skills/` directory. A
  synthetic list containing one existing and one missing skill linked only
  the existing skill and warned about the missing ID without aborting. The
  bats suite additionally covers inline and block lists.

- **Model arguments survived both launch paths.** A real launcher exec against
  a fake kimchi binary captured argv for `--model` only, `--models` only, both
  together, and no `kimchi-models.json`, on both fresh and resume paths. The
  no-file case passed no model arguments.

- **The current automated suite passes all 24 tests.** The tests use isolated
  temporary directories and a fake kimchi executable to cover binary lookup,
  fresh and resumed session arguments, native launch-result references,
  `KIMCHI_CODING_AGENT_DIR`, custom seat state, credential links, role and
  culture delivery, overlay construction and omission, and selective skills.

Run the suite with:

```bash
bats tests/openrig-kimchi-launch.bats
```

Two regressions are called out explicitly:

- **macOS bash 3.2:** invoking the launcher directly with `/bin/bash` must not
  fail on an empty argument array under `set -u`.
- **Unset `OPENRIG_SESSION_NAME`:** under bash 4.4 and newer, the launcher must
  default the variable before parameter expansion and use the `default` seat
  directory rather than raising an unbound-variable error.

## Lessons that still apply

- **The launch-result harness must match the preset name.** The JSON
  `harness` value must be `kimchi-tui`, exactly matching `name:` in
  `kimchi-tui.yaml`, not the binary name `kimchi`. Otherwise OpenRig rejects
  the launch identity as naming the wrong harness.

- **`protocol: pi-rpc` does not apply to kimchi.** Although kimchi uses the
  same `@earendil-works/pi-coding-agent` library as Pi, kimchi's `--mode rpc`
  exposes its own ACP server, not Pi's CLI/JSONL RPC contract. It also lacks
  the `--session-dir` and `--name` interface expected by that protocol.

- **Moving an existing live seat requires pod removal and re-addition, not
  `set-runtime`.** In the released OpenRig versions checked,
  `rig seat set-runtime --runtime <x>` accepted only built-in runtimes and did
  not accept this community-harness target. The tested migration path was to
  take `rig snapshot <rig>`, verify that no live queue work depended on the
  seat, run `rig shrink <rig> <podNamespace>`, then run
  `rig expand <rig> <pod-fragment-path> --rig-root <dir>` with the fragment
  already declaring `runtime: kimchi-tui`. Restore edges omitted by the pod
  fragment with `rig edge add`. This is a real removal, not a soft reconfiguration;
  check the capabilities of the installed OpenRig version before repeating it.

- **Do not reverse-engineer kimchi's cwd-to-session-folder encoding.** It is
  not merely slash replacement; the encoded folder is wrapped in double
  dashes. For example, `/Users/you/.openrig/workspace/kernel` becomes
  `--Users-you-.openrig-workspace-kernel--`. If session files must be found by
  cwd again, diff the sessions tree recursively instead of guessing this
  encoding.

- **`$TMPDIR` can differ across sandbox modes.** Sandboxed and unsandboxed
  calls in one investigation resolved it to different real paths. Pin one
  absolute temporary directory for an entire throwaway-rig test rather than
  assuming `$TMPDIR` remains stable across execution modes.

## What's not covered

- Adoption of already-running kimchi sessions or the associated runtime
  misidentification during discovery and adoption.
- The full OpenRig community-harness promotion-test checklist.
- Multiple concurrent kimchi seats; testing used one seat at a time.
- Resume across an OpenRig daemon restart, host reboot, or kimchi version
  upgrade.
- Whether a long-running seat's approvals and dialogs are consistently
  classified by OpenRig's `needsAttention` logic; unrecognized interactions
  remain pane-driven.
- Translation of OpenRig `permission_policy` into kimchi `--yolo` or `--auto`.
  No such community-harness input exists in the verified integration.

## Files

- `kimchi-tui.yaml` — preset declaration with `launch_result: true`,
  `first_input: true`, `resume: true`, and the authoritative `limits:` list.
- `openrig-kimchi-launch` — launcher implementing the mechanism above.
- `setup.sh` — installer that links the launcher and this document and renders
  the preset YAML with the checkout's absolute launcher path.
- `tests/openrig-kimchi-launch.bats` — 24-test isolated launcher suite.
- `README.md` — installation, usage, prerequisites, status, and test entry
  point.
