# dual_claude 프로젝트 코드 분석

작성일: 2026-04-28

---

## 1. 프로젝트 개요

dual_claude는 Claude Code의 인증 모드를 한 명령으로 전환하는 CLI 도구 프로젝트다.
핵심 산출물은 `bin/dcswitch` 단일 Bash 스크립트이며, Claude 기본 모드(구독/API 키)와 OpenRouter 모드 사이를 안전하게 왕복 전환한다.

### 프로젝트 목표의 변천
- **최초 목표**: Claude Code 구독 크레딧을 그대로 활용하면서 일부 요청만 OpenRouter로 라우팅 (이른바 "분기 라우팅")
- **현재 목표**: 위 구조가 2026-04-04 Anthropic 서버측 강제로 인해 ToS 위반 + 기술적 불가로 판명되어, **원클릭 모드 스위칭**으로 변경됨
- `.research/` 디렉토리에 폐기된 가설에 대한 상세 조사 결과가 보관되어 있음

---

## 2. 주요 소스 코드 파일 분석

### 2.1 `bin/dcswitch` (343줄, 핵심 스크립트)

프로젝트의 유일한 실행 코드. Bash + jq로 작성되었다.

#### 상수/경로 정의 (L18-31)

```bash
DC_DIR="${HOME}/.config/dual-claude"
DC_STATE="${DC_DIR}/state.json"
DC_KEYFILE="${DC_DIR}/openrouter.key"
CC_SETTINGS="${HOME}/.claude/settings.json"

MANAGED_KEYS=(
  ANTHROPIC_BASE_URL
  ANTHROPIC_AUTH_TOKEN
  ANTHROPIC_API_KEY
  ANTHROPIC_DEFAULT_OPUS_MODEL
  ANTHROPIC_DEFAULT_SONNET_MODEL
  ANTHROPIC_DEFAULT_HAIKU_MODEL
  ANTHROPIC_CUSTOM_MODEL_OPTION
)
```

- `DC_DIR`: XDG 규약에 따른 사용자 단위 설정 디렉토리
- `MANAGED_KEYS`: dcswitch가 settings.json에서 관리(추가/제거)하는 7개 환경변수 키. 이 외의 키는 절대 건드리지 않음

#### 모델 별칭 해결 (L33-41)

`resolve_model()` 함수는 짧은 별칭을 OpenRouter 풀 ID로 변환한다:
- `gemini-3.1-pro`/`gemini` -> `google/gemini-3.1-pro-preview`
- `gpt-5.4`/`gpt`/`gpt5`/`gpt5.4` -> `openai/gpt-5.4`
- `glm-5.1`/`glm`/`glm5`/`glm5.1` -> `z-ai/glm-5.1`
- `*/*` 패턴(슬래시 포함) -> 그대로 통과 (OpenRouter 풀 ID 직접 입력)
- 그 외 -> 에러 (return 1)

#### 디렉토리/파일 초기화 (L68-78)

`ensure_dirs()`: 최초 실행 시 필요한 디렉토리와 파일을 생성한다.
- `~/.config/dual-claude/` 디렉토리 (chmod 700)
- `state.json` 초기값: `{"mode":"claude","model_alias":null,"model_id":null,"switched_at":null,"stashed_env":{}}`
- `settings.json`이 없으면 빈 `{}` 로 생성

#### API 키 관리 (L80-99)

- `read_key()`: `~/.config/dual-claude/openrouter.key` 파일에서 키 읽기
- `save_key()`: 키 저장 + chmod 600. `sk-or-` 접두사 검증(경고만, 저장은 함)

#### settings.json 읽기/쓰기 (L101-158)

핵심 로직이 집중된 영역이다.

**`get_settings_env()`** (L103-106): settings.json의 env 필드에서 특정 키의 값을 jq로 읽어 JSON 인코딩된 값으로 반환. null이면 absent.

**`stash_managed_env()`** (L109-117): MANAGED_KEYS 각각에 대해 현재 settings.json env 값을 읽어 state.json의 `stashed_env`에 저장. 이것이 "원래 설정 보존" 메커니즘의 핵심이다.

**`apply_openrouter_env()`** (L120-132): settings.json의 env 필드에 OpenRouter 설정을 주입:
- `ANTHROPIC_BASE_URL` = `https://openrouter.ai/api`
- `ANTHROPIC_AUTH_TOKEN` = 저장된 OpenRouter 키
- `ANTHROPIC_API_KEY` = `""` (빈 문자열, Anthropic API 키 충돌 방지)
- `ANTHROPIC_DEFAULT_OPUS_MODEL` / `SONNET_MODEL` / `HAIKU_MODEL` = 선택한 모델 ID
- `ANTHROPIC_CUSTOM_MODEL_OPTION` = 선택한 모델 ID
- 원자적 쓰기: `.tmp` 파일에 쓴 후 `mv`로 교체

**`restore_managed_env()`** (L135-158): OpenRouter 설정을 복원하는 3단계:
1. MANAGED_KEYS를 settings.json env에서 제거 (del 필터)
2. stash된 원래 값 중 null이 아닌 것을 재적용
3. env가 빈 객체면 env 필드 자체를 제거 (청결성 유지)

#### 대화형 모델 선택 (L160-173)

`interactive_pick_model()`: 터미널에서 1/2/3 메뉴로 모델 선택. stdin이 터미널이 아닐 경우 `--model` 플래그로만 동작.

#### 명령어 구현 (L175-342)

**`cmd_openrouter()`** (L175-240): OpenRouter 모드로 전환
1. `--model`/`--key` 인자 파싱
2. 키가 없으면 대화형으로 입력 요청 (비대화형이면 에러)
3. 모델 별칭이 없으면 대화형으로 선택 (비대화형이면 에러)
4. **중요**: 이미 openrouter 모드면 stash를 건너뜀 (이중 stash 방지)
5. `apply_openrouter_env()`로 settings.json 수정
6. state.json 갱신 (mode, model_alias, model_id, switched_at)

**`cmd_claude()`** (L242-262): 기본 모드로 복귀
1. 이미 claude 모드면 no-op
2. `restore_managed_env()`로 설정 복원
3. state.json 갱신 (mode=claude, stashed_env={})

**`cmd_status()`** (L264-287): 현재 상태 표시
- mode, model_alias, model_id, switched_at, 키 존재 여부
- openrouter 모드면 settings.json의 ANTHROPIC_* env 표시 (키는 마스킹)

**`cmd_set_key()`** (L289-318): API 키 갱신
- 키 저장 후, 현재 openrouter 모드면 settings.json에도 즉시 반영

**`cmd_list_models()`** (L320-326): 모델 별칭 목록 출력

**`main()`** (L328-342): 명령어 라우팅

### 2.2 `tests/test_dcswitch.sh` (207줄)

샌드박스 환경에서 16개 테스트 케이스를 실행하는 Bash 테스트 스크립트.

#### 테스트 인프라
- `setup_sandbox()`: 임시 HOME 생성, 사전 settings.json(다른 키 포함) + credentials.json 세팅
- `teardown_sandbox()`: 임시 디렉토리 제거
- `run_test()`: PASS/FAIL 카운팅 래퍼

#### 16개 테스트 케이스

| # | 테스트명 | 검증 내용 |
|---|---------|----------|
| 1 | status_initial | 초기 상태: claude 모드, 키 없음 |
| 2 | set_key_saves | 키 파일 생성, 내용, chmod 600 |
| 3 | set_key_persists | 상태에서 키 존재 확인 |
| 4 | openrouter_with_alias_gpt | gpt-5.4 별칭 -> settings.json 7개 키 올바르게 설정 |
| 5 | existing_keys_preserved_on_switch | 사용자 기존 설정(skipDangerousModePermissionPrompt, theme 등) 보존 |
| 6 | status_shows_openrouter | 상태 출력에 모드/모델 정보 표시, 키 마스킹 |
| 7 | switch_models_no_double_stash | 모델 재전환 시 stash 덮어쓰지 않음 |
| 8 | glm_alias | glm-5.1 별칭 동작 |
| 9 | full_id_passthrough | 풀 ID 직접 입력 동작 |
| 10 | unknown_model_errors | 알 수 없는 모델 에러 |
| 11 | claude_restore | claude 모드 복귀 시 모든 ANTHROPIC_* 키 제거 + 사용자 설정 보존 |
| 12 | credentials_untouched | credentials.json 전혀 수정 안 됨 |
| 13 | idempotent_claude | 이미 claude 모드에서 재실행 시 no-op |
| 14 | non_interactive_no_model_errors | 비대화형 모드에서 모델 미지정 시 에러 |
| 15 | stash_restore_preexisting | 기존 ANTHROPIC_API_KEY 보존 후 복원 |
| 16 | settings_valid_json | settings.json이 항상 유효한 JSON |

---

## 3. 핵심 로직과 알고리즘

### 3.1 상태 관리 (State Machine)

dcswitch는 2-상태 머신이다:

```
[claude 모드] <--restore-- [openrouter 모드]
       |                        ^
       +----stash + apply-------+
```

- 상태 저장: `~/.config/dual-claude/state.json`
- 상태 전이 시 settings.json을 원자적으로 수정 (tmp + mv 패턴)
- 이미 대상 상태면 멱등성 보장 (no-op 또는 덮어쓰기 없음)

### 3.2 Stash & Restore 메커니즘

**진입 시 (openrouter)**:
1. settings.json env에서 MANAGED_KEYS 7개의 현재 값을 읽음
2. state.json의 `stashed_env`에 저장
3. 7개 키를 OpenRouter 값으로 덮어씀

**복귀 시 (claude)**:
1. state.json의 `stashed_env`에서 원래 값을 읽음
2. settings.json env에서 7개 키를 제거
3. stash된 값 중 null이 아닌 것을 재적용
4. `stashed_env`를 `{}`로 초기화

**이중 stash 방지**: 이미 openrouter 모드에서 다른 모델로 전환 시 stash를 생략. 원래 stash(사용자의 진짜 원래 값)를 보존.

### 3.3 안전성 원칙

1. **credentials.json 절대 미접촉**: 구독 OAuth 토큰은 항상 그대로
2. **MANAGED_KEYS 외 보존**: 사용자가 settings.json에 추가한 다른 키/값은 전혀 수정하지 않음
3. **원자적 쓰기**: 모든 JSON 수정은 `.tmp` 파일 -> `mv` 패턴
4. **비대화형 에러**: stdin이 터미널이 아니면 에러 (CI/스크립트 안전)
5. **키 마스킹**: status 출력에서 `sk-or-*` 키를 `***REDACTED***`로 표시

---

## 4. 데이터 흐름

### 4.1 OpenRouter 모드 전환 흐름

```
사용자: dcswitch openrouter --model gpt-5.4
  |
  v
[인자 파싱] --model, --key
  |
  v
[키 확인] ~/.config/dual-claude/openrouter.key 존재?
  |           |
  | YES       | NO -> 대화형 입력 or 에러
  v           v
[모델 해석] "gpt-5.4" -> "openai/gpt-5.4"
  |
  v
[이중 stash 방지] 현재 mode != openrouter 인가?
  |           |
  | YES       | NO -> stash 스킵
  v
[stash_managed_env] settings.json -> state.json.stashed_env
  |
  v
[apply_openrouter_env] 7개 키를 settings.json env에 주입
  |
  v
[state.json 갱신] mode=openrouter, model_alias, model_id, switched_at
  |
  v
[출력] 전환 결과 + 재시작 안내
```

### 4.2 Claude 모드 복귀 흐름

```
사용자: dcswitch claude
  |
  v
[모드 확인] 현재 mode == openrouter 인가?
  |           |
  | YES       | NO -> "Already in claude mode" 출력 후 종료
  v
[restore_managed_env]
  1) settings.json에서 7개 키 제거
  2) stash에서 원래 값 복원 (null 제외)
  3) env가 비면 env 필드 제거
  |
  v
[state.json 갱신] mode=claude, stashed_env={}
  |
  v
[출력] 복귀 결과 + 재시작 안내
```

### 4.3 인증 우선순위와 dcswitch의 작동 원리

Claude Code 인증 우선순위 (높음 -> 낮음):
1. Cloud creds (Bedrock/Vertex)
2. `ANTHROPIC_AUTH_TOKEN` (Bearer 헤더)
3. `ANTHROPIC_API_KEY` (X-Api-Key 헤더)
4. apiKeyHelper
5. `CLAUDE_CODE_OAUTH_TOKEN`
6. 구독 OAuth (credentials.json) -- 가장 낮음

dcswitch는 이 우선순위를 이용한다:
- **OpenRouter 모드**: `ANTHROPIC_AUTH_TOKEN`(2순위)과 `ANTHROPIC_API_KEY=""`를 설정하여 OAuth(6순위)를 자동으로 무시
- **Claude 모드 복귀**: env 변수를 제거하면 OAuth가 자동으로 다시 활성화됨. credentials.json은 건드리지 않았으므로

---

## 5. 외부 의존성 및 API 호출

### 5.1 런타임 의존성

| 의존성 | 용도 | 필수 여부 |
|--------|------|-----------|
| bash | 스크립트 실행 | 필수 |
| jq | JSON 읽기/쓰기 (settings.json, state.json) | 필수 |
| coreutils (mkdir, cat, mv, chmod, date) | 파일/디렉토리 조작 | 필수 |

### 5.2 외부 API 호출

dcswitch 자체는 **어떤 네트워크 호출도 하지 않는다.** 로컬 파일 시스템만 조작한다.
실제 API 호출은 Claude Code 프로세스가 dcswitch가 설정한 환경변수를 읽어 수행한다:
- `ANTHROPIC_BASE_URL=https://openrouter.ai/api` -> Claude Code가 OpenRouter 엔드포인트로 호출
- `ANTHROPIC_AUTH_TOKEN` -> Claude Code가 Bearer 인증 헤더로 사용

### 5.3 대상 서비스 (간접)

| 서비스 | 용도 | 프로토콜 |
|--------|------|---------|
| OpenRouter API (`https://openrouter.ai/api`) | 비-Anthropic 모델 추론 | Anthropic Messages API 호환 |
| Anthropic API (`https://api.anthropic.com`) | Claude 구독/API 키 추론 (기본 모드) | Anthropic Messages API |

---

## 6. 스크립트 간의 관계와 호출 구조

### 6.1 프로젝트 내 파일 관계

```
bin/dcswitch (메인 스크립트)
  |
  +-- 읽기/쓰기 --> ~/.claude/settings.json (env 필드만)
  +-- 읽기/쓰기 --> ~/.config/dual-claude/state.json
  +-- 읽기/쓰기 --> ~/.config/dual-claude/openrouter.key
  +-- 절대 미접촉 --> ~/.claude/.credentials.json

tests/test_dcswitch.sh
  |
  +-- 실행 --> bin/dcswitch (샌드박스 HOME으로 격리)
  +-- 검증 --> 임시 settings.json, state.json, credentials.json, openrouter.key
```

### 6.2 Hook 스크립트 (`.claude/hooks/`)

dcswitch와는 독립적인 Claude Code Hook 스크립트들이다:

| 스크립트 | 훅 타입 | 동작 |
|----------|---------|------|
| `auto-format.sh` | PostToolUse (Edit/Write) | 편집된 파일의 확장자에 따라 ruff/prettier/gofmt/rustfmt 자동 실행 |
| `auto-test.sh` | Stop | 프로젝트 유형 감지 후 pytest/npm test/go test/cargo test 자동 실행 |
| `reflection-reminder.py` | Stop | 코드 변경 감지 시 /reflection 강제 실행 (block decision) |
| `precompact.sh` | PreCompact | 컨텍스트 압축 전 중요 정보 보존 요청 |

### 6.3 .claude/settings.json Hook 설정

현재 프로젝트의 settings.json은 다음 Hook 체인을 정의한다:
- **PreToolUse**: `mcp__tavily__tavily_research` 차단 (tavily_search 사용 유도)
- **PostToolUse**: Edit/Write 후 auto-format.sh 실행
- **Stop**: auto-test.sh + reflection-reminder.py 실행
- **PreCompact**: precompact.sh 실행

---

## 7. dcswitch 명령어 동작 방식 상세 분석

### 7.1 명령어 목록

| 명령어 | 기능 | 대화형 | 비대화형 |
|--------|------|--------|----------|
| `openrouter [--model M] [--key K]` | OpenRouter 모드 전환 | 모델/키 대화형 입력 가능 | --model, --key 필수 |
| `claude` | 기본 모드 복귀 | 항상 동일 | 항상 동일 |
| `status` | 현재 상태 표시 | 항상 동일 | 항상 동일 |
| `set-key [--key K]` | API 키 저장/갱신 | 대화형 입력 가능 | --key 필수 |
| `list-models` | 모델 별칭 목록 | 항상 동일 | 항상 동일 |

### 7.2 모델 선택 흐름

```
--model 인자 있?
  |       |
  | YES   | NO
  v       v
별칭 해석   stdin이 터미널?
  |            |         |
  |            | YES     | NO -> 에러 (exit 4)
  v            v
풀 ID 반환  대화형 메뉴 (1/2/3)
  |            |
  v            v
resolve_model() 성공?
  |         |
  | YES     | NO -> 에러 (exit 5)
  v
설정 적용 계속
```

### 7.3 set-key 시 현재 모드에 따른 동작

- **claude 모드에서 set-key**: 키만 저장. settings.json은 수정하지 않음
- **openrouter 모드에서 set-key**: 키 저장 + settings.json에 즉시 새 키 반영 (`apply_openrouter_env` 재실행)

### 7.4 종료 코드

| 코드 | 의미 |
|------|------|
| 0 | 성공 |
| 1 | 인자 없음 / 알 수 없는 명령어 |
| 2 | 알 수 없는 인자 |
| 3 | 키 없음 (비대화형) |
| 4 | 모델 미지정 (비대화형) |
| 5 | 알 수 없는 모델 별칭 |

### 7.5 설정 적용 타이밍

dcswitch는 settings.json만 수정할 뿐, 실행 중인 Claude Code 프로세스에는 즉시 영향을 주지 않는다.
Claude Code는 새 세션 시작 시 settings.json을 읽으므로, 모드 전환 후 **새 터미널에서 `claude`를 실행**해야 변경이 적용된다.

---

## 8. 파일 시스템 레이아웃

```
~/.config/dual-claude/          # dcswitch 상태/키 (XDG)
  openrouter.key                 # OpenRouter API 키 (chmod 600)
  state.json                     # 현재 모드 + stash된 env

~/.claude/
  settings.json                  # Claude Code 사용자 설정 (dcswitch가 env 일부 수정)
  .credentials.json              # 구독 OAuth 토큰 (dcswitch 절대 미접촉)
```

### state.json 스키마

```json
{
  "mode": "claude" | "openrouter",
  "model_alias": "gpt-5.4" | null,
  "model_id": "openai/gpt-5.4" | null,
  "switched_at": "2026-04-28T18:07:00+09:00" | null,
  "stashed_env": {
    "ANTHROPIC_BASE_URL": null,
    "ANTHROPIC_AUTH_TOKEN": null,
    "ANTHROPIC_API_KEY": "user-original-key",
    ...
  }
}
```

### settings.json env (OpenRouter 모드 시)

```json
{
  "env": {
    "MY_OWN_VAR": "preserve-me",
    "ANTHROPIC_BASE_URL": "https://openrouter.ai/api",
    "ANTHROPIC_AUTH_TOKEN": "sk-or-v1-...",
    "ANTHROPIC_API_KEY": "",
    "ANTHROPIC_DEFAULT_OPUS_MODEL": "openai/gpt-5.4",
    "ANTHROPIC_DEFAULT_SONNET_MODEL": "openai/gpt-5.4",
    "ANTHROPIC_DEFAULT_HAIKU_MODEL": "openai/gpt-5.4",
    "ANTHROPIC_CUSTOM_MODEL_OPTION": "openai/gpt-5.4"
  }
}
```

---

## 9. 제약사항 및 알려진 한계

1. **세션 내 실시간 전환 불가**: settings.json 변경은 새 Claude Code 세션부터 적용
2. **OpenRouter 모드에서 구독 크레딧 사용 불가**: 모든 청구가 OpenRouter 잔액으로 처리
3. **비-Anthropic 모델 호환성**: Tool use, Thinking 블록 등 일부 기능에 제약 있을 수 있음
4. **MCP Tool Search 비활성화**: ANTHROPIC_BASE_URL이 비-Anthropic 호스트면 MCP Tool Search 기본 비활성
5. **모델 별칭 하드코딩**: 새 모델 추가 시 스크립트 수정 필요
6. **단일 모델만 선택**: OpenRouter 모드에서 Opus/Sonnet/Haiku가 모두 같은 모델로 설정됨 (역할별 분리 불가)

---

## 10. 보조 파일 및 연구 자료

### `.research/` (5개 파일)

프로젝트 목표 변경의 근거가 된 조사 결과:

| 파일 | 내용 |
|------|------|
| `00-SYNTHESIS.md` | 종합 결론: "구독+OpenRouter 동시 라우팅" 불가 판정 |
| `01-y-router.md` | y-router 실제 동작 분석 (archived, 분기 라우팅 미구현) |
| `02-subscription-auth.md` | 구독 OAuth 인증 메커니즘 + ToS 위반 판정 |
| `03-routing-mechanism.md` | 모델 분리 라우팅 기술적 한계 분석 |
| `04-proxy-alternatives.md` | y-router/CCR/LiteLLM 등 프록시 대안 비교 |
| `05-portability.md` | .claude/ 디렉토리 이식성 가이드 |

### Memory 파일 (`~/.claude/projects/-home-ubuntu-dual-claude/memory/`)

세션 간 지속되는 메모리:

| 파일 | 내용 |
|------|------|
| `dual_claude_goal.md` | 프로젝트 목표 정의 (변경 이력 포함) |
| `dcswitch_usage.md` | dcswitch 사용법 요약 |
| `claude_auth_locations.md` | 인증 정보 위치 및 우선순위 |
| `deprecated_research.md` | 폐기된 가설 정리 |
| `env_tools_availability.md` | 환경 도구 가용성 (Tavily/Memory MCP 미설치) |
| `claude_subscription_oauth_policy.md` | 구독 OAuth 정책 변경 내역 |
| `dual_claude_constraints.md` | 프로젝트 제약사항 |
| `y_router_status.md` | y-router 상태 |
| `research_location.md` | 연구 자료 위치 |
