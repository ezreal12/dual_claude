---
name: Anthropic+OpenRouter 분리 프록시 대안 비교
description: y-router/CCR/LiteLLM 등 분리 라우팅 프록시 비교 (구독 크레딧 호환성 중심)
type: reference
sources:
  - https://github.com/luohy15/y-router
  - https://github.com/musistudio/claude-code-router
  - https://github.com/musistudio/claude-code-router/blob/main/README.md
  - https://github.com/musistudio/claude-code-router/issues/482
  - https://github.com/BerriAI/litellm
  - https://docs.litellm.ai/docs/pass_through/anthropic_completion
  - https://docs.litellm.ai/docs/tutorials/claude_code_max_subscription
  - https://docs.litellm.ai/docs/tutorials/claude_non_anthropic_models
  - https://github.com/nielspeter/claude-code-proxy
  - https://github.com/maxnowack/anthropic-proxy
  - https://github.com/elusznik/open-claude-router
verified_at: 2026-04-28
---

## 결론 (어떤 도구가 가장 적합한가)

"Anthropic 직접 + OpenRouter 동시" 분기 라우팅을 **단일 프록시에서, 구독 크레딧(OAuth Pro/Max)을 살리면서** 구현하려는 경우, 현 시점(2026-04) 가장 적합한 선택지는 **LiteLLM**이다. LiteLLM만이 `forward_client_headers_to_llm_api: true` 옵션으로 클라이언트의 OAuth Authorization 헤더를 `api.anthropic.com`까지 그대로 통과시키는 패스스루 모드를 공식 지원한다. 동시에 동일 프록시 내에서 OpenRouter 등 다른 모델을 모델명 기준으로 라우팅할 수 있다.

**Claude Code Router(CCR)** 는 분기 라우팅 자체는 가장 깔끔하지만 (Anthropic 트랜스포머 + OpenRouter 트랜스포머 병행 가능), 다운스트림 인증이 **config의 `api_key` 전용**이라 구독 OAuth 토큰 전달이 공식 지원되지 않는다 (Issue #482가 미해결 Open 상태).

**y-router** 는 2026-01-11에 **archived** 되었고, OpenRouter 단방향 변환만 수행 — 분리 구조 자체가 불가능하다.

따라서:
- 구독 크레딧 보존이 최우선 → **LiteLLM**
- 단순 다중 프로바이더 라우팅 + API 키 사용 → **CCR**
- 가벼운 단일 바이너리 + Go 기반 + thinking 블록까지 지원 → **nielspeter/claude-code-proxy** (단, Anthropic 직접 패스스루 미지원)

## 비교표

| 항목 | y-router | Claude Code Router (CCR) | LiteLLM | nielspeter/claude-code-proxy |
|------|----------|--------------------------|---------|------------------------------|
| 저장소 | luohy15/y-router | musistudio/claude-code-router | BerriAI/litellm | nielspeter/claude-code-proxy |
| 별 수 | 384 | 33.1k | 45k | 31 |
| 최신 활동 | **2026-01-11 archived** | 활발 (33k stars) | v1.83.14 (2026-04-27) | v1.3.0 (2025-11-24) |
| 분기 라우팅 (Anthropic 직접 + OpenRouter 동시) | 불가 (단방향 변환만) | 가능 (트랜스포머 조합) | 가능 (passthrough + 모델 라우팅) | 부분 (OpenRouter/OpenAI/Ollama만, Anthropic 직접 X) |
| Anthropic 네이티브 패스스루 | 없음 | "Anthropic" 트랜스포머로 원본 보존 | `/anthropic` 패스스루 엔드포인트 (네이티브 포맷, 무변환) | 없음 |
| 구독 크레딧(OAuth Pro/Max) | N/A | **미지원** (Issue #482 Open) | **지원** (`forward_client_headers_to_llm_api: true`) | 미지원 (Anthropic 백엔드 자체 없음) |
| 설치 복잡도 | Cloudflare Worker 배포 (낮음) | `npm i -g @musistudio/claude-code-router` (낮음) | `uv tool install 'litellm[proxy]'` + config.yaml (중간) | Go 빌드/`make install` (낮음) |
| Tool use | OpenRouter 경유 | tooluse 트랜스포머 제공 | 명시 한계 없음 | 완전 지원 (tool_use↔tool_result 매핑) |
| MCP | Claude Code에서 그대로 동작 (proxy는 forward만) | 동일 | 별도 튜토리얼 존재 | 완전 지원 |
| Thinking 블록 | OpenRouter "Anthropic Skin" 의존 | reasoning 트랜스포머 | VertexAI 패스스루는 `prompt-caching-scope-2026-01-05` 헤더 호환성 이슈 존재 | 명시 지원 (UI hiding 포함) |

## 각 프록시 상세

### y-router

- 저장소: `luohy15/y-router`, 384 stars, **2026-01-11 archived**.
- 동작: Cloudflare Worker. Anthropic `/v1/messages` 포맷을 OpenAI Chat Completions로 변환 후 OpenRouter로 전달. 응답 역변환.
- 분리 구조: **미지원**. 단방향 변환 프록시. README 자체가 "Anthropic 모델 사용이 잦으면 claude-relay-service를 권장"이라고 명시.
- 구독 호환성: 해당 없음 (Anthropic 직접 경로 자체가 없음).
- 결론: 분리 구조 후보에서 **제외**.

### Claude Code Router (CCR)

- 저장소: `musistudio/claude-code-router`, 33.1k stars, 매우 활발.
- 설치: `npm install -g @musistudio/claude-code-router`, `~/.claude-code-router/config.json`, `ccr code`로 기동.
- 분리 라우팅: **지원**. 시나리오 키(`default`, `background`, `think`, `longContext`, `webSearch`, `image`) 또는 사용자 정의 router 스크립트로 모델별 분기. "Anthropic" 트랜스포머가 원 요청/응답을 보존하므로 `api.anthropic.com` 직결 가능. 동일 config에서 OpenRouter 트랜스포머 프로바이더와 공존 가능.
- **결정적 한계**: 다운스트림 인증이 프로바이더별 `api_key` 필드 전용. 환경변수 보간(`$VAR_NAME`)은 가능하나 **사용자 OAuth/구독 토큰 forward 미지원**. 관련 기능 요청 Issue #482("Combining Pro/Max Subscription Access with API Keys in CCR")는 **Open, 응답 없음** 상태.
- Tool use/Thinking: 전용 트랜스포머(`tooluse`, `reasoning`) 제공.
- MCP: Claude Code 자체 기능이므로 proxy 패스스루 모드에서 정상 동작.

### LiteLLM

- 저장소: `BerriAI/litellm`, 45k stars, v1.83.14.rc.1 (2026-04-27 릴리스). 가장 활발한 OSS LLM 게이트웨이.
- 설치: `uv tool install 'litellm[proxy]'` + `config.yaml` + `litellm --config ...`. 중간 복잡도(가상 키, 마스터 키, UI 대시보드).
- 분리 라우팅 — **두 가지 메커니즘**:
  1. **Anthropic 패스스루 엔드포인트** (`LITELLM_PROXY_BASE_URL/anthropic`): "call provider-specific endpoint, in native format (no translation)". `ANTHROPIC_BASE_URL=http://0.0.0.0:4000/anthropic`로 설정하면 Claude Code 요청이 그대로 `api.anthropic.com`까지 전달됨.
  2. **통합 `/v1/messages` 엔드포인트**: 모델명 기준으로 OpenRouter/Bedrock/Vertex/OpenAI 등으로 변환 라우팅.
- **구독 크레딧 호환성**: **명시 지원**. `general_settings.forward_client_headers_to_llm_api: true` 설정 시 클라이언트 Authorization 헤더(Claude Code의 OAuth 토큰)를 그대로 Anthropic으로 forward → Pro/Max 구독으로 차감. 공식 튜토리얼 `Using Claude Code Max Subscription` 존재.
- 한계: VertexAI 패스스루에서 `anthropic-beta: prompt-caching-scope-2026-01-05` 헤더 호환성 버그 보고됨 (Issue #19984, 2026-01). Anthropic 직결에는 영향 없음.

### 기타

- **maxnowack/anthropic-proxy**: Anthropic→OpenAI 변환 후 OpenRouter 전달. y-router와 유사한 단방향 변환. 분리 구조 미지원.
- **nielspeter/claude-code-proxy**: Go 기반 경량 HTTP 프록시. OpenRouter/OpenAI Direct(GPT-5)/Ollama 지원, 모델명 패턴 매칭("opus"/"sonnet"/"haiku") 자동 라우팅. tool_use↔tool_result, thinking 블록 완전 지원. 단, **Anthropic 백엔드 자체를 미지원**하므로 본 비교의 분리 구조에는 부적합.
- **elusznik/open-claude-router**, **JulesMellot/Claude-Code-openrouter-proxy**: 모두 OpenRouter 단일 변환 프록시. 분리 구조 미지원.
- **rynfar/meridian**: Claude Max OAuth 토큰을 Anthropic SDK로 브리지하여 OpenCode/Aider/Cline 등 서드파티 도구가 Max 구독을 사용하게 해주는 별도 프록시. Claude Code 자체보다는 다른 클라이언트용이지만, OAuth 패스스루 패턴의 참고 사례.

## 추천

**1순위: LiteLLM** — 분리 라우팅 + 구독 크레딧 보존이라는 두 요구를 동시에 만족하는 유일한 도구. 단일 프록시에서:
- `/anthropic` 패스스루로 OAuth 헤더를 forward → Pro/Max로 Anthropic 모델 호출
- `/v1/messages` 통합 엔드포인트로 OpenRouter 변환 라우팅
- 가상 키, 사용량 추적, 폴백 등 운영 기능 포함

**2순위: CCR** — 구독 크레딧이 불필요하고 모든 트래픽을 API 키로 처리해도 무방하다면 가장 단순. 트랜스포머 시스템이 명료하고 커뮤니티가 크다. 단, OAuth 토큰 forward는 직접 패치 필요.

**비추천: y-router** — archived. 신규 채택하지 말 것.

**고려할 트레이드오프**:
- LiteLLM은 Python proxy 운영 부담(프로세스 관리, 가상 키)이 추가됨.
- CCR은 향후 Issue #482가 머지되면 1순위로 올라설 수 있음 — 정기 모니터링 권장.
- VertexAI 경유 시 LiteLLM `prompt-caching-scope-2026-01-05` 베타 헤더 이슈 확인 필요 (Anthropic 직결만 쓴다면 무관).
