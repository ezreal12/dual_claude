---
name: y-router 저장소 현황
description: luohy15/y-router 프로젝트의 활성도/라우팅 로직/제약사항 검증
type: reference
sources:
  - https://github.com/luohy15/y-router
  - https://api.github.com/repos/luohy15/y-router
  - https://raw.githubusercontent.com/luohy15/y-router/main/README.md
  - https://raw.githubusercontent.com/luohy15/y-router/main/index.ts
  - https://raw.githubusercontent.com/luohy15/y-router/main/formatRequest.ts
  - https://api.github.com/repos/luohy15/y-router/issues?state=all
verified_at: 2026-04-28
---

# y-router 저장소 현황 검증

## 1. 활성도 (현재 상태: ARCHIVED)

- **archived: true** (GitHub API `archived` 필드 확인)
- **마지막 push**: 2026-01-11T16:31:13Z
- **archive 시점**: 2026-01-11 (push 시점과 동일, README 추가와 함께 보관됨)
- **별 수**: 384
- **포크**: 64
- **이슈**: open 8개, 가장 최근 이슈는 2025-11-21 (#22 "Added support for reasoning")
- **README 상단 deprecation 메시지**: "This project is archived. OpenRouter now provides an official integration for Claude Code."

→ 더 이상 유지보수되지 않음. 메인테이너가 OpenRouter 공식 Claude Code 통합으로 이전을 권장.

## 2. 라이선스

**MIT License** (GitHub API 및 LICENSE 파일 확인)

## 3. 동작 방식 — "분기 라우팅"은 사실인가?

**결론: y-router는 "Anthropic vs OpenRouter" 분기 라우팅을 하지 않습니다.** 모든 `/v1/messages` 요청을 OpenRouter 한 곳으로만 전달합니다.

### 실제 코드 (index.ts):
```ts
const baseUrl = env.OPENROUTER_BASE_URL || 'https://openrouter.ai/api/v1';
const openaiResponse = await fetch(`${baseUrl}/chat/completions`, { ... });
```

- 엔드포인트: `/v1/messages` (Anthropic 포맷) 수신 → OpenAI Chat Completions 포맷으로 변환 → OpenRouter로 forward → Anthropic 포맷으로 역변환하여 반환
- **모델 ID prefix(`claude-*` vs `openrouter/*`)에 따라 도착지를 분기하는 코드는 존재하지 않음.** 전부 OpenRouter로 감.

### 모델 ID 매핑 (formatRequest.ts의 `mapModel`):
요청에 들어온 Anthropic 형식 모델명을 OpenRouter 모델명으로 **재작성**하는 로직만 있음:
- 모델명에 `haiku` 포함 → `anthropic/claude-3.5-haiku`
- 모델명에 `sonnet` 포함 → `anthropic/claude-sonnet-4`
- 모델명에 `opus` 포함 → `anthropic/claude-opus-4`
- 이미 `/`가 포함된 ID(예: `moonshotai/kimi-k2`)는 그대로 통과

즉 `claude-sonnet-4-20250514` 같은 요청도 결국 OpenRouter의 `anthropic/claude-sonnet-4`로 가며, **Anthropic 직결 경로는 없음**.

## 4. 사용자 가설 ("구독 크레딧 그대로 활용 + 일부만 OpenRouter로") 검증

**호환되지 않습니다.**

- y-router는 사용자의 Claude Pro/Max 구독 크레딧을 사용하지 않음. 인증은 `X-Api-Key` 또는 `Authorization` 헤더로 들어온 키를 그대로 OpenRouter에 전달함 (사용자 자신의 OpenRouter API 키 필요).
- 환경변수 설정: `ANTHROPIC_BASE_URL`을 라우터로 바꾸고 `ANTHROPIC_API_KEY`에 OpenRouter 키를 넣음 → Claude Code가 모든 호출을 라우터에 보냄 → 전부 OpenRouter 과금.
- 즉 이 패턴은 "Anthropic 구독을 우회/혼합"하는 게 아니라 "Anthropic API 키를 OpenRouter 키로 완전히 대체"하는 방식.
- README에도 "intensive usage exceeding $200"의 경우 `claude-relay-service`를 권장한다고 명시되어 있으나, y-router 자체는 구독 크레딧 활용 메커니즘 없음.

## 5. 알려진 제한 / 이슈

- **Tool use**: `formatRequest.ts`에 `validateOpenAIToolCalls` 함수 존재. tool_calls와 tool 메시지의 즉시 인접 시퀀스를 강제하고, orphan tool_call/tool 메시지를 제거함. 즉 변환 과정에서 일부 도구 호출이 누락될 수 있음.
- **MCP**: README에 MCP 언급 없음. 이슈 #16에서 "이걸 MCP로 패키징할 수 있느냐"는 질문이 있을 뿐, MCP 호환성 보장 코드는 없음. y-router는 단순히 Anthropic Messages API 프록시이므로 Claude Code의 MCP 클라이언트 동작 자체에는 영향을 주지 않으나, 구독 크레딧과는 무관.
- **인증 헤더 이슈**: #14 "ANTHROPIC_API_KEY doesn't work but ANTHROPIC_AUTH_TOKEN works" — 일부 환경에서 키 헤더 처리 미해결.
- **모델 자동 매핑 이슈**: #15 "Router auto using claude sonnet 4" — `mapModel`이 의도와 달리 sonnet으로 강제 매핑하는 보고.
- **405 에러**: #17 일부 프로바이더 변경 시 응답 처리 실패.
- 위 이슈들 모두 archived 상태에서 미해결.

## 6. 모델 ID 분기 규칙 요약

| 입력 모델 ID 패턴 | y-router 동작 | 도착지 |
|-----|-----|-----|
| `*haiku*` | `anthropic/claude-3.5-haiku`로 재작성 | OpenRouter |
| `*sonnet*` | `anthropic/claude-sonnet-4`로 재작성 | OpenRouter |
| `*opus*` | `anthropic/claude-opus-4`로 재작성 | OpenRouter |
| `provider/model` (슬래시 포함) | 그대로 통과 | OpenRouter |
| 그 외 | (확인 안됨 — 코드 일부만 노출. 폴백 동작은 직접 검증 필요) | OpenRouter |

**Anthropic 본가로 분기되는 패턴은 존재하지 않음.**

## 7. 핵심 결론

1. y-router는 **archived** 상태이며 메인테이너가 OpenRouter 공식 통합으로 이전 권장.
2. 사용자가 가정한 "어떤 요청은 Anthropic, 어떤 요청은 OpenRouter로 분기" 동작은 **이 저장소에 구현되어 있지 않음**. 100% OpenRouter로 forward.
3. **Claude Code 구독 크레딧을 그대로 쓰면서 일부만 OpenRouter로 빼는 구조는 y-router로 달성 불가능.** y-router 사용 시점에 Claude Code의 모든 호출은 OpenRouter 키로 결제됨.
4. 만약 "구독 크레딧 + 일부 OpenRouter" 분기 라우팅이 진짜 목표라면 y-router를 포크하여 `mapModel` 위에 `if (model.startsWith('claude-'))` 분기로 `https://api.anthropic.com`에 직접 보내는 로직을 추가해야 함. 단, Anthropic OAuth 토큰(Claude Code 구독 토큰)을 어떻게 획득/사용할지는 별도 과제이며 ToS 위험이 있음 (확인 안됨).
