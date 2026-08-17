# 학습 (Learnings)

비직관적 해결책 / 1시간+ 디버깅 / 반복 실수 기록.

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
