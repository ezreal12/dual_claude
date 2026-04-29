# 학습 (Learnings)

비직관적 해결책 / 1시간+ 디버깅 / 반복 실수 기록.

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
