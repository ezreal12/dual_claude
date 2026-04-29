# z.ai 모드 추가 + Windows 포팅 — Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** `dcswitch`에 z.ai 모드를 추가하고, OpenRouter 모드를 슬롯별 매핑(Opus/Sonnet/Haiku)으로 확장하며, Windows에서도 동일 UX(`dcswitch zai`)로 동작하도록 PowerShell 포팅을 수행한다.

**Architecture:** 단일 bash 스크립트(`bin/dcswitch`)에 `zai` 모드를 추가하고, 매핑 키를 슬롯별 분리한다. z.ai 기본은 **서버 위임**(ANTHROPIC_DEFAULT_*_MODEL 미설정), OpenRouter 기본은 **슬롯별 분리 기본값**. Windows는 동일한 명령어 표면을 갖는 PowerShell 스크립트(`bin/dcswitch.ps1`) + cmd 래퍼(`bin/dcswitch.cmd`)로 포팅하며 상태 파일은 `~/.config/dual-claude/`로 통일.

**Tech Stack:** bash + jq (Linux/macOS), PowerShell 5+ / 7+ (Windows). 추가 의존성 없음.

---

## 디자인 정리 (승인 완료)

### 모드 ↔ env 매핑

| env 키 | claude | openrouter | zai |
|---|---|---|---|
| `ANTHROPIC_BASE_URL` | (제거) | `https://openrouter.ai/api` | `https://api.z.ai/api/anthropic` |
| `ANTHROPIC_AUTH_TOKEN` | (제거) | `<openrouter.key>` | `<zai.key>` |
| `ANTHROPIC_API_KEY` | (제거) | `""` | (미설정) |
| `ANTHROPIC_DEFAULT_OPUS_MODEL` | (제거) | `z-ai/glm-5.1` 또는 사용자 명시 | (미설정) 또는 사용자 명시 |
| `ANTHROPIC_DEFAULT_SONNET_MODEL` | (제거) | `anthropic/claude-sonnet-4.6` 또는 사용자 명시 | (미설정) 또는 사용자 명시 |
| `ANTHROPIC_DEFAULT_HAIKU_MODEL` | (제거) | `z-ai/glm-4.5-air` 또는 사용자 명시 | (미설정) 또는 사용자 명시 |
| `API_TIMEOUT_MS` | (제거) | (미설정) | `3000000` |
| `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` | (제거) | (미설정) | `1` |

**관리 키(MANAGED_KEYS) 확장:** 위 9개 + 기존 `ANTHROPIC_CUSTOM_MODEL_OPTION`(레거시 호환).

### state.json 스키마 (확장)

```json
{
  "mode": "claude|openrouter|zai",
  "opus_model":   null | "<id>",
  "sonnet_model": null | "<id>",
  "haiku_model":  null | "<id>",
  "switched_at": "ISO8601",
  "stashed_env": { "<key>": <prev value or null>, ... }
}
```

기존 `model_alias` / `model_id` 필드는 `--model`(레거시) 사용 시에만 채우고 status에 표시.

### resolve_model (alias → 풀 ID)

| alias | OpenRouter ID |
|---|---|
| `gemini-3.1-pro`, `gemini` | `google/gemini-3.1-pro-preview` |
| `gpt-5.4`, `gpt`, `gpt5`, `gpt5.4` | `openai/gpt-5.4` |
| `glm-5.1`, `glm`, `glm5`, `glm5.1` | `z-ai/glm-5.1` |
| `glm-4.5-air`, `glm-air` | `z-ai/glm-4.5-air` |
| `glm-4.6` | `z-ai/glm-4.6` |
| `sonnet`, `sonnet-4.6` | `anthropic/claude-sonnet-4.6` |
| `opus`, `opus-4.7` | `anthropic/claude-opus-4.7` |
| `haiku`, `haiku-4.5` | `anthropic/claude-haiku-4.5` |
| `*/*` (full ID) | passthrough |

**z.ai 모드는 alias 없음** — GLM 모델 ID(`GLM-5.1`, `GLM-5-Turbo`, `GLM-4.7`, `GLM-4.5-Air`, `GLM-4.6`)를 그대로 사용. 빈값 = 미설정 = 서버 위임.

### CLI 표면

```
dcswitch claude
dcswitch openrouter [--opus-model M] [--sonnet-model M] [--haiku-model M] [--key K]
dcswitch zai        [--opus-model M] [--sonnet-model M] [--haiku-model M] [--key K]
dcswitch openrouter --model M    # 레거시: 3슬롯 동일 매핑 (deprecation warning)
dcswitch status
dcswitch set-key [openrouter|zai] [--key K]   # mode 생략 시 openrouter (호환)
dcswitch list-models [openrouter|zai]         # mode 생략 시 openrouter (호환)
```

### 대화형 입력 UX

```
$ dcswitch zai
Enter Z.AI API key: ********
Opus   model [server-side routing]: GLM-5.1
Sonnet model [server-side routing]: ↵      ← Enter only
Haiku  model [server-side routing]: ↵
Switched to: z.ai
  Opus   = GLM-5.1
  Sonnet = (server-side routing)
  Haiku  = (server-side routing)
```

OpenRouter는 default가 다름:
```
Opus   model [z-ai/glm-5.1]:               ↵
Sonnet model [anthropic/claude-sonnet-4.6]: ↵
Haiku  model [z-ai/glm-4.5-air]:           ↵
```

### Windows 경로

| Linux/macOS | Windows |
|---|---|
| `~/.config/dual-claude/state.json` | `%USERPROFILE%\.config\dual-claude\state.json` |
| `~/.config/dual-claude/openrouter.key` | 동일 |
| `~/.config/dual-claude/zai.key` | 동일 |
| `~/.claude/settings.json` | `%USERPROFILE%\.claude\settings.json` |

PowerShell에서 `$env:USERPROFILE` 사용해 Linux와 동일 디렉토리 트리.

---

## Phase 1 — bash dcswitch 확장

### Task 1: 테스트 RED — z.ai 모드 (서버 위임 default)

**Files:**
- Modify: `tests/test_dcswitch.sh` (테스트 추가)

**Step 1.1: 테스트 케이스 추가** — 다음 함수를 `# === Test cases ===` 섹션 끝(`test_settings_remains_valid_json` 다음)에 추가:

```bash
test_zai_set_key_saves() {
  "$BIN" set-key zai --key zai-test-abc123 >/dev/null
  [[ -f "$HOME/.config/dual-claude/zai.key" ]] && \
    [[ "$(cat "$HOME/.config/dual-claude/zai.key")" == "zai-test-abc123" ]] && \
    [[ "$(stat -c %a "$HOME/.config/dual-claude/zai.key")" == "600" ]]
}

test_zai_default_server_side() {
  "$BIN" zai --key zai-test-abc123 < /dev/null >/dev/null 2>&1 || true
  # Non-interactive with no model flags = server-side routing (no DEFAULT_*_MODEL set)
  jq -e '.env.ANTHROPIC_BASE_URL == "https://api.z.ai/api/anthropic"
         and .env.ANTHROPIC_AUTH_TOKEN == "zai-test-abc123"
         and .env.API_TIMEOUT_MS == "3000000"
         and .env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC == "1"
         and (.env.ANTHROPIC_DEFAULT_OPUS_MODEL // null) == null
         and (.env.ANTHROPIC_DEFAULT_SONNET_MODEL // null) == null
         and (.env.ANTHROPIC_DEFAULT_HAIKU_MODEL // null) == null' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_zai_explicit_opus_only() {
  "$BIN" zai --opus-model GLM-5.1 < /dev/null >/dev/null 2>&1 || true
  jq -e '.env.ANTHROPIC_DEFAULT_OPUS_MODEL == "GLM-5.1"
         and (.env.ANTHROPIC_DEFAULT_SONNET_MODEL // null) == null
         and (.env.ANTHROPIC_DEFAULT_HAIKU_MODEL // null) == null' \
    "$HOME/.claude/settings.json" >/dev/null
}

test_zai_status() {
  local out
  out=$("$BIN" status 2>&1)
  grep -q "mode         : zai" <<<"$out" && \
    grep -q "opus model   : GLM-5.1" <<<"$out" && \
    grep -q "sonnet model : (server-side routing)" <<<"$out"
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
  "$BIN" openrouter < /dev/null >/dev/null 2>&1 || true
  # Non-interactive with no flags = use built-in defaults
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
  "$BIN" zai --key zai-test-abc123 --opus-model GLM-5.1 < /dev/null >/dev/null 2>&1
  "$BIN" claude >/dev/null
  jq -e '(.env.ANTHROPIC_BASE_URL // null) == null
         and (.env.API_TIMEOUT_MS // null) == null
         and (.env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC // null) == null
         and .env.MY_OWN_VAR == "preserve-me"' \
    "$HOME/.claude/settings.json" >/dev/null
}
```

**Step 1.2: `main()`의 `run_test` 호출 목록에 새 테스트 등록** (기존 호출 다음에):

```bash
  run_test "zai_set_key_saves"                 test_zai_set_key_saves
  run_test "zai_default_server_side"           test_zai_default_server_side
  run_test "zai_explicit_opus_only"            test_zai_explicit_opus_only
  run_test "zai_status"                        test_zai_status
  run_test "openrouter_slot_split"             test_openrouter_slot_split
  run_test "openrouter_defaults_when_no_flags" test_openrouter_defaults_when_no_flags
  run_test "legacy_model_flag_still_works"     test_legacy_model_flag_still_works
  run_test "claude_restores_zai"               test_claude_restores_zai
```

**Step 1.3: 테스트 실행 → 새 테스트 FAIL 확인**

```bash
tests/test_dcswitch.sh
```
Expected: 기존 16 PASS, 새 8 FAIL (z.ai 미구현, 슬롯별 분리 미구현, default flag 동작 미구현).

**Step 1.4: 커밋**

```bash
git add tests/test_dcswitch.sh
git commit -m "test: add z.ai mode and per-slot mapping tests (RED)"
```

---

### Task 2: bin/dcswitch GREEN — z.ai 모드 + 슬롯별 매핑 + 새 default

**Files:**
- Modify: `bin/dcswitch` (대규모 수정)

**Step 2.1: 상수/변수 추가** — 파일 상단 변수 블록에 추가:

```bash
DC_OR_KEYFILE="${DC_DIR}/openrouter.key"
DC_ZAI_KEYFILE="${DC_DIR}/zai.key"

ZAI_BASE_URL="https://api.z.ai/api/anthropic"
ZAI_API_TIMEOUT_MS="3000000"
OR_BASE_URL="https://openrouter.ai/api"

# Default per-slot models for openrouter mode (when user didn't specify)
OR_DEFAULT_OPUS="z-ai/glm-5.1"
OR_DEFAULT_SONNET="anthropic/claude-sonnet-4.6"
OR_DEFAULT_HAIKU="z-ai/glm-4.5-air"
```

**Step 2.2: MANAGED_KEYS 확장**:

```bash
MANAGED_KEYS=(
  ANTHROPIC_BASE_URL
  ANTHROPIC_AUTH_TOKEN
  ANTHROPIC_API_KEY
  ANTHROPIC_DEFAULT_OPUS_MODEL
  ANTHROPIC_DEFAULT_SONNET_MODEL
  ANTHROPIC_DEFAULT_HAIKU_MODEL
  ANTHROPIC_CUSTOM_MODEL_OPTION
  API_TIMEOUT_MS
  CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC
)
```

**Step 2.3: `DC_KEYFILE` 변수 제거하고 `DC_OR_KEYFILE` 사용으로 치환** (기존 호출처 모두 업데이트).

**Step 2.4: `resolve_model` 확장**:

```bash
resolve_model() {
  case "$1" in
    gemini-3.1-pro|gemini)         echo "google/gemini-3.1-pro-preview" ;;
    gpt-5.4|gpt|gpt5|gpt5.4)       echo "openai/gpt-5.4" ;;
    glm-5.1|glm|glm5|glm5.1)       echo "z-ai/glm-5.1" ;;
    glm-4.5-air|glm-air)           echo "z-ai/glm-4.5-air" ;;
    glm-4.6)                       echo "z-ai/glm-4.6" ;;
    sonnet|sonnet-4.6)             echo "anthropic/claude-sonnet-4.6" ;;
    opus|opus-4.7)                 echo "anthropic/claude-opus-4.7" ;;
    haiku|haiku-4.5)               echo "anthropic/claude-haiku-4.5" ;;
    */*)                           echo "$1" ;;
    *)                             return 1 ;;
  esac
}
```

**Step 2.5: state.json 스키마 마이그레이션** — `ensure_dirs`에서 초기 state.json 구조 변경:

```bash
ensure_dirs() {
  mkdir -p "$DC_DIR"
  chmod 700 "$DC_DIR"
  if [[ ! -f "$DC_STATE" ]]; then
    cat > "$DC_STATE" <<'EOF'
{"mode":"claude","opus_model":null,"sonnet_model":null,"haiku_model":null,"switched_at":null,"stashed_env":{},"model_alias":null,"model_id":null}
EOF
  fi
  if [[ ! -f "$CC_SETTINGS" ]]; then
    mkdir -p "$(dirname "$CC_SETTINGS")"
    echo '{}' > "$CC_SETTINGS"
  fi
}
```

**Step 2.6: 슬롯별 매핑 적용 함수 추가**:

```bash
apply_openrouter_env() {
  local key="$1" opus="$2" sonnet="$3" haiku="$4"
  jq --arg key "$key" --arg opus "$opus" --arg sonnet "$sonnet" --arg haiku "$haiku" '
    .env = (.env // {}) |
    .env.ANTHROPIC_BASE_URL = "https://openrouter.ai/api" |
    .env.ANTHROPIC_AUTH_TOKEN = $key |
    .env.ANTHROPIC_API_KEY = "" |
    .env.ANTHROPIC_DEFAULT_OPUS_MODEL = $opus |
    .env.ANTHROPIC_DEFAULT_SONNET_MODEL = $sonnet |
    .env.ANTHROPIC_DEFAULT_HAIKU_MODEL = $haiku
  ' "$CC_SETTINGS" > "$CC_SETTINGS.tmp" && mv "$CC_SETTINGS.tmp" "$CC_SETTINGS"
}

apply_zai_env() {
  local key="$1" opus="$2" sonnet="$3" haiku="$4"
  # Build base env first (always set)
  jq --arg key "$key" --arg url "$ZAI_BASE_URL" --arg timeout "$ZAI_API_TIMEOUT_MS" '
    .env = (.env // {}) |
    .env.ANTHROPIC_BASE_URL = $url |
    .env.ANTHROPIC_AUTH_TOKEN = $key |
    .env.API_TIMEOUT_MS = $timeout |
    .env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = "1"
  ' "$CC_SETTINGS" > "$CC_SETTINGS.tmp" && mv "$CC_SETTINGS.tmp" "$CC_SETTINGS"

  # Per-slot: only set if user provided value (server-side routing otherwise)
  for slot_pair in "ANTHROPIC_DEFAULT_OPUS_MODEL:$opus" \
                   "ANTHROPIC_DEFAULT_SONNET_MODEL:$sonnet" \
                   "ANTHROPIC_DEFAULT_HAIKU_MODEL:$haiku"; do
    local k="${slot_pair%%:*}"
    local v="${slot_pair#*:}"
    if [[ -n "$v" ]]; then
      jq --arg k "$k" --arg v "$v" '.env[$k] = $v' "$CC_SETTINGS" > "$CC_SETTINGS.tmp" && mv "$CC_SETTINGS.tmp" "$CC_SETTINGS"
    else
      # Ensure key is absent (in case it was previously set)
      jq --arg k "$k" 'del(.env[$k])' "$CC_SETTINGS" > "$CC_SETTINGS.tmp" && mv "$CC_SETTINGS.tmp" "$CC_SETTINGS"
    fi
  done
}
```

**Step 2.7: 슬롯별 입력 헬퍼**:

```bash
# Read slot model with default. $1=slot label (Opus/Sonnet/Haiku), $2=default display, $3=default value
prompt_slot() {
  local label="$1" default_display="$2" default_value="$3"
  printf "%-6s model [%s]: " "$label" "$default_display" >&2
  local val
  read -r val
  if [[ -z "$val" ]]; then
    printf '%s' "$default_value"
  else
    printf '%s' "$val"
  fi
}
```

**Step 2.8: `cmd_openrouter` 재작성**:

```bash
cmd_openrouter() {
  local opus="" sonnet="" haiku="" key="" legacy_model=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --opus-model)   opus="$2";   shift 2 ;;
      --sonnet-model) sonnet="$2"; shift 2 ;;
      --haiku-model)  haiku="$2";  shift 2 ;;
      --model)        legacy_model="$2"; shift 2 ;;
      --key)          key="$2";    shift 2 ;;
      -h|--help)      usage; return 0 ;;
      *) echo "ERROR: unknown arg $1" >&2; return 2 ;;
    esac
  done

  ensure_dirs

  if [[ -n "$key" ]]; then
    save_or_key "$key"
    echo "Saved OpenRouter API key to $DC_OR_KEYFILE"
  fi

  local saved_key
  if ! saved_key=$(read_or_key); then
    if [[ ! -t 0 ]]; then
      echo "ERROR: no OpenRouter key saved. Pass --key once or run 'dcswitch set-key openrouter'." >&2
      return 3
    fi
    printf "Enter OpenRouter API key (sk-or-...): " >&2
    read -rs saved_key; echo >&2
    save_or_key "$saved_key"
  fi

  # Legacy --model: apply to all 3 slots (deprecation warning)
  if [[ -n "$legacy_model" ]]; then
    echo "WARNING: --model is deprecated; use --opus-model/--sonnet-model/--haiku-model" >&2
    local resolved
    if ! resolved=$(resolve_model "$legacy_model"); then
      echo "ERROR: unknown model alias '$legacy_model'. Use 'list-models openrouter'." >&2
      return 5
    fi
    opus="$resolved"; sonnet="$resolved"; haiku="$resolved"
  fi

  # Interactive prompt for unspecified slots
  if [[ -t 0 ]] && [[ -z "$opus" || -z "$sonnet" || -z "$haiku" ]]; then
    [[ -z "$opus"   ]] && opus=$(prompt_slot   "Opus"   "$OR_DEFAULT_OPUS"   "$OR_DEFAULT_OPUS")
    [[ -z "$sonnet" ]] && sonnet=$(prompt_slot "Sonnet" "$OR_DEFAULT_SONNET" "$OR_DEFAULT_SONNET")
    [[ -z "$haiku"  ]] && haiku=$(prompt_slot  "Haiku"  "$OR_DEFAULT_HAIKU"  "$OR_DEFAULT_HAIKU")
  fi

  # Non-interactive fallback: use defaults for unspecified slots
  : "${opus:=$OR_DEFAULT_OPUS}"
  : "${sonnet:=$OR_DEFAULT_SONNET}"
  : "${haiku:=$OR_DEFAULT_HAIKU}"

  # Resolve aliases (each slot independently)
  for var in opus sonnet haiku; do
    local val="${!var}"
    local resolved
    if resolved=$(resolve_model "$val" 2>/dev/null); then
      printf -v "$var" '%s' "$resolved"
    else
      echo "ERROR: unknown alias '$val' in $var slot. Use 'list-models openrouter' or pass full ID (vendor/model)." >&2
      return 5
    fi
  done

  # Stash (only if entering openrouter from a different mode)
  local current_mode
  current_mode=$(jq -r '.mode' "$DC_STATE")
  if [[ "$current_mode" != "openrouter" ]]; then
    stash_managed_env
  fi

  apply_openrouter_env "$saved_key" "$opus" "$sonnet" "$haiku"

  jq --arg o "$opus" --arg s "$sonnet" --arg h "$haiku" --arg ts "$(date -Iseconds)" '
    .mode = "openrouter" |
    .opus_model = $o | .sonnet_model = $s | .haiku_model = $h |
    .switched_at = $ts
  ' "$DC_STATE" > "$DC_STATE.tmp" && mv "$DC_STATE.tmp" "$DC_STATE"

  cat <<EOF
Switched to: OpenRouter
  Opus   = $opus
  Sonnet = $sonnet
  Haiku  = $haiku
  base url    : $OR_BASE_URL
  settings    : $CC_SETTINGS

Restart Claude Code (start a new session) for env vars to apply.
EOF
}
```

**Step 2.9: `cmd_zai` 신규 작성** (cmd_openrouter와 비슷하지만 빈값=서버위임):

```bash
cmd_zai() {
  local opus="" sonnet="" haiku="" key=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --opus-model)   opus="$2";   shift 2 ;;
      --sonnet-model) sonnet="$2"; shift 2 ;;
      --haiku-model)  haiku="$2";  shift 2 ;;
      --key)          key="$2";    shift 2 ;;
      -h|--help)      usage; return 0 ;;
      *) echo "ERROR: unknown arg $1" >&2; return 2 ;;
    esac
  done

  ensure_dirs

  if [[ -n "$key" ]]; then
    save_zai_key "$key"
    echo "Saved Z.AI API key to $DC_ZAI_KEYFILE"
  fi

  local saved_key
  if ! saved_key=$(read_zai_key); then
    if [[ ! -t 0 ]]; then
      echo "ERROR: no Z.AI key saved. Pass --key once or run 'dcswitch set-key zai'." >&2
      return 3
    fi
    printf "Enter Z.AI API key: " >&2
    read -rs saved_key; echo >&2
    save_zai_key "$saved_key"
  fi

  # Interactive prompt: empty = server-side routing
  if [[ -t 0 ]] && [[ -z "$opus" && -z "$sonnet" && -z "$haiku" ]]; then
    opus=$(prompt_slot   "Opus"   "server-side routing" "")
    sonnet=$(prompt_slot "Sonnet" "server-side routing" "")
    haiku=$(prompt_slot  "Haiku"  "server-side routing" "")
  fi

  # Stash if entering from a different mode
  local current_mode
  current_mode=$(jq -r '.mode' "$DC_STATE")
  if [[ "$current_mode" != "zai" ]]; then
    stash_managed_env
  fi

  apply_zai_env "$saved_key" "$opus" "$sonnet" "$haiku"

  jq --arg o "$opus" --arg s "$sonnet" --arg h "$haiku" --arg ts "$(date -Iseconds)" '
    .mode = "zai" |
    .opus_model   = (if $o == "" then null else $o end) |
    .sonnet_model = (if $s == "" then null else $s end) |
    .haiku_model  = (if $h == "" then null else $h end) |
    .switched_at = $ts
  ' "$DC_STATE" > "$DC_STATE.tmp" && mv "$DC_STATE.tmp" "$DC_STATE"

  local fmt() { [[ -z "$1" ]] && echo "(server-side routing)" || echo "$1"; }
  cat <<EOF
Switched to: z.ai
  Opus   = $(fmt "$opus")
  Sonnet = $(fmt "$sonnet")
  Haiku  = $(fmt "$haiku")
  base url    : $ZAI_BASE_URL
  settings    : $CC_SETTINGS

Restart Claude Code (start a new session) for env vars to apply.
EOF
}
```

**Step 2.10: `cmd_status` 업데이트**:

```bash
cmd_status() {
  ensure_dirs
  local mode opus sonnet haiku switched_at or_key zai_key
  mode=$(jq -r '.mode' "$DC_STATE")
  opus=$(jq -r '.opus_model // ""' "$DC_STATE")
  sonnet=$(jq -r '.sonnet_model // ""' "$DC_STATE")
  haiku=$(jq -r '.haiku_model // ""' "$DC_STATE")
  switched_at=$(jq -r '.switched_at // "-"' "$DC_STATE")
  or_key=$( [[ -f "$DC_OR_KEYFILE" ]] && echo "yes" || echo "no" )
  zai_key=$( [[ -f "$DC_ZAI_KEYFILE" ]] && echo "yes" || echo "no" )

  local fmt() { [[ -z "$1" ]] && echo "(server-side routing)" || echo "$1"; }
  cat <<EOF
mode         : $mode
opus model   : $(fmt "$opus")
sonnet model : $(fmt "$sonnet")
haiku model  : $(fmt "$haiku")
switched_at  : $switched_at
or  key      : $or_key  ($DC_OR_KEYFILE)
zai key      : $zai_key  ($DC_ZAI_KEYFILE)
settings     : $CC_SETTINGS
EOF

  if [[ "$mode" == "openrouter" || "$mode" == "zai" ]]; then
    echo "current env in settings.json:"
    jq '.env | with_entries(select(.key | startswith("ANTHROPIC_") or .key == "API_TIMEOUT_MS" or .key == "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"))' "$CC_SETTINGS" 2>/dev/null \
      | sed -e 's/"sk-or-[^"]*"/"sk-or-***REDACTED***"/' \
            -e 's/"\(ANTHROPIC_AUTH_TOKEN\)": "[^"]*"/"\1": "***REDACTED***"/'
  fi
}
```

**Step 2.11: `cmd_set_key` 모드 인자 추가**:

```bash
cmd_set_key() {
  local target="openrouter" key=""
  if [[ $# -gt 0 && "$1" != --* ]]; then
    target="$1"; shift
  fi
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --key) key="$2"; shift 2 ;;
      *) echo "ERROR: unknown arg $1" >&2; return 2 ;;
    esac
  done
  ensure_dirs
  case "$target" in
    openrouter)
      [[ -z "$key" ]] && { [[ -t 0 ]] || { echo "ERROR: --key required" >&2; return 3; }
        printf "Enter OpenRouter API key (sk-or-...): " >&2; read -rs key; echo >&2; }
      save_or_key "$key"
      echo "Saved OpenRouter API key to $DC_OR_KEYFILE"
      ;;
    zai)
      [[ -z "$key" ]] && { [[ -t 0 ]] || { echo "ERROR: --key required" >&2; return 3; }
        printf "Enter Z.AI API key: " >&2; read -rs key; echo >&2; }
      save_zai_key "$key"
      echo "Saved Z.AI API key to $DC_ZAI_KEYFILE"
      ;;
    *) echo "ERROR: unknown target '$target' (use openrouter|zai)" >&2; return 2 ;;
  esac
}
```

**Step 2.12: `save_or_key` / `read_or_key` / `save_zai_key` / `read_zai_key` 분리** — 기존 `save_key`/`read_key`는 OpenRouter용으로 rename, z.ai 버전 추가. z.ai 키는 형식 검증 없음.

**Step 2.13: `cmd_list_models` 모드 인자 추가**:

```bash
cmd_list_models() {
  local target="${1:-openrouter}"
  case "$target" in
    openrouter)
      cat <<EOF
OpenRouter aliases:
  gemini-3.1-pro    google/gemini-3.1-pro-preview
  gpt-5.4           openai/gpt-5.4
  glm-5.1           z-ai/glm-5.1
  glm-4.5-air       z-ai/glm-4.5-air
  glm-4.6           z-ai/glm-4.6
  sonnet-4.6        anthropic/claude-sonnet-4.6
  opus-4.7          anthropic/claude-opus-4.7
  haiku-4.5         anthropic/claude-haiku-4.5

Or pass any full OpenRouter ID (vendor/model).
Defaults (when no --*-model given):
  Opus   = $OR_DEFAULT_OPUS
  Sonnet = $OR_DEFAULT_SONNET
  Haiku  = $OR_DEFAULT_HAIKU
EOF
      ;;
    zai)
      cat <<EOF
Z.AI models (use ID directly; no aliases):
  GLM-5.1           latest flagship (recommended for Opus/Sonnet)
  GLM-5-Turbo       fast & cheap (recommended for Haiku)
  GLM-4.7           previous flagship
  GLM-4.5-Air       lightweight
  GLM-4.6           mid-tier

Default behavior: empty value -> server-side routing (z.ai picks model).
EOF
      ;;
    *) echo "ERROR: unknown target '$target'" >&2; return 2 ;;
  esac
}
```

**Step 2.14: `main()` 디스패처에 `zai` 추가**:

```bash
case "$cmd" in
  openrouter)   cmd_openrouter "$@" ;;
  zai)          cmd_zai "$@" ;;
  claude)       cmd_claude "$@" ;;
  status)       cmd_status "$@" ;;
  set-key)      cmd_set_key "$@" ;;
  list-models)  cmd_list_models "$@" ;;
  help|-h|--help) usage ;;
  *) echo "ERROR: unknown command '$cmd'" >&2; usage; exit 1 ;;
esac
```

**Step 2.15: `usage()` 업데이트** — 새 명령/플래그 반영.

**Step 2.16: 테스트 실행 → 모두 PASS 확인**

```bash
tests/test_dcswitch.sh
```
Expected: Total 24 PASS, 0 FAIL.

**Step 2.17: 커밋**

```bash
git add bin/dcswitch
git commit -m "feat(dcswitch): add z.ai mode and per-slot model mapping (GREEN)

- New 'dcswitch zai' command with server-side routing default
  (omits ANTHROPIC_DEFAULT_*_MODEL when slot empty, matching official z.ai script)
- Per-slot --opus-model/--sonnet-model/--haiku-model on openrouter and zai
- OpenRouter defaults: Opus=z-ai/glm-5.1, Sonnet=anthropic/claude-sonnet-4.6, Haiku=z-ai/glm-4.5-air
- Z.AI sets API_TIMEOUT_MS=3000000 and CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 (per official script)
- Legacy --model flag retained with deprecation warning
- Separate API key files: openrouter.key, zai.key
- Expanded MANAGED_KEYS to stash/restore z.ai-specific env"
```

---

## Phase 2 — PowerShell 포팅

### Task 3: bin/dcswitch.ps1 — 동등 기능 PS 포팅

**Files:**
- Create: `bin/dcswitch.ps1`

**핵심 매핑** (bash → PS):
- `jq ...` → `ConvertFrom-Json` / `ConvertTo-Json -Depth 10` + 객체 조작
- `read -rs` → `Read-Host -AsSecureString` + Marshal 변환
- `chmod 600` → Windows에서는 ACL로 SYSTEM/사용자만 권한 (best-effort `icacls`)
- `[[ -t 0 ]]` → `[System.Console]::IsInputRedirected -eq $false`
- `mktemp -d` → `[System.IO.Path]::GetTempPath() + [Guid]::NewGuid()`

**Step 3.1: 골격 작성** — `param([string]$Cmd, [string[]]$Rest)` 시작, switch로 디스패치.

**Step 3.2: `Get-State` / `Save-State` 헬퍼** (JSON 객체로 로드/저장).

**Step 3.3: `Apply-OpenRouterEnv` / `Apply-ZaiEnv` / `Restore-ManagedEnv` / `Stash-ManagedEnv` 구현**.

**Step 3.4: `Resolve-Model` 함수** — bash와 동일 alias.

**Step 3.5: `Read-SlotModel` 헬퍼** — Read-Host 기반 prompt + 빈값 default.

**Step 3.6: `Invoke-Openrouter` / `Invoke-Zai` / `Invoke-Claude` / `Show-Status` / `Set-Key` / `List-Models` 구현**.

**Step 3.7: 파일 권한 best-effort** — `icacls $path /inheritance:r /grant:r "$($env:USERNAME):F"` (실패해도 경고만).

**Step 3.8: 수동 syntax 검증** — 가능한 한 정적으로 (PS가 환경에 없어 실행 불가, 사용자 측 검증 필요).

**Step 3.9: 커밋**

```bash
git add bin/dcswitch.ps1
git commit -m "feat(dcswitch): PowerShell port (Windows)"
```

### Task 4: bin/dcswitch.cmd — 래퍼

**Files:**
- Create: `bin/dcswitch.cmd`

```bat
@echo off
setlocal
set "SCRIPT_DIR=%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%dcswitch.ps1" %*
exit /b %ERRORLEVEL%
```

**Step 4.1: 커밋**

```bash
git add bin/dcswitch.cmd
git commit -m "feat(dcswitch): cmd wrapper for Windows (auto ExecutionPolicy bypass)"
```

---

## Phase 3 — 문서 / 메모리

### Task 5: README 업데이트

**Files:**
- Modify: `README.md` 전체 재작성 (z.ai 모드 섹션 추가, Windows 사용법 섹션 추가, 슬롯별 매핑 표 추가).

**Step 5.1**: README 업데이트 — 핵심 변경:
- 모드 3개 (claude/openrouter/zai) 설명
- 슬롯별 매핑(`--opus-model` 등) + 기본값 표
- z.ai 서버 위임 동작 설명 + 공식 install 스크립트와의 동등성
- Windows 설치/사용법 (PATH에 `bin/` 추가 → `dcswitch zai`로 실행)
- 레거시 `--model` 호환성 안내 + deprecation 시점 미정 명시
- 알려진 제약: 공식 z.ai 권고("자동 매핑 권장")와 우리 옵션 관계

**Step 5.2: 커밋**

```bash
git add README.md
git commit -m "docs: update README for z.ai mode, per-slot mapping, Windows port"
```

### Task 6: 메모리 / learnings 업데이트

**Files:**
- Update: `~/.claude/projects/-home-ubuntu-dual-claude/memory/dcswitch_usage.md`
- Append: `.learnings/done-tasks.md`

**Step 6.1**: 메모리 갱신 (z.ai 모드, 슬롯별 매핑, Windows 포팅 사실 추가).

**Step 6.2**: `.learnings/done-tasks.md`에 작업 이력 1줄 기록.

**Step 6.3: 커밋**

```bash
git add .learnings/done-tasks.md
git commit -m "docs: record task history"
```

---

## Phase 4 — 마무리 검증

### Task 7: 전체 검증

**Step 7.1**: `tests/test_dcswitch.sh` 전체 PASS 재확인.

**Step 7.2**: bash dcswitch 수동 시연 (sandbox에서):
```bash
bash -c '
  export HOME=$(mktemp -d)
  mkdir -p $HOME/.claude
  echo "{}" > $HOME/.claude/settings.json
  bin/dcswitch zai --key zai-fake --opus-model GLM-5.1 --sonnet-model GLM-5.1 --haiku-model GLM-5-Turbo < /dev/null
  bin/dcswitch status
  bin/dcswitch claude
  bin/dcswitch status
'
```

**Step 7.3**: PowerShell 검증은 사용자가 Windows에서 수행 — README에 검증 명령어 안내.

**Step 7.4**: `git log --oneline` 깔끔한 commit 트리 확인.

---

## Verification Checklist (verification-before-completion)

- [ ] `tests/test_dcswitch.sh` 24 PASS / 0 FAIL
- [ ] bash 수동 시연: claude → zai → openrouter → claude 순환에서 settings.json 깨끗하게 복원
- [ ] z.ai 빈 슬롯 시 `ANTHROPIC_DEFAULT_*_MODEL` 키가 settings.json에 **부재**
- [ ] z.ai 모드 시 `API_TIMEOUT_MS=3000000`, `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` 설정됨
- [ ] OpenRouter 모드에서 빈값 호출 시 default(`z-ai/glm-5.1` / `anthropic/claude-sonnet-4.6` / `z-ai/glm-4.5-air`) 적용
- [ ] 레거시 `--model` flag도 deprecation 메시지와 함께 동작
- [ ] PowerShell 스크립트 정적 검토 통과 (사용자 환경에서 실 실행 검증 필요 — 별도 안내)
- [ ] README가 모든 변경사항을 반영
- [ ] `~/.claude/.credentials.json`은 어떤 모드 전환에도 절대 건드려지지 않음 (test_credentials_untouched가 보장)
