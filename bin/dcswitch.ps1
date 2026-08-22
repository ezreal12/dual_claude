# dcswitch — switch Claude Code between default (Anthropic), OpenRouter, z.ai, and MiniMax.
# Windows port of bin/dcswitch (bash). Manages env keys in
# %USERPROFILE%\.claude\settings.json with stash/restore. .credentials.json
# is NEVER touched. Storage: %USERPROFILE%\.config\dual-claude\.

[CmdletBinding()]
param(
  [Parameter(Position = 0)] [string] $Command,
  [Parameter(ValueFromRemainingArguments = $true)] [string[]] $Rest
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ValueFromRemainingArguments binds $Rest to $null (not @()) when zero extra
# tokens are given (e.g. bare `dcswitch zai`). $null.Count throws under strict
# mode, so normalize once here rather than in every function that reads it.
if ($null -eq $Rest) { $Rest = @() }

$DC_DIR         = Join-Path $env:USERPROFILE '.config\dual-claude'
$DC_STATE       = Join-Path $DC_DIR 'state.json'
$DC_OR_KEYFILE  = Join-Path $DC_DIR 'openrouter.key'
$DC_ZAI_KEYFILE = Join-Path $DC_DIR 'zai.key'
$DC_MM_KEYFILE  = Join-Path $DC_DIR 'minimax.key'
$CC_SETTINGS    = Join-Path $env:USERPROFILE '.claude\settings.json'

$OR_BASE_URL          = 'https://openrouter.ai/api'
$ZAI_BASE_URL         = 'https://api.z.ai/api/anthropic'
$ZAI_API_TIMEOUT_MS   = '3000000'
$MM_BASE_URL          = 'https://api.minimax.io/anthropic'
$MM_AUTO_COMPACT_WINDOW = '1000000'

$OR_DEFAULT_OPUS   = 'z-ai/glm-5.1'
$OR_DEFAULT_SONNET = 'anthropic/claude-sonnet-4.6'
$OR_DEFAULT_HAIKU  = 'z-ai/glm-4.5-air'

# Per-slot defaults for z.ai (z.ai official recommended explicit mapping).
# Server-side routing defaults to GLM-4.7, not GLM-5.1, so we set these explicitly.
$ZAI_DEFAULT_OPUS   = 'glm-5.1'
$ZAI_DEFAULT_SONNET = 'glm-5-turbo'
$ZAI_DEFAULT_HAIKU  = 'glm-4.5-air'

# Per-slot defaults for MiniMax. MiniMax's official guidance keeps all 3 slots on the
# same M3[1m] model — CLAUDE_CODE_AUTO_COMPACT_WINDOW is a single global setting, not
# per-slot, so mixing a 1M model with a ~200K model risks a real context-overflow error
# instead of a graceful compact. Keep uniform unless you know what you're doing.
$MM_DEFAULT_OPUS   = 'MiniMax-M3[1m]'
$MM_DEFAULT_SONNET = 'MiniMax-M3[1m]'
$MM_DEFAULT_HAIKU  = 'MiniMax-M3[1m]'

$MANAGED_KEYS = @(
  'ANTHROPIC_BASE_URL'
  'ANTHROPIC_AUTH_TOKEN'
  'ANTHROPIC_API_KEY'
  'ANTHROPIC_DEFAULT_OPUS_MODEL'
  'ANTHROPIC_DEFAULT_SONNET_MODEL'
  'ANTHROPIC_DEFAULT_HAIKU_MODEL'
  'ANTHROPIC_CUSTOM_MODEL_OPTION'
  'API_TIMEOUT_MS'
  'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC'
  'CLAUDE_CODE_AUTO_COMPACT_WINDOW'
)

function Test-Interactive {
  -not [System.Console]::IsInputRedirected
}

function Resolve-Model {
  param([string] $Alias)
  switch -Regex ($Alias) {
    '^(gemini-3\.1-pro|gemini)$'                    { 'google/gemini-3.1-pro-preview'; return }
    '^(gpt-5\.4|gpt|gpt5|gpt5\.4)$'                { 'openai/gpt-5.4'; return }
    '^(deepseek-v4-flash|deepseek-flash)$'          { 'deepseek/deepseek-v4-flash'; return }
    '^(deepseek-v4-pro|deepseek-pro)$'              { 'deepseek/deepseek-v4-pro'; return }
    '^(glm-5\.1|glm|glm5|glm5\.1)$'                { 'z-ai/glm-5.1'; return }
    '^glm-5-turbo$'                                 { 'z-ai/glm-5-turbo'; return }
    '^glm-4\.7$'                                    { 'z-ai/glm-4.7'; return }
    '^glm-4\.7-flash$'                              { 'z-ai/glm-4.7-flash'; return }
    '^(glm-4\.5-air|glm-air)$'                      { 'z-ai/glm-4.5-air'; return }
    '^glm-4\.6$'                                    { 'z-ai/glm-4.6'; return }
    '^(sonnet|sonnet-4\.6)$'                        { 'anthropic/claude-sonnet-4.6'; return }
    '^(opus|opus-4\.7)$'                            { 'anthropic/claude-opus-4.7'; return }
    '^(haiku|haiku-4\.5)$'                          { 'anthropic/claude-haiku-4.5'; return }
    '/'                                             { $Alias; return }
    default                                         { throw "unknown model alias '$Alias'" }
  }
}

function Resolve-MinimaxModel {
  # Expand a few convenience aliases to MiniMax's literal API model ID; anything
  # else (including future MiniMax model IDs we don't know about yet) passes
  # through unchanged, same as z.ai's direct-ID convention.
  param([string] $Alias)
  switch -Regex ($Alias) {
    '^(minimax|minimax-m3|m3|minimax-m3-1m|1m)$' { 'MiniMax-M3[1m]'; return }
    default                                      { $Alias; return }
  }
}

function Initialize-Dirs {
  if (-not (Test-Path $DC_DIR)) {
    New-Item -ItemType Directory -Force -Path $DC_DIR | Out-Null
  }
  if (-not (Test-Path $DC_STATE)) {
    $initial = [ordered] @{
      mode         = 'claude'
      opus_model   = $null
      sonnet_model = $null
      haiku_model  = $null
      switched_at  = $null
      stashed_env  = [ordered] @{}
    }
    $initial | ConvertTo-Json -Depth 10 | Set-Content -Path $DC_STATE -Encoding UTF8
  }
  $settingsDir = Split-Path -Parent $CC_SETTINGS
  if (-not (Test-Path $settingsDir)) {
    New-Item -ItemType Directory -Force -Path $settingsDir | Out-Null
  }
  if (-not (Test-Path $CC_SETTINGS)) {
    '{}' | Set-Content -Path $CC_SETTINGS -Encoding UTF8
  }
}

function Get-StateObject {
  Get-Content -Raw -Path $DC_STATE | ConvertFrom-Json
}

function Save-StateObject {
  param($State)
  $State | ConvertTo-Json -Depth 10 | Set-Content -Path $DC_STATE -Encoding UTF8
}

function Get-SettingsObject {
  Get-Content -Raw -Path $CC_SETTINGS | ConvertFrom-Json
}

function Save-SettingsObject {
  param($Settings)
  $Settings | ConvertTo-Json -Depth 10 | Set-Content -Path $CC_SETTINGS -Encoding UTF8
}

function Test-HasProperty {
  # Strict-mode-safe presence check. Avoids `.PSObject.Properties.Name -contains`,
  # which throws under Set-StrictMode v3 on empty PSCustomObjects (Windows PS 5.1).
  param($Object, [string] $Name)
  if ($null -eq $Object) { return $false }
  return ($null -ne $Object.PSObject.Properties[$Name])
}

function Set-EnvKey {
  param($Settings, [string] $Key, [string] $Value)
  if (-not (Test-HasProperty $Settings 'env') -or $null -eq $Settings.env) {
    $Settings | Add-Member -NotePropertyName 'env' -NotePropertyValue ([pscustomobject]@{}) -Force
  }
  if (Test-HasProperty $Settings.env $Key) {
    $Settings.env.$Key = $Value
  } else {
    $Settings.env | Add-Member -NotePropertyName $Key -NotePropertyValue $Value -Force
  }
}

function Remove-EnvKey {
  param($Settings, [string] $Key)
  if ((Test-HasProperty $Settings 'env') -and $null -ne $Settings.env -and
      (Test-HasProperty $Settings.env $Key)) {
    $Settings.env.PSObject.Properties.Remove($Key)
  }
}

function Get-EnvKey {
  # Returns $null if absent
  param($Settings, [string] $Key)
  if ((Test-HasProperty $Settings 'env') -and $null -ne $Settings.env -and
      (Test-HasProperty $Settings.env $Key)) {
    return $Settings.env.$Key
  }
  return $null
}

function Cleanup-EmptyEnv {
  param($Settings)
  if ((Test-HasProperty $Settings 'env') -and $null -ne $Settings.env) {
    if (@($Settings.env.PSObject.Properties).Count -eq 0) {
      $Settings.PSObject.Properties.Remove('env')
    }
  }
}

function Stash-ManagedEnv {
  $settings = Get-SettingsObject
  $state    = Get-StateObject
  $stash = [ordered] @{}
  foreach ($k in $MANAGED_KEYS) {
    $stash[$k] = Get-EnvKey -Settings $settings -Key $k  # may be $null
  }
  $state.stashed_env = [pscustomobject] $stash
  Save-StateObject -State $state
}

function Restore-ManagedEnv {
  $settings = Get-SettingsObject
  $state    = Get-StateObject
  foreach ($k in $MANAGED_KEYS) {
    Remove-EnvKey -Settings $settings -Key $k
  }
  if ((Test-HasProperty $state 'stashed_env') -and $null -ne $state.stashed_env) {
    foreach ($k in $MANAGED_KEYS) {
      if (Test-HasProperty $state.stashed_env $k) {
        $v = $state.stashed_env.$k
        if ($null -ne $v) { Set-EnvKey -Settings $settings -Key $k -Value $v }
      }
    }
  }
  Cleanup-EmptyEnv -Settings $settings
  Save-SettingsObject -Settings $settings
}

function Apply-OpenRouterEnv {
  param([string] $Key, [string] $Opus, [string] $Sonnet, [string] $Haiku)
  $settings = Get-SettingsObject
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_BASE_URL'             -Value $OR_BASE_URL
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_AUTH_TOKEN'           -Value $Key
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_API_KEY'              -Value ''
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_DEFAULT_OPUS_MODEL'   -Value $Opus
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_DEFAULT_SONNET_MODEL' -Value $Sonnet
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_DEFAULT_HAIKU_MODEL'  -Value $Haiku
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_CUSTOM_MODEL_OPTION'  -Value $Opus
  Save-SettingsObject -Settings $settings
}

function Apply-ZaiEnv {
  param([string] $Key, [string] $Opus, [string] $Sonnet, [string] $Haiku)
  $settings = Get-SettingsObject
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_BASE_URL'                       -Value $ZAI_BASE_URL
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_AUTH_TOKEN'                     -Value $Key
  Set-EnvKey -Settings $settings -Key 'API_TIMEOUT_MS'                           -Value $ZAI_API_TIMEOUT_MS
  Set-EnvKey -Settings $settings -Key 'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC' -Value '1'
  Remove-EnvKey -Settings $settings -Key 'ANTHROPIC_API_KEY'

  $pairs = @(
    @{ Key = 'ANTHROPIC_DEFAULT_OPUS_MODEL';   Value = $Opus   }
    @{ Key = 'ANTHROPIC_DEFAULT_SONNET_MODEL'; Value = $Sonnet }
    @{ Key = 'ANTHROPIC_DEFAULT_HAIKU_MODEL';  Value = $Haiku  }
  )
  foreach ($p in $pairs) {
    if ([string]::IsNullOrEmpty($p.Value)) {
      Remove-EnvKey -Settings $settings -Key $p.Key
    } else {
      Set-EnvKey -Settings $settings -Key $p.Key -Value $p.Value
    }
  }

  # Same fix as OpenRouter (LRN-20260618-001): without this, Claude Code's /model
  # picker validates non-Anthropic model IDs against its allowlist and rejects
  # them, causing a cycling-loop retry. Only set it if an explicit opus model was
  # given — an empty opus slot means server-side routing, nothing to bypass for.
  if (-not [string]::IsNullOrEmpty($Opus)) {
    Set-EnvKey -Settings $settings -Key 'ANTHROPIC_CUSTOM_MODEL_OPTION' -Value $Opus
  } else {
    Remove-EnvKey -Settings $settings -Key 'ANTHROPIC_CUSTOM_MODEL_OPTION'
  }

  Save-SettingsObject -Settings $settings
}

# MiniMax: always explicit on all 3 slots (official guidance — CLAUDE_CODE_AUTO_COMPACT_WINDOW
# is global, not per-slot, so leaving MiniMax's own server-side default in place isn't safe here
# the way z.ai's server-side routing is).
function Apply-MinimaxEnv {
  param([string] $Key, [string] $Opus, [string] $Sonnet, [string] $Haiku)
  $settings = Get-SettingsObject
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_BASE_URL'               -Value $MM_BASE_URL
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_AUTH_TOKEN'             -Value $Key
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_DEFAULT_OPUS_MODEL'     -Value $Opus
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_DEFAULT_SONNET_MODEL'   -Value $Sonnet
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_DEFAULT_HAIKU_MODEL'    -Value $Haiku
  Set-EnvKey -Settings $settings -Key 'ANTHROPIC_CUSTOM_MODEL_OPTION'    -Value $Opus
  Set-EnvKey -Settings $settings -Key 'CLAUDE_CODE_AUTO_COMPACT_WINDOW'  -Value $MM_AUTO_COMPACT_WINDOW
  Remove-EnvKey -Settings $settings -Key 'ANTHROPIC_API_KEY'
  Save-SettingsObject -Settings $settings
}

function Save-OrKey {
  param([string] $Key)
  if ([string]::IsNullOrEmpty($Key)) { throw 'empty API key' }
  if (-not $Key.StartsWith('sk-or-')) {
    Write-Warning "key doesn't start with 'sk-or-'; saving anyway"
  }
  Set-Content -Path $DC_OR_KEYFILE -Value $Key -NoNewline -Encoding UTF8
  Lock-FilePermissions -Path $DC_OR_KEYFILE
}

function Save-ZaiKey {
  param([string] $Key)
  if ([string]::IsNullOrEmpty($Key)) { throw 'empty API key' }
  Set-Content -Path $DC_ZAI_KEYFILE -Value $Key -NoNewline -Encoding UTF8
  Lock-FilePermissions -Path $DC_ZAI_KEYFILE
}

function Save-MmKey {
  param([string] $Key)
  if ([string]::IsNullOrEmpty($Key)) { throw 'empty API key' }
  Set-Content -Path $DC_MM_KEYFILE -Value $Key -NoNewline -Encoding UTF8
  Lock-FilePermissions -Path $DC_MM_KEYFILE
}

function Lock-FilePermissions {
  # Best-effort: restrict to current user only. icacls failures are non-fatal
  # since on misconfigured systems the user may already have appropriate ACLs.
  param([string] $Path)
  try {
    $user = "$env:USERDOMAIN\$env:USERNAME"
    if (-not $env:USERDOMAIN) { $user = $env:USERNAME }
    & icacls $Path /inheritance:r /grant:r "$($user):F" 2>$null | Out-Null
  } catch { }
}

function Read-OrKey  { if (Test-Path $DC_OR_KEYFILE)  { Get-Content -Raw -Path $DC_OR_KEYFILE  } else { $null } }
function Read-ZaiKey { if (Test-Path $DC_ZAI_KEYFILE) { Get-Content -Raw -Path $DC_ZAI_KEYFILE } else { $null } }
function Read-MmKey  { if (Test-Path $DC_MM_KEYFILE)  { Get-Content -Raw -Path $DC_MM_KEYFILE  } else { $null } }

function Read-SecretInput {
  param([string] $Prompt)
  $secure = Read-Host -Prompt $Prompt -AsSecureString
  $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
  try   { [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr) }
  finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

# Read-SlotModel LABEL DEFAULT_DISPLAY DEFAULT_VALUE  (used by z.ai — free text)
function Read-SlotModel {
  param([string] $Label, [string] $DefaultDisplay, [string] $DefaultValue)
  $prompt = ('{0,-6} model [{1}]' -f $Label, $DefaultDisplay)
  $val = Read-Host $prompt
  if ([string]::IsNullOrEmpty($val)) { return $DefaultValue }
  return $val
}

# Read-SlotMenu LABEL DefaultIdx models[]  (used by OpenRouter — numbered menu)
# Empty input → option DefaultIdx. Number → that option. Anything else → literal.
function Read-SlotMenu {
  param([string] $Label, [int] $DefaultIdx, [string[]] $Models)
  Write-Host "`n$($Label.PadRight(6)) model:"
  for ($i = 0; $i -lt $Models.Count; $i++) {
    $marker = if ($i + 1 -eq $DefaultIdx) { ' (default)' } else { '' }
    Write-Host ("  {0}) {1}{2}" -f ($i + 1), $Models[$i], $marker)
  }
  $val = Read-Host ("  Choice [{0}]" -f $DefaultIdx)
  if ([string]::IsNullOrEmpty($val)) { return $Models[$DefaultIdx - 1] }
  $n = 0
  if ([int]::TryParse($val, [ref] $n) -and $n -ge 1 -and $n -le $Models.Count) {
    return $Models[$n - 1]
  }
  return $val
}

function Format-Slot { param([string] $V) if ([string]::IsNullOrEmpty($V)) { '(server-side routing)' } else { $V } }

function Parse-ModeArgs {
  # Returns hashtable: Opus, Sonnet, Haiku, Key, LegacyModel
  # NOTE: parameter must NOT be named $Args — that collides with PowerShell's
  # automatic $args variable and silently breaks -ArgList binding (see LEARNINGS).
  param([string[]] $ArgList)
  $h = @{ Opus = ''; Sonnet = ''; Haiku = ''; Key = ''; LegacyModel = '' }
  $i = 0
  while ($i -lt $ArgList.Count) {
    switch ($ArgList[$i]) {
      '--opus-model'   { $h.Opus       = $ArgList[$i + 1]; $i += 2; break }
      '--sonnet-model' { $h.Sonnet     = $ArgList[$i + 1]; $i += 2; break }
      '--haiku-model'  { $h.Haiku      = $ArgList[$i + 1]; $i += 2; break }
      '--model'        { $h.LegacyModel = $ArgList[$i + 1]; $i += 2; break }
      '--key'          { $h.Key        = $ArgList[$i + 1]; $i += 2; break }
      '-h'             { Show-Usage; exit 0 }
      '--help'         { Show-Usage; exit 0 }
      default          { throw "unknown arg $($ArgList[$i])" }
    }
  }
  return $h
}

function Invoke-OpenRouter {
  param([string[]] $ArgList)
  Initialize-Dirs
  $a = Parse-ModeArgs -ArgList $ArgList

  if ($a.Key) {
    Save-OrKey -Key $a.Key
    Write-Output "Saved OpenRouter API key to $DC_OR_KEYFILE"
  }

  $savedKey = Read-OrKey
  if (-not $savedKey) {
    if (-not (Test-Interactive)) {
      throw "no OpenRouter key saved. Pass --key sk-or-... or run 'dcswitch set-key openrouter'."
    }
    $savedKey = Read-SecretInput -Prompt 'Enter OpenRouter API key (sk-or-...)'
    Save-OrKey -Key $savedKey
  }

  if ($a.LegacyModel) {
    Write-Warning '--model is deprecated; use --opus-model/--sonnet-model/--haiku-model'
    $resolved = Resolve-Model -Alias $a.LegacyModel
    $a.Opus = $resolved; $a.Sonnet = $resolved; $a.Haiku = $resolved
  }

  if ((Test-Interactive) -and (-not $a.Opus -or -not $a.Sonnet -or -not $a.Haiku)) {
    if (-not $a.Opus)   { $a.Opus   = Read-SlotMenu 'Opus'   1 @('z-ai/glm-5.1', 'z-ai/glm-4.7', 'anthropic/claude-opus-4.7', 'deepseek/deepseek-v4-flash') }
    if (-not $a.Sonnet) { $a.Sonnet = Read-SlotMenu 'Sonnet' 1 @('anthropic/claude-sonnet-4.6', 'z-ai/glm-5-turbo', 'z-ai/glm-4.7') }
    if (-not $a.Haiku)  { $a.Haiku  = Read-SlotMenu 'Haiku'  1 @('z-ai/glm-4.5-air', 'z-ai/glm-4.7-flash', 'anthropic/claude-haiku-4.5') }
  }

  if (-not $a.Opus)   { $a.Opus   = $OR_DEFAULT_OPUS }
  if (-not $a.Sonnet) { $a.Sonnet = $OR_DEFAULT_SONNET }
  if (-not $a.Haiku)  { $a.Haiku  = $OR_DEFAULT_HAIKU }

  $a.Opus   = Resolve-Model -Alias $a.Opus
  $a.Sonnet = Resolve-Model -Alias $a.Sonnet
  $a.Haiku  = Resolve-Model -Alias $a.Haiku

  $state = Get-StateObject
  if ($state.mode -eq 'claude') {
    Stash-ManagedEnv
  } elseif ($state.mode -ne 'openrouter') {
    # Switch between external modes: scrub residue, keep original stash
    $settings = Get-SettingsObject
    foreach ($k in $MANAGED_KEYS) { Remove-EnvKey -Settings $settings -Key $k }
    Save-SettingsObject -Settings $settings
  }
  Apply-OpenRouterEnv -Key $savedKey -Opus $a.Opus -Sonnet $a.Sonnet -Haiku $a.Haiku

  $state = Get-StateObject
  $state.mode         = 'openrouter'
  $state.opus_model   = $a.Opus
  $state.sonnet_model = $a.Sonnet
  $state.haiku_model  = $a.Haiku
  $state.switched_at  = (Get-Date).ToString('o')
  Save-StateObject -State $state

  @"
Switched to: OpenRouter
  Opus   = $($a.Opus)
  Sonnet = $($a.Sonnet)
  Haiku  = $($a.Haiku)
  base url    : $OR_BASE_URL
  settings    : $CC_SETTINGS

Restart Claude Code (start a new session) for env vars to apply.
"@
}

function Invoke-Zai {
  param([string[]] $ArgList)
  Initialize-Dirs
  $a = Parse-ModeArgs -ArgList $ArgList
  if ($a.LegacyModel) { throw "--model is not supported in 'zai' mode; use per-slot flags." }

  if ($a.Key) {
    Save-ZaiKey -Key $a.Key
    Write-Output "Saved Z.AI API key to $DC_ZAI_KEYFILE"
  }

  $savedKey = Read-ZaiKey
  if (-not $savedKey) {
    if (-not (Test-Interactive)) {
      throw "no Z.AI key saved. Pass --key or run 'dcswitch set-key zai'."
    }
    $savedKey = Read-SecretInput -Prompt 'Enter Z.AI API key'
    Save-ZaiKey -Key $savedKey
  }

  # Interactive: prompt for any slot not given on the CLI; Enter = use z.ai recommended default.
  if ((Test-Interactive) -and (-not $a.Opus -or -not $a.Sonnet -or -not $a.Haiku)) {
    if (-not $a.Opus)   { $a.Opus   = Read-SlotModel 'Opus'   $ZAI_DEFAULT_OPUS   $ZAI_DEFAULT_OPUS }
    if (-not $a.Sonnet) { $a.Sonnet = Read-SlotModel 'Sonnet' $ZAI_DEFAULT_SONNET $ZAI_DEFAULT_SONNET }
    if (-not $a.Haiku)  { $a.Haiku  = Read-SlotModel 'Haiku'  $ZAI_DEFAULT_HAIKU  $ZAI_DEFAULT_HAIKU }
  }
  # Non-interactive fallback: apply z.ai recommended defaults for unset slots
  if (-not $a.Opus)   { $a.Opus   = $ZAI_DEFAULT_OPUS }
  if (-not $a.Sonnet) { $a.Sonnet = $ZAI_DEFAULT_SONNET }
  if (-not $a.Haiku)  { $a.Haiku  = $ZAI_DEFAULT_HAIKU }

  $state = Get-StateObject
  if ($state.mode -eq 'claude') {
    Stash-ManagedEnv
  } elseif ($state.mode -ne 'zai') {
    $settings = Get-SettingsObject
    foreach ($k in $MANAGED_KEYS) { Remove-EnvKey -Settings $settings -Key $k }
    Save-SettingsObject -Settings $settings
  }
  Apply-ZaiEnv -Key $savedKey -Opus $a.Opus -Sonnet $a.Sonnet -Haiku $a.Haiku

  $state = Get-StateObject
  $state.mode         = 'zai'
  $state.opus_model   = if ($a.Opus)   { $a.Opus }   else { $null }
  $state.sonnet_model = if ($a.Sonnet) { $a.Sonnet } else { $null }
  $state.haiku_model  = if ($a.Haiku)  { $a.Haiku }  else { $null }
  $state.switched_at  = (Get-Date).ToString('o')
  Save-StateObject -State $state

  @"
Switched to: z.ai
  Opus   = $(Format-Slot $a.Opus)
  Sonnet = $(Format-Slot $a.Sonnet)
  Haiku  = $(Format-Slot $a.Haiku)
  base url    : $ZAI_BASE_URL
  settings    : $CC_SETTINGS

Restart Claude Code (start a new session) for env vars to apply.
"@
}

function Invoke-Minimax {
  param([string[]] $ArgList)
  Initialize-Dirs
  $a = Parse-ModeArgs -ArgList $ArgList
  if ($a.LegacyModel) { throw "--model is not supported in 'minimax' mode; use per-slot flags." }

  if ($a.Key) {
    Save-MmKey -Key $a.Key
    Write-Output "Saved MiniMax API key to $DC_MM_KEYFILE"
  }

  $savedKey = Read-MmKey
  if (-not $savedKey) {
    if (-not (Test-Interactive)) {
      throw "no MiniMax key saved. Pass --key or run 'dcswitch set-key minimax'."
    }
    $savedKey = Read-SecretInput -Prompt 'Enter MiniMax API key'
    Save-MmKey -Key $savedKey
  }

  # Interactive: prompt for any slot not given on the CLI; Enter = MiniMax-M3[1m]
  if ((Test-Interactive) -and (-not $a.Opus -or -not $a.Sonnet -or -not $a.Haiku)) {
    if (-not $a.Opus)   { $a.Opus   = Read-SlotModel 'Opus'   $MM_DEFAULT_OPUS   $MM_DEFAULT_OPUS }
    if (-not $a.Sonnet) { $a.Sonnet = Read-SlotModel 'Sonnet' $MM_DEFAULT_SONNET $MM_DEFAULT_SONNET }
    if (-not $a.Haiku)  { $a.Haiku  = Read-SlotModel 'Haiku'  $MM_DEFAULT_HAIKU  $MM_DEFAULT_HAIKU }
  }
  # Non-interactive fallback: MiniMax defaults for unset slots
  if (-not $a.Opus)   { $a.Opus   = $MM_DEFAULT_OPUS }
  if (-not $a.Sonnet) { $a.Sonnet = $MM_DEFAULT_SONNET }
  if (-not $a.Haiku)  { $a.Haiku  = $MM_DEFAULT_HAIKU }

  # Expand convenience aliases (minimax/m3/minimax-m3-1m/1m); literal IDs pass through.
  $a.Opus   = Resolve-MinimaxModel -Alias $a.Opus
  $a.Sonnet = Resolve-MinimaxModel -Alias $a.Sonnet
  $a.Haiku  = Resolve-MinimaxModel -Alias $a.Haiku

  $state = Get-StateObject
  if ($state.mode -eq 'claude') {
    Stash-ManagedEnv
  } elseif ($state.mode -ne 'minimax') {
    $settings = Get-SettingsObject
    foreach ($k in $MANAGED_KEYS) { Remove-EnvKey -Settings $settings -Key $k }
    Save-SettingsObject -Settings $settings
  }
  Apply-MinimaxEnv -Key $savedKey -Opus $a.Opus -Sonnet $a.Sonnet -Haiku $a.Haiku

  $state = Get-StateObject
  $state.mode         = 'minimax'
  $state.opus_model   = $a.Opus
  $state.sonnet_model = $a.Sonnet
  $state.haiku_model  = $a.Haiku
  $state.switched_at  = (Get-Date).ToString('o')
  Save-StateObject -State $state

  @"
Switched to: MiniMax
  Opus   = $($a.Opus)
  Sonnet = $($a.Sonnet)
  Haiku  = $($a.Haiku)
  base url             : $MM_BASE_URL
  auto-compact window  : $MM_AUTO_COMPACT_WINDOW tokens
  settings             : $CC_SETTINGS

Restart Claude Code (start a new session) for env vars to apply.
"@
}

function Invoke-Claude {
  Initialize-Dirs
  $state = Get-StateObject
  if ($state.mode -eq 'claude') {
    Write-Output 'Already in claude mode (no overrides active). Nothing to do.'
    return
  }
  Restore-ManagedEnv
  $state = Get-StateObject
  $state.mode         = 'claude'
  $state.opus_model   = $null
  $state.sonnet_model = $null
  $state.haiku_model  = $null
  $state.switched_at  = (Get-Date).ToString('o')
  $state.stashed_env  = [pscustomobject]@{}
  Save-StateObject -State $state

  @"
Switched to: Claude (default)
  Anthropic subscription / API key login is restored automatically (credentials.json unchanged).
  Restart Claude Code for the change to apply.
"@
}

function Show-Status {
  Initialize-Dirs
  $state = Get-StateObject
  $opus   = if ($state.opus_model)   { [string] $state.opus_model }   else { '' }
  $sonnet = if ($state.sonnet_model) { [string] $state.sonnet_model } else { '' }
  $haiku  = if ($state.haiku_model)  { [string] $state.haiku_model }  else { '' }
  $switched = if ($state.switched_at) { [string] $state.switched_at } else { '-' }
  $orKey  = if (Test-Path $DC_OR_KEYFILE)  { 'yes' } else { 'no' }
  $zaiKey = if (Test-Path $DC_ZAI_KEYFILE) { 'yes' } else { 'no' }
  $mmKey  = if (Test-Path $DC_MM_KEYFILE)  { 'yes' } else { 'no' }

  @"
mode         : $($state.mode)
opus model   : $(Format-Slot $opus)
sonnet model : $(Format-Slot $sonnet)
haiku model  : $(Format-Slot $haiku)
switched_at  : $switched
or  key      : $orKey  ($DC_OR_KEYFILE)
zai key      : $zaiKey  ($DC_ZAI_KEYFILE)
minimax key  : $mmKey  ($DC_MM_KEYFILE)
settings     : $CC_SETTINGS
"@

  if ($state.mode -eq 'openrouter' -or $state.mode -eq 'zai' -or $state.mode -eq 'minimax') {
    $settings = Get-SettingsObject
    if ((Test-HasProperty $settings 'env') -and $null -ne $settings.env) {
      $shown = [ordered] @{}
      foreach ($p in $settings.env.PSObject.Properties) {
        if ($p.Name -like 'ANTHROPIC_*' -or $p.Name -eq 'API_TIMEOUT_MS' -or $p.Name -eq 'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC' -or $p.Name -eq 'CLAUDE_CODE_AUTO_COMPACT_WINDOW') {
          $val = $p.Value
          if ($p.Name -eq 'ANTHROPIC_AUTH_TOKEN') { $val = '***REDACTED***' }
          $shown[$p.Name] = $val
        }
      }
      Write-Output 'current env in settings.json:'
      ($shown | ConvertTo-Json -Depth 5)
    }
  }
}

function Set-ApiKey {
  param([string[]] $ArgList)
  Initialize-Dirs
  $target = 'openrouter'
  $key = ''
  $i = 0
  if ($ArgList.Count -gt 0 -and -not $ArgList[0].StartsWith('--')) {
    $target = $ArgList[0]; $i = 1
  }
  while ($i -lt $ArgList.Count) {
    switch ($ArgList[$i]) {
      '--key'  { $key = $ArgList[$i + 1]; $i += 2; break }
      default  { throw "unknown arg $($ArgList[$i])" }
    }
  }

  switch ($target) {
    'openrouter' {
      if (-not $key) {
        if (-not (Test-Interactive)) { throw '--key required in non-interactive mode' }
        $key = Read-SecretInput -Prompt 'Enter OpenRouter API key (sk-or-...)'
      }
      Save-OrKey -Key $key
      Write-Output "Saved OpenRouter API key to $DC_OR_KEYFILE"
    }
    'zai' {
      if (-not $key) {
        if (-not (Test-Interactive)) { throw '--key required in non-interactive mode' }
        $key = Read-SecretInput -Prompt 'Enter Z.AI API key'
      }
      Save-ZaiKey -Key $key
      Write-Output "Saved Z.AI API key to $DC_ZAI_KEYFILE"
    }
    'minimax' {
      if (-not $key) {
        if (-not (Test-Interactive)) { throw '--key required in non-interactive mode' }
        $key = Read-SecretInput -Prompt 'Enter MiniMax API key'
      }
      Save-MmKey -Key $key
      Write-Output "Saved MiniMax API key to $DC_MM_KEYFILE"
    }
    default { throw "unknown target '$target' (use openrouter|zai|minimax)" }
  }

  # Re-apply if currently active in that mode
  $state = Get-StateObject
  if ($target -eq 'openrouter' -and $state.mode -eq 'openrouter') {
    Apply-OpenRouterEnv -Key $key -Opus $state.opus_model -Sonnet $state.sonnet_model -Haiku $state.haiku_model
    Write-Output 'Re-applied to settings.json (currently in openrouter mode).'
  }
  elseif ($target -eq 'zai' -and $state.mode -eq 'zai') {
    $o = if ($state.opus_model)   { [string] $state.opus_model }   else { '' }
    $s = if ($state.sonnet_model) { [string] $state.sonnet_model } else { '' }
    $h = if ($state.haiku_model)  { [string] $state.haiku_model }  else { '' }
    Apply-ZaiEnv -Key $key -Opus $o -Sonnet $s -Haiku $h
    Write-Output 'Re-applied to settings.json (currently in zai mode).'
  }
  elseif ($target -eq 'minimax' -and $state.mode -eq 'minimax') {
    $o = if ($state.opus_model)   { [string] $state.opus_model }   else { '' }
    $s = if ($state.sonnet_model) { [string] $state.sonnet_model } else { '' }
    $h = if ($state.haiku_model)  { [string] $state.haiku_model }  else { '' }
    Apply-MinimaxEnv -Key $key -Opus $o -Sonnet $s -Haiku $h
    Write-Output 'Re-applied to settings.json (currently in minimax mode).'
  }
}

function List-Models {
  param([string[]] $ArgList)
  $target = if ($ArgList.Count -gt 0) { $ArgList[0] } else { 'openrouter' }
  switch ($target) {
    'openrouter' {
      @"
OpenRouter aliases (use --opus-model/--sonnet-model/--haiku-model):
  gemini-3.1-pro    google/gemini-3.1-pro-preview
  gpt-5.4           openai/gpt-5.4
  glm-5.1           z-ai/glm-5.1
  glm-5-turbo       z-ai/glm-5-turbo
  glm-4.7           z-ai/glm-4.7
  glm-4.7-flash     z-ai/glm-4.7-flash
  glm-4.5-air       z-ai/glm-4.5-air
  glm-4.6           z-ai/glm-4.6
  sonnet-4.6        anthropic/claude-sonnet-4.6
  opus-4.7          anthropic/claude-opus-4.7
  haiku-4.5         anthropic/claude-haiku-4.5

Or pass any full OpenRouter ID (vendor/model).

Defaults (when no --*-model given):
  Opus   = $OR_DEFAULT_OPUS
  Sonnet = $OR_DEFAULT_SONNET
  Haiku  = $OR_DEFAULT_HAIKU

Interactive menu options (when no flags given, terminal detected):
  Opus:   z-ai/glm-5.1 (default), z-ai/glm-4.7, anthropic/claude-opus-4.7
  Sonnet: anthropic/claude-sonnet-4.6 (default), z-ai/glm-5-turbo, z-ai/glm-4.7
  Haiku:  z-ai/glm-4.5-air (default), z-ai/glm-4.7-flash, anthropic/claude-haiku-4.5
"@
    }
    'zai' {
      @"
Z.AI models (pass the ID directly; no aliases):
  glm-5.1           latest flagship (Opus default)
  glm-5-turbo       fast & capable (Sonnet default)
  glm-4.7           previous flagship
  glm-4.5-air       lightweight (Haiku default)
  glm-4.6           mid-tier

Defaults (when no --*-model given):
  Opus   = $ZAI_DEFAULT_OPUS
  Sonnet = $ZAI_DEFAULT_SONNET
  Haiku  = $ZAI_DEFAULT_HAIKU

Note: z.ai server-side routing defaults to GLM-4.7, not GLM-5.1.
Explicit defaults are applied so you always get the recommended models.
"@
    }
    'minimax' {
      @"
MiniMax models (pass the ID directly; aliases below expand to it):
  MiniMax-M3[1m]    1M context, agentic coding + extended thinking (only 1M model)

Aliases: minimax, minimax-m3, m3, minimax-m3-1m, 1m -> MiniMax-M3[1m]

Default: all 3 slots (Opus/Sonnet/Haiku) = MiniMax-M3[1m].
Keep it that way. CLAUDE_CODE_AUTO_COMPACT_WINDOW=1000000 is set globally
(not per-slot) whenever minimax mode is active -- mixing in a ~200K model
(e.g. MiniMax-M2.5) on another slot risks a real context-overflow error
instead of a graceful compact.

Base URL: $MM_BASE_URL (international platform.minimax.io account/keys only;
api.minimaxi.com is a separate China-only platform, not supported here).
"@
    }
    default { throw "unknown target '$target' (use openrouter|zai|minimax)" }
  }
}

function Show-Usage {
  @"
dcswitch — switch Claude Code between default (Anthropic), OpenRouter, z.ai, and MiniMax

Commands:
  dcswitch claude
  dcswitch openrouter [--opus-model M] [--sonnet-model M] [--haiku-model M] [--key K]
                      [--model M  (legacy: applies to all 3 slots)]
  dcswitch zai        [--opus-model M] [--sonnet-model M] [--haiku-model M] [--key K]
  dcswitch minimax    [--opus-model M] [--sonnet-model M] [--haiku-model M] [--key K]
  dcswitch status
  dcswitch set-key [openrouter|zai|minimax] [--key K]
  dcswitch list-models [openrouter|zai|minimax]

OpenRouter defaults: Opus=$OR_DEFAULT_OPUS, Sonnet=$OR_DEFAULT_SONNET, Haiku=$OR_DEFAULT_HAIKU
Z.AI defaults: Opus=$ZAI_DEFAULT_OPUS, Sonnet=$ZAI_DEFAULT_SONNET, Haiku=$ZAI_DEFAULT_HAIKU
MiniMax defaults: Opus=$MM_DEFAULT_OPUS, Sonnet=$MM_DEFAULT_SONNET, Haiku=$MM_DEFAULT_HAIKU
  (sets CLAUDE_CODE_AUTO_COMPACT_WINDOW=$MM_AUTO_COMPACT_WINDOW; keep all 3 slots on a
  [1m] model, see 'dcswitch list-models minimax')

Storage:
  $DC_DIR
  $CC_SETTINGS  (touched, partial keys)
  ~/.claude/.credentials.json  NEVER touched.
"@
}

if (-not $Command) { Show-Usage; exit 1 }

try {
  switch ($Command) {
    'openrouter'   { Invoke-OpenRouter -ArgList $Rest }
    'zai'          { Invoke-Zai        -ArgList $Rest }
    'minimax'      { Invoke-Minimax    -ArgList $Rest }
    'claude'       { Invoke-Claude }
    'status'       { Show-Status }
    'set-key'      { Set-ApiKey  -ArgList $Rest }
    'list-models'  { List-Models -ArgList $Rest }
    'help'         { Show-Usage }
    '-h'           { Show-Usage }
    '--help'       { Show-Usage }
    default        { Write-Error "unknown command '$Command'"; Show-Usage; exit 1 }
  }
} catch {
  Write-Error $_.Exception.Message
  exit 2
}
