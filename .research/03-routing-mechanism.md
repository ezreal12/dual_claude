---
name: 메인-서브에이전트 모델 분리 라우팅
description: Claude Code의 모델 분리 메커니즘 및 모델 ID 기반 프록시 분기 가능성
type: reference
sources:
  - https://code.claude.com/docs/en/model-config
  - https://code.claude.com/docs/en/sub-agents
  - https://code.claude.com/docs/en/env-vars
  - https://code.claude.com/docs/en/settings
  - https://support.claude.com/en/articles/11940350-claude-code-model-configuration
verified_at: 2026-04-28
---

## 결론

- 메인은 Opus 구독, 서브에이전트는 OpenRouter로의 분리는 **공식적으로 지원되는 단일 메커니즘이 없다**. `ANTHROPIC_BASE_URL`은 프로세스 전역(전체 Claude Code 프로세스에 단일 base URL만 적용)이므로, 메인과 서브에이전트가 서로 다른 base URL을 직접 갖는 것은 불가능하다.
- 따라서 분리는 **반드시 단일 프록시(LLM gateway)를 거쳐**, 프록시가 HTTP body의 `model` 필드를 보고 Anthropic vs OpenRouter로 분기하는 방식으로만 구현 가능하다.
- 모델 분기 신호는 `CLAUDE_CODE_SUBAGENT_MODEL` 환경변수 + (선택적으로) 서브에이전트 frontmatter `model:`이 발생시키는 **요청 body의 `model` 필드 차이**다. Claude Code는 모델별로 서로 다른 Authorization/Endpoint를 보내지 않는다.
- `model:` frontmatter는 v2.1.x 기준 `sonnet`/`opus`/`haiku`/`inherit`/full model ID(예: `claude-opus-4-7`)를 받는다. **임의의 OpenRouter 식별자(`deepseek/deepseek-chat`)가 검증을 통과하는지는 문서로 명시되지 않으며, 통과시키려면 `ANTHROPIC_CUSTOM_MODEL_OPTION`을 통한 등록이 안전한 경로**다(이 경로는 ID 검증을 명시적으로 스킵함).

## 1. CLAUDE_CODE_SUBAGENT_MODEL 동작

공식 출처: model-config 페이지 "Environment variables" 표

> `CLAUDE_CODE_SUBAGENT_MODEL` — "The model to use for [subagents](/en/sub-agents)"

서브에이전트 페이지의 모델 해석 우선순위(공식 명시):

1. `CLAUDE_CODE_SUBAGENT_MODEL` 환경변수 (설정된 경우)
2. per-invocation `model` 파라미터
3. 서브에이전트 정의의 `model` frontmatter
4. 메인 대화의 모델

요지: **메인 세션 모델과 독립적으로 서브에이전트 모델을 강제로 지정 가능**. 단, GitHub issue #25546 (2026-02-13)에 따라 **명시적 `model:`을 가진 빌트인 에이전트(Explore=Haiku 등)에는 적용되지 않을 수 있다**(공식 문서 미언급, 비공식). 즉 `model: inherit`(기본값) 인 커스텀/일반 서브에이전트에만 100% 적용된다.

## 2. 서브에이전트 frontmatter model 필드

sub-agents 페이지 verbatim:

> "`model` — Model to use: `sonnet`, `opus`, `haiku`, a full model ID (for example, `claude-opus-4-7`), or `inherit`. Defaults to `inherit`"
> "Full model ID: Use a full model ID such as `claude-opus-4-7` or `claude-sonnet-4-6`. Accepts the same values as the `--model` flag"

- 받는 값: 별칭 3종 + Anthropic full model ID + `inherit`.
- 비-Anthropic ID(`deepseek/deepseek-chat` 등)에 대한 동작은 **문서에 명시되지 않음**. `--model` 플래그가 받는 값과 동일하다고 명시되어 있으며, `--model`/`ANTHROPIC_MODEL`은 `availableModels` allowlist 검증을 거친다(settings 페이지). 따라서 임의 OpenRouter ID는 거부될 가능성이 있다.
- 안전한 우회: `ANTHROPIC_CUSTOM_MODEL_OPTION` 사용. 공식 문서: "Claude Code skips validation for the model ID set in `ANTHROPIC_CUSTOM_MODEL_OPTION`, so you can use any string your API endpoint accepts."

## 3. 모델 ID 기반 프록시 분기 메커니즘

핵심 사실:

- `ANTHROPIC_BASE_URL`은 프로세스 환경변수 1개로 전역 적용. 메인/서브 분리 base URL은 Claude Code 자체 기능으로 **불가능**(공식 문서 어디에도 서브에이전트 전용 base URL 변수 없음).
- Claude Code는 모든 요청을 단일 base URL과 단일 인증 자격으로 보낸다. 서브에이전트 라우팅 시 차이가 나는 것은 HTTP body의 `model` 필드뿐이다.

따라서 분기 가능한 유일한 신호:

- 요청 body의 `"model": "..."` 필드. 프록시는 이 값으로 분기한다.
- 보조 신호로 `User-Agent`(Claude Code CLI), `x-api-key`/`Authorization` 헤더는 동일하므로 분기에 쓸 수 없다.

권장 구현:

1. `ANTHROPIC_BASE_URL=https://my-proxy/...`(메인+서브 모두 여기로 보냄)
2. 메인 세션 모델: Opus 별칭 → 프록시는 `claude-opus-4-7`을 보고 → Anthropic 직접 통과 (구독 인증 헤더는 Claude Code 클라이언트가 1P 흐름으로 보내는데, **`ANTHROPIC_BASE_URL`이 비-1P 호스트로 설정되면 OAuth 구독 흐름이 동작하지 않을 수 있음** — env-vars 페이지가 비-1P 호스트일 때 일부 기능 비활성화를 명시하고 있고, OAuth/구독은 `api.anthropic.com` 직결을 전제로 함).
3. 서브에이전트: `CLAUDE_CODE_SUBAGENT_MODEL=openrouter/deepseek-chat` 또는 `ANTHROPIC_CUSTOM_MODEL_OPTION`으로 등록한 ID → 프록시가 OpenRouter로 라우팅.

**중요한 모순(아래 §5 참조)**: 구독(OAuth) 인증과 `ANTHROPIC_BASE_URL` 프록시 경로는 일반적으로 양립하지 않는다.

## 4. ANTHROPIC_DEFAULT_*_MODEL 환경변수

model-config 페이지 verbatim 표:

> `ANTHROPIC_DEFAULT_OPUS_MODEL` — "The model to use for `opus`, or for `opusplan` when Plan Mode is active."
> `ANTHROPIC_DEFAULT_SONNET_MODEL` — "The model to use for `sonnet`, or for `opusplan` when Plan Mode is not active."
> `ANTHROPIC_DEFAULT_HAIKU_MODEL` — "The model to use for `haiku`, or background functionality"

> "must be full model names (or equivalent for your API provider), to control the model names that the aliases map to."

즉 별칭(`opus`/`sonnet`/`haiku`)이 무엇으로 해석되는지를 재정의하는 변수. 비-Anthropic ID도 "equivalent for your API provider"이므로 게이트웨이 ID를 넣을 수 있다. 단 사용자는 여전히 `/model`에서 별칭을 골라야 한다.

`ANTHROPIC_CUSTOM_MODEL_OPTION` (verbatim):

> "Model ID to add as a custom entry in the `/model` picker. Use this to make a non-standard or gateway-specific model selectable without replacing built-in aliases."
> "Claude Code skips validation for the model ID set in `ANTHROPIC_CUSTOM_MODEL_OPTION`, so you can use any string your API endpoint accepts."

→ 임의의 OpenRouter ID를 등록할 수 있는 유일한 검증-스킵 경로.

## 5. opusplan / 모순 / 미확인

`opusplan` (verbatim):

> "Special mode that uses `opus` during plan mode, then switches to `sonnet` for execution"
> "In plan mode — Uses `opus` for complex reasoning and architecture decisions"
> "In execution mode — Automatically switches to `sonnet` for code generation and implementation"
> "The plan-mode Opus phase runs with the standard 200K context window. The automatic 1M upgrade ... applies to the `opus` model setting and does not extend to `opusplan`."

해석: opusplan은 동일 프로세스 내에서 plan↔execute 전환 시 별칭이 바뀐다. `ANTHROPIC_DEFAULT_OPUS_MODEL`/`SONNET_MODEL`로 각각 무엇이 송신되는지를 제어 가능. 메인-서브 분리와는 다른 축이지만, 비용 절감용 plan/execute 분리에 그대로 활용 가능.

### 미확인 / 모순

1. **구독 인증 + `ANTHROPIC_BASE_URL` 양립성**: env-vars 페이지는 "When set to a non-first-party host, MCP tool search is disabled by default"라고만 언급. **OAuth 구독 흐름이 비-1P 호스트로도 라우팅되는지에 대한 명시적 공식 문서 없음**. 실무상 Pro/Max OAuth는 `api.anthropic.com` 직결 전제. → "메인은 Anthropic 구독 직접, 서브는 OpenRouter"를 단일 프로세스로 달성하려면 프록시가 메인 트래픽을 그대로 `api.anthropic.com`으로 패스스루(헤더 포함)하고 서브 트래픽만 OpenRouter로 분기해야 하며, OAuth 토큰까지 통과시킬 수 있어야 한다. **이는 비공식 영역**.
2. **frontmatter `model:`가 OpenRouter slash-ID(`vendor/name`)를 거부하는지**: 공식 문서에는 "full model ID"의 예시로 Anthropic 형태만 제시. `availableModels` 검증 우회 여부 미명시.
3. **GitHub issue #25546**: `CLAUDE_CODE_SUBAGENT_MODEL`이 명시적 `model:`을 가진 빌트인 에이전트(Explore=Haiku 고정 등)를 오버라이드하지 않는다는 사용자 보고. 공식 문서에 직접 확인되지 않음.
4. **per-invocation `model` 파라미터**: 서브에이전트 페이지가 우선순위 2번으로 명시하나, 그 파라미터를 호출자가 어떻게 전달하는지(메인 모델이 자동으로 결정)는 문서화되어 있지 않음.

### 실무 권고

- 메인 Opus 구독 + 서브 OpenRouter는 단일 Claude Code 프로세스에서는 비공식이며 인증 충돌 위험이 있음. 안전한 대안:
  - **방안 A(권장)**: 메인은 일반 Claude Code(Opus 구독, base URL 미설정), 서브 작업은 별도 CLI 호출(`claude` CLI를 `ANTHROPIC_BASE_URL=openrouter-proxy`로 실행)을 통해 외부 프로세스로 위임. Bash 도구로 호출.
  - **방안 B**: 모든 트래픽을 패스스루 프록시로 보내고 모델 ID로 분기. `ANTHROPIC_CUSTOM_MODEL_OPTION`으로 OpenRouter ID 등록 + `CLAUDE_CODE_SUBAGENT_MODEL`로 강제. 단 OAuth 구독은 API key 기반(API 크레딧 또는 콘솔)으로 전환 필요할 수 있음.
