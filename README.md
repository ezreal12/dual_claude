# dcswitch

Claude Code의 인증 모드를 한 명령으로 **Claude 기본(구독/API 키)** ↔ **OpenRouter** 사이에서 전환하는 CLI.

## 설치

```bash
# 1. 의존성 확인
which jq    # 없으면: sudo apt install jq

# 2. PATH 등록 (택 1)
export PATH="$HOME/dual_claude/bin:$PATH"        # .bashrc/.zshrc에 추가
# 또는
ln -s "$HOME/dual_claude/bin/dcswitch" ~/.local/bin/dcswitch

# 3. OpenRouter API 키 1회 등록 (이후 다시 묻지 않음)
dcswitch set-key --key sk-or-v1-...
```

## 사용법

### 모드 전환

```bash
# OpenRouter 모드 (비대화형, 모델 직접 지정)
dcswitch openrouter --model gpt-5.4

# OpenRouter 모드 (대화형, 1/2/3 메뉴)
dcswitch openrouter

# Claude 기본 모드(구독/API)로 복귀
dcswitch claude

# 현재 상태
dcswitch status
```

> **중요**: settings.json 변경은 **새 Claude Code 세션부터 적용**됩니다. 전환 후 새 터미널에서 `claude`를 실행하세요.

### 모델 별칭

| 별칭 | OpenRouter ID |
|---|---|
| `gemini-3.1-pro` | `google/gemini-3.1-pro-preview` |
| `gpt-5.4` | `openai/gpt-5.4` |
| `glm-5.1` | `z-ai/glm-5.1` |

다른 OpenRouter 모델은 풀 ID로 직접 입력 가능 — 예: `dcswitch openrouter --model anthropic/claude-sonnet-4`

### 기타

```bash
dcswitch list-models              # 별칭 목록
dcswitch set-key                  # 키 갱신 (대화형)
dcswitch set-key --key sk-or-...  # 키 갱신 (비대화형)
dcswitch help
```

## 동작 원리

`dcswitch openrouter` 시:
1. `~/.claude/settings.json`의 `env` 필드에 다음을 주입
   - `ANTHROPIC_BASE_URL=https://openrouter.ai/api`
   - `ANTHROPIC_AUTH_TOKEN=<saved OpenRouter key>`
   - `ANTHROPIC_API_KEY=""`
   - `ANTHROPIC_DEFAULT_OPUS_MODEL`/`SONNET_MODEL`/`HAIKU_MODEL` = 선택 모델
2. 동일 키 중 사용자가 이미 갖고 있던 값은 `state.json`에 stash

`dcswitch claude` 시:
1. 위 키만 settings.json에서 제거
2. stash된 원래 값 복원
3. Claude Code는 인증 우선순위에 따라 `~/.claude/.credentials.json`(구독 OAuth)으로 자동 폴백

## 보존되는 것 (절대 건드리지 않음)

- `~/.claude/.credentials.json` (구독 로그인) — 항상 그대로
- `~/.claude/settings.json`의 다른 모든 키 (`theme`, `effortLevel`, 사용자가 직접 추가한 env 등)
- 다른 프로젝트의 `.claude/` 설정

## 파일 위치

| 경로 | 내용 |
|---|---|
| `bin/dcswitch` | 스크립트 본체 |
| `tests/test_dcswitch.sh` | 테스트 (샌드박스 HOME, 16 케이스) |
| `~/.config/dual-claude/openrouter.key` | API 키 (chmod 600) |
| `~/.config/dual-claude/state.json` | 현재 모드 + stash |
| `~/.claude/settings.json` | Claude Code 사용자 설정 (스크립트가 일부 키만 수정) |

## 다른 호스트로 이식

스크립트는 사용자 단위(`~/.claude/`, `~/.config/dual-claude/`)에서 동작하므로 한 호스트에 한 번 설치하면 그 사용자의 **모든 Claude Code 프로젝트**에 자동 적용됩니다.

새 호스트에서:
```bash
# 1. bin/dcswitch 복사 + PATH 등록
# 2. dcswitch set-key --key sk-or-... (또는 openrouter.key 파일을 호스트 간 복사)
```

## 알려진 제약

- OpenRouter 모드에서는 Claude 구독 크레딧이 차감되지 않습니다 (OpenRouter 잔액으로 청구).
- 비-Anthropic 모델(GPT/Gemini/GLM)은 Tool use, Thinking 블록 호환성에 일부 제약이 있을 수 있습니다 ([OpenRouter 공식 안내](https://openrouter.ai/docs/guides/coding-agents/claude-code-integration)).
- `ANTHROPIC_BASE_URL`이 비-Anthropic 호스트로 지정되면 MCP Tool Search가 기본 비활성화됩니다.

## 테스트

```bash
tests/test_dcswitch.sh
# 임시 HOME으로 격리 실행 → 실제 ~/.claude는 영향 없음
```
