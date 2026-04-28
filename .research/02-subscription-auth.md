---
name: 구독 크레딧 인증 메커니즘
description: Claude Code 구독 인증 흐름과 프록시 경유 시 크레딧 유지 가능 여부
type: reference
sources:
  - https://code.claude.com/docs/en/authentication
  - https://support.claude.com/en/articles/11145838-using-claude-code-with-your-pro-or-max-plan
  - https://github.com/anthropics/claude-code/issues/23022
  - https://github.com/anthropics/claude-code/issues/48011
  - https://github.com/anthropics/claude-code/issues/22992
  - https://github.com/rynfar/meridian
  - https://aihackers.net/posts/anthropic-claude-code-oauth-policy-feb-2026/
  - https://kersai.com/anthropic-killed-third-party-claude-access-heres-every-workaround-that-still-works/
  - https://winbuzzer.com/2026/02/19/anthropic-bans-claude-subscription-oauth-in-third-party-apps-xcxwbn/
  - https://www.theregister.com/2026/02/20/anthropic_clarifies_ban_third_party_claude_access/
verified_at: 2026-04-28
---

## 결론 (한 문장)

Claude Code Pro/Max 구독은 **OAuth 토큰**으로 인증되며, `ANTHROPIC_BASE_URL`을 자체 프록시로 돌려서 OAuth 토큰을 그대로 통과시키는 방식은 **2026-02-20 약관 개정 + 2026-04-04 서버측 강제로 명시적으로 금지·차단**되었기 때문에 "구독 크레딧으로 청구되도록 프록시를 끼우는 구조"는 ToS 위반이며 동작도 보장되지 않는다.

## 1. 구독 인증 메커니즘

공식 문서(`code.claude.com/docs/en/authentication`)에 따라 Claude Code의 인증 우선순위는 다음과 같다(상위가 우선):

1. Cloud provider creds (`CLAUDE_CODE_USE_BEDROCK/VERTEX/FOUNDRY`)
2. `ANTHROPIC_AUTH_TOKEN` → `Authorization: Bearer ...` 헤더 (LLM 게이트웨이용)
3. `ANTHROPIC_API_KEY` → `X-Api-Key` 헤더 (Console API 키)
4. `apiKeyHelper` 스크립트 출력
5. `CLAUDE_CODE_OAUTH_TOKEN` (`claude setup-token`으로 발급한 1년짜리 장기 OAuth 토큰)
6. **`/login`으로 받은 구독 OAuth 자격증명 (Pro/Max/Team/Enterprise 기본)**

`/login`은 브라우저 OAuth 플로우를 열고, 자격증명은 macOS 키체인 또는 `~/.claude/.credentials.json`(0600)에 저장된다. 저장 파일에는 `subscriptionType: "max"` 같은 필드가 들어 있다(이슈 #23022 확인).

`claude setup-token`은 같은 OAuth 플로우를 거쳐 `inference-only` 스코프의 1년 토큰을 발급해 콘솔에 출력한다(저장하지 않음). Remote Control 세션은 이 토큰으로 만들 수 없다. Bare 모드(`--bare`)는 이 토큰을 읽지 않는다.

요약: **구독 크레딧 = Anthropic OAuth 토큰**. API 키와는 별도 인증 경로이다.

## 2. 기본 엔드포인트

- 추론(messages 등) 기본 베이스 URL: `https://api.anthropic.com` (이슈 #48011에서 `BASE_API_URL`로 하드코딩 언급).
- OAuth/관리 엔드포인트(약 30개, `/api/oauth/*`, `/api/claude_code/*`, `/v1/sessions/*`, `/v1/mcp_servers`, 이벤트 로깅)는 **항상 `api.anthropic.com`로 하드코딩**되어 `ANTHROPIC_BASE_URL`을 무시한다.
- `CLAUDE_CODE_CUSTOM_OAUTH_URL`이 존재하지만 Anthropic 소유 도메인 화이트리스트로 제한되어 임의 프록시는 받지 않는다.

즉 추론 엔드포인트만 `ANTHROPIC_BASE_URL`로 우회 가능하며, OAuth 갱신/세션은 항상 anthropic 본사로 직접 간다.

## 3. 프록시 경유 시 OAuth 통과 가능성

기술적 동작:
- `ANTHROPIC_BASE_URL`을 설정하면 추론 트래픽은 그 URL로 흐른다.
- 그러나 이슈 #23022에 따르면 **`ANTHROPIC_BASE_URL`이 OAuth/구독 자격증명보다 우선**되어 silently override한다. 사용자가 Pro/Max 로그인되어 있어도 요청은 그 베이스 URL로 가고 본사 api.anthropic.com이 아니므로 구독 청구가 일어나지 않는다.
- 우선순위 표상 OAuth는 가장 낮음(6순위). `ANTHROPIC_AUTH_TOKEN`(2순위)이나 `ANTHROPIC_API_KEY`(3순위)가 환경에 있으면 OAuth는 사용되지 않는다.

이론적으로 프록시가 단순 패스스루(bearer 헤더 그대로 전달)여서 결국 `api.anthropic.com`로 OAuth 토큰이 전달되면 토큰 자체는 유효해 보일 수 있다. 그러나:

- 2026-01-09부터 Anthropic이 서버측 검증을 도입해 "공식 Claude Code 바이너리에서 온 OAuth 세션"인지를 확인한다(kersai/winbuzzer 보도).
- 2026-04-04 강제 시행 이후 비공식 클라이언트의 OAuth 토큰은 **거부**된다. 검출 메커니즘 세부(User-Agent, 핑거프린트, 바이너리 시그니처 등)는 비공개지만, 결과적으로 인증 레이어에서 토큰이 reject된다.
- Meridian처럼 "공식 Claude Code SDK의 `query()`를 그대로 호출"하는 프록시는 SDK 내부 OAuth 흐름을 사용하므로 일부 사례에서 동작했지만, Anthropic ToS는 "Agent SDK 포함 어떤 third-party 도구도 금지"라고 2026-02 개정에서 명시했다 — 즉 SDK 래핑조차 약관 위반.

결론: 프록시가 OAuth 토큰을 통과시켜도, (a) 약관상 금지이고 (b) 서버측 강제로 거부될 수 있어 신뢰 가능한 청구 경로가 아니다.

## 4. ToS 관점

- 2026-02-20 Anthropic Consumer Terms 개정: "Claude Free/Pro/Max 계정으로 발급된 OAuth 토큰을 다른 제품·도구·서비스(Agent SDK 포함)에서 사용하는 것은 허용되지 않으며 Consumer Terms 위반에 해당한다."
- 2026-04-04: 구독 쿼터가 third-party 도구를 더 이상 커버하지 않음. Pro($20)/Max($200) 쿼터는 공식 Claude Code CLI, claude.ai, Desktop만 적용.
- Anthropic이 차단 대상으로 든 사례: OpenClaw, OpenCode, 기타 "Claude Code 바이너리인 척 헤더를 위조하는 도구".
- 합법 경로: 공식 Claude Code CLI 사용, API 키(별도 종량제 과금), Bedrock/Vertex/Foundry, SSH로 원격 공식 바이너리 실행.

따라서 사용자의 목표("구독 크레딧을 그대로 활용하면서 일부 요청만 OpenRouter로 라우팅") 중 "구독 크레딧 활용" 부분을 자체 프록시 경유로 달성하는 것은 **약관 위반이며 기술적으로도 차단 대상**이다.

## 5. 미확인/모순되는 부분

- Anthropic이 "공식 Claude Code 바이너리"를 정확히 어떻게 식별하는지(User-Agent, TLS fingerprint, 서명된 JWT 클레임, 세션 발급 시점의 클라이언트 메타데이터 등)는 공식 문서/코드에서 비공개. 보도는 "헤더 위조 차단" 수준만 언급.
- 공식 Claude Code가 `ANTHROPIC_BASE_URL`로 요청을 보낼 때 **구독 OAuth 토큰을 헤더에 실어주는지**는 직접 코드 확인이 필요. 인증 우선순위 표는 OAuth보다 `ANTHROPIC_AUTH_TOKEN`/`API_KEY`가 위라서, 일반적 사용에서는 OAuth가 BASE_URL로 새어 나가지 않을 가능성이 높음(이슈 #23022에서도 OAuth 토큰 노출 자체보다 "404 model not found" 식 오작동을 문제삼음).
- 공식 Claude Code 자체가 자식 프로세스로 `claude`를 호출하는 형태(예: 사용자 자신의 머신에서 공식 CLI를 라우팅 레이어로 사용하고, 그 안에서 일부 요청만 OpenRouter API 키로 분기)는 ToS상 명시 위반은 아님 — 다만 현재 보고서 범위 밖.
