# dual_claude 프로젝트 구조 분석

분석 일시: 2026-04-28

---

## 1. 전체 디렉토리 트리 (최대 3레벨, .git 제외)

```
dual_claude/
├── bin/
│   └── dcswitch
├── tests/
│   └── test_dcswitch.sh
├── .claude/
│   ├── commands/
│   │   ├── amplifier/
│   │   └── speckit-*.md, deepplan.md
│   ├── hooks/
│   │   ├── auto-format.sh
│   │   ├── auto-test.sh
│   │   ├── precompact.sh
│   │   └── reflection-reminder.py
│   ├── rules/
│   │   ├── always-loaded/
│   │   │   ├── core-workflow.md
│   │   │   ├── subagent-rules.md
│   │   │   └── web-search.md
│   │   └── conditional/
│   │       ├── backend-python.md
│   │       └── frontend.md
│   ├── settings.json
│   ├── skills/          (30개 스킬 디렉토리)
│   │   ├── artifacts-builder/
│   │   ├── brainstorming/
│   │   ├── changelog-generator/
│   │   ├── code-connect-components/
│   │   ├── condition-based-waiting/
│   │   ├── content-research-writer/
│   │   ├── create-design-system-rules/
│   │   ├── deepplan/
│   │   ├── devtools-mcp-testing/
│   │   ├── dispatching-parallel-agents/
│   │   ├── executing-plans/
│   │   ├── figma-design/
│   │   ├── figma-design-analyzer/
│   │   ├── figma-to-code/
│   │   ├── github-repo-search/
│   │   ├── implement-design/
│   │   ├── mcp-builder/
│   │   ├── playwright-skill/
│   │   ├── pypict-claude-skill/
│   │   ├── receiving-code-review/
│   │   ├── reflection/
│   │   ├── requesting-code-review/
│   │   ├── root-cause-tracing/
│   │   ├── sharing-skills/
│   │   ├── skill-creator/
│   │   ├── software-architecture/
│   │   ├── subagent-driven-development/
│   │   ├── superpowers-lab/
│   │   ├── systematic-debugging/
│   │   ├── ui-implementer/
│   │   ├── using-git-worktrees/
│   │   ├── using-superpowers/
│   │   ├── verification-before-completion/
│   │   ├── writing-plans/
│   │   └── writing-skills/
│   └── tools/
│       └── amplifier/   (Python 훅 스크립트 모음)
├── .learnings/
│   └── (신규 생성됨)
├── .research/
│   ├── 00-SYNTHESIS.md
│   ├── 01-y-router.md
│   ├── 02-subscription-auth.md
│   ├── 03-routing-mechanism.md
│   ├── 04-proxy-alternatives.md
│   └── 05-portability.md
├── CLAUDE.md
├── README.md
└── chat_log.xml
```

---

## 2. 주요 디렉토리별 역할

### `bin/` — 핵심 실행 스크립트
- 프로젝트의 유일한 실행 파일인 `dcswitch` 포함
- Claude Code의 인증 모드를 Anthropic 구독/API와 OpenRouter 간 전환하는 CLI 도구
- 의존성: `jq` (JSON 조작), `bash`

### `tests/` — 테스트
- `test_dcswitch.sh`: dcswitch 스크립트의 통합 테스트 (16개 케이스)
- 샌드박스 HOME을 사용하여 실제 설정 파일에 영향 없이 실행

### `.claude/` — Claude Code 설정 및 확장
- **commands/**: 슬래시 커맨드 정의 (amplifier 10개, speckit 6개, deepplan)
- **hooks/**: 자동화 훅 (포맷팅, 테스트, 압축 전 처리, 리플렉션 리마인더)
- **rules/**: 에이전트 동작 규칙 (항상 로드/조건부 로드)
- **skills/**: 30개 스킬 (디버깅, 아키텍처, Figma, 테스트, 코드 리뷰 등)
- **tools/**: amplifier 도구 (Python 훅 로거, 서브에이전트 로거 등)
- **settings.json**: 프로젝트 수준 Claude Code 설정

### `.research/` — 사전 조사 문서
- 5개 병렬 조사 + 1개 종합 결론 (총 608줄)
- y-router, 구독 인증, 라우팅 메커니즘, 프록시 대안, 이식성 검토
- 최종 결론: 구독+OpenRouter 동시 라우팅은 불가, dcswitch 방식 채택

### `.learnings/` — 실수 축적 시스템 (신규)
- CLAUDE.md에 정의된 승격 규칙에 따라 에러/학습 기록

---

## 3. 파일 타입별 분포

| 확장자 | 개수 | 비고 |
|--------|------|------|
| `.md` | 115 | 대다수는 .claude/skills/ 내 문서 |
| `.py` | 29 | 스크립트, 훅, 도구 |
| `.sh` | 10 | 훅, 테스트, 스킬 내 스크립트 |
| `.txt` | 5 | 라이선스, 요구사항 |
| `.xml` | 2 | chat_log, 평가 예시 |
| `.json` | 2 | settings.json, package.json |
| `.ts` | 1 | condition-based-waiting 예시 |
| `.js` | 1 | playwright-skill 실행기 |
| `.gz` | 1 | shadcn 컴포넌트 번들 |
| `.zip` | 1 | pypict 배포 패키지 |
| `.dot` | 1 | Graphviz 다이어그램 규약 |
| `.env_example` | 1 | github-repo-search 환경변수 예시 |
| (확장자 없음) | 1 | bin/dcswitch |

**프로젝트 핵심 파일** (.claude, .research, .git 제외):
- `bin/dcswitch` (342줄 bash)
- `tests/test_dcswitch.sh` (207줄 bash)
- `CLAUDE.md` (프로젝트 지침)
- `README.md` (사용법 문서)
- `chat_log.xml` (169줄, 초기 설계 대화 기록)

---

## 4. bin/ 디렉토리 실행 스크립트 내용

### `bin/dcswitch` (342줄, 실행 권한 있음)

**목적**: Claude Code의 인증 모드를 Anthropic 기본(구독/API 키)과 OpenRouter 간 원터치 전환

**명령어**:
| 명령 | 기능 |
|------|------|
| `dcswitch openrouter [--model M] [--key K]` | OpenRouter 모드로 전환 |
| `dcswitch claude` | Anthropic 기본 모드로 복귀 |
| `dcswitch status` | 현재 모드/모델 상태 표시 |
| `dcswitch set-key [--key K]` | OpenRouter API 키 저장/갱신 |
| `dcswitch list-models` | 사용 가능한 모델 별칭 목록 |

**모델 별칭**:
| 별칭 | OpenRouter ID |
|------|---------------|
| `gemini-3.1-pro` | `google/gemini-3.1-pro-preview` |
| `gpt-5.4` | `openai/gpt-5.4` |
| `glm-5.1` | `z-ai/glm-5.1` |

**동작 원리**:
1. OpenRouter 전환 시 `~/.claude/settings.json`의 `env` 필드에 ANTHROPIC_BASE_URL, ANTHROPIC_AUTH_TOKEN 등 7개 키 주입
2. 기존 값은 `~/.config/dual-claude/state.json`에 stash 보존
3. Claude 복귀 시 주입한 키만 제거하고 stash 복원
4. `~/.claude/.credentials.json` (구독 OAuth)은 절대 수정하지 않음

**상태 파일**:
- `~/.config/dual-claude/state.json`: 현재 모드, 모델, 전환 시각, stash
- `~/.config/dual-claude/openrouter.key`: API 키 (chmod 600)

---

## 5. 설정 파일 상세

### `.claude/settings.json`
프로젝트 수준 Claude Code 설정:
- **env**: `ENABLE_LSP_TOOL=1`, `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=50`
- **permissions**: Read/Glob/Grep 허용, tavily_research 차단
- **hooks**:
  - `PreToolUse`: tavily_research 차단 (안내 메시지 출력)
  - `PostToolUse`: Edit/Write 후 auto-format.sh 실행
  - `Stop`: 세션 종료 시 auto-test.sh + reflection-reminder.py
  - `PreCompact`: 압축 전 precompact.sh 실행

### `.claude/rules/` (에이전트 규칙)
| 파일 | 로드 조건 | 내용 |
|------|-----------|------|
| `always-loaded/core-workflow.md` | 항상 | 필수 규칙 3가지, TDD, 프론트엔드 완료 조건 |
| `always-loaded/subagent-rules.md` | 항상 | 서브에이전트 생성 시 필수 지시사항 |
| `always-loaded/web-search.md` | 항상 | Memory MCP → Tavily 순서 웹 검색 규칙 |
| `conditional/backend-python.md` | Python 파일 작업 시 | ruff 린팅, 타입 힌트, pytest |
| `conditional/frontend.md` | 프론트엔드 작업 시 | Chrome DevTools MCP 필수, 스크린샷 검증 |

### `.claude/commands/` (슬래시 커맨드)
- **amplifier/**: commit, create-plan, execute-plan, modular-build, prime, review-changes, review-code-at-path, test-webapp-ui, transcripts, ultrathink-task (10개)
- **speckit 시리즈**: constitution, implement, migration-note, plan, specify, tasks (6개)
- **deepplan**: 로컬 멀티 에이전트 딥 플래닝

### `.claude/hooks/` (자동화 훅)
| 파일 | 트리거 | 역할 |
|------|--------|------|
| `auto-format.sh` | PostToolUse (Edit/Write) | ruff 등 자동 포맷팅 |
| `auto-test.sh` | Stop | 세션 종료 시 자동 테스트 |
| `precompact.sh` | PreCompact | 컨텍스트 압축 전 처리 |
| `reflection-reminder.py` | Stop | 리플렉션 리마인더 |

### `.claude/skills/` (30개 스킬)
카테고리별 분류:
- **디버깅/검증**: systematic-debugging, root-cause-tracing, condition-based-waiting, verification-before-completion
- **개발 워크플로우**: using-superpowers, subagent-driven-development, dispatching-parallel-agents, writing-plans, executing-plans, deepplan, brainstorming
- **아키텍처/품질**: software-architecture, requesting-code-review, receiving-code-review, simplify(code-connect)
- **Figma/UI**: figma-design, figma-design-analyzer, figma-to-code, implement-design, ui-implementer, create-design-system-rules
- **테스트**: devtools-mcp-testing, pypict-claude-skill, playwright-skill
- **도구/유틸**: skill-creator, writing-skills, sharing-skills, mcp-builder, github-repo-search, artifacts-builder, changelog-generator, content-research-writer, reflection, using-git-worktrees, superpowers-lab

### `.research/` (사전 조사, 총 608줄)
| 파일 | 주제 | 줄 수 |
|------|------|-------|
| `00-SYNTHESIS.md` | 종합 결론 | 134 |
| `01-y-router.md` | y-router 검증 | 90 |
| `02-subscription-auth.md` | 구독 인증 구조 | 76 |
| `03-routing-mechanism.md` | 라우팅 메커니즘 | 108 |
| `04-proxy-alternatives.md` | 프록시 대안 | 98 |
| `05-portability.md` | 이식성 검토 | 102 |

핵심 결론: "구독 크레딧 + OpenRouter 동시 라우팅"은 ToS 위반 + 서버측 차단으로 불가능. dcswitch 방식(전체 모드 전환)이 채택됨.

---

## 6. 프로젝트 요약

**dual_claude**는 Claude Code의 인증 모드를 Anthropic 구독/API와 OpenRouter 간 한 명령으로 전환하는 CLI 도구 프로젝트.

- 핵심 산출물: `bin/dcswitch` (단일 bash 스크립트, 342줄)
- 테스트: `tests/test_dcswitch.sh` (16개 케이스, 샌드박스 격리)
- .claude/ 인프라: 규칙, 훅, 30개 스킬, 슬래시 커맨드로 구성된 에이전트 작업 환경
- .research/: 초기 설계 단계에서 "동시 라우팅" 가설을 검증하고 기각한 조사 기록
