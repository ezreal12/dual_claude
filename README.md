# dcswitch

Claude Code의 모델/엔드포인트를 한 명령으로 **Anthropic 기본(구독/API)** ↔ **OpenRouter** ↔ **z.ai (GLM)** ↔ **MiniMax (M3, 1M 컨텍스트)** 사이에서 전환하는 CLI. Linux / macOS / Windows 동일 UX. **터미널에서 실행하는 `claude` CLI 기준이며, Claude Desktop 앱에 내장된 Claude Code는 미지원입니다** (아래 [알려진 제약](#알려진-제약) 참고).

## 설치

### Linux / macOS

```bash
# 의존성: jq (sudo apt install jq / brew install jq)
which jq

# PATH 등록 (택 1)
export PATH="$HOME/dual_claude/bin:$PATH"             # .bashrc/.zshrc에 추가
ln -s "$HOME/dual_claude/bin/dcswitch" ~/.local/bin/dcswitch

# 키 1회 등록 (이후 다시 묻지 않음)
dcswitch set-key openrouter --key sk-or-v1-...
dcswitch set-key zai        --key <Z.AI key>
```

### Windows

```powershell
# Powershell 5+ 또는 7+ (Win10 이후 기본 탑재)

# PATH 등록 — 영구 등록 권장 (터미널 새로 열 때마다 다시 안 쳐도 됨)
[Environment]::SetEnvironmentVariable("Path", [Environment]::GetEnvironmentVariable("Path", "User") + ";C:\path\to\dual_claude\bin", "User")
# 등록 직후에는 이미 열려 있는 터미널에 반영 안 됨 → 새 터미널 창을 열어야 적용됩니다.

# 임시 등록 (현재 세션에만, 터미널 새로 열면 사라짐)
$env:Path += ";C:\path\to\dual_claude\bin"

dcswitch.cmd set-key openrouter --key sk-or-v1-...
dcswitch.cmd set-key zai        --key <Z.AI key>
```

> **PowerShell에서는 반드시 `dcswitch.cmd`로 확장자를 붙여서 실행하세요.** `bin\`에는 `dcswitch`(bash), `dcswitch.ps1`, `dcswitch.cmd`가 같이 있는데, PowerShell은 확장자 없이 `dcswitch`만 치면 `.cmd`보다 `.ps1`을 먼저 찾아 직접 실행합니다. 이때 Windows 기본 스크립트 실행 정책(`Restricted`)에 막혀 `이 시스템에서 스크립트를 실행할 수 없으므로...` 에러가 납니다. `dcswitch.cmd`를 명시하면 그 안에서 `powershell -NoProfile -ExecutionPolicy Bypass`로 `.ps1`을 호출하므로 실행 정책을 바꿀 필요가 없습니다. **아래 모든 예시에서 PowerShell 사용자는 `dcswitch`를 `dcswitch.cmd`로 바꿔서 실행하세요.**

> **Claude Desktop 앱(내장 Claude Code)에서는 동작하지 않습니다.** Desktop 앱의 에이전트 모드는 구독 OAuth 보호를 위해 `ANTHROPIC_BASE_URL`/`ANTHROPIC_AUTH_TOKEN` 등 제공자 라우팅 관련 env를 자체 값으로 관리·override하는 것으로 확인되어, `settings.json`에 dcswitch가 값을 써도 무시됩니다. **터미널에서 직접 실행하는 `claude` CLI에서만 사용하세요.**

## 사용법

### 모드 전환

```bash
# z.ai (GLM 모델, 서버 사이드 자동 매핑이 기본)
dcswitch zai

# OpenRouter (코딩 가성비 균형 기본값)
dcswitch openrouter

# MiniMax (M3[1m], 1M 컨텍스트 — 3슬롯 모두 동일 모델 권장)
dcswitch minimax

# 슬롯별 명시 매핑
dcswitch openrouter --opus-model glm-5.1 --sonnet-model anthropic/claude-sonnet-4.6 --haiku-model glm-4.5-air
dcswitch zai        --opus-model GLM-5.1 --sonnet-model GLM-5.1 --haiku-model GLM-5-Turbo

# Anthropic 기본(구독/API)으로 복귀
dcswitch claude

# 현재 상태
dcswitch status
```

> **중요**: settings.json 변경은 **새 Claude Code 세션부터 적용**됩니다. 전환 후 새 터미널에서 `claude`를 실행하세요.

### 대화형 입력

키 미저장 또는 모델 미지정 시 슬롯별로 묻습니다. **Enter만 누르면 기본값**.

```
$ dcswitch zai
Enter Z.AI API key: ********
Opus   model [server-side routing]: GLM-5.1
Sonnet model [server-side routing]: ↵
Haiku  model [server-side routing]: ↵
Switched to: z.ai
  Opus   = GLM-5.1
  Sonnet = (server-side routing)
  Haiku  = (server-side routing)
```

```
$ dcswitch openrouter
Opus   model [z-ai/glm-5.1]:                  ↵
Sonnet model [anthropic/claude-sonnet-4.6]:   ↵
Haiku  model [z-ai/glm-4.5-air]:              ↵
```

### 기본값 (빈값/미지정 시 적용)

| 슬롯 | OpenRouter | z.ai |
|---|---|---|
| Opus | `z-ai/glm-5.1` | (미설정 = 서버 사이드 라우팅) |
| Sonnet | `anthropic/claude-sonnet-4.6` | (미설정 = 서버 사이드 라우팅) |
| Haiku | `z-ai/glm-4.5-air` | (미설정 = 서버 사이드 라우팅) |

**z.ai의 서버 사이드 라우팅이 기본인 이유**: z.ai 공식 install 스크립트(`claude_code_zai_env.sh`)와 동일한 동작이며, 이렇게 두면 z.ai 측에서 새로운 GLM 모델을 출시할 때 클라이언트 변경 없이 자동으로 반영됩니다. 명시 매핑이 필요한 사용자는 슬롯별로 모델을 직접 입력하면 됩니다.

**MiniMax는 3슬롯 모두 `MiniMax-M3[1m]`가 기본** (MiniMax 공식 권장). `CLAUDE_CODE_AUTO_COMPACT_WINDOW=1000000`도 함께 설정되는데, 이 값은 슬롯별이 아니라 세션 전체에 적용되는 **전역 설정**이라 3슬롯을 서로 다른 컨텍스트 크기의 모델로 섞으면(예: Opus만 M3[1m], Sonnet/Haiku는 ~200K짜리 M2.5) 실제 컨텍스트 한도를 넘어서까지 compact가 안 걸려 API 에러가 날 수 있습니다. 기본값을 그대로 쓰는 걸 권장합니다.

### 모델 별칭 / 모델 ID 목록

```bash
dcswitch list-models openrouter
dcswitch list-models zai
dcswitch list-models minimax
```

| OpenRouter alias | OpenRouter ID |
|---|---|
| `gemini-3.1-pro` | `google/gemini-3.1-pro-preview` |
| `gpt-5.4` | `openai/gpt-5.4` |
| `glm-5.1` | `z-ai/glm-5.1` |
| `glm-4.5-air` | `z-ai/glm-4.5-air` |
| `glm-4.6` | `z-ai/glm-4.6` |
| `sonnet-4.6` | `anthropic/claude-sonnet-4.6` |
| `opus-4.7` | `anthropic/claude-opus-4.7` |
| `haiku-4.5` | `anthropic/claude-haiku-4.5` |
| `vendor/model` | (그대로 사용) |

z.ai는 alias 없이 모델 ID 직접 입력: `GLM-5.1`, `GLM-5-Turbo`, `GLM-4.7`, `GLM-4.5-Air`, `GLM-4.6`.

MiniMax는 별칭 `minimax` / `minimax-m3` / `m3` / `minimax-m3-1m` / `1m`이 전부 `MiniMax-M3[1m]`로 확장됩니다. 그 외 문자열은 그대로 전달(향후 MiniMax가 새 모델 ID를 내놔도 바로 사용 가능).

### 키 관리

```bash
dcswitch set-key openrouter --key sk-or-...
dcswitch set-key zai        --key <Z.AI key>
dcswitch set-key minimax    --key <MiniMax key>
dcswitch set-key            --key sk-or-...    # mode 생략 시 openrouter (호환)
dcswitch set-key zai                           # 대화형 (입력 마스킹)
```

키 저장 위치 (chmod 600 / Windows ACL 잠금):
- `~/.config/dual-claude/openrouter.key`
- `~/.config/dual-claude/zai.key`
- `~/.config/dual-claude/minimax.key`

### 레거시 `--model` flag (deprecated)

```bash
dcswitch openrouter --model glm-5.1   # 3슬롯 모두 동일 매핑 + deprecation warning
```

향후 메이저 버전에서 제거 예정. 신규 코드는 `--opus-model`/`--sonnet-model`/`--haiku-model` 사용을 권장합니다. z.ai 모드에는 `--model`이 지원되지 않습니다.

## 동작 원리

`~/.claude/settings.json`의 `env` 필드에 다음 키만 추가/제거합니다:

| 키 | claude | openrouter | zai | minimax |
|---|---|---|---|---|
| `ANTHROPIC_BASE_URL` | (제거) | `https://openrouter.ai/api` | `https://api.z.ai/api/anthropic` | `https://api.minimax.io/anthropic` |
| `ANTHROPIC_AUTH_TOKEN` | (제거) | OpenRouter 키 | Z.AI 키 | MiniMax 키 |
| `ANTHROPIC_API_KEY` | (제거) | `""` | (제거) | (제거) |
| `ANTHROPIC_DEFAULT_OPUS_MODEL` | (제거) | 기본/명시값 | 명시 시만 | 기본/명시값 |
| `ANTHROPIC_DEFAULT_SONNET_MODEL` | (제거) | 기본/명시값 | 명시 시만 | 기본/명시값 |
| `ANTHROPIC_DEFAULT_HAIKU_MODEL` | (제거) | 기본/명시값 | 명시 시만 | 기본/명시값 |
| `ANTHROPIC_CUSTOM_MODEL_OPTION` | (제거) | Opus 값과 동일 | Opus 값과 동일(명시 시만) | Opus 값과 동일 |
| `API_TIMEOUT_MS` | (제거) | (제거) | `3000000` | (제거) |
| `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` | (제거) | (제거) | `1` | (제거) |
| `CLAUDE_CODE_AUTO_COMPACT_WINDOW` | (제거) | (제거) | (제거) | `1000000` |

`ANTHROPIC_CUSTOM_MODEL_OPTION`은 Claude Code의 `/model` 피커가 비-Anthropic 모델 ID를 allowlist 검증으로 거부하는 것을 우회하는 용도입니다 (없으면 cycling-loop 재시도에 빠질 수 있음). `CLAUDE_CODE_AUTO_COMPACT_WINDOW`는 MiniMax의 `/anthropic` 엔드포인트가 M3의 실제 1M 컨텍스트를 200K로 잘못 보고하는 버그를 우회하기 위한 클라이언트 강제 설정입니다.

전환 시 사용자가 갖고 있던 동일 키 값은 `state.json`에 stash됐다가 `dcswitch claude`로 복귀할 때 정확히 복원됩니다. **다른 키(`theme`, `effortLevel`, 사용자 직접 추가 env 등)는 절대 건드리지 않습니다.**

## 보존되는 것 (절대 건드리지 않음)

- `~/.claude/.credentials.json` (구독 OAuth 로그인) — 항상 그대로
- `~/.claude/settings.json`의 다른 모든 키
- 다른 프로젝트의 `.claude/` 설정

## 파일 위치

| 경로 | 내용 |
|---|---|
| `bin/dcswitch` | bash 본체 (Linux/macOS) |
| `bin/dcswitch.ps1` | PowerShell 본체 (Windows) |
| `bin/dcswitch.cmd` | Windows cmd 래퍼 |
| `tests/test_dcswitch.sh` | 테스트 (샌드박스 HOME, 53 케이스) |
| `~/.config/dual-claude/openrouter.key` | OpenRouter 키 (chmod 600) |
| `~/.config/dual-claude/zai.key` | Z.AI 키 (chmod 600) |
| `~/.config/dual-claude/minimax.key` | MiniMax 키 (chmod 600) |
| `~/.config/dual-claude/state.json` | 현재 모드 + per-slot 모델 + stash |
| `~/.claude/settings.json` | Claude Code 설정 (스크립트가 일부 키만 수정) |

## 다른 호스트로 이식

스크립트는 사용자 단위(`~/.claude/`, `~/.config/dual-claude/`)에서 동작하므로 한 호스트에 한 번 설치하면 그 사용자의 **모든 Claude Code 프로젝트**에 자동 적용됩니다.

## 알려진 제약

- 비-Anthropic 모델(GPT/Gemini/GLM)은 Tool use, Thinking 블록 호환성에 일부 제약이 있을 수 있습니다 ([OpenRouter 안내](https://openrouter.ai/docs/guides/coding-agents/claude-code-integration)).
- `ANTHROPIC_BASE_URL`이 비-Anthropic 호스트로 지정되면 MCP Tool Search가 기본 비활성화됩니다.
- z.ai 측이 새 GLM 모델을 추가해도 사용자가 명시 매핑을 했다면 자동 반영되지 않습니다. **z.ai 공식 권고**: 가능하면 슬롯을 비워 서버 사이드 라우팅에 맡기세요.
- MiniMax는 `platform.minimax.io`(국제 플랫폼) 계정/키 전용입니다. `api.minimaxi.com`(중국 본토 전용, 별도 계정·결제 체계)은 지원하지 않습니다.
- MiniMax의 `/anthropic` 엔드포인트가 M3의 컨텍스트 창을 200K로 잘못 보고하는 알려진 버그가 있어([MiniMax-AI/MiniMax-M2.7#46](https://github.com/MiniMax-AI/MiniMax-M2.7/issues/46)) `CLAUDE_CODE_AUTO_COMPACT_WINDOW=1000000`으로 우회합니다. 이 값은 세션 전역 설정이라, 3슬롯을 다른 컨텍스트 크기 모델로 섞으면 위험합니다 (위 "기본값" 섹션 참고).
- **Claude Desktop 앱(내장 Claude Code / 에이전트 모드)은 미지원입니다.** Desktop 앱이 provider-routing env(`ANTHROPIC_BASE_URL` 등)를 구독 OAuth 보호 목적으로 자체 관리·override하는 것으로 확인되어, `settings.json`을 고쳐도 반영되지 않습니다. 터미널에서 실행하는 `claude` CLI에서만 정상 동작합니다.
- Windows PowerShell 포팅은 실제 Windows 11 (PowerShell 5.1) 환경에서 zai/openrouter 전 경로(플래그 포함) 실행 검증 완료. 단, PowerShell에서는 반드시 `dcswitch.cmd`로 실행해야 합니다 (위 Windows 설치 섹션 참고).

## 테스트

```bash
tests/test_dcswitch.sh
# 임시 HOME으로 격리 실행 → 실제 ~/.claude는 영향 없음
# 53 케이스 (claude/openrouter/zai/minimax 모드, 슬롯별 매핑, stash/restore, 레거시 호환,
# ANTHROPIC_CUSTOM_MODEL_OPTION 회귀, status env-dump 회귀)
# 참고: chmod 600 검증 케이스(set_key_saves 등 6개)는 Windows Git Bash/NTFS에서
# POSIX 권한 비트가 실제로 반영되지 않아 실패합니다 (환경 한계, 로직 버그 아님).
# Linux/macOS에서는 정상 통과합니다.
```

Windows PowerShell 포팅의 매뉴얼 검증:

```powershell
# 격리된 USERPROFILE로 실행
$env:USERPROFILE = "$env:TEMP\dcswitch-sandbox"
New-Item -ItemType Directory -Force "$env:USERPROFILE\.claude" | Out-Null
'{}' | Set-Content "$env:USERPROFILE\.claude\settings.json"

.\bin\dcswitch.cmd set-key zai --key zai-test-1234
.\bin\dcswitch.cmd zai --opus-model GLM-5.1
.\bin\dcswitch.cmd status
.\bin\dcswitch.cmd claude
```
