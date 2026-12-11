#!/usr/bin/env bats
# Tests for openrig-kimchi-launch. Run with: bats tests/openrig-kimchi-launch.bats
#
# The launcher's final step is `exec "$KIMCHI_BIN" ...`, so every test stubs
# kimchi with a fake executable that just prints its argv (one per line,
# prefixed "ARG:") and exits 0, then inspects that output instead of driving
# a real kimchi TUI. $HOME is pointed at a per-test tmpdir so the launcher's
# own path-resolution, credential-symlink, context-delivery and skill-loadout
# logic all run against a clean, isolated filesystem.

LAUNCHER="$BATS_TEST_DIRNAME/../openrig-kimchi-launch"

setup() {
  TEST_TMP="$(mktemp -d)"
  export HOME="$TEST_TMP/home"
  mkdir -p "$HOME"

  KIMCHI_GLOBAL_HARNESS_DIR="$HOME/.config/kimchi/harness"
  mkdir -p "$KIMCHI_GLOBAL_HARNESS_DIR"

  PROJECT_DIR="$TEST_TMP/project"
  mkdir -p "$PROJECT_DIR"
  cd "$PROJECT_DIR" || return 1

  export OPENRIG_SESSION_NAME="seat1@rig1"
  unset OPENRIG_SEAT_STATE_DIR OPENRIG_RESUME_REF OPENRIG_LAUNCH_ATTEMPT \
    OPENRIG_LAUNCH_RESULT OPENRIG_FIRST_INPUT OPENRIG_HOME

  # Sanitized PATH: the launcher's own fallback (`command -v kimchi`) must
  # never reach this machine's real kimchi install, or a test without a
  # stub would exec the real interactive TUI and hang forever on stdin.
  # Keep /opt/homebrew/bin (ahead of /bin) so the launcher's own
  # `#!/usr/bin/env bash` shebang resolves a modern bash (5.x) on macOS
  # rather than the bundled /bin/bash 3.2 - behavior under `set -u` differs
  # between the two for unset-variable expansion, which one of the
  # regression tests below exercises explicitly via /bin/bash.
  export PATH="/opt/homebrew/bin:/usr/bin:/bin"

  SEAT_DIR="$HOME/.openrig/state/kimchi/$OPENRIG_SESSION_NAME"
}

teardown() {
  rm -rf "$TEST_TMP"
}

stub_kimchi() {
  local bin_dir="$HOME/.local/bin"
  mkdir -p "$bin_dir"
  cat > "$bin_dir/kimchi" <<'EOF'
#!/usr/bin/env bash
printf 'ENV:KIMCHI_CODING_AGENT_DIR=%s\n' "${KIMCHI_CODING_AGENT_DIR:-}"
for a in "$@"; do printf 'ARG:%s\n' "$a"; done
exit 0
EOF
  chmod +x "$bin_dir/kimchi"
}

has_arg() {
  # has_arg <expected-arg> checks $output has an exact "ARG:<expected-arg>" line.
  printf '%s\n' "$output" | grep -qx "ARG:$1"
}

has_env() {
  # has_env <expected-value> checks $output has an exact
  # "ENV:KIMCHI_CODING_AGENT_DIR=<expected-value>" line.
  printf '%s\n' "$output" | grep -qx "ENV:KIMCHI_CODING_AGENT_DIR=$1"
}

@test "fails with a clear error when no kimchi binary can be found" {
  # No stub installed. The launcher checks /opt/homebrew/bin/kimchi and
  # /usr/local/bin/kimchi by absolute path before falling back to PATH, so
  # this test is only meaningful on a machine without a real kimchi in
  # either location.
  if [ -x /opt/homebrew/bin/kimchi ] || [ -x /usr/local/bin/kimchi ]; then
    skip "a real kimchi is installed in a hardcoded candidate path"
  fi
  export OPENRIG_LAUNCH_RESULT="$TEST_TMP/launch-result.json"

  run "$LAUNCHER"

  [ "$status" -eq 1 ]
  [[ "$output" == *"kimchi binary not found"* ]]
  grep -q '"error":"kimchi binary not found' "$OPENRIG_LAUNCH_RESULT"
  grep -q '"harness":"kimchi-tui"' "$OPENRIG_LAUNCH_RESULT"
}

@test "resolves kimchi from \$HOME/.local/bin ahead of PATH" {
  stub_kimchi
  run "$LAUNCHER"
  [ "$status" -eq 0 ]
  has_arg "--mode"
  has_arg "text"
}

@test "fresh launch passes --session-id derived from OPENRIG_LAUNCH_ATTEMPT" {
  stub_kimchi
  export OPENRIG_LAUNCH_ATTEMPT="11111111-1111-1111-1111-111111111111"

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  has_arg "--session-id"
  has_arg "$OPENRIG_LAUNCH_ATTEMPT"
  ! has_arg "--session"
}

@test "fresh launch falls back to a generated id when OPENRIG_LAUNCH_ATTEMPT is unset" {
  stub_kimchi
  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  has_arg "--session-id"
  generated="$(printf '%s\n' "$output" | sed -n 's/^ARG:--session-id$/MATCH/p' | wc -l)"
  [ "$generated" -eq 1 ]
}

@test "fresh launch writes OPENRIG_LAUNCH_RESULT with the exec'd session id as nativeRef" {
  stub_kimchi
  export OPENRIG_LAUNCH_ATTEMPT="22222222-2222-2222-2222-222222222222"
  export OPENRIG_LAUNCH_RESULT="$TEST_TMP/launch-result.json"

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  grep -q "\"nativeRef\":\"$OPENRIG_LAUNCH_ATTEMPT\"" "$OPENRIG_LAUNCH_RESULT"
  grep -q '"attempt":"22222222-2222-2222-2222-222222222222"' "$OPENRIG_LAUNCH_RESULT"
}

@test "resume passes --session with OPENRIG_RESUME_REF verbatim, never --session-id" {
  stub_kimchi
  export OPENRIG_RESUME_REF="existing-session-uuid"

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  has_arg "--session"
  has_arg "existing-session-uuid"
  ! has_arg "--session-id"
}

@test "resume writes OPENRIG_LAUNCH_RESULT with nativeRef equal to OPENRIG_RESUME_REF" {
  stub_kimchi
  export OPENRIG_RESUME_REF="existing-session-uuid"
  export OPENRIG_LAUNCH_RESULT="$TEST_TMP/launch-result.json"

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  grep -q '"nativeRef":"existing-session-uuid"' "$OPENRIG_LAUNCH_RESULT"
}

@test "exports KIMCHI_CODING_AGENT_DIR pointed at the per-seat state directory" {
  stub_kimchi
  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  has_env "$SEAT_DIR"
}

@test "honors OPENRIG_SEAT_STATE_DIR over the derived default path" {
  stub_kimchi
  custom_seat_dir="$TEST_TMP/custom-seat"
  export OPENRIG_SEAT_STATE_DIR="$custom_seat_dir"

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  has_env "$custom_seat_dir"
  [ -d "$custom_seat_dir" ]
}

@test "symlinks auth.json and models.json from the global harness dir when absent" {
  stub_kimchi
  echo '{"token":"global"}' > "$KIMCHI_GLOBAL_HARNESS_DIR/auth.json"
  echo '{"models":[]}' > "$KIMCHI_GLOBAL_HARNESS_DIR/models.json"

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  [ -L "$SEAT_DIR/auth.json" ]
  [ "$(readlink "$SEAT_DIR/auth.json")" = "$KIMCHI_GLOBAL_HARNESS_DIR/auth.json" ]
  [ -L "$SEAT_DIR/models.json" ]
  [ "$(readlink "$SEAT_DIR/models.json")" = "$KIMCHI_GLOBAL_HARNESS_DIR/models.json" ]
}

@test "never clobbers an existing auth.json already in the seat directory" {
  stub_kimchi
  echo '{"token":"global"}' > "$KIMCHI_GLOBAL_HARNESS_DIR/auth.json"
  mkdir -p "$SEAT_DIR"
  echo '{"token":"per-seat-untouched"}' > "$SEAT_DIR/auth.json"

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  [ ! -L "$SEAT_DIR/auth.json" ]
  grep -q "per-seat-untouched" "$SEAT_DIR/auth.json"
}

@test "copies OPENRIG_FIRST_INPUT content to context/role.md" {
  stub_kimchi
  first_input_file="$TEST_TMP/first-input.md"
  echo "PINEAPPLE-42" > "$first_input_file"
  export OPENRIG_FIRST_INPUT="$first_input_file"

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  [ -f "$SEAT_DIR/context/role.md" ]
  grep -q "PINEAPPLE-42" "$SEAT_DIR/context/role.md"
}

@test "does not create context/role.md when OPENRIG_FIRST_INPUT is unset" {
  stub_kimchi
  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  [ ! -e "$SEAT_DIR/context/role.md" ]
}

@test "symlinks the rig's culture file to context/culture.md when it exists" {
  stub_kimchi
  culture_file="$HOME/.openrig/workspace/rig1/culture/CULTURE.md"
  mkdir -p "$(dirname "$culture_file")"
  echo "# culture" > "$culture_file"

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  [ -L "$SEAT_DIR/context/culture.md" ]
  [ "$(readlink "$SEAT_DIR/context/culture.md")" = "$culture_file" ]
}

@test "does not create context/culture.md when the rig has no culture file" {
  stub_kimchi
  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  [ ! -e "$SEAT_DIR/context/culture.md" ]
}

@test "omits --launch-overlay when the project has no .mcp.json" {
  stub_kimchi
  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  ! has_arg "--launch-overlay"
}

@test "runs under macOS's bundled bash 3.2 without an unbound-variable crash" {
  # Regression for a real portability bug: with `set -u`, bash < 4.4
  # errors on "${empty_array[@]}" (LAUNCH_OVERLAY_ARGS is empty whenever
  # there's no project .mcp.json). The launcher only avoids this today
  # because its `#!/usr/bin/env bash` shebang happens to resolve a modern
  # bash first on PATH; invoking it explicitly under /bin/bash (macOS's
  # bundled 3.2.57) reproduces the crash directly, independent of PATH.
  stub_kimchi
  run /bin/bash "$LAUNCHER"

  [ "$status" -eq 0 ]
  [[ "$output" != *"unbound variable"* ]]
}

@test "tolerates an unset OPENRIG_SESSION_NAME under bash >= 4.4" {
  # Regression: "${unset_var##pattern}" is a hard error under `set -u` on
  # bash >= 4.4 (bash 3.2 silently expands it to empty). The launcher must
  # default OPENRIG_SESSION_NAME once, up front, before deriving the seat
  # dir and agent.yaml path from it.
  stub_kimchi
  unset OPENRIG_SESSION_NAME

  if [ -x /opt/homebrew/bin/bash ]; then
    run /opt/homebrew/bin/bash "$LAUNCHER"
  else
    run "$LAUNCHER"
  fi

  [ "$status" -eq 0 ]
  [[ "$output" != *"unbound variable"* ]]
  has_env "$HOME/.openrig/state/kimchi/default"
}

@test "passes --launch-overlay built from the project's .mcp.json when present" {
  stub_kimchi
  echo '{"mcpServers":{"foo":{"command":"bar"}}}' > "$PROJECT_DIR/.mcp.json"

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  has_arg "--launch-overlay"
  overlay_file="$(printf '%s\n' "$output" | sed -n 's/^ARG:\(.*launch-overlay\.json\)$/\1/p')"
  [ -f "$overlay_file" ]
  grep -q '"mcp":{"mcpServers":{"foo":{"command":"bar"}}}' "$overlay_file"
}

@test "creates no skills directory when agent.yaml does not exist" {
  stub_kimchi
  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  [ ! -e "$SEAT_DIR/skills" ]
}

@test "creates no skills directory when agent.yaml declares an empty skills list" {
  stub_kimchi
  agent_yaml="$HOME/.openrig/workspace/rig1/.openrig/agents/seat1/agent.yaml"
  mkdir -p "$(dirname "$agent_yaml")"
  cat > "$agent_yaml" <<'EOF'
profiles:
  default:
    uses:
      skills: []
EOF

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  [ ! -e "$SEAT_DIR/skills" ]
}

@test "symlinks skills declared in agent.yaml's block-list form" {
  stub_kimchi
  agent_yaml="$HOME/.openrig/workspace/rig1/.openrig/agents/seat1/agent.yaml"
  mkdir -p "$(dirname "$agent_yaml")"
  cat > "$agent_yaml" <<'EOF'
profiles:
  default:
    uses:
      skills:
        - foo
        - bar
EOF
  mkdir -p "$KIMCHI_GLOBAL_HARNESS_DIR/skills/foo" "$KIMCHI_GLOBAL_HARNESS_DIR/skills/bar"

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  [ -L "$SEAT_DIR/skills/foo" ]
  [ "$(readlink "$SEAT_DIR/skills/foo")" = "$KIMCHI_GLOBAL_HARNESS_DIR/skills/foo" ]
  [ -L "$SEAT_DIR/skills/bar" ]
  [ "$(readlink "$SEAT_DIR/skills/bar")" = "$KIMCHI_GLOBAL_HARNESS_DIR/skills/bar" ]
}

@test "symlinks skills declared in agent.yaml's inline-list form" {
  stub_kimchi
  agent_yaml="$HOME/.openrig/workspace/rig1/.openrig/agents/seat1/agent.yaml"
  mkdir -p "$(dirname "$agent_yaml")"
  cat > "$agent_yaml" <<'EOF'
profiles:
  default:
    uses:
      skills: [foo, bar]
EOF
  mkdir -p "$KIMCHI_GLOBAL_HARNESS_DIR/skills/foo" "$KIMCHI_GLOBAL_HARNESS_DIR/skills/bar"

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  [ -L "$SEAT_DIR/skills/foo" ]
  [ -L "$SEAT_DIR/skills/bar" ]
}

@test "warns and skips a declared skill whose source directory is missing" {
  stub_kimchi
  agent_yaml="$HOME/.openrig/workspace/rig1/.openrig/agents/seat1/agent.yaml"
  mkdir -p "$(dirname "$agent_yaml")"
  cat > "$agent_yaml" <<'EOF'
profiles:
  default:
    uses:
      skills:
        - missing-skill
EOF

  run "$LAUNCHER"

  [ "$status" -eq 0 ]
  [[ "$output" == *"declares skill 'missing-skill'"* ]]
  [[ "$output" == *"not found at"* ]]
  [ ! -e "$SEAT_DIR/skills/missing-skill" ]
}
