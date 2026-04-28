# dual_claude 프로젝트 규칙 및 설정 시스템 분석

분석 일시: 2026-04-28

---

## 1. CLAUDE.md 내용과 역할

### 위치
`/home/ubuntu/dual_claude/CLAUDE.md`

### 역할
CLAUDE.md는 Claude Code가 프로젝트를 이해하고 작업할 때 참조하는 **최상위 프로젝트 지시서**다. 규칙 우선순위 체계에서 가장 높은 순위를 가진다 (CLAUDE.md > .claude/rules/ > Skills).

### 현재 상태
프로젝트 메타 정보(프로젝트명, 기술 스택, 명령어)는 **템플릿 상태**로 아직 채워지지 않았다 (`[프로젝트명]`, `[명령어]` 등 플레이스홀더). 실제 프로젝트는 `dcswitch`라는 CLI 도구이며, README.md에 상세 설명이 있으나 CLAUDE.md에는 반영되지 않았다.

### 주요 구성 섹션
| 섹션 | 내용 |
|------|------|
| 기술 스택 | 미입력 (실제: Bash 스크립트, jq) |
| 명령어 | 미입력 (실제: `tests/test_dcswitch.sh`) |
| 규칙 참조 | `.claude/rules/` 파일들의 요약 및 MUST 지시 |
| 실수 축적 시스템 | `.learnings/` 기반 학습/승격 메커니즘 |
| 세션 종료 시 | 에러/학습 기록, 작업 이력, Gotchas 업데이트 |
| 한국어 응답 | 모든 답변 한국어 작성 규칙 |
| 규칙 우선순위 | CLAUDE.md > .claude/rules/ > Skills |

### 개선 필요 사항
- 프로젝트명, 기술 스택, 명령어를 실제 내용으로 채워야 함
- dcswitch 프로젝트 특성(Bash, jq, 샌드박스 테스트)을 반영해야 함

---

## 2. .claude/rules/ 규칙 파일 분석

### 디렉토리 구조
```
.claude/rules/
  always-loaded/        # 항상 로드되는 규칙
    core-workflow.md
    subagent-rules.md
    web-search.md
  conditional/          # 파일 확장자에 따라 조건부 로드
    backend-python.md
    frontend.md
```

### 2.1 always-loaded/core-workflow.md

**핵심 워크플로우 규칙** - 모든 세션에서 항상 적용

- **Rule 1**: 모든 작업 전 `using-superpowers` 스킬 실행 필수
- **Rule 2**: 프로덕션 코드 작성 전 계획/설계 수행 필수
- **Rule 3**: 작업 완료 주장 전 실제 검증 수행 (증거 필수)
- **TDD 원칙**: Red-Green-Refactor 사이클 강제
- **프론트엔드 작업 완료 조건**: 5단계 검증 체크리스트 (Visual/JS Errors/API/Data/Flow/Production-Ready)

### 2.2 always-loaded/subagent-rules.md

**서브 에이전트 운용 규칙**

- 서브 에이전트 생성 시 필수 포함 지시사항 템플릿 제공
  - using-superpowers 스킬 확인
  - 고객 제공 가능 상태 기준
  - 예상된 오류 무시 금지
  - Memory MCP -> Tavily 검색 순서 준수
- 병렬 vs 순차 판단 기준
  - 독립적 작업 + 공유 상태 없음 -> dispatching-parallel-agents
  - 의존성 있는 순차 작업 -> subagent-driven-development
  - 2개 독립 부분도 병렬 가능

### 2.3 always-loaded/web-search.md

**웹 검색 규칙** (Memory MCP + Tavily)

3단계 워크플로우:
1. Memory MCP `search_nodes()` 우선 확인
2. 없을 때만 `mcp__tavily__tavily_search` 사용
3. 결과를 Memory MCP `create_entities()`로 즉시 저장

사용 금지: Claude 기본 WebSearch, WebFetch, 기타 검색 도구
엔티티명 규칙: 소문자-하이픈-연결 (예: `fastapi-websocket-connection-guide`)

### 2.4 conditional/backend-python.md

**Python 백엔드 조건부 규칙** - `*.py` 파일 작업 시 자동 로드

- ruff 자동 포맷팅/린팅 (Hook에서 실행)
- 타입 힌트 사용 권장
- docstring은 변경한 함수에만 추가
- pytest + TDD 원칙
- 테스트 파일은 tests/ 디렉토리에 미러링 구조

### 2.5 conditional/frontend.md

**프론트엔드 조건부 규칙** - `*.tsx,*.jsx,*.vue,*.html,*.css,*.scss` 파일 작업 시 자동 로드

- devtools-mcp-testing 스킬 필수 (Phase 1-5 워크플로우)
- Chrome DevTools MCP로 브라우저 동작 확인 필수
- 스크린샷 증거 수집 필수
- 타임아웃 최소 5초 이상
- curl은 백엔드 단독 검증 시만 허용

### CLAUDE.md에서 참조하나 실제 존재하지 않는 규칙 파일
CLAUDE.md는 아래 파일들을 참조하지만, `.claude/rules/`에 존재하지 않음:
- `skills-workflow.md` - 스킬 탐색 및 사용 절차
- `code-quality.md` - 코딩 규칙, 디버깅 원칙, 600줄 제한
- `skills-scenarios.md` - 스킬 선택 가이드
- `security.md` - 보안 관련 규칙
- `self-improvement.md` - 승격 워크플로우 상세 규칙

이는 규칙 시스템이 아직 완전히 구축되지 않았음을 나타낸다.

---

## 3. .claude/settings.json 및 설정 파일 분석

### 위치
`/home/ubuntu/dual_claude/.claude/settings.json`

### 설정 내용

#### 환경 변수
```json
"env": {
  "ENABLE_LSP_TOOL": "1",
  "CLAUDE_AUTOCOMPACT_PCT_OVERRIDE": "50"
}
```
- LSP 도구 활성화
- 컨텍스트 자동 압축 임계값 50%

#### 권한 설정
```json
"permissions": {
  "allow": ["Read", "Glob", "Grep"],
  "deny": ["mcp__tavily__tavily_research"]
}
```
- Read, Glob, Grep은 자동 허용
- tavily_research는 명시적 차단 (tavily_search 사용 유도)

#### 훅(Hooks) 시스템

| 훅 타입 | 매처 | 명령 | 설명 |
|----------|------|------|------|
| PreToolUse | mcp__tavily__tavily_research | echo BLOCKED + exit 2 | tavily_research 호출 차단 |
| PostToolUse | Edit\|Write | auto-format.sh | 파일 편집 후 자동 포맷팅 |
| Stop | (전체) | auto-test.sh | 작업 종료 시 자동 테스트 |
| Stop | (전체) | reflection-reminder.py | 작업 종료 시 /reflection 강제 |
| PreCompact | (전체) | precompact.sh | 컨텍스트 압축 전 정보 보존 |

#### 훅 상세 분석

**auto-format.sh** - 파일 확장자별 자동 포맷터:
- `.py` -> ruff format
- `.js/.ts/.jsx/.tsx/.json/.css/.scss/.html/.vue` -> prettier --write
- `.go` -> gofmt -w
- `.rs` -> rustfmt

**auto-test.sh** - 프로젝트 감지 자동 테스트:
- pytest.ini/pyproject.toml/setup.py 감지 -> python3 -m pytest
- package.json + test 스크립트 감지 -> npm test
- go.mod 감지 -> go test
- Cargo.toml 감지 -> cargo test
- 결과를 additionalContext로 주입 (block하지 않음)

**reflection-reminder.py** - 세션 종료 시 /reflection 강제:
- 세션 ID 기반 플래그로 중복 방지
- git 변경사항 감지 (unstaged, staged, 오늘 커밋)
- 변경사항 있으면 decision:block으로 Claude 정지 차단
- /reflection 실행 후에만 종료 허용

**precompact.sh** - 컨텍스트 압축 전 보존 요청:
- 작업 목표, 진행 상황, 미완료 항목, 버그/이슈, 사용 중인 스킬 보존 지시

---

## 4. .learnings/ 디렉토리 구조와 기존 학습 내용

### 현재 상태
`.learnings/` 디렉토리가 **존재하지 않음**. 아직 학습 내용이 축적되지 않았다.

### 예상 구조 (CLAUDE.md 기준)
```
.learnings/
  ERRORS.md          # 에러 기록 (ERR-YYYYMMDD-XXX)
  LEARNINGS.md       # 학습 기록 (LRN-YYYYMMDD-XXX)
  FEATURE_REQUESTS.md # 개선 요청 (FEAT-YYYYMMDD-XXX)
  done-tasks.md      # 작업 이력
  README.md          # 학습 시스템 가이드
```

### 승격 규칙
- `.learnings/`에서 3회 이상 반복 -> `.claude/rules/`에 규칙으로 승격
- 프로젝트 전체 영향 -> CLAUDE.md에 승격

### 사용자 메모리 시스템 (별도)
`~/.claude/projects/-home-ubuntu-dual-claude/memory/`에 프로젝트 관련 메모리 파일이 존재:
- `MEMORY.md` - 전체 메모리 인덱스
- `dual_claude_goal.md` - 프로젝트 목표
- `dcswitch_usage.md` - dcswitch 사용법
- `claude_auth_locations.md` - 인증 정보 위치
- `env_tools_availability.md` - 도구 가용성 (Tavily/Memory MCP 미설치)
- `deprecated_research.md` - 폐기된 가설
- `claude_subscription_oauth_policy.md`
- `dual_claude_constraints.md`
- `research_location.md`
- `y_router_status.md`

---

## 5. 조건부 규칙(conditional/) 시스템 분석

### 작동 방식
conditional/ 디렉토리의 규칙 파일은 YAML frontmatter의 `match` 필드를 통해 파일 확장자 기반 조건부 로딩을 지원한다.

### 현재 조건부 규칙

| 파일 | match 패턴 | 적용 조건 |
|------|-----------|----------|
| backend-python.md | `*.py` | Python 파일 작업 시 |
| frontend.md | `*.tsx,*.jsx,*.vue,*.html,*.css,*.scss` | 프론트엔드 파일 작업 시 |

### 한계점
- 현재 dcswitch 프로젝트는 Bash 스크립트 기반이지만, `*.sh`에 대한 조건부 규칙이 없음
- Shellcheck, shfmt 등 Bash 관련 규칙이 누락됨
- YAML, JSON 설정 파일에 대한 조건부 규칙도 없음

---

## 6. 스킬 시스템과 워크플로우 규칙

### 스킬 디렉토리 구조
`/home/ubuntu/dual_claude/.claude/skills/`에 35개 스킬이 설치되어 있다.

### 전체 스킬 목록

| 스킬명 | 용도 |
|--------|------|
| using-superpowers | 모든 작업 시작 시 필수 스킬 탐색/사용 |
| brainstorming | 코딩 전 아이디어 정제 |
| systematic-debugging | 버그/테스트 실패 체계적 디버깅 |
| verification-before-completion | 작업 완료 전 검증 |
| reflection | 세션 분석 및 학습 캡처 |
| writing-plans | 구현 계획 작성 |
| executing-plans | 계획 실행 |
| deepplan | 로컬 멀티 에이전트 딥 플래닝 |
| subagent-driven-development | 순차적 서브에이전트 개발 |
| dispatching-parallel-agents | 병렬 서브에이전트 디스패치 |
| software-architecture | 소프트웨어 아키텍처 가이드 |
| devtools-mcp-testing | Chrome DevTools MCP 기반 테스트 |
| requesting-code-review | 코드 리뷰 요청 |
| receiving-code-review | 코드 리뷰 피드백 수용 |
| changelog-generator | 체인지로그 자동 생성 |
| skill-creator | 스킬 생성 가이드 |
| writing-skills | 스킬 작성/편집 |
| sharing-skills | 스킬 공유 |
| condition-based-waiting | 테스트 레이스 컨디션 대응 |
| root-cause-tracing | 근본 원인 추적 |
| using-git-worktrees | 깃 워크트리 격리 작업 |
| github-repo-search | 깃허브 저장소 검색 |
| figma-design | 피그마 디자인 워크플로우 |
| figma-design-analyzer | 피그마 디자인 분석 |
| figma-to-code | 피그마 -> React/Next.js 코드 |
| implement-design | 디자인 -> 프로덕션 코드 |
| ui-implementer | UI 컴포넌트 구현 |
| code-connect-components | 피그마-코드 컴포넌트 연결 |
| create-design-system-rules | 디자인 시스템 규칙 생성 |
| mcp-builder | MCP 서버 구축 가이드 |
| pypict-claude-skill | PICT 기반 테스트 케이스 설계 |
| content-research-writer | 콘텐츠 리서치/작성 |
| artifacts-builder | 멀티 컴포넌트 아티팩트 생성 |
| playwright-skill | Playwright 테스트 자동화 |

### 핵심 스킬: using-superpowers

모든 작업의 시작점. 주요 규칙:
- 작업 전 반드시 관련 스킬 확인 및 사용
- 스킬 사용 전제 조건: "1%라도 관련 가능성이 있으면 반드시 사용"
- 체크리스트가 있는 스킬은 TodoWrite로 각 항목 추적 필수
- 스킬 사용 전 반드시 사용을 발표
- "간단한 작업"이라는 합리화로 스킬 스킵 금지

### 커맨드(Commands) 시스템
`/home/ubuntu/dual_claude/.claude/commands/`에 사용자 정의 슬래시 명령어가 존재:

| 명령어 | 소속 |
|--------|------|
| /deepplan | 독립 |
| /speckit-constitution | SpecKit |
| /speckit-specify | SpecKit |
| /speckit-plan | SpecKit |
| /speckit-tasks | SpecKit |
| /speckit-implement | SpecKit |
| /speckit-migration-note | SpecKit |
| /amplifier/commit | Amplifier |
| /amplifier/create-plan | Amplifier |
| /amplifier/execute-plan | Amplifier |
| /amplifier/modular-build | Amplifier |
| /amplifier/prime | Amplifier |
| /amplifier/review-changes | Amplifier |
| /amplifier/review-code-at-path | Amplifier |
| /amplifier/test-webapp-ui | Amplifier |
| /amplifier/transcripts | Amplifier |
| /amplifier/ultrathink-task | Amplifier |

### Amplifier 도구 시스템
`/home/ubuntu/dual_claude/.claude/tools/amplifier/`에 Amplifier 플러그인의 유틸리티 스크립트가 존재:
- hook_logger.py, hook_post_tool_use.py, hook_precompact.py
- hook_session_start.py, hook_stop.py
- memory_cli.py, on_code_change_hook.sh
- on_notification_hook.py, statusline-example.sh, subagent-logger.py

---

## 종합 평가 및 개선 제안

### 잘 구축된 부분
1. **훅 시스템**: 자동 포맷팅, 자동 테스트, reflection 강제 등이 체계적으로 구현됨
2. **스킬 생태계**: 35개 스킬이 포괄적인 개발 워크플로우를 지원
3. **조건부 규칙**: 파일 확장자 기반 자동 로딩으로 컨텍스트 효율성 확보
4. **승격 메커니즘**: 학습 -> 규칙 -> CLAUDE.md로의 점진적 개선 구조

### 개선이 필요한 부분
1. **CLAUDE.md 미입력**: 프로젝트 메타 정보가 템플릿 상태 (실제 dcswitch 정보 반영 필요)
2. **누락된 규칙 파일**: CLAUDE.md가 참조하는 5개 규칙 파일이 존재하지 않음
   - skills-workflow.md, code-quality.md, skills-scenarios.md, security.md, self-improvement.md
3. **.learnings/ 미생성**: 학습 축적 시스템의 기반 디렉토리가 없음
4. **Bash 조건부 규칙 누락**: dcswitch는 Bash 프로젝트이나 `*.sh` 규칙이 없음
5. **도구 가용성 불일치**: web-search.md는 Memory MCP와 Tavily MCP를 요구하나, 메모리에 따르면 실제로는 미설치 상태
