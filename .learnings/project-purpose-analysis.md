# dual_claude 프로젝트 목적 및 기능 분석

작성일: 2026-04-28

---

## 1. 프로젝트 핵심 목적

**dual_claude는 Claude Code의 인증 모드를 한 명령으로 전환하는 CLI 도구(`dcswitch`)를 제공하는 프로젝트다.**

사용자는 Claude Pro/Max 구독(Anthropic 직결)과 OpenRouter(비-Anthropic 모델 접근) 사이에서 원클릭 스위칭을 통해 다음 목적을 달성하고자 한다:

- 구독 크레딧이 있는 상태에서 비-Anthropic 모델(GPT-5.4, Gemini-3.1-Pro, GLM-5.1 등)을 Claude Code에서 사용
- 모델별 비용 차이를 활용한 비용 최적화
- 작업 성격에 따라 적합한 모델을 선택적 사용

### 목표의 변천

| 시기 | 목표 | 결과 |
|------|------|------|
| 초기 | "구독 크레딧 직접 + OpenRouter 동시 분기 라우팅" | 불가능 결론 (ToS 위반 + 서버측 차단) |
| 2026-04-28 | "원클릭 모드 스위칭 스크립트" | dcswitch로 구현 완료 |

초기 목표였던 "Opus 어드바이저 + OpenRouter 실행자 동시 운영"은 다음 이유로 불가능해졌다:
1. y-router는 실제 분기 라우팅을 한 적이 없음 (archived, 단방향 OpenRouter forward만)
2. 2026-02-20 Anthropic ToS 개정으로 구독 OAuth 제3자 도구 사용 금지
3. 2026-04-04 서버측 강제로 비공식 클라이언트 OAuth 거부
4. 단일 Claude Code 프로세스에서 메인/서브에이전트의 다른 base URL 불가

이에 따라 차선책으로 "명시적 모드 전환" 방식이 채택되었다.

---

## 2. 주요 기능과 사용 시나리오

### 2.1 dcswitch 명령어 구성

| 명령어 | 기능 |
|--------|------|
| `dcswitch openrouter [--model M] [--key K]` | OpenRouter 모드로 전환 |
| `dcswitch claude` | Claude 기본 모드(구독/API)로 복귀 |
| `dcswitch status` | 현재 모드/모델/키 상태 확인 |
| `dcswitch set-key [--key K]` | OpenRouter API 키 저장/갱신 |
| `dcswitch list-models` | 모델 별칭 목록 |

### 2.2 사용 시나리오

**시나리오 A: 비-Anthropic 모델로 일시 전환**
```bash
dcswitch openrouter --model gpt-5.4    # GPT-5.4로 전환
# ... 새 Claude Code 세션에서 작업 ...
dcswitch claude                         # 구독 모드로 복귀
```

**시나리오 B: 대화형 모델 선택**
```bash
dcswitch openrouter                     # 1/2/3 메뉴로 모델 선택
# 1) gemini-3.1-pro
# 2) gpt-5.4
# 3) glm-5.1
```

**시나리오 C: 비대화형(CI/자동화)**
```bash
dcswitch openrouter --model gpt-5.4 --key sk-or-v1-...  # 모든 인자 전달
```

**시나리오 D: 현재 상태 확인**
```bash
dcswitch status
# mode, model alias, model id, switched_at, key saved, current env
```

---

## 3. Claude Code 인증/설정 전환 기능 상세

### 3.1 동작 원리

dcswitch는 Claude Code의 **인증 우선순위**를 활용한다:

```
Cloud creds > ANTHROPIC_AUTH_TOKEN > ANTHROPIC_API_KEY > apiKeyHelper
> CLAUDE_CODE_OAUTH_TOKEN > 구독 OAuth (가장 낮음)
```

**OpenRouter 전환 시** (`dcswitch openrouter`):
1. `~/.claude/settings.json`의 `env` 필드에 7개 키 주입:
   - `ANTHROPIC_BASE_URL` = `https://openrouter.ai/api`
   - `ANTHROPIC_AUTH_TOKEN` = 저장된 OpenRouter 키
   - `ANTHROPIC_API_KEY` = `""` (빈 문자열로 충돌 방지)
   - `ANTHROPIC_DEFAULT_OPUS_MODEL` = 선택 모델 ID
   - `ANTHROPIC_DEFAULT_SONNET_MODEL` = 선택 모델 ID
   - `ANTHROPIC_DEFAULT_HAIKU_MODEL` = 선택 모델 ID
   - `ANTHROPIC_CUSTOM_MODEL_OPTION` = 선택 모델 ID
2. 전환 전 기존 env 값을 `state.json`에 stash (보존)

**Claude 복귀 시** (`dcswitch claude`):
1. settings.json에서 관리하는 7개 키만 제거
2. stash된 원래 값 복원
3. Claude Code는 인증 우선순위에 따라 자동으로 `~/.claude/.credentials.json`(구독 OAuth)으로 폴백

### 3.2 보존 원칙 (절대 건드리지 않는 것)

- `~/.claude/.credentials.json` — 구독 OAuth 토큰 (항상 그대로)
- `~/.claude/settings.json`의 관리 키 외 모든 값 (theme, effortLevel, 사용자 env 등)
- 다른 프로젝트의 `.claude/` 설정

### 3.3 상태 파일

| 경로 | 용도 |
|------|------|
| `~/.config/dual-claude/state.json` | 현재 모드, 선택 모델, 전환 시각, stash된 env |
| `~/.config/dual-claude/openrouter.key` | API 키 (chmod 600) |
| `~/.claude/settings.json` | Claude Code 사용자 설정 (7개 키만 수정) |

### 3.4 안전 장치

- **멱등성**: 이미 claude 모드에서 `dcswitch claude` 실행 시 "Already in claude mode" 안내 후 no-op
- **이중 stash 방지**: openrouter 모드에서 다른 모델로 재전환 시 stash를 덮어쓰지 않음 (원래 값 보존)
- **API 키 마스킹**: `dcswitch status` 출력에서 키 값은 `sk-or-***REDACTED***`로 표시
- **비대화형 오류**: 터미널이 아닌 환경에서 model/key 누락 시 명확한 에러 코드 반환
- **키 검증**: `sk-or-` 접두사가 없으면 경고 (저장은 함)
- **샌드박스 테스트**: 테스트는 임시 HOME에서 실행, 실제 설정 파일에 영향 없음

---

## 4. 지원 모드별 동작 차이

### 4.1 Claude 기본 모드 (구독/API)

| 항목 | 내용 |
|------|------|
| 인증 | `~/.claude/.credentials.json`의 OAuth 토큰 또는 API 키 |
| 엔드포인트 | `https://api.anthropic.com` (기본값) |
| 청구 | Pro/Max 구독 크레딧 또는 API 키 종량제 |
| 모델 | Opus, Sonnet, Haiku 등 Anthropic 모델 |
| Tool use | 완전 지원 |
| Thinking 블록 | 완전 지원 |
| MCP Tool Search | 활성화 |

### 4.2 OpenRouter 모드

| 항목 | 내용 |
|------|------|
| 인증 | OpenRouter API 키 (`ANTHROPIC_AUTH_TOKEN`) |
| 엔드포인트 | `https://openrouter.ai/api` |
| 청구 | OpenRouter 잔액 (구독 크레딧 미사용) |
| 모델 | GPT-5.4, Gemini-3.1-Pro, GLM-5.1 등 + Claude 모델도 가능 |
| Tool use | Claude 계열은 호환, 비-Claude 모델은 부분 지원 |
| Thinking 블록 | 비-Anthropic 1st-party이므로 미보장 |
| MCP Tool Search | 비활성화 (비-Anthropic 호스트 감지 시) |

### 4.3 모델 별칭 시스템

| 별칭 | OpenRouter ID | 비고 |
|------|---------------|------|
| `gemini-3.1-pro` / `gemini` | `google/gemini-3.1-pro-preview` | |
| `gpt-5.4` / `gpt` / `gpt5` / `gpt5.4` | `openai/gpt-5.4` | |
| `glm-5.1` / `glm` / `glm5` / `glm5.1` | `z-ai/glm-5.1` | |
| 풀 ID (예: `anthropic/claude-sonnet-4`) | 입력값 그대로 | 검증 스킵 |

별칭은 `resolve_model()` 함수에서 처리되며, 슬래시가 포함된 문자열은 풀 ID로 간주하여 그대로 통과시킨다.

---

## 5. 사용자 편의성 기능

### 5.1 dcswitch 자체 기능

- **1회 키 등록**: `set-key`로 한 번 저장하면 이후 재사용
- **대화형 모델 선택**: 터미널에서 1/2/3으로 선택 가능
- **비대화형 지원**: `--model`, `--key` 플래그로 CI/자동화 대응
- **상태 가시성**: `status` 명령으로 현재 모드, 모델, 전환 시각, env 값 확인
- **키 자동 갱신**: openrouter 모드 중 `set-key` 실행 시 settings.json에도 즉시 반영

### 5.2 프로젝트 훅 (자동화)

| 훅 | 트리거 | 기능 |
|----|--------|------|
| `auto-format.sh` | PostToolUse (파일 편집 후) | 언어 감지 후 ruff/prettier/gofmt/rustfmt 자동 포맷 |
| `auto-test.sh` | Stop (작업 완료 시) | 프로젝트 유형 감지 후 pytest/npm test/go test/cargo test 자동 실행 |
| `precompact.sh` | PreCompact | 컨텍스트 압축 전 작업 목표/진행상황 보존 요청 |
| `reflection-reminder.py` | Stop | 코드 변경 감지 시 /reflection 강제 실행 (block 결정) |

### 5.3 스킬 시스템

프로젝트에는 20개 이상의 스킬이 포함되어 있으며, 주요 스킬은 다음과 같다:

- **using-superpowers**: 모든 작업 시작 시 관련 스킬 탐색
- **systematic-debugging**: 버그/테스트 실패 체계적 해결
- **dispatching-parallel-agents**: 독립적 작업 병렬 실행
- **subagent-driven-development**: 의존성 있는 작업 순차 실행
- **verification-before-completion**: 작업 완료 주장 전 검증
- **devtools-mcp-testing**: 프론트엔드 브라우저 테스트

### 5.4 .learnings 시스템

에이전트 실수 축적 및 점진적 개선 체계:
- `.learnings/ERRORS.md` — 반복 에러 기록
- `.learnings/LEARNINGS.md` — 학습 내용 기록
- `.learnings/FEATURE_REQUESTS.md` — 개선 요청
- `.learnings/done-tasks.md` — 작업 이력
- 승격 규칙: 3회 이상 반복 시 `.claude/rules/`로 승격

---

## 6. 프로젝트 한계점 및 개선 가능 영역

### 6.1 현재 한계점

1. **세션 재시작 필요**: settings.json 변경은 새 Claude Code 세션부터 적용. 실행 중인 세션에서는 모드 전환 불가
2. **비-Claude 모델 호환성**: GPT/Gemini/GLM은 Tool use, Thinking 블록에서 일부 제약 (OpenRouter 공식 경고)
3. **MCP Tool Search 비활성화**: OpenRouter 모드에서는 MCP 툴 검색이 자동으로 꺼짐
4. **단일 모드만 가능**: "구독 + OpenRouter 동시 운영"은 불가능 (ToS/기술 제약)
5. **모델 별칭 하드코딩**: 새로운 모델 추가 시 스크립트 수정 필요
6. **자동 전환 부재**: 작업 유형에 따른 자동 모드 선택 불가 (수동 실행 필요)
7. **bash/jq 의존성**: Windows 환경에서 직접 실행 불가

### 6.2 개선 가능 영역

1. **모델 목록 동적 로딩**: OpenRouter API에서 지원 모델 목록을 실시간 조회하여 별칭 하드코딩 제거
2. **세션 내 전환**: Claude Code가 런타임에 settings.json 변경을 감지하는 기능이 추가되면 즉시 적용 가능
3. **프로필 시스템**: 여러 모델 조합을 "프로필"로 저장/불러오기 (예: "비용절감 프로필" = Opus 어드바이저 + DeepSeek 실행)
4. **자동 복귀**: 타이머 기반 또는 종료 훅 기반 자동 claude 모드 복귀
5. **상태 동기화**: 여러 터미널에서 dcswitch 실행 시 일관성 보장 (현재는 파일 기반이라 레이스 컨디션 가능)
6. **대화형 모델 탐색**: fzf/peco 기반 모델 검색 및 선택 UI
7. **크로스 플랫폼**: PowerShell/Python 재작성으로 Windows/macOS/Linux 통합 지원
8. **검증 강화**: OpenRouter 키 유효성 사전 검증, 모델 ID 존재 여부 확인
9. **설정 백업**: 전환 전 settings.json 자동 백업 (롤백 보장)
10. **CCR 통합**: Claude Code Router(CCR)를 백엔드로 사용하는 고급 모드 (Issue #482 해결 후)

### 6.3 조사에서 확인된 대안 경로 (현재 미구현)

SYNTHESIS.md에서 권장한 1+4 조합:
- **대안 1**: opusplan (Opus plan + Sonnet exec, 공식)
- **대안 4**: `.claude/skills/`에서 OpenRouter API를 직접 호출하는 위임 스킬

이 조합이 "ToS 위반 없이 구독 크레딧 100% 보존하면서 OpenRouter 모델 활용"의 가장 합법적 경로이나, 아직 스킬로 구현되지 않았다.

---

## 부록: 프로젝트 변천사 타임라인

| 시점 | 사건 |
|------|------|
| 초기 | 사용자 요청: "Claude Code에서 OpenRouter 모델 추가 및 자유 스위칭" |
| | chat_log.xml에서 3가지 방법 조사 (BASE_URL, opusplan, y-router) |
| 2026-01-11 | y-router archived (OpenRouter 공식 통합 권장) |
| 2026-02-20 | Anthropic ToS 개정: 구독 OAuth 제3자 도구 사용 금지 |
| 2026-04-04 | Anthropic 서버측 강제: 비공식 클라이언트 OAuth 거부 |
| 2026-04-28 | 5개 병렬 조사 수행 (y-router, 구독 인증, 라우팅, 프록시 대안, 이식성) |
| 2026-04-28 | SYNTHESIS.md 종합 결론: "동시 분기 라우팅 불가능" 확정 |
| 2026-04-28 | 프로젝트 목표 변경: "원클릭 모드 스위칭"으로 전환 |
| 2026-04-28 | dcswitch 스크립트 구현 완료 (16개 테스트 케이스 PASS) |
| 2026-04-28 | README.md 작성, 메모리 파일 8개 정리 |
