---
name: .claude 디렉토리 이식성 패턴
description: dual_claude 환경을 다른 프로젝트로 이식하기 위한 표준 디렉토리/설정 가이드
type: reference
sources:
  - https://code.claude.com/docs/en/settings
  - https://code.claude.com/docs/en/env-vars
  - https://code.claude.com/docs/en/sub-agents
  - https://code.claude.com/docs/en/hooks
  - https://code.claude.com/docs/en/slash-commands
  - https://github.com/anthropics/claude-code/issues/8500
verified_at: 2026-04-28
---

## 결론 (이식 가능 / 이식 불가 / 환경별 분리)

| 항목 | 분류 | 위치 |
|---|---|---|
| `.claude/agents/*.md` (서브에이전트) | 이식 가능 | 프로젝트 또는 `~/.claude/agents/` |
| `.claude/commands/*.md` (슬래시 커맨드) | 이식 가능 | 프로젝트 또는 `~/.claude/commands/` |
| `.claude/skills/*/SKILL.md` | 이식 가능 | 프로젝트 또는 `~/.claude/skills/` |
| `.claude/hooks/*.sh` (스크립트 본체) | 이식 가능 (단, `$CLAUDE_PROJECT_DIR` 사용) | 프로젝트 |
| `.claude/settings.json` (hooks/permissions/env 비밀 제외) | 이식 가능 | 프로젝트 (커밋) |
| `.claude/settings.local.json` | 이식 불가 (gitignore) | 사용자 로컬만 |
| `ANTHROPIC_AUTH_TOKEN` (API 키) | 환경별 분리 | `~/.claude/settings.json` 또는 shell rc |
| `ANTHROPIC_BASE_URL` | 호스트별 (개인 환경) | `~/.claude/settings.json` 권장 |
| `CLAUDE_CODE_SUBAGENT_MODEL` | 프로젝트별 의도 가능 | `.claude/settings.json` env |
| y-router/CCR 프록시 프로세스 | 호스트당 1개로 충분 | systemd / pm2 등 |

## 1. settings.json 우선순위

공식 문서 명시 우선순위 (높음 → 낮음):

1. **Managed** (엔터프라이즈, 변경 불가)
2. **Command line arguments**
3. **Local** = `.claude/settings.local.json` (gitignore 권장)
4. **Project** = `.claude/settings.json` (커밋 대상)
5. **User** = `~/.claude/settings.json`

배열 값(`permissions.allow`, `hooks` 등)은 **연결되어 중복 제거**되며, 스칼라/객체는 상위 스코프가 덮어씁니다. `/status` 명령으로 활성 소스를 확인할 수 있습니다.

설정 변경 후 새 터미널 세션이 필요합니다. v2.0.1 이후 `settings.json` 값이 환경변수보다 우선합니다 (issue #8500).

## 2. 이식 가능 항목 (그대로 복사)

### `.claude/agents/<name>.md`
프로젝트 또는 사용자 스코프 둘 다 가능. 프론트매터(`name`, `description`, `tools`, `model`)만 사용한다면 경로 의존성이 없어 **다른 프로젝트로 그대로 복사 가능**. 동일 이름은 프로젝트가 사용자보다 우선.

### `.claude/commands/<name>.md`
공식 문서: "Custom commands have been merged into skills." `.claude/commands/foo.md`와 `.claude/skills/foo/SKILL.md`가 동일하게 `/foo`를 만듭니다. 이식 가능. dual_claude의 `deepplan.md`, `speckit-*.md` 등 모두 그대로 복사 가능.

### `.claude/skills/<name>/SKILL.md`
프로젝트 단위로 그대로 이식 가능. `${CLAUDE_SKILL_DIR}` 사용 시 위치 독립적.

### `.claude/hooks/*.sh` 스크립트 본체
스크립트 자체는 이식 가능. **단, `settings.json`에서 참조할 때 `"$CLAUDE_PROJECT_DIR"/.claude/hooks/foo.sh` 형태로 작성해야 모든 프로젝트에서 동작**합니다. 현재 dual_claude는 `.claude/hooks/auto-format.sh`처럼 상대 경로를 쓰고 있는데, CWD에 의존하므로 이식 시 `$CLAUDE_PROJECT_DIR`로 바꾸는 게 안전합니다.

### `.claude/settings.json` (env/permissions/hooks 구조 부분)
구조(키/스크립트 경로)는 이식 가능. 단, **API 키나 호스트별 URL은 제거하고 커밋**해야 합니다.

## 3. 환경별 분리 항목 (비밀, 호스트 의존)

- `ANTHROPIC_AUTH_TOKEN` (OpenRouter/y-router 키) — `~/.claude/settings.json` env 또는 shell rc
- `ANTHROPIC_API_KEY` — 위와 동일. 설정 시 구독 우회 동작
- `ANTHROPIC_BASE_URL` — y-router 주소. 호스트마다 포트가 다를 수 있음
- `.claude/settings.local.json` — 머신 종속 오버라이드
- y-router/CCR 프로세스 — **호스트당 1개면 충분**. 프로젝트마다 띄울 필요 없음 (단일 로컬 HTTP 프록시이므로)

## 4. 권장 이식 절차

1. **새 프로젝트에 `.claude/` 복사** (단, `settings.local.json`, `.learnings/`, 비밀 제외)
2. **hooks 스크립트의 경로를 `$CLAUDE_PROJECT_DIR` 기준으로 수정**
   ```json
   "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/auto-format.sh"
   ```
3. **사용자 글로벌 설정**(`~/.claude/settings.json`)에 base URL/토큰/서브에이전트 모델을 한 번만 설정:
   ```json
   {
     "env": {
       "ANTHROPIC_BASE_URL": "http://localhost:8787",
       "ANTHROPIC_AUTH_TOKEN": "sk-or-v1-...",
       "CLAUDE_CODE_SUBAGENT_MODEL": "anthropic/claude-haiku-4.5"
     }
   }
   ```
4. **재사용 빈도 높은 서브에이전트/스킬은 `~/.claude/agents/`, `~/.claude/skills/`로 승격** — 프로젝트별 복사 불필요
5. **y-router는 systemd/launchd/pm2로 호스트당 1회만 기동**
6. 새 터미널 세션 시작 후 `/status`로 활성 설정 확인

## 5. 비밀 관리

- **금지**: `.claude/settings.json`(커밋 대상)에 토큰/키 직접 기재
- **권장 1**: `~/.claude/settings.json` env (사용자 홈, 권한 600)
- **권장 2**: shell rc(`~/.zshrc`, `.envrc`) — `direnv` 사용 시 프로젝트별 분리 가능
- **권장 3**: `apiKeyHelper` 필드 — `/bin/sh` 스크립트로 키체인/`pass`/1Password CLI에서 동적으로 가져오기. 헤더는 `X-Api-Key`와 `Authorization: Bearer`로 자동 전송됨
- **공식 가이드 인용**: User scope is best for "API keys and authentication (stored securely)"
- 프로젝트 `permissions.deny`에 `Read(./.env)`, `Read(./.env.*)`, `Read(./secrets/**)` 추가 권장

## 검증되지 않은/주의 사항

- 본 조사는 공식 문서 + GitHub 이슈 기반. y-router 자체의 멀티 프로젝트 동작은 별도 검증 필요
- `CLAUDE_CODE_SUBAGENT_MODEL`이 settings.json env로 동작함은 env-vars 문서에 명시되어 있으나, 일부 v2.x 릴리즈에서 회귀가 있었음 (issue #8500 — v2.0.1에서 정반대 우선순위 변경). 2026-04 기준 최신 동작을 `/status`로 직접 확인 권장
