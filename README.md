# openrig-kimchi-preset

An OpenRig community-harness preset for [kimchi](https://github.com/earendil-works) — runs
kimchi's own interactive TUI as an OpenRig-managed seat (`runtime: kimchi-tui`), not kimchi's
headless `--mode rpc`/`acp` form.

## Status

Local, unpublished. Verified once (2026-11-20) against a throwaway test rig — not yet through
the full promotion-test checklist. Being actively refined as part of a larger design project:
see `~/PKB/projects/castai-openrig-workflows/castai-openrig-workflows.md` for the full context,
decisions, and known gaps (per-seat skill/agent/instruction isolation, permission-policy
translation, compaction/MCP gaps).

## Files

- `kimchi-tui.yaml` — the preset declaration.
- `openrig-kimchi-launch` — the launcher script (what the preset's `command:` points at).
- `kimchi-tui-protocol.md` — the test protocol and results from the original verification pass.

## Installed via symlink

OpenRig only discovers community-harness presets by scanning `$OPENRIG_HOME/community-harnesses/`
directly (`rig community-harness` has no "register an external path" command). So this repo is
the real source of truth, and `$OPENRIG_HOME/community-harnesses/` holds symlinks back to it:

```bash
ln -s ~/projects/openrig-kimchi-preset/kimchi-tui.yaml ~/.openrig/community-harnesses/kimchi-tui.yaml
ln -s ~/projects/openrig-kimchi-preset/openrig-kimchi-launch ~/.openrig/community-harnesses/openrig-kimchi-launch
ln -s ~/projects/openrig-kimchi-preset/kimchi-tui-protocol.md ~/.openrig/community-harnesses/kimchi-tui-protocol.md
```

## Publish plan

Not yet a git repo. Plan: `git init` here, push to a real remote, and update the
symlink targets (or a fresh `git clone` on another machine) to point at the published copy —
per OpenRig's own community-harness contribution model ("write it, test it in a rig, publish the
preset and the launcher in your own package" — `docs/reference/community-harness-presets.md`).
Promotion to an OpenRig-maintained built-in runtime is a separate, maintainer-judged step, not
required for this to be usable.
