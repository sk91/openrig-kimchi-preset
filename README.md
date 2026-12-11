# openrig-kimchi-preset

An OpenRig community-harness preset that runs the kimchi coding agent's
interactive terminal UI as an OpenRig-managed seat (`runtime: kimchi-tui`).

## What it is

This package connects [OpenRig](https://github.com/mvschwarz/openrig)
([openrig.dev](https://openrig.dev)) to
[kimchi](https://github.com/getkimchi/kimchi)
([kimchi.dev](https://kimchi.dev)). OpenRig launches kimchi's real interactive
TUI in a seat pane; this is not an adapter for kimchi's headless RPC or ACP
modes.

The repository contains the preset declaration, its launcher, an installer,
protocol and verification notes, and an isolated launcher test suite.

## Prerequisites

- [OpenRig](https://github.com/mvschwarz/openrig), with the `rig` CLI on
  `PATH`.
- [kimchi](https://github.com/getkimchi/kimchi), installed and executable.
  The launcher checks `$HOME/.local/bin/kimchi`, `/opt/homebrew/bin/kimchi`,
  `/usr/local/bin/kimchi`, and finally `PATH`, in that order. Verification
  used the [`sk91/kimchi` `local` branch](https://github.com/sk91/kimchi/tree/local);
  see [Status and limitations](#status-and-limitations) for the fork caveat.
- Bash and the standard Unix utilities used by the launcher, including
  `shasum`.
- `python3` on `PATH`. The launcher requires it to pre-seed trust state,
  merge per-seat settings, and parse model selection.
- kimchi's global harness configuration under `~/.config/kimchi/harness/`.
  The launcher links `auth.json` and `models.json` from this directory into
  each seat and sources shared skills from its `skills/` directory.
- [bats-core](https://github.com/bats-core/bats-core) to run the tests; it is
  not needed to install or run the preset.

## Installation

Clone over HTTPS and run the installer:

```bash
git clone https://github.com/sk91/openrig-kimchi-preset.git
cd openrig-kimchi-preset
./setup.sh
```

The installer creates `${OPENRIG_HOME:-$HOME/.openrig}/community-harnesses/`
if necessary, then:

- symlinks `openrig-kimchi-launch` and `kimchi-tui-protocol.md` into it;
- renders `kimchi-tui.yaml` into it, replacing `__PRESET_DIR__` with this
  checkout's absolute path so the preset's `command:` points at the launcher.

The YAML is rendered rather than symlinked because that absolute path is
machine-specific. Re-run `./setup.sh` after moving the checkout.

Verify that OpenRig discovers the `kimchi-tui` preset:

```bash
rig community-harness list
```

To install manually instead, run these commands from the repository root:

```bash
PRESET_DIR="$(pwd)"
TARGET_DIR="${OPENRIG_HOME:-$HOME/.openrig}/community-harnesses"
mkdir -p "$TARGET_DIR"
ln -sf "$PRESET_DIR/openrig-kimchi-launch" \
  "$TARGET_DIR/openrig-kimchi-launch"
ln -sf "$PRESET_DIR/kimchi-tui-protocol.md" \
  "$TARGET_DIR/kimchi-tui-protocol.md"
sed "s|__PRESET_DIR__|$PRESET_DIR|g" \
  "$PRESET_DIR/kimchi-tui.yaml" > "$TARGET_DIR/kimchi-tui.yaml"
```

## Usage

Declare a seat with `runtime: kimchi-tui` and a seat-specific working
directory in the rig spec:

```yaml
format: 1
name: my-rig
members:
  - id: my-seat
    runtime: kimchi-tui
    cwd: /path/to/my-project
```

Two kimchi seats must not share a `cwd`: kimchi namespaces session storage by
working directory, and the launcher deliberately leaves that directory
unchanged.

For a spec saved as `my-rig.yaml`, use OpenRig's normal seat commands:

```bash
rig up my-rig.yaml
rig send my-seat "Review the current diff"
rig capture my-seat
rig down my-rig
```

Launch the existing topology again with:

```bash
rig up my-rig --existing
```

A fresh launch uses OpenRig's launch-attempt UUID as kimchi's session ID. With
`--existing`, OpenRig supplies the saved native session reference and the
launcher resumes it with kimchi's `--session` option. A missing session fails
instead of silently starting a new one.

Approvals and any dialogs that OpenRig does not recognize must be answered
interactively in the seat pane. See
[kimchi-tui-protocol.md](kimchi-tui-protocol.md) for context delivery,
selective skills, trust defaults, MCP and permission overlays, model selection,
and the other per-seat configuration files.

## Files

- `kimchi-tui.yaml` — community-harness declaration. Its `limits:` block is
  the authoritative known-limits list.
- `openrig-kimchi-launch` — executable launcher referenced by the rendered
  preset's `command:`.
- `setup.sh` — installs the launcher, protocol document, and rendered preset.
- `kimchi-tui-protocol.md` — detailed launch mechanism, verification evidence,
  operational lessons, and scope exclusions.
- `tests/openrig-kimchi-launch.bats` — 24 isolated bats tests for the launcher.
- `LICENSE` — the MIT license.

## Status and limitations

This is a public community preset, not an OpenRig-maintained built-in runtime.
The current mechanism is dated 2026-12-10. Verification covers real kimchi
probes, argv-level fresh/resume checks, and the 24-test launcher suite. It is
not the full OpenRig community-harness promotion-test checklist.

Testing used the
[`sk91/kimchi` `local` branch](https://github.com/sk91/kimchi/tree/local).
That fork carries fixes this preset relies on, including skills-directory
threading, `--launch-overlay`, `--session-id`, and `context/` support; those
fixes were not all upstream when verified. Agent-directory isolation now uses
upstream kimchi's `KIMCHI_CODING_AGENT_DIR` support (#1892), not a custom
`--agent-dir` argument. Upstream kimchi as a whole has not been verified.

Known limits:

- Session isolation is cwd-based. Each seat needs a distinct member-spec
  `cwd`; the launcher never changes it.
- Activity detection is screen-read only, with no runner. A quiet prompt is
  reported as unknown, never as idle.
- Approvals and any dialogs not recognized by OpenRig are answered in the
  pane, not through `rig send`.
- There is no OpenRig `permission_policy` translation for this community
  harness. The launcher passes neither `--yolo` nor `--auto`, so kimchi's own
  default permission mode applies.
- Multiple concurrent kimchi seats and resume across an OpenRig daemon
  restart, host reboot, or kimchi upgrade have not been tested.

The preset YAML's `limits:` block also records the per-seat defaults and
configuration caveats introduced with the current launcher.

## Testing

Install bats-core, then run from the repository root:

```bash
bats tests/openrig-kimchi-launch.bats
```

The suite contains 24 tests. It uses temporary home and project directories
and a fake `kimchi` executable that records environment and argv, so it does
not open a real TUI or modify the user's kimchi configuration. Coverage
includes fresh and resumed launches, launch-result records, isolated agent
state, credential links, context files, overlays, skill selection, binary
resolution, and the bash and unset-session-name regressions.

## License

MIT; see [LICENSE](LICENSE).
