#!/usr/bin/env bash
# Test dcswitch script. Sandboxes HOME so it never touches the real config.

set -euo pipefail

BIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/bin/dcswitch"

PASS=0
FAIL=0

run_test() {
  local name="$1"; shift
  if "$@"; then
    echo "PASS: $name"
    PASS=$((PASS+1))
  else
    echo "FAIL: $name"
    FAIL=$((FAIL+1))
  fi
}

setup_sandbox() {
  SANDBOX="$(mktemp -d)"
  export HOME="$SANDBOX"
  mkdir -p "$HOME/.claude"
  # Simulate a pre-existing Claude Code settings + credentials
  cat > "$HOME/.claude/settings.json" <<'EOF'
{
  "skipDangerousModePermissionPrompt": true,
  "theme": "dark",
  "effortLevel": "high",
  "env": {
    "MY_OWN_VAR": "preserve-me"
  }
}
EOF
  echo '{"claudeAiOauth":{"accessToken":"FAKE_TOKEN","subscriptionType":"max"}}' > "$HOME/.claude/.credentials.json"
  chmod 600 "$HOME/.claude/.credentials.json"
}

teardown_sandbox() {
  rm -rf "$SANDBOX"
}

# === Test cases ===

test_status_initial() {
  local out
  out=$("$BIN" status 2>&1)
  grep -q "mode         : claude" <<<"$out" && grep -q "or  key      : no" <<<"$out"
}

test_set_key_saves() {
  "$BIN" set-key --key sk-or-test-1234 >/dev/null
  [[ -f "$HOME/.config/dual-claude/openrouter.key" ]] && \
    [[ "$(cat "$HOME/.config/dual-claude/openrouter.key")" == "sk-or-test-1234" ]] && \
    [[ "$(stat -c %a "$HOME/.config/dual-claude/openrouter.key")" == "600" ]]
}

test_set_key_persists() {
  local out
  out=$("$BIN" status 2>&1)
  grep -q "or  key      : yes" <<<"$out"
}

test_openrouter_with_alias_gpt() {
  "$BIN" openrouter --model gpt-5.4 >/dev/null
  jq -e '.env.ANTHROPIC_BASE_URL == "https://openrouter.ai/api"
         and .env.ANTHROPIC_AUTH_TOKEN == "sk-or-test-1234"
         and .env.ANTHROPIC_API_KEY == ""
         and .env.ANTHROPIC_DEFAULT_OPUS_MODEL == "openai/gpt-5.4"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "openai/gpt-5.4"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "openai/gpt-5.4"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_existing_keys_preserved_on_switch() {
  jq -e '.skipDangerousModePermissionPrompt == true
         and .theme == "dark"
         and .effortLevel == "high"
         and .env.MY_OWN_VAR == "preserve-me"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_status_shows_openrouter() {
  local out
  out=$("$BIN" status 2>&1)
  grep -q "mode         : openrouter" <<<"$out" && \
    grep -q "opus model   : openai/gpt-5.4" <<<"$out" && \
    grep -q "sonnet model : openai/gpt-5.4" <<<"$out" && \
    grep -q "haiku model  : openai/gpt-5.4" <<<"$out" && \
    ! grep -q "sk-or-test-1234" <<<"$out"  # key should be redacted in output
}

test_switch_models_does_not_double_stash() {
  "$BIN" openrouter --model gemini-3.1-pro >/dev/null
  jq -e '.env.ANTHROPIC_DEFAULT_SONNET_MODEL == "google/gemini-3.1-pro-preview"' \
    "$HOME/.claude/settings.json" >/dev/null && \
  jq -e '.stashed_env.MY_OWN_VAR == null' "$HOME/.config/dual-claude/state.json" >/dev/null && \
  # MY_OWN_VAR should still be in settings.json (we didn't manage that key)
  jq -e '.env.MY_OWN_VAR == "preserve-me"' "$HOME/.claude/settings.json" >/dev/null
}

test_glm_alias() {
  "$BIN" openrouter --model glm-5.1 >/dev/null
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "z-ai/glm-5.1"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_full_id_passthrough() {
  "$BIN" openrouter --model "anthropic/claude-sonnet-4-7" >/dev/null
  jq -e '.env.ANTHROPIC_DEFAULT_SONNET_MODEL == "anthropic/claude-sonnet-4-7"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_unknown_model_errors() {
  ! "$BIN" openrouter --model foo-bar 2>/dev/null
}

test_claude_restore() {
  "$BIN" claude >/dev/null
  # ANTHROPIC_* should be gone
  jq -e '(.env.ANTHROPIC_BASE_URL // null) == null
         and (.env.ANTHROPIC_AUTH_TOKEN // null) == null
         and (.env.ANTHROPIC_API_KEY // null) == null
         and (.env.ANTHROPIC_DEFAULT_OPUS_MODEL // null) == null
         and (.env.ANTHROPIC_DEFAULT_SONNET_MODEL // null) == null
         and (.env.ANTHROPIC_DEFAULT_HAIKU_MODEL // null) == null
         and (.env.ANTHROPIC_CUSTOM_MODEL_OPTION // null) == null' \
    "$HOME/.claude/settings.json" >/dev/null && \
  # User's own keys preserved
  jq -e '.skipDangerousModePermissionPrompt == true
         and .theme == "dark"
         and .effortLevel == "high"
         and .env.MY_OWN_VAR == "preserve-me"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_credentials_untouched() {
  jq -e '.claudeAiOauth.accessToken == "FAKE_TOKEN"
         and .claudeAiOauth.subscriptionType == "max"' \
    "$HOME/.claude/.credentials.json" >/dev/null && \
  [[ "$(stat -c %a "$HOME/.claude/.credentials.json")" == "600" ]]
}

test_idempotent_claude() {
  # Running claude again is no-op
  local out
  out=$("$BIN" claude 2>&1)
  grep -q "Already in claude mode" <<<"$out"
}

test_non_interactive_no_key_errors() {
  # Non-interactive without any saved key must error (key file required)
  local rc=0
  rm -f "$HOME/.config/dual-claude/openrouter.key"
  if "$BIN" openrouter --opus-model glm-5.1 < /dev/null 2>/dev/null; then
    rc=1   # should have failed
  fi
  # Restore key for subsequent tests
  printf '%s' "sk-or-test-1234" > "$HOME/.config/dual-claude/openrouter.key"
  chmod 600 "$HOME/.config/dual-claude/openrouter.key"
  return $rc
}

test_stash_restore_preexisting_anthropic_var() {
  # If user already had ANTHROPIC_API_KEY in settings.json, switching to openrouter
  # should stash it, then `claude` should restore it.
  # Reset to claude mode first so the stash captures user's preexisting value cleanly.
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true

  jq '.env.ANTHROPIC_API_KEY = "user-original-key"' "$HOME/.claude/settings.json" \
    > "$HOME/.claude/settings.json.tmp" && mv "$HOME/.claude/settings.json.tmp" "$HOME/.claude/settings.json"

  "$BIN" openrouter --model gpt-5.4 < /dev/null >/dev/null 2>&1
  # In openrouter mode, our key wins (empty string per OpenRouter docs)
  local during
  during=$(jq -r '.env.ANTHROPIC_API_KEY' "$HOME/.claude/settings.json")
  [[ "$during" == "" ]] || return 1

  "$BIN" claude >/dev/null
  # After claude, original is restored
  jq -e '.env.ANTHROPIC_API_KEY == "user-original-key"' "$HOME/.claude/settings.json" >/dev/null
}

test_settings_remains_valid_json() {
  jq empty "$HOME/.claude/settings.json"
}

# === New tests: z.ai mode + per-slot mapping + new defaults ===

test_zai_set_key_saves() {
  "$BIN" set-key zai --key zai-test-abc123 >/dev/null
  [[ -f "$HOME/.config/dual-claude/zai.key" ]] && \
    [[ "$(cat "$HOME/.config/dual-claude/zai.key")" == "zai-test-abc123" ]] && \
    [[ "$(stat -c %a "$HOME/.config/dual-claude/zai.key")" == "600" ]]
}

test_zai_defaults_applied() {
  # Non-interactive dcswitch zai must apply the official z.ai recommended defaults:
  # Opus=glm-5.1, Sonnet=glm-5-turbo, Haiku=glm-4.5-air
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" zai --key zai-test-abc123 < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_BASE_URL == "https://api.z.ai/api/anthropic"
         and .env.ANTHROPIC_AUTH_TOKEN == "zai-test-abc123"
         and .env.API_TIMEOUT_MS == "3000000"
         and .env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC == "1"
         and .env.ANTHROPIC_DEFAULT_OPUS_MODEL == "glm-5.1"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "glm-5-turbo"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "glm-4.5-air"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_zai_explicit_overrides_default() {
  # Explicit --*-model flags must override the defaults
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" zai --key zai-test-abc123 --opus-model glm-4.7 --sonnet-model glm-4.5-air < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "glm-4.7"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "glm-4.5-air"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "glm-4.5-air"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_zai_explicit_opus_only() {
  # When only --opus-model given, opus uses explicit value; sonnet/haiku use defaults
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" zai --opus-model GLM-5.1 < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "GLM-5.1"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "glm-5-turbo"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "glm-4.5-air"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_zai_status() {
  local out
  out=$("$BIN" status 2>&1)
  grep -q "mode         : zai" <<<"$out" && \
    grep -q "opus model   : GLM-5.1" <<<"$out" && \
    grep -q "sonnet model : glm-5-turbo" <<<"$out"
}

test_openrouter_slot_split() {
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" openrouter --opus-model glm-5.1 --sonnet-model "anthropic/claude-sonnet-4.6" --haiku-model glm-4.5-air \
    < /dev/null >/dev/null
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "z-ai/glm-5.1"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "anthropic/claude-sonnet-4.6"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "z-ai/glm-4.5-air"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_openrouter_defaults_when_no_flags() {
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" openrouter < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "z-ai/glm-5.1"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "anthropic/claude-sonnet-4.6"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "z-ai/glm-4.5-air"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_legacy_model_flag_still_works() {
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" openrouter --model gpt-5.4 < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "openai/gpt-5.4"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "openai/gpt-5.4"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "openai/gpt-5.4"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_claude_restores_zai() {
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" zai --key zai-test-abc123 --opus-model GLM-5.1 < /dev/null >/dev/null 2>&1
  "$BIN" claude >/dev/null
  jq -e '(.env.ANTHROPIC_BASE_URL // null) == null
         and (.env.API_TIMEOUT_MS // null) == null
         and (.env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC // null) == null
         and (.env.ANTHROPIC_DEFAULT_OPUS_MODEL // null) == null
         and .env.MY_OWN_VAR == "preserve-me"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_credentials_untouched_zai() {
  # credentials.json must not be touched during a zai cycle
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  local before_content before_perms
  before_content=$(cat "$HOME/.claude/.credentials.json")
  before_perms=$(stat -c %a "$HOME/.claude/.credentials.json")

  "$BIN" zai --key zai-test-abc123 --opus-model GLM-5.1 < /dev/null >/dev/null 2>&1
  "$BIN" claude >/dev/null

  local after_content after_perms
  after_content=$(cat "$HOME/.claude/.credentials.json")
  after_perms=$(stat -c %a "$HOME/.claude/.credentials.json")

  [[ "$before_content" == "$after_content" ]] && [[ "$before_perms" == "$after_perms" ]] && \
    [[ "$after_perms" == "600" ]]
}

test_zai_stash_restore_preexisting_api_key() {
  # User had ANTHROPIC_API_KEY="user-anthropic-key" in settings.json (regular API key user).
  # Switching to zai must NOT lose it; switching back to claude must restore it.
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  jq '.env = (.env // {}) | .env.ANTHROPIC_API_KEY = "user-anthropic-key"' \
    "$HOME/.claude/settings.json" > "$HOME/.claude/settings.json.tmp" \
    && mv "$HOME/.claude/settings.json.tmp" "$HOME/.claude/settings.json"

  "$BIN" zai --key zai-test-abc123 --opus-model GLM-5.1 < /dev/null >/dev/null 2>&1
  # During zai mode: ANTHROPIC_API_KEY should be absent (zai mode actively removes it)
  jq -e '(.env.ANTHROPIC_API_KEY // null) == null' "$HOME/.claude/settings.json" >/dev/null || return 1

  "$BIN" claude >/dev/null
  # After claude: original key restored
  jq -e '.env.ANTHROPIC_API_KEY == "user-anthropic-key"' "$HOME/.claude/settings.json" >/dev/null
}

test_preexisting_auth_token_restored_or() {
  # User had ANTHROPIC_AUTH_TOKEN="user-3rdparty-token" in settings.json.
  # OR path must stash and restore it on claude.
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  # Reset to a clean baseline
  jq 'if .env then .env |= (with_entries(select(.key == "MY_OWN_VAR"))) else . end' \
    "$HOME/.claude/settings.json" > "$HOME/.claude/settings.json.tmp" \
    && mv "$HOME/.claude/settings.json.tmp" "$HOME/.claude/settings.json"
  jq '.env = (.env // {}) | .env.ANTHROPIC_AUTH_TOKEN = "user-3rdparty-token"' \
    "$HOME/.claude/settings.json" > "$HOME/.claude/settings.json.tmp" \
    && mv "$HOME/.claude/settings.json.tmp" "$HOME/.claude/settings.json"

  "$BIN" openrouter --opus-model glm-5.1 < /dev/null >/dev/null 2>&1
  # During: AUTH_TOKEN is overwritten with our OR key
  jq -e '.env.ANTHROPIC_AUTH_TOKEN == "sk-or-test-1234"' "$HOME/.claude/settings.json" >/dev/null || return 1

  "$BIN" claude >/dev/null
  jq -e '.env.ANTHROPIC_AUTH_TOKEN == "user-3rdparty-token"' "$HOME/.claude/settings.json" >/dev/null
}

test_preexisting_auth_token_restored_zai() {
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  jq 'if .env then .env |= (with_entries(select(.key == "MY_OWN_VAR" or .key == "ANTHROPIC_AUTH_TOKEN"))) else . end' \
    "$HOME/.claude/settings.json" > "$HOME/.claude/settings.json.tmp" \
    && mv "$HOME/.claude/settings.json.tmp" "$HOME/.claude/settings.json"
  jq '.env = (.env // {}) | .env.ANTHROPIC_AUTH_TOKEN = "user-3rdparty-token"' \
    "$HOME/.claude/settings.json" > "$HOME/.claude/settings.json.tmp" \
    && mv "$HOME/.claude/settings.json.tmp" "$HOME/.claude/settings.json"

  "$BIN" zai --key zai-test-abc123 < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_AUTH_TOKEN == "zai-test-abc123"' "$HOME/.claude/settings.json" >/dev/null || return 1

  "$BIN" claude >/dev/null
  jq -e '.env.ANTHROPIC_AUTH_TOKEN == "user-3rdparty-token"' "$HOME/.claude/settings.json" >/dev/null
}

test_zai_model_change_no_double_stash() {
  # zai -> zai with different models must not re-stash (preserve original claude-era stash).
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  jq 'if .env then .env |= (with_entries(select(.key == "MY_OWN_VAR"))) else . end' \
    "$HOME/.claude/settings.json" > "$HOME/.claude/settings.json.tmp" \
    && mv "$HOME/.claude/settings.json.tmp" "$HOME/.claude/settings.json"
  # Inject a preexisting user value
  jq '.env = (.env // {}) | .env.ANTHROPIC_API_KEY = "user-anthropic-key"' \
    "$HOME/.claude/settings.json" > "$HOME/.claude/settings.json.tmp" \
    && mv "$HOME/.claude/settings.json.tmp" "$HOME/.claude/settings.json"

  "$BIN" zai --key zai-test-abc123 --opus-model GLM-5.1 < /dev/null >/dev/null 2>&1
  # Now change models inside zai mode — must not re-stash
  "$BIN" zai --opus-model GLM-4.7 --sonnet-model GLM-5-Turbo < /dev/null >/dev/null 2>&1

  # stashed_env.ANTHROPIC_API_KEY must still hold the original user value
  jq -e '.stashed_env.ANTHROPIC_API_KEY == "user-anthropic-key"' \
    "$HOME/.config/dual-claude/state.json" >/dev/null || return 1

  # And claude restore should give it back
  "$BIN" claude >/dev/null
  jq -e '.env.ANTHROPIC_API_KEY == "user-anthropic-key"' "$HOME/.claude/settings.json" >/dev/null
}

test_full_cycle_credentials_invariant() {
  # 6-step cycle: credentials.json must remain bit-identical and chmod 600 throughout.
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  local sha_before perms_before
  sha_before=$(sha256sum "$HOME/.claude/.credentials.json" | awk '{print $1}')
  perms_before=$(stat -c %a "$HOME/.claude/.credentials.json")

  "$BIN" zai --key zai-test-abc123 < /dev/null >/dev/null 2>&1
  "$BIN" openrouter --opus-model glm-5.1 < /dev/null >/dev/null 2>&1
  "$BIN" zai --opus-model GLM-5.1 < /dev/null >/dev/null 2>&1
  "$BIN" openrouter --sonnet-model gpt-5.4 < /dev/null >/dev/null 2>&1
  "$BIN" claude >/dev/null

  local sha_after perms_after
  sha_after=$(sha256sum "$HOME/.claude/.credentials.json" | awk '{print $1}')
  perms_after=$(stat -c %a "$HOME/.claude/.credentials.json")

  [[ "$sha_before" == "$sha_after" ]] && [[ "$perms_before" == "$perms_after" ]] && [[ "$perms_after" == "600" ]]
}

test_external_mode_chain_no_leak() {
  # Bug regression (2026-04-29): switching zai -> openrouter must scrub the
  # zai-mode env keys (API_TIMEOUT_MS, CLAUDE_CODE_DISABLE_...) without
  # re-stashing them, so they don't get "restored" on subsequent claude.
  # Reset to a clean baseline (no preexisting managed keys in settings).
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  jq 'if .env then .env |= (with_entries(select(.key == "MY_OWN_VAR"))) else . end' \
    "$HOME/.claude/settings.json" > "$HOME/.claude/settings.json.tmp" \
    && mv "$HOME/.claude/settings.json.tmp" "$HOME/.claude/settings.json"

  "$BIN" zai --key zai-test-abc123 < /dev/null >/dev/null 2>&1
  "$BIN" openrouter --opus-model glm-5.1 < /dev/null >/dev/null 2>&1
  "$BIN" claude >/dev/null
  jq -e '(.env.ANTHROPIC_BASE_URL // null) == null
         and (.env.ANTHROPIC_AUTH_TOKEN // null) == null
         and (.env.ANTHROPIC_API_KEY // null) == null
         and (.env.ANTHROPIC_DEFAULT_OPUS_MODEL // null) == null
         and (.env.ANTHROPIC_DEFAULT_SONNET_MODEL // null) == null
         and (.env.ANTHROPIC_DEFAULT_HAIKU_MODEL // null) == null
         and (.env.API_TIMEOUT_MS // null) == null
         and (.env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC // null) == null
         and .env.MY_OWN_VAR == "preserve-me"' \
    "$HOME/.claude/settings.json" >/dev/null
}

# === OpenRouter new aliases ===

test_or_alias_glm47() {
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" openrouter --opus-model glm-4.7 < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "z-ai/glm-4.7"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_or_alias_glm5turbo() {
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" openrouter --sonnet-model glm-5-turbo < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_DEFAULT_SONNET_MODEL == "z-ai/glm-5-turbo"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_or_alias_glm47flash() {
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" openrouter --haiku-model glm-4.7-flash < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "z-ai/glm-4.7-flash"' \
    "$HOME/.claude/settings.json" >/dev/null
}

# === OpenRouter interactive menu (stdin injection) ===
# [[ -t 0 ]] is false in a pipe, so we set DCSWITCH_FORCE_INTERACTIVE=1
# to force the interactive branch. stdin lines are fed via printf.

test_or_menu_opus_pick2() {
  # "2\n\n\n": option 2 for Opus (z-ai/glm-4.7), Enter for Sonnet/Haiku (defaults)
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  printf '2\n\n\n' | DCSWITCH_FORCE_INTERACTIVE=1 "$BIN" openrouter 2>/dev/null || true
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "z-ai/glm-4.7"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "anthropic/claude-sonnet-4.6"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "z-ai/glm-4.5-air"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_or_menu_sonnet_pick2() {
  # "\n2\n\n": Enter for Opus (default), option 2 for Sonnet (z-ai/glm-5-turbo), Enter for Haiku
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  printf '\n2\n\n' | DCSWITCH_FORCE_INTERACTIVE=1 "$BIN" openrouter 2>/dev/null || true
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "z-ai/glm-5.1"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "z-ai/glm-5-turbo"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "z-ai/glm-4.5-air"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_or_menu_haiku_pick2() {
  # "\n\n2\n": Enter for Opus/Sonnet (defaults), option 2 for Haiku (z-ai/glm-4.7-flash)
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  printf '\n\n2\n' | DCSWITCH_FORCE_INTERACTIVE=1 "$BIN" openrouter 2>/dev/null || true
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "z-ai/glm-5.1"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "anthropic/claude-sonnet-4.6"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "z-ai/glm-4.7-flash"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_or_menu_direct_input() {
  # Full model ID typed directly (not a number) as Opus choice
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  printf 'z-ai/glm-4.6\n\n\n' | DCSWITCH_FORCE_INTERACTIVE=1 "$BIN" openrouter 2>/dev/null || true
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "z-ai/glm-4.6"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_or_menu_enter_uses_default() {
  # All Enter → all defaults applied (same as non-interactive, but via menu path)
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  printf '\n\n\n' | DCSWITCH_FORCE_INTERACTIVE=1 "$BIN" openrouter 2>/dev/null || true
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "z-ai/glm-5.1"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "anthropic/claude-sonnet-4.6"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "z-ai/glm-4.5-air"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_or_alias_deepseek_flash() {
  # deepseek-v4-flash alias must resolve to deepseek/deepseek-v4-flash
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" openrouter --opus-model deepseek-v4-flash < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "deepseek/deepseek-v4-flash"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_or_custom_model_option_set() {
  # ANTHROPIC_CUSTOM_MODEL_OPTION must be set to the opus model after openrouter switch
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" openrouter --opus-model glm-5.1 < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_CUSTOM_MODEL_OPTION == "z-ai/glm-5.1"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_or_deepseek_full_cycle() {
  # Full scenario: deepseek/deepseek-v4-flash as opus sets both
  # ANTHROPIC_DEFAULT_OPUS_MODEL and ANTHROPIC_CUSTOM_MODEL_OPTION
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" openrouter \
    --opus-model deepseek/deepseek-v4-flash \
    --sonnet-model anthropic/claude-sonnet-4.6 \
    --haiku-model glm-4.5-air \
    < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "deepseek/deepseek-v4-flash"
         and .env.ANTHROPIC_CUSTOM_MODEL_OPTION == "deepseek/deepseek-v4-flash"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "anthropic/claude-sonnet-4.6"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "z-ai/glm-4.5-air"' \
    "$HOME/.claude/settings.json" >/dev/null
}

# === z.ai: ANTHROPIC_CUSTOM_MODEL_OPTION fix (was missing; openrouter had it, zai didn't) ===

test_zai_custom_model_option_set() {
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" zai --opus-model GLM-5.1 < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_CUSTOM_MODEL_OPTION == "GLM-5.1"' \
    "$HOME/.claude/settings.json" >/dev/null
}

# === status: regression for jq operator-precedence bug in the env-dump filter ===
# `select(.key | startswith("ANTHROPIC_") or .key == "X")` used to crash with
# "Cannot index string with string" for any non-ANTHROPIC_* key (API_TIMEOUT_MS,
# CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC, CLAUDE_CODE_AUTO_COMPACT_WINDOW),
# because `|` binds looser than `or`, so `.key == "X"` ran with the boolean/string
# result of the first clause as its input, not the original {key,value} object.
# Prior tests never caught this because they only grepped the mode/model lines
# that print *before* the crash, never the trailing JSON dump itself.

test_status_env_dump_no_crash_zai() {
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" zai --key zai-test-abc123 --opus-model GLM-5.1 < /dev/null >/dev/null 2>&1
  local out rc=0
  out=$("$BIN" status 2>&1) || rc=$?
  [[ $rc -eq 0 ]] || return 1
  grep -q '"API_TIMEOUT_MS"' <<<"$out" && \
    grep -q '"CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"' <<<"$out"
}

test_status_env_dump_no_crash_minimax() {
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" set-key minimax --key mm-test-abc123 < /dev/null >/dev/null 2>&1
  "$BIN" minimax < /dev/null >/dev/null 2>&1
  local out rc=0
  out=$("$BIN" status 2>&1) || rc=$?
  [[ $rc -eq 0 ]] || return 1
  grep -q '"CLAUDE_CODE_AUTO_COMPACT_WINDOW"' <<<"$out"
}

# === MiniMax mode ===

test_minimax_set_key_saves() {
  "$BIN" set-key minimax --key mm-test-xyz789 >/dev/null
  [[ -f "$HOME/.config/dual-claude/minimax.key" ]] && \
    [[ "$(cat "$HOME/.config/dual-claude/minimax.key")" == "mm-test-xyz789" ]] && \
    [[ "$(stat -c %a "$HOME/.config/dual-claude/minimax.key")" == "600" ]]
}

test_minimax_defaults_applied() {
  # Non-interactive dcswitch minimax must default all 3 slots to MiniMax-M3[1m]
  # plus the base URL, CUSTOM_MODEL_OPTION bypass, and the 1M auto-compact window.
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" minimax --key mm-test-xyz789 < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_BASE_URL == "https://api.minimax.io/anthropic"
         and .env.ANTHROPIC_AUTH_TOKEN == "mm-test-xyz789"
         and .env.ANTHROPIC_DEFAULT_OPUS_MODEL == "MiniMax-M3[1m]"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "MiniMax-M3[1m]"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "MiniMax-M3[1m]"
         and .env.ANTHROPIC_CUSTOM_MODEL_OPTION == "MiniMax-M3[1m]"
         and .env.CLAUDE_CODE_AUTO_COMPACT_WINDOW == "1000000"
         and (.env.ANTHROPIC_API_KEY // null) == null' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_minimax_alias_resolution() {
  # minimax/m3/minimax-m3-1m/1m must all expand to the literal MiniMax-M3[1m] ID
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" minimax --opus-model m3 --sonnet-model minimax-m3-1m --haiku-model 1m \
    < /dev/null >/dev/null 2>&1
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "MiniMax-M3[1m]"
         and .env.ANTHROPIC_DEFAULT_SONNET_MODEL == "MiniMax-M3[1m]"
         and .env.ANTHROPIC_DEFAULT_HAIKU_MODEL == "MiniMax-M3[1m]"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_minimax_status() {
  local out
  out=$("$BIN" status 2>&1)
  grep -q "mode         : minimax" <<<"$out" && \
    grep -q "opus model   : MiniMax-M3\[1m\]" <<<"$out"
}

test_claude_restores_minimax() {
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" minimax --key mm-test-xyz789 < /dev/null >/dev/null 2>&1
  "$BIN" claude >/dev/null
  jq -e '(.env.ANTHROPIC_BASE_URL // null) == null
         and (.env.ANTHROPIC_AUTH_TOKEN // null) == null
         and (.env.ANTHROPIC_DEFAULT_OPUS_MODEL // null) == null
         and (.env.ANTHROPIC_CUSTOM_MODEL_OPTION // null) == null
         and (.env.CLAUDE_CODE_AUTO_COMPACT_WINDOW // null) == null
         and .env.MY_OWN_VAR == "preserve-me"' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_minimax_stash_restore_preexisting() {
  # User had ANTHROPIC_API_KEY="user-anthropic-key" in settings.json.
  # Switching to minimax must not lose it; switching back to claude restores it.
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  jq '.env = (.env // {}) | .env.ANTHROPIC_API_KEY = "user-anthropic-key"' \
    "$HOME/.claude/settings.json" > "$HOME/.claude/settings.json.tmp" \
    && mv "$HOME/.claude/settings.json.tmp" "$HOME/.claude/settings.json"

  "$BIN" minimax --key mm-test-xyz789 < /dev/null >/dev/null 2>&1
  jq -e '(.env.ANTHROPIC_API_KEY // null) == null' "$HOME/.claude/settings.json" >/dev/null || return 1

  "$BIN" claude >/dev/null
  jq -e '.env.ANTHROPIC_API_KEY == "user-anthropic-key"' "$HOME/.claude/settings.json" >/dev/null
}

test_minimax_to_zai_chain_no_leak() {
  # minimax -> zai must scrub CLAUDE_CODE_AUTO_COMPACT_WINDOW so it doesn't
  # leak into zai mode or get "restored" on a later claude.
  "$BIN" claude < /dev/null >/dev/null 2>&1 || true
  "$BIN" minimax --key mm-test-xyz789 < /dev/null >/dev/null 2>&1
  "$BIN" zai --key zai-test-abc123 --opus-model GLM-5.1 < /dev/null >/dev/null 2>&1
  jq -e '(.env.CLAUDE_CODE_AUTO_COMPACT_WINDOW // null) == null' \
    "$HOME/.claude/settings.json" >/dev/null || return 1

  "$BIN" claude >/dev/null
  jq -e '(.env.CLAUDE_CODE_AUTO_COMPACT_WINDOW // null) == null
         and .env.MY_OWN_VAR == "preserve-me"' \
    "$HOME/.claude/settings.json" >/dev/null
}

# === Run ===

main() {
  setup_sandbox
  trap teardown_sandbox EXIT

  run_test "status_initial"                    test_status_initial
  run_test "set_key_saves"                     test_set_key_saves
  run_test "set_key_persists"                  test_set_key_persists
  run_test "openrouter_with_alias_gpt"         test_openrouter_with_alias_gpt
  run_test "existing_keys_preserved_on_switch" test_existing_keys_preserved_on_switch
  run_test "status_shows_openrouter"           test_status_shows_openrouter
  run_test "switch_models_no_double_stash"     test_switch_models_does_not_double_stash
  run_test "glm_alias"                         test_glm_alias
  run_test "full_id_passthrough"               test_full_id_passthrough
  run_test "unknown_model_errors"              test_unknown_model_errors
  run_test "claude_restore"                    test_claude_restore
  run_test "credentials_untouched"             test_credentials_untouched
  run_test "idempotent_claude"                 test_idempotent_claude
  run_test "non_interactive_no_key_errors"     test_non_interactive_no_key_errors
  run_test "stash_restore_preexisting"         test_stash_restore_preexisting_anthropic_var
  run_test "settings_valid_json"               test_settings_remains_valid_json

  # New: z.ai mode + per-slot mapping + new defaults
  run_test "zai_set_key_saves"                 test_zai_set_key_saves
  run_test "zai_defaults_applied"              test_zai_defaults_applied
  run_test "zai_explicit_overrides_default"    test_zai_explicit_overrides_default
  run_test "zai_explicit_opus_only"            test_zai_explicit_opus_only
  run_test "zai_status"                        test_zai_status
  run_test "openrouter_slot_split"             test_openrouter_slot_split
  run_test "openrouter_defaults_when_no_flags" test_openrouter_defaults_when_no_flags
  run_test "legacy_model_flag_still_works"     test_legacy_model_flag_still_works
  run_test "claude_restores_zai"               test_claude_restores_zai
  run_test "external_mode_chain_no_leak"       test_external_mode_chain_no_leak

  # Critical-review additions: login info preservation across modes
  run_test "credentials_untouched_zai"            test_credentials_untouched_zai
  run_test "zai_stash_restore_preexisting_key"    test_zai_stash_restore_preexisting_api_key
  run_test "preexisting_auth_token_restored_or"   test_preexisting_auth_token_restored_or
  run_test "preexisting_auth_token_restored_zai"  test_preexisting_auth_token_restored_zai
  run_test "zai_model_change_no_double_stash"     test_zai_model_change_no_double_stash
  run_test "full_cycle_credentials_invariant"     test_full_cycle_credentials_invariant

  # OpenRouter: new GLM aliases + interactive menu
  run_test "or_alias_glm47"                    test_or_alias_glm47
  run_test "or_alias_glm5turbo"                test_or_alias_glm5turbo
  run_test "or_alias_glm47flash"               test_or_alias_glm47flash
  run_test "or_menu_opus_pick2"                test_or_menu_opus_pick2
  run_test "or_menu_sonnet_pick2"              test_or_menu_sonnet_pick2
  run_test "or_menu_haiku_pick2"               test_or_menu_haiku_pick2
  run_test "or_menu_direct_input"              test_or_menu_direct_input
  run_test "or_menu_enter_uses_default"        test_or_menu_enter_uses_default

  # DeepSeek: alias resolution + ANTHROPIC_CUSTOM_MODEL_OPTION
  run_test "or_alias_deepseek_flash"           test_or_alias_deepseek_flash
  run_test "or_custom_model_option_set"        test_or_custom_model_option_set
  run_test "or_deepseek_full_cycle"            test_or_deepseek_full_cycle

  # z.ai: ANTHROPIC_CUSTOM_MODEL_OPTION fix
  run_test "zai_custom_model_option_set"       test_zai_custom_model_option_set

  # status: jq operator-precedence crash regression
  run_test "status_env_dump_no_crash_zai"      test_status_env_dump_no_crash_zai
  run_test "status_env_dump_no_crash_minimax"  test_status_env_dump_no_crash_minimax

  # MiniMax mode
  run_test "minimax_set_key_saves"             test_minimax_set_key_saves
  run_test "minimax_defaults_applied"          test_minimax_defaults_applied
  run_test "minimax_alias_resolution"          test_minimax_alias_resolution
  run_test "minimax_status"                    test_minimax_status
  run_test "claude_restores_minimax"           test_claude_restores_minimax
  run_test "minimax_stash_restore_preexisting" test_minimax_stash_restore_preexisting
  run_test "minimax_to_zai_chain_no_leak"      test_minimax_to_zai_chain_no_leak

  echo
  echo "Total: $((PASS+FAIL))   Pass: $PASS   Fail: $FAIL"
  [[ $FAIL -eq 0 ]]
}

main "$@"
