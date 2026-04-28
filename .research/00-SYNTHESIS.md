---
name: 종합 결론 — Opus 어드바이저 + OpenRouter 실행자 분리 구조 검증
description: 5개 병렬 조사 결과 종합. 사용자가 원한 "구독 크레딧 직접 + OpenRouter 동시" 구조의 가능 여부와 합법적 대안.
type: project
verified_at: 2026-04-28
sources:
  - 01-y-router.md
  - 02-subscription-auth.md
  - 03-routing-mechanism.md
  - 04-proxy-alternatives.md
  - 05-portability.md
  - https://github.com/anthropics/claude-code/issues/45572
  - https://github.com/anthropics/claude-code/issues/23022
  - https://github.com/BerriAI/litellm/issues/13380
  - https://docs.litellm.ai/docs/tutorials/claude_code_max_subscription
---

# 결론 (한 줄)

**사용자가 원했던 구조 — "Claude Code 구독 크레딧을 그대로 활용하면서 일부 요청만 OpenRouter로 라우팅" — 은 2026년 4월 현재 ToS 위반 + 서버측 차단으로 사실상 불가능하다.** chat_log.xml의 "방법 3 (y-router)" 설명 자체가 사실과 달랐고(y-router는 분기 라우팅을 한 적이 없음), 기술적으로 같은 동작을 하는 LiteLLM도 2026-04-04 Anthropic 서버측 강제 이후 구독이 아닌 API 과금으로 분류된다.

---

# 1. 사용자 가설 vs 실제

## 가설 (chat_log.xml 방법 3)
- y-router 프록시가 모델 ID에 따라
  - `claude-*` → Anthropic 직접 (구독 크레딧 사용)
  - `deepseek/*` 등 → OpenRouter
- 분기 라우팅으로 메인은 구독 크레딧, 서브에이전트는 OpenRouter

## 실제 (검증 결과)

| 검증 항목 | 사실 | 출처 |
|---|---|---|
| y-router가 분기 라우팅을 하는가 | **NO** — 모든 `/v1/messages`를 OpenRouter 한 곳으로 forward. `claude-*` prefix 분기 코드 자체가 존재하지 않음 | 01-y-router.md (소스 `index.ts` 직접 검증) |
| y-router는 활성 프로젝트인가 | **NO** — 2026-01-11 archived. README도 "OpenRouter 공식 통합 사용" 권장 | GitHub API |
| Claude Code 구독 OAuth를 자체 프록시로 통과시킬 수 있는가 | **NO** — 2026-02-20 ToS로 명시 금지. 2026-04-04부터 서버측 강제 (구독 차감 안 되고 API로 청구됨) | Issue #45572, kersai.com |
| 단일 Claude Code 프로세스에서 메인/서브에이전트가 다른 base URL을 가질 수 있는가 | **NO** — `ANTHROPIC_BASE_URL`은 프로세스 전역. 분기 가능한 신호는 HTTP body의 `model` 필드뿐 | env-vars 공식 문서 |

---

# 2. 결정적 차단 요소 두 가지

## (A) 기술적: y-router 자체가 사용자 가설대로 동작한 적이 없음
- y-router 코드는 단방향 OpenAI-format → OpenRouter 변환기
- chat_log.xml에 인용된 "y-router가 Anthropic + OpenRouter 동시 라우팅" 설명은 **잘못된 정보**
- 더구나 archived

## (B) 정책적: 구독 OAuth의 제3자 도구 사용 금지 (2026-02 → 2026-04 강제)

> "Free/Pro/Max OAuth 토큰을 다른 제품·도구·서비스(Agent SDK 포함)에서 사용 금지"
> — Anthropic 2026-02-20 ToS 개정

> "Claude Code Max 5x 구독자가 4월 4일경부터 구독 사용량이 API 과금으로 분류됨"
> — GitHub Issue #45572 (anthropics/claude-code)

- LiteLLM의 `forward_client_headers_to_llm_api: true` 메커니즘은 **기술적으로는 OAuth를 통과시킬 수 있지만**, Anthropic이 서버측에서 비공식 클라이언트 OAuth를 식별해 구독으로 인정하지 않음
- LiteLLM 공식 튜토리얼 페이지에는 이 정책 변경에 대한 경고가 아직 반영되지 않음 (튜토리얼은 정책 변경 이전 작성)

---

# 3. 합법적이고 실제 동작하는 대안

## 대안 1: opusplan (가장 단순, 권장)
- 메인=Opus(plan), 실행=Sonnet 자동 전환
- 공식 기능, 구독 크레딧 그대로 사용
- **한계**: 실행 모델이 Sonnet 고정, OpenRouter 사용 불가
- 사용자 목표가 "비용 절감"이라면 이것만으로도 상당한 절감 효과

## 대안 2: 두 개의 독립 Claude Code 프로세스
- **메인 세션**: 정상 Claude Code 실행 (구독 크레딧, Anthropic 직결)
- **실행 세션**: Bash 도구나 별도 터미널에서 `ANTHROPIC_BASE_URL=https://openrouter.ai/api`, `ANTHROPIC_AUTH_TOKEN=$OPENROUTER_KEY`로 Claude Code 또는 다른 도구 호출
- 메인 에이전트가 서브 프로세스를 명시적으로 spawn
- 한 프로세스 내 분리는 불가능하므로 프로세스 분리로 우회

## 대안 3: 전체 OpenRouter 라우팅 + API 키 사용 (구독 포기)
- `ANTHROPIC_BASE_URL=https://openrouter.ai/api`
- `ANTHROPIC_AUTH_TOKEN=<OpenRouter key>`
- `ANTHROPIC_DEFAULT_OPUS_MODEL=anthropic/claude-opus-4-7`
- `CLAUDE_CODE_SUBAGENT_MODEL=deepseek/deepseek-chat`
- 구독 크레딧 활용은 포기, 모든 청구가 OpenRouter
- chat_log.xml의 "방법 1"과 동일

## 대안 4: 어드바이저는 Claude API SDK로 별도 구현
- Claude Code 본체는 Opus 구독 그대로
- OpenRouter 호출은 사용자가 직접 만든 슬래시 커맨드/스킬/MCP 서버에서 수행
- 예: `/ask-deepseek <prompt>` 슬래시 커맨드가 OpenRouter API를 직접 호출
- 메인 에이전트는 그 결과를 컨텍스트로 받아 의사결정
- 가장 구조적·합법적이며 이식성도 좋음

---

# 4. 권장 실행 경로

**1단계 — 즉시 채택**: **대안 1 (opusplan)** + **대안 4 (스킬/MCP에서 OpenRouter 직접 호출)** 결합
- Claude Code는 그대로 두고
- `.claude/skills/openrouter-query/SKILL.md` 스킬을 만들어 메인 에이전트가 필요할 때 OpenRouter 모델에 위임
- 구독 크레딧 100% 보존, ToS 위반 없음
- 다른 프로젝트 이식: `.claude/skills/`만 복사하면 됨

**2단계 — 정책 변화 모니터링**: 다음 항목을 주기적으로 확인
- LiteLLM Issue #13380 (Anthropic OAuth passthrough)
- CCR Issue #482 (Pro/Max 지원 요청)
- Anthropic이 공식 어드바이저-실행자 분리 기능을 제공하는지

**채택하지 말 것**:
- y-router (archived, 동작 안 함)
- LiteLLM의 OAuth passthrough (서버측 차단으로 구독 차감 안 됨)
- 구독 OAuth를 어떤 형태로든 자체 프록시로 통과시키는 모든 구조 (ToS 위반)

---

# 5. 이식성 권고 (대안 1+4 조합 기준)

`.claude/`에서 다른 프로젝트로 그대로 복사 가능:
- `.claude/skills/` (OpenRouter 위임 스킬)
- `.claude/agents/` (서브에이전트 정의, `model: inherit` 또는 OpenRouter ID)
- `.claude/commands/` (슬래시 커맨드)
- `.claude/hooks/*.sh` (단, settings.json 참조 시 `$CLAUDE_PROJECT_DIR` 사용)

호스트 단위로만 두는 것:
- `~/.claude/settings.json`의 `env`에 `OPENROUTER_API_KEY` 등록 (또는 keychain)
- y-router/CCR을 굳이 띄운다면 호스트당 1개 (대안 4에서는 불필요)

상세: `05-portability.md` 참조.

---

# 6. 미확인/추가 검증이 필요한 부분

1. Anthropic이 "공식 클라이언트" 식별에 사용하는 정확한 메커니즘 (User-Agent? TLS fingerprint? 세션 클레임?) — 비공개
2. 향후 Anthropic이 공식 어드바이저-실행자 분리 API를 제공할 가능성 — 모니터링 필요
3. Claude Agent SDK가 위 제약을 우회할 수 있는 합법 경로를 제공하는지 — 별도 조사 권장
