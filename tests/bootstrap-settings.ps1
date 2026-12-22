$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# Load the functions without running the interactive bootstrap or changing this PC.
$bootstrap = Join-Path (Split-Path -Parent $PSScriptRoot) 'bootstrap.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($bootstrap, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw 'Bootstrap syntax is invalid.' }
foreach ($name in @('Set-InternationalKeyboard', 'Invoke-WorkModules')) {
    $definition = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name }, $true)
    if ($definition) { . ([scriptblock]::Create($definition.Extent.Text)) }
}

function Assert-Equal($Actual, $Expected, [string]$Message) {
    if ($Actual -ne $Expected) { throw "$Message (expected '$Expected', got '$Actual')" }
}

function Get-WinUserLanguageList { return ,$script:languages }
function Set-WinUserLanguageList($LanguageList, [switch]$Force) { $script:languages = $LanguageList }
function Set-WinDefaultInputMethodOverride([string]$InputTip) { $script:defaultTip = $InputTip }
function Get-WinDefaultInputMethodOverride { return [pscustomobject]@{ InputMethodTip = $script:defaultTip } }
function Write-Ok([string]$Text) {}
function Write-Info([string]$Text) {}
function Write-Title([string]$Text) {}

$failures = 0
foreach ($testCase in @(
    @{ Languages = @('pt-BR', 'en-US'); ExpectedLanguages = 'pt-BR'; Tip = '0416:00020409' }
    @{ Languages = @('en-US'); ExpectedLanguages = 'en-US'; Tip = '0409:00020409' }
    @{ Languages = @('fr-FR'); ExpectedLanguages = 'en-US'; Tip = '0409:00020409' }
)) {
    try {
        $script:languages = New-WinUserLanguageList $testCase.Languages[0]
        foreach ($tag in ($testCase.Languages | Select-Object -Skip 1)) { $script:languages.Add($tag) }
        $script:defaultTip = $null
        if (-not (Get-Command Set-InternationalKeyboard -ErrorAction SilentlyContinue)) { throw 'International keyboard setup is missing.' }
        Set-InternationalKeyboard
        Set-InternationalKeyboard
        Assert-Equal (($script:languages.LanguageTag) -join ',') $testCase.ExpectedLanguages 'Only the target preferred language should remain'
        Assert-Equal (($script:languages.InputMethodTips) -join ',') $testCase.Tip 'US International must be the only keyboard'
        Assert-Equal $script:defaultTip $testCase.Tip 'US International must be the default keyboard'
        Write-Host "PASS: keyboard for $($testCase.ExpectedLanguages)"
    } catch {
        $failures++
        Write-Host "FAIL: keyboard for $($testCase.ExpectedLanguages): $_"
    }
}

$script:moduleSelection = '2'
function Read-Host { return $script:moduleSelection }
function Test-StepComplete { return $false }
function Install-WinGetPackage([string]$Id, [string]$Name) { $script:installed = $Id }
function Start-AppIfKnown([string]$Name) { $script:opened = $Name }
function Wait-ManualConfirmation([string]$Text) { $script:confirmed = $true }
function Invoke-Step([string]$Id, [string]$Title, [scriptblock]$Action) {
    & $Action
    $script:completed = $Id
    $script:steps += $Id
}

try {
    $script:installed = $null
    $script:opened = $null
    $script:completed = $null
    $script:steps = @()
    $script:confirmed = $false
    Invoke-WorkModules
    Assert-Equal $script:installed 'Microsoft.Teams' 'Selecting Outserv must install Teams'
    Assert-Equal $script:opened 'Microsoft Teams' 'Teams must open for account setup'
    Assert-Equal $script:confirmed $true 'Outserv must wait for login confirmation'
    Assert-Equal $script:completed 'work.module.outserv.teams' 'Outserv needs an independent resumable step'
    Write-Host 'PASS: Outserv Teams setup'
} catch {
    $failures++
    Write-Host "FAIL: Outserv Teams setup: $_"
}

function Configure-ChefAiWireGuard {}
function Configure-ChefAiClaudeDesktop {}
function Configure-GitDirectoryIdentity([string]$ModuleId, [string]$Directory) { $script:gitDirectory = $Directory }
function Assert-WslUsername { return 'test-user' }
function Invoke-WslBootstrapScript([string]$LinuxUser, [string[]]$ScriptArguments) {
    $script:cloneUser = $LinuxUser
    $script:clonePhase = $ScriptArguments -join ','
}

try {
    $script:moduleSelection = '1'
    $script:steps = @()
    $script:gitDirectory = $null
    $script:clonePhase = $null
    $script:cloneUser = $null
    Invoke-WorkModules
    Assert-Equal $script:gitDirectory 'development/chefai' 'ChefAI Git identity must use the clone directory'
    Assert-Equal $script:clonePhase 'chefai-repositories' 'ChefAI must invoke the repository clone phase'
    Assert-Equal $script:cloneUser 'test-user' 'Cloning must run as the WSL user'
    if ($script:steps -notcontains 'work.module.chef-ai.repositories') { throw 'The clone phase must have a resumable step.' }
    Write-Host 'PASS: ChefAI repository setup'
} catch {
    $failures++
    Write-Host "FAIL: ChefAI repository setup: $_"
}

if ($failures) { throw "$failures test(s) failed." }
Write-Host 'All bootstrap settings tests passed.'
