# 작업 이력

## 2026-08-23
- **MiniMax 모드 추가 (z.ai와 동급 3번째 provider) + 부수 버그 2건 수정**
  - 조사: MiniMax 공식 Anthropic 호환 엔드포인트(`platform.minimax.io`) 확인. 1M 컨텍스트는 `MiniMax-M3[1m]`뿐 (M2/M2.1/M2.5는 전부 ~200K). `/anthropic` 엔드포인트가 컨텍스트 창을 200K로 잘못 보고하는 버그 확인([MiniMax-AI/MiniMax-M2.7#46](https://github.com/MiniMax-AI/MiniMax-M2.7/issues/46)) → `CLAUDE_CODE_AUTO_COMPACT_WINDOW=1000000`으로 클라이언트 강제
  - 사용자와 논의 후 결정: 3슬롯 모두 `MiniMax-M3[1m]` 균일 매핑 (비용 최적화 혼합은 `CLAUDE_CODE_AUTO_COMPACT_WINDOW`가 세션 전역 설정이라 다른 슬롯이 실제 컨텍스트 초과로 API 에러날 위험 있어 기각), 중국 리전(`api.minimaxi.com`) 미지원 (사용자의 Max 구독이 국제 플랫폼 확인됨)
  - `bin/dcswitch`(bash) + `bin/dcswitch.ps1`(PS1) 양쪽에 동일하게 구현: `minimax` 명령, `set-key minimax`, `list-models minimax`, status 표시, MANAGED_KEYS에 `CLAUDE_CODE_AUTO_COMPACT_WINDOW` 추가
  - **덤으로 발견/수정한 기존 버그 1**: z.ai 모드에 `ANTHROPIC_CUSTOM_MODEL_OPTION`이 빠져있던 걸(지난 턴 발견) 이번에 실제로 고침 (openrouter는 있었음) — 같은 클래스의 cycling-loop 위험 제거
  - **덤으로 발견/수정한 기존 버그 2**: `cmd_status`의 jq 필터가 연산자 우선순위 문제로 z.ai/minimax 모드에서 크래시하던 것 발견 및 수정 (`.key | A or .key == B` → `(.key | A) or .key == B`)
  - **덤으로 발견/수정한 기존 버그 3**: PowerShell `$Rest`가 인자 0개일 때 `$null`로 바인딩되어 `dcswitch zai`/`openrouter`를 인자 없이 실행하면 strict-mode 크래시하던 것 발견 및 수정 (스크립트 진입점에서 `@()`로 정규화)
  - 검증: 실제 Windows 11 PC에서 bash(jq winget 설치) + PS1 양쪽 sandbox로 전 모드 순환(claude→zai→minimax→openrouter→minimax→claude) 실행 검증, 잔여 env 누출 없음 확인
  - `tests/test_dcswitch.sh`에 신규 케이스 13개 추가 (minimax 7개, z.ai CUSTOM_MODEL_OPTION 회귀 1개, status 크래시 회귀 2개 등) — 53케이스 중 47 PASS, 나머지 6은 chmod 600 검증(Windows Git Bash/NTFS 환경 한계, 로직과 무관 — 사전에 존재하던 제약)
  - README.md 전체 갱신 (모드 전환/기본값/별칭/키관리/동작원리/파일위치/알려진제약/테스트 섹션)
  - 상세: `.learnings/LEARNINGS.md` LRN-20260823-001(jq 우선순위), LRN-20260823-002(PS null $Rest)

## 2026-08-18 (2)
- **Claude Desktop 앱 미지원으로 확정 + README 수정 + PATH 영구 등록**
  - 사용자 결정: Desktop 앱 내장 Claude Code(에이전트 모드) 지원 시도는 중단. `settings.json`을 dcswitch가 정확히 써도 Desktop 앱이 provider-routing env를 자체 관리·override하는 것으로 확인되어 반영 안 됨(GitHub headroomlabs-ai/headroom#869 근거) — 앞으로 dcswitch는 **터미널에서 실행하는 `claude` CLI 전용**으로 문서화
  - `README.md` 수정: Windows 섹션에 `dcswitch.cmd` 명시 필수 안내(PowerShell이 확장자 없는 `dcswitch` 입력 시 `.cmd`보다 `.ps1`을 먼저 찾아 기본 실행 정책에 막히는 문제), PATH 영구 등록 명령 추가, Claude Desktop 앱 미지원 경고를 상단·Windows 섹션·알려진 제약 3곳에 명시
  - 이 PC의 User PATH에 `bin\` 디렉토리 영구 등록 (`[Environment]::SetEnvironmentVariable(...,"User")`) — 새 터미널부터 `dcswitch.cmd` 그대로 사용 가능
  - 상세: `.learnings/LEARNINGS.md` LRN-20260818-001, 이전 턴 웹 검색 근거([headroomlabs-ai/headroom#869](https://github.com/headroomlabs-ai/headroom/issues/869))

## 2026-08-18
- **Windows 11 호환성 검토 + `$Args` 파라미터명 충돌 버그 수정**
  - 실제 Windows 11 PC(PowerShell 5.1.26100.9168)에서 sandbox `$env:USERPROFILE`로 `dcswitch.ps1` 전 경로 실행 검증
  - 발견: `Parse-ModeArgs`/`Invoke-OpenRouter`/`Invoke-Zai`/`Set-ApiKey`/`List-Models` 5개 함수가 파라미터명을 PowerShell 자동 변수 `$Args`와 충돌시켜, 모든 CLI 플래그(`--opus-model`/`--sonnet-model`/`--haiku-model`/`--model`/`--key`)가 조용히 무시되는 버그 확인
  - 수정: 5개 함수 + 호출부 전부 `$Args` → `$ArgList`로 변경
  - 재검증: set-key(zai/openrouter) --key 플래그, zai/openrouter --opus-model 등 슬롯 플래그, status, list-models 위치 인자, claude 복귀까지 전부 정상 동작 확인 (EXIT=0)
  - 상세: `.learnings/LEARNINGS.md` LRN-20260818-001

## 2026-06-18
- **deepseek cycling loop 원인 파악 + 수정** (commit `43a96c4`)
  - 근본 원인: `ANTHROPIC_CUSTOM_MODEL_OPTION`이 `apply_openrouter_env()`에서 설정되지 않아 Claude Code가 비-Anthropic 모델 ID 검증 실패 → cycling loop
  - bash + PS 양쪽 apply 함수에 `ANTHROPIC_CUSTOM_MODEL_OPTION = $opus` 추가
  - `deepseek-v4-flash` / `deepseek-v4-pro` 별칭 추가 (bash + PS)
  - 인터랙티브 메뉴 Opus 선택지에 `deepseek/deepseek-v4-flash` 추가
  - 신규 테스트 3개 추가: `or_alias_deepseek_flash`, `or_custom_model_option_set`, `or_deepseek_full_cycle`
  - 최종: 43/43 PASS

## 2026-04-30
- **OpenRouter 모드에 GLM 별칭 + 번호 메뉴 인터랙티브 선택 추가** (commit `82446be`)
  - `resolve_model` / `Resolve-Model`: `glm-5-turbo`, `glm-4.7`, `glm-4.7-flash` 별칭 추가
  - `prompt_slot_menu` / `Read-SlotMenu`: 슬롯별 번호 메뉴 (Opus/Sonnet/Haiku 각기 다른 3선택지)
  - `is_interactive()` 헬퍼: `DCSWITCH_FORCE_INTERACTIVE=1`으로 테스트 하네스에서 인터랙티브 경로 강제 진입 가능
  - `list-models` 출력에 새 별칭 및 메뉴 선택지 반영
  - TDD: RED 8개 추가 → 구현 → 40/40 PASS

- **z.ai 모드 기본 모델을 서버 라우팅 → 명시 기본값으로 변경** (commit `b8e7b28`)
  - 배경: z.ai 서버 사이드 라우팅은 GLM-4.7 반환, GLM-5.1 아님 (z.ai 공식 문서로 검증)
  - z.ai 공식 권장 매핑 적용: Opus=`glm-5.1`, Sonnet=`glm-5-turbo`, Haiku=`glm-4.5-air`
  - bash + PS1 양쪽에 `ZAI_DEFAULT_OPUS/SONNET/HAIKU` 상수 추가
  - 비인터랙티브 폴백 및 인터랙티브 프롬프트 기본값 모두 업데이트
  - TDD: RED 테스트 4개 추가 → 구현 → 32/32 PASS

## 2026-04-29
- **dcswitch에 z.ai 모드 추가 + 슬롯별 매핑 + Windows 포팅** (commits `016ac68`, `7612684`, `3c31071`, `baaa6fe`)
  - `dcswitch zai` 신규: z.ai 공식 `claude_code_zai_env.sh`와 동등한 4개 env(`ANTHROPIC_BASE_URL`, `ANTHROPIC_AUTH_TOKEN`, `API_TIMEOUT_MS`, `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`) 설정 + 빈 슬롯 시 `ANTHROPIC_DEFAULT_*_MODEL` **부재**(서버 사이드 라우팅)
  - 슬롯별 매핑: `--opus-model` / `--sonnet-model` / `--haiku-model` (openrouter/zai 공통)
  - OpenRouter 기본값: Opus `z-ai/glm-5.1`, Sonnet `anthropic/claude-sonnet-4.6`, Haiku `z-ai/glm-4.5-air`
  - 레거시 `--model`은 호환 유지 + deprecation warning
  - Windows: `bin/dcswitch.ps1` (PowerShell 5+) + `bin/dcswitch.cmd` 래퍼. 환경에 PS 없어 정적 검토만; Windows 자체 검증 필요
  - 테스트 24/24 PASS (RED 8개 추가 → GREEN으로 전환 + 기존 status 출력 형식 변경 반영)
  - 디자인 문서: `docs/plans/2026-04-29-zai-and-windows-port.md`
- **dcswitch.ps1 strict-mode 빈 객체 버그 핫픽스** (이 세션)
  - Windows 첫 실행 시 빈 `settings.json`(`{}`)에서 `.PSObject.Properties.Name -contains` 패턴이 strict-mode v3 + 0속성 PSCustomObject 조합으로 throw → `Test-HasProperty` 헬퍼 도입 + 8개 호출지점 일괄 치환
  - 정적 트레이싱으로 원래 실패 경로 통과 확인. Pester/Windows 러너 부재 → 사용자 환경 재실행 검증 필요
  - 상세: `.learnings/LEARNINGS.md` LRN-20260429-001

## 비직관적 발견
- z.ai의 권장 매핑을 동적으로 받아오는 공개 API는 **존재하지 않음**. `/api/anthropic/...` 게이트웨이가 미정의 경로에도 HTTP 200 + JSON `{"code":500,"msg":"404 NOT_FOUND"}`를 반환하므로 endpoint 존재 검증 시 본문까지 확인해야 함.
- z.ai 공식 install 스크립트는 의도적으로 모델 매핑을 설정하지 않음 — 매핑은 z.ai 서버 사이드 라우팅에 위임. 클라이언트가 명시 매핑하면 새 모델 출시 시 자동 반영이 끊김.
