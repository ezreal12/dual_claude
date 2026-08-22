# 학습 (Learnings)

비직관적 해결책 / 1시간+ 디버깅 / 반복 실수 기록.

---

## LRN-20260823-002: PowerShell `ValueFromRemainingArguments`는 인자가 0개면 `$null`을 바인딩

**증상**
`dcswitch zai`처럼 추가 플래그 없이 모드 명령만 실행하면 (비대화형 환경, 예: 파이프/스크립트) `The property 'Count' cannot be found on this object` 크래시. MiniMax 모드를 추가하며 `dcswitch minimax`를 테스트하다 처음 발견했지만, 재현해보니 기존 `zai`/`openrouter`도 동일하게 깨져 있었음 — MiniMax와 무관한 기존 버그.

**원인**
`[Parameter(ValueFromRemainingArguments = $true)] [string[]] $Rest`는 남는 위치 인자가 **0개**일 때 `@()`가 아니라 `$null`을 바인딩한다. `Set-StrictMode -Version Latest` 하에서 `$null.Count`는 예외를 던짐. `Invoke-Zai -ArgList $Rest` → `Parse-ModeArgs -ArgList $ArgList` → `while ($i -lt $ArgList.Count)`에서 크래시.

**해결**
스크립트 최상단, `Set-StrictMode` 직후에 한 줄로 정규화:
```powershell
if ($null -eq $Rest) { $Rest = @() }
```
개별 함수마다 널 체크를 넣는 대신 진입점 한 곳에서 막는 게 맞음 — `$Rest`에서 파생되는 모든 하위 `-ArgList` 호출에 자동으로 적용됨.

**교훈**
- PowerShell 배열 타입 파라미터([string[]] 등)는 "0개 바인딩"과 "빈 배열"을 구분하지 않는다고 가정하면 안 됨 — 자동 변수/리메이닝 인자는 특히 `$null`을 돌려줄 수 있음
- 이전 세션에서 "Windows에서 정적 검토만 했다"고 기록된 코드는, 이후 실제 실행 검증을 거쳤어도 **아직 안 밟아본 인자 조합**(이번엔 "인자 0개")에 새 버그가 남아있을 수 있음 — 커버리지를 넓힐 때마다 재검증

**적용 범위**
`bin/dcswitch.ps1` 전체 (진입점 한 곳 수정으로 zai/openrouter/minimax/set-key/list-models 전부 해결).

---

## LRN-20260823-001: jq `select(.key | A or .key == B)`는 `.key`가 파이프 스코프에 갇혀서 크래시

**증상**
`dcswitch status`가 z.ai/minimax 모드에서 `Cannot index string with string ("key")` 에러로 죽음 (exit 5). z.ai 모드용 `API_TIMEOUT_MS`/`CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` 필터링 코드가 z.ai 모드 추가 시점부터 있었던 것으로 보이는, 오래된 pre-existing 버그. MiniMax의 `CLAUDE_CODE_AUTO_COMPACT_WINDOW`를 같은 필터에 추가하려다 발견.

**원인**
```jq
.env | with_entries(select(.key | startswith("ANTHROPIC_") or .key == "API_TIMEOUT_MS"))
```
jq의 `|`는 `or`/`==`보다 우선순위가 **낮음**. 따라서 이 표현식은
`.key | (startswith("ANTHROPIC_") or (.key == "API_TIMEOUT_MS"))`로 파싱됨 —
즉 `.key` 파이프 뒤의 `or` 전체가 그 파이프 스코프 안에 들어가버려서, `.key == "API_TIMEOUT_MS"`의 `.`(현재 입력)이 원본 `{key,value}` 객체가 아니라 **앞선 `.key`가 뽑아낸 문자열**이 됨. 그 문자열에 다시 `.key`를 시도하니 "Cannot index string with string" 에러.
`or`가 첫 조건에서 `true`로 단락(short-circuit)되는 엔트리(키가 `ANTHROPIC_`로 시작)는 무사히 통과하고, `false`로 넘어가는 엔트리(`API_TIMEOUT_MS` 등)에서만 터지는 게 함정 — 부분적으로만 작동해서 더 눈에 안 띔.

기존 테스트(`test_zai_status`)가 이 버그를 못 잡은 이유: `cmd_status`는 mode/opus/sonnet/haiku 줄을 먼저 출력한 뒤 이 jq를 호출하므로, `set -euo pipefail`로 죽어도 앞부분 출력은 이미 flush됨. 테스트는 그 앞부분 grep만 검증했지 뒤에 나오는 JSON dump 내용은 한 번도 검증한 적이 없었음.

**해결**
파이프 스코프를 괄호로 명시적으로 좁힘:
```jq
select((.key | startswith("ANTHROPIC_")) or .key == "API_TIMEOUT_MS" or ...)
```

**교훈**
- jq에서 `A | B or C`처럼 파이프 뒤에 `or`/`and` 체인을 쓸 때는 **항상 괄호로 파이프 범위를 명시**할 것 — `|`가 `or`보다 낮은 우선순위라는 게 전혀 직관적이지 않음
- "일부 입력에서만 실패하는" 버그는 `or`/`and` 단락 평가 때문에 숨어있을 수 있음 — 첫 절이 참인 케이스만 테스트하면 절대 못 잡음
- 출력 로직을 테스트할 땐 "먼저 출력되는 부분"만 grep하지 말고 **전체 exit code**와 **마지막에 출력되는 내용**까지 검증할 것 (이번에 `status_env_dump_no_crash_*` 테스트로 보강)

**적용 범위**
`bin/dcswitch`(bash)의 `cmd_status`. PowerShell판(`Show-Status`)은 `foreach` + `-or`로 구현돼 있어 이 클래스의 버그 자체가 없음.

---

## LRN-20260818-001: PowerShell 함수 파라미터를 `$Args`로 선언하면 바인딩 자체가 조용히 실패

**증상**
Windows 11 (PowerShell 5.1.26100.9168)에서 `dcswitch.ps1`을 실제로 실행해 호환성 검증하던 중 발견. README가 안내하는 그대로 `dcswitch set-key zai --key <값>`을 실행하면 `--key required in non-interactive mode`로 실패. `dcswitch openrouter --opus-model ...` 등 플래그를 주는 모든 호출도 조용히 플래그가 무시됨(대화형 세션이면 프롬프트로 폴백, 비대화형이면 에러).

**원인**
`Parse-ModeArgs`, `Invoke-OpenRouter`, `Invoke-Zai`, `Set-ApiKey`, `List-Models` 5개 함수 모두 `param([string[]] $Args)`로 파라미터명을 `Args`로 선언하고 있었음. PowerShell은 `$Args`(대소문자 무관)를 "바인딩되지 않은 인자"를 담는 **자동 변수**로 항상 예약해 두는데, 함수가 같은 이름으로 명시적 파라미터를 선언하면 `-Args $Rest`처럼 이름을 지정해 호출해도 바인딩이 조용히 실패하고 함수 내부의 `$Args`는 항상 빈 배열이 됨 (에러도, 경고도 없음).

최소 재현 스크립트로 확인:
```powershell
function Set-ApiKey { param([string[]] $Args) "Count=$($Args.Count)" }
Set-ApiKey -Args @('zai','--key','x')   # Count=0  (버그)

function Set-ApiKey { param([string[]] $ArgList) "Count=$($ArgList.Count)" }
Set-ApiKey -ArgList @('zai','--key','x')  # Count=3  (정상)
```

**해결책**
5개 함수 + 모든 호출부에서 파라미터명을 `$Args` → `$ArgList`로 일괄 변경 (`bin/dcswitch.ps1`). bash 버전(`bin/dcswitch`)은 위치 인자(`$1`/`$2`) 방식이라 해당 없음.

**교훈**
- PowerShell 자동 변수(`$Args`, `$_`, `$PSItem`, `$Input` 등)와 이름이 겹치는 파라미터/변수는 선언 자체는 에러 없이 통과하지만 바인딩이 조용히 깨질 수 있음 — 반드시 자동 변수 이름을 피할 것
- 이 프로젝트는 Pester/Windows CI가 없어 "정적 검토만 완료"라고 기록된 코드([[project-purpose-analysis]] 6.1 한계점, LRN-20260429-001)는 실제로 Windows에서 한 번도 실행 안 됐을 가능성을 항상 의심할 것 — 실행 가능한 sandbox 환경이 있으면 반드시 실행해서 검증
- 이번 버그는 두 이전 버그(LRN-20260429-001 strict-mode, LRN-20260618-001 CUSTOM_MODEL_OPTION)가 고쳐진 뒤에도 남아 있던 것 — "Windows 버그 다 고쳤다"는 가정 없이 매번 실제 실행 검증 필요

**적용 범위**
`bin/dcswitch.ps1` 전체. 실행 후 sandbox `$env:USERPROFILE`에서 zai/openrouter 모드 전환 + `--opus-model`/`--key` 플래그 + `status`/`claude` 복귀까지 전 경로 재검증 완료 (PowerShell 5.1, Windows 11).

---

## LRN-20260618-001: ANTHROPIC_CUSTOM_MODEL_OPTION 없으면 비-Anthropic 모델 ID cycling loop

**증상**
`dcswitch openrouter --opus-model deepseek/deepseek-v4-flash` 실행 후 Claude Code가 cycling loop (무한 재시도) 상태가 됨.

**원인**
`ANTHROPIC_CUSTOM_MODEL_OPTION`이 `MANAGED_KEYS` 배열에는 있었지만 (항상 의도했던 변수), `apply_openrouter_env()` / `Apply-OpenRouterEnv` 함수에서 실제로 쓰지 않았음. 이 변수가 없으면 Claude Code가 `/model` 픽커에서 비-Anthropic 모델 ID(`vendor/model` 형식)를 `availableModels` allowlist 검증으로 거부하고 재시도를 반복함.

**해결책**
`ANTHROPIC_CUSTOM_MODEL_OPTION = $opus` 를 apply 함수에 추가. 공식 문서: "Claude Code skips validation for the model ID set in `ANTHROPIC_CUSTOM_MODEL_OPTION`, so you can use any string your API endpoint accepts."

**교훈**
- `MANAGED_KEYS`에 있다고 실제로 쓰이는 게 아님 — stash/restore 대상만 관리함
- OpenRouter 모드에서 비표준 모델 ID를 쓸 때는 반드시 `ANTHROPIC_CUSTOM_MODEL_OPTION` 설정 필요

---

## LRN-20260429-001: PowerShell 5.1 strict-mode + 빈 PSCustomObject의 `.PSObject.Properties.Name -contains` 패턴

**증상**
`dcswitch zai` Windows 첫 실행 시 키 입력 + 슬롯 프롬프트 직후:
```
The property 'Name' cannot be found on this object. Verify that the property exists.
```

**원인**
Windows PowerShell 5.1에서 `Set-StrictMode -Version Latest` 적용 시, **속성 0개**인 PSCustomObject에 대해 `$obj.PSObject.Properties.Name -contains 'x'` 패턴이 throw.

`Properties`는 `PSMemberInfoIntegratingCollection<PSPropertyInfo>` — 컬렉션 자체에는 `.Name` 속성이 없음. 일반적으로 PowerShell이 멤버 액세스 열거(member-access enumeration)로 각 항목의 `Name`을 투영하지만, 컬렉션이 비어 있으면 strict-mode가 "투영할 멤버 없음"으로 판단해 거부.

신규 설치 시 `%USERPROFILE%\.claude\settings.json = {}`이므로 `Get-SettingsObject` → 0속성 PSCustomObject → 첫 `Get-EnvKey` 호출에서 발화.

**해결**
인덱서 `$obj.PSObject.Properties[$name]` 사용 — 열거 없이 PSPropertyInfo 또는 `$null` 반환. 헬퍼로 캡슐화:

```powershell
function Test-HasProperty {
  param($Object, [string] $Name)
  if ($null -eq $Object) { return $false }
  return ($null -ne $Object.PSObject.Properties[$Name])
}
```

`bin/dcswitch.ps1`의 8개 호출지점 일괄 치환.

**검증 갭**
- 리포지토리에 Pester 테스트 + Windows CI 러너 부재
- bash bats(`tests/dcswitch.bats`)는 PowerShell 포트의 회귀 미감지
- 정적 트레이싱으로만 검증 가능 — 사용자 환경에서 재실행 확인 필요

**적용 범위**
PowerShell 한정. 3회 미만 발생 — 현 시점 `.claude/rules/` 승격 보류.
