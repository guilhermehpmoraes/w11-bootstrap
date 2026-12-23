# Bootstrap unificado para os perfis pessoal e de trabalho.
[CmdletBinding()]
param(
    [ValidateSet('All', 'Preflight', 'Apps', 'WSL', 'Final')]
    [string] $Stage = 'All',
    [ValidateSet('Personal', 'Work')]
    [string] $Profile = '',
    [string] $ConfigPath = '',
    [switch] $ResetState
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$WslScriptPath = Join-Path $ScriptRoot 'scripts\wsl-bootstrap.sh'
$ProfileSelectionPath = Join-Path $ScriptRoot '.bootstrap-profile'

function Write-Title([string] $Text) {
    Write-Host "`n============================================================" -ForegroundColor DarkCyan
    Write-Host " $Text" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor DarkCyan
}
function Write-Info([string] $Text) { Write-Host "[INFO] $Text" -ForegroundColor Cyan }
function Write-Ok([string] $Text)   { Write-Host "[ OK ] $Text" -ForegroundColor Green }
function Write-Warn([string] $Text) { Write-Host "[WARN] $Text" -ForegroundColor Yellow }

function Read-Choice {
    param([string] $Prompt, [System.Collections.IDictionary] $Choices)
    while ($true) {
        Write-Host ''
        foreach ($entry in $Choices.GetEnumerator()) { Write-Host "  [$($entry.Key)] $($entry.Value)" }
        $answer = (Read-Host $Prompt).Trim().ToUpperInvariant()
        if ($Choices.Contains($answer)) { return $answer }
        Write-Warn 'Opcao invalida.'
    }
}

function Test-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-Administrator)) {
    Write-Host 'Abra o PowerShell como Administrador e execute o script novamente.' -ForegroundColor Yellow
    exit 1
}

function Save-ProfileSelection([string] $SelectedProfile) {
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($ProfileSelectionPath, $SelectedProfile, $utf8)
}

function Select-BootstrapProfile([string] $RequestedProfile) {
    if (-not [string]::IsNullOrWhiteSpace($RequestedProfile)) {
        Save-ProfileSelection $RequestedProfile
        return $RequestedProfile
    }

    $savedProfile = ''
    if (Test-Path -LiteralPath $ProfileSelectionPath) {
        $savedProfile = (Get-Content -LiteralPath $ProfileSelectionPath -Raw).Trim()
    }

    if ($savedProfile -in @('Personal', 'Work')) {
        $savedLabel = if ($savedProfile -eq 'Personal') { 'Pessoal' } else { 'Trabalho' }
        Write-Title "Perfil salvo: $savedLabel"
        $savedChoice = Read-Choice 'Como deseja continuar?' ([ordered]@{
            C = "Continuar com o perfil $savedLabel"
            T = 'Trocar de perfil'
            S = 'Sair'
        })
        if ($savedChoice -eq 'C') { return $savedProfile }
        if ($savedChoice -eq 'S') { exit 0 }
    }

    Write-Title 'Escolha o perfil deste computador'
    $choice = Read-Choice 'Qual bootstrap deseja executar?' ([ordered]@{
        P = 'Pessoal: jogos, Google Drive, Playnite, NVIDIA e ferramentas pessoais'
        W = 'Trabalho: conjunto enxuto e opcao de identidade Git corporativa'
        S = 'Sair'
    })
    if ($choice -eq 'S') { exit 0 }

    $selected = if ($choice -eq 'P') { 'Personal' } else { 'Work' }
    Save-ProfileSelection $selected
    return $selected
}

$Profile = Select-BootstrapProfile $Profile
$IsPersonal = $Profile -eq 'Personal'
$IsWork = $Profile -eq 'Work'
$ProfileSlug = $Profile.ToLowerInvariant()
$ProfileLabel = if ($IsPersonal) { 'Pessoal' } else { 'Trabalho' }
$StatePath = Join-Path $ScriptRoot ".bootstrap-state.$ProfileSlug.json"
$LegacyDirectory = Join-Path $ScriptRoot $ProfileSlug
$LegacyStatePath = Join-Path $LegacyDirectory '.bootstrap-state.json'

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $localConfig = Join-Path $ScriptRoot 'config.local.psd1'
    $legacyConfig = Join-Path $LegacyDirectory 'config.local.psd1'
    $ConfigPath = if (Test-Path -LiteralPath $localConfig) {
        $localConfig
    } elseif (Test-Path -LiteralPath $legacyConfig) {
        Write-Warn "Usando a configuracao local legada: $legacyConfig"
        $legacyConfig
    } else {
        Join-Path $ScriptRoot 'config.example.psd1'
    }
}
$ConfigPath = (Resolve-Path -LiteralPath $ConfigPath).Path
$ImportedConfig = Import-PowerShellDataFile -LiteralPath $ConfigPath
if ($ImportedConfig.ContainsKey('Profiles')) {
    if (-not $ImportedConfig.Profiles.ContainsKey($Profile)) {
        throw "O arquivo de configuracao nao possui o perfil '$Profile'."
    }
    $Config = $ImportedConfig.Profiles[$Profile]
} else {
    # Compatibilidade com config.local.psd1 das antigas pastas personal/ e work/.
    $Config = $ImportedConfig
}

function Test-ProfileFeature([string] $Name) {
    if ($Config.ContainsKey('Features') -and $Config.Features.ContainsKey($Name)) {
        return [bool]$Config.Features[$Name]
    }
    $personalDefaults = @('NvidiaGameReady')
    $workDefaults = @('WorkPolicy', 'WorkGitIdentity')
    return ($IsPersonal -and $Name -in $personalDefaults) -or ($IsWork -and $Name -in $workDefaults)
}

function Set-InternationalKeyboard {
    $currentLanguages = Get-WinUserLanguageList
    $targetLanguage = $currentLanguages | Where-Object LanguageTag -eq 'pt-BR' | Select-Object -First 1
    if (-not $targetLanguage) {
        $targetLanguage = $currentLanguages | Where-Object LanguageTag -eq 'en-US' | Select-Object -First 1
    }
    $targetLanguageTag = if ($targetLanguage) { $targetLanguage.LanguageTag } else { 'en-US' }

    # Windows restores a language's default layout when that language has no input methods.
    # Keep one preferred language so it cannot add a second layout back.
    Write-Info "O Windows associa layouts aos idiomas; a lista de idiomas preferidos sera reduzida a $targetLanguageTag para manter um unico teclado."
    $languages = New-WinUserLanguageList -Language $targetLanguageTag
    $targetLanguage = $languages[0]
    $inputTip = if ($targetLanguage.LanguageTag -eq 'pt-BR') { '0416:00020409' } else { '0409:00020409' }
    $targetLanguage.InputMethodTips.Clear()
    $targetLanguage.InputMethodTips.Add($inputTip)
    Set-WinUserLanguageList -LanguageList $languages -Force
    Set-WinDefaultInputMethodOverride -InputTip $inputTip

    $configuredLanguages = Get-WinUserLanguageList
    $configured = @(
        foreach ($language in $configuredLanguages) {
            foreach ($tip in $language.InputMethodTips) {
                [string]$tip
            }
        }
    )
    $default = Get-WinDefaultInputMethodOverride
    $configuredTags = @($configuredLanguages | ForEach-Object { $_.LanguageTag })
    if ($configuredLanguages.Count -ne 1 -or $configuredTags[0] -ne $targetLanguageTag -or $configured.Count -ne 1 -or $configured[0] -ne $inputTip -or -not $default -or $default.InputMethodTip -ne $inputTip) {
        $configuredSummary = @(
            foreach ($language in $configuredLanguages) {
                '{0}=[{1}]' -f $language.LanguageTag, (@($language.InputMethodTips) -join ',')
            }
        ) -join '; '
        $defaultTip = if ($default) { $default.InputMethodTip } else { '(nenhum)' }
        throw "Nao consegui confirmar o US International como unico teclado. Configurado: $configuredSummary; padrao: $defaultTip."
    }
    Write-Ok 'Teclado US International configurado. Saia e entre novamente no Windows para aplicar a mudanca em aplicativos abertos.'
}

function Set-CloudflareDns {
    $adapters = @(Get-NetAdapter -Physical | Where-Object Status -eq 'Up')
    if ($adapters.Count -eq 0) {
        throw 'Conecte o Wi-Fi ou Ethernet para configurar o DNS da Cloudflare.'
    }

    $servers = @('1.1.1.1', '1.0.0.1', '2606:4700:4700::1111', '2606:4700:4700::1001')
    foreach ($adapter in $adapters) {
        Set-DnsClientServerAddress -InterfaceIndex $adapter.ifIndex -ServerAddresses $servers
        $configured = Get-DnsClientServerAddress -InterfaceIndex $adapter.ifIndex |
            Sort-Object AddressFamily | ForEach-Object { $_.ServerAddresses }
        if (($configured -join ',') -ne ($servers -join ',')) {
            throw "Nao consegui confirmar o DNS da Cloudflare em $($adapter.Name)."
        }
        Write-Ok "DNS da Cloudflare configurado em $($adapter.Name)."
    }
}

function New-EmptyState { return @{ Completed = @(); Data = @{} } }

function Read-State {
    if (-not (Test-Path -LiteralPath $StatePath)) { return New-EmptyState }
    try {
        $raw = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
        $result = New-EmptyState
        $result.Completed = @($raw.Completed)
        if ($null -ne $raw.Data) {
            foreach ($property in $raw.Data.PSObject.Properties) {
                $result.Data[$property.Name] = $property.Value
            }
        }
        return $result
    } catch {
        throw "Estado local corrompido. Rode com -ResetState. Detalhe: $($_.Exception.Message)"
    }
}

function Add-StateAliases {
    param([hashtable] $CurrentState)
    $aliases = @{
        'preflight.debloat-confirmed' = 'preflight.debloat'
        'wsl.install-arch' = 'wsl.install'
        'wsl.bitwarden-bridge' = 'wsl.bitwarden'
        'final.terminal-dracula' = 'final.dracula'
    }
    foreach ($oldId in $aliases.Keys) {
        $newId = $aliases[$oldId]
        if ($CurrentState.Completed -contains $oldId -and $CurrentState.Completed -notcontains $newId) {
            $CurrentState.Completed += $newId
        }
    }
}

function Save-State {
    $temporary = "$StatePath.tmp"
    $payload = [ordered]@{
        Version = 1
        UpdatedAt = (Get-Date).ToString('o')
        Completed = @($script:State.Completed | Sort-Object -Unique)
        Data = $script:State.Data
    }
    $json = $payload | ConvertTo-Json -Depth 10
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($temporary, $json, $utf8)
    Move-Item -LiteralPath $temporary -Destination $StatePath -Force
}

if ($ResetState) {
    if (Test-Path -LiteralPath $StatePath) { Remove-Item -LiteralPath $StatePath -Force }
} elseif (-not (Test-Path -LiteralPath $StatePath) -and (Test-Path -LiteralPath $LegacyStatePath)) {
    Copy-Item -LiteralPath $LegacyStatePath -Destination $StatePath
    Write-Ok "Estado do antigo perfil $ProfileLabel importado automaticamente."
}
$script:State = Read-State
Add-StateAliases $script:State
Save-State

function Test-StepComplete([string] $Id) { return $script:State.Completed -contains $Id }
function Complete-Step([string] $Id) {
    if (-not (Test-StepComplete $Id)) {
        $script:State.Completed += $Id
        Save-State
    }
}

function Wait-ManualConfirmation {
    param([string] $Instruction, [string] $OpenTarget = '')
    Write-Host "`n$Instruction" -ForegroundColor White
    if (-not [string]::IsNullOrWhiteSpace($OpenTarget)) {
        try { Start-Process $OpenTarget | Out-Null } catch { Write-Warn "Nao consegui abrir automaticamente: $OpenTarget" }
    }
    $choice = Read-Choice 'Confirme a etapa' ([ordered]@{
        C = 'Conclui; continuar'
        L = 'Deixar para a proxima execucao'
        S = 'Salvar e sair'
    })
    if ($choice -eq 'L') { throw [OperationCanceledException]::new('Etapa deixada para depois.') }
    if ($choice -eq 'S') { Save-State; exit 0 }
}

function Invoke-Step {
    param([string] $Id, [string] $Title, [scriptblock] $Action)
    if (Test-StepComplete $Id) { Write-Ok "$Title (ja concluido)"; return }

    Write-Title $Title
    $choice = Read-Choice 'O que deseja fazer?' ([ordered]@{
        E = 'Executar agora'
        P = 'Pular por enquanto'
        S = 'Salvar e sair'
    })
    if ($choice -eq 'P') { Write-Warn 'Etapa mantida como pendente.'; return }
    if ($choice -eq 'S') { Save-State; exit 0 }

    while ($true) {
        try {
            & $Action
            Complete-Step $Id
            Write-Ok "$Title concluido."
            return
        } catch [OperationCanceledException] {
            Write-Warn $_.Exception.Message
            return
        } catch {
            Write-Warn $_.Exception.Message
            $retry = Read-Choice 'Como deseja continuar?' ([ordered]@{
                R = 'Tentar novamente'
                P = 'Manter pendente e continuar'
                S = 'Salvar e sair'
            })
            if ($retry -eq 'R') { continue }
            if ($retry -eq 'S') { Save-State; exit 1 }
            return
        }
    }
}

function Test-Phase([string] $Name) { return $Stage -eq 'All' -or $Stage -eq $Name }

function Invoke-Native {
    param([string] $FilePath, [string[]] $Arguments, [int[]] $SuccessCodes = @(0))
    & $FilePath @Arguments
    $code = $LASTEXITCODE
    if ($SuccessCodes -notcontains $code) { throw "$FilePath terminou com codigo $code." }
}

function Assert-WinGet {
    if (Get-Command winget.exe -ErrorAction SilentlyContinue) { return }
    Write-Warn 'WinGet nao encontrado. Ele vem no App Installer da Microsoft Store.'
    Wait-ManualConfirmation `
        'Instale/atualize o App Installer e aguarde o comando winget ficar disponivel.' `
        'ms-windows-store://pdp/?ProductId=9NBLGGH4NNS1'
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
        throw 'winget ainda nao esta disponivel. Reabra o PowerShell e tente novamente.'
    }
}

function Install-WinGetPackage {
    param(
        [string] $Id,
        [string] $Name,
        [ValidateSet('winget', 'msstore')]
        [string] $Source = 'winget'
    )
    Assert-WinGet
    Write-Info "Validando $Name ($Id) na fonte $Source..."
    Invoke-Native winget.exe @('show', '--id', $Id, '--exact', '--source', $Source, '--accept-source-agreements', '--disable-interactivity')
    $arguments = @(
        'install', '--id', $Id, '--exact', '--source', $Source,
        '--accept-source-agreements', '--accept-package-agreements',
        '--disable-interactivity', '--silent'
    )
    & winget.exe @arguments
    $code = $LASTEXITCODE
    if ($code -eq -1978335189) {
        # 0x8A15002B: APPINSTALLER_CLI_ERROR_UPDATE_NOT_APPLICABLE.
        Write-Ok "$Name ja esta instalado e nao possui atualizacao disponivel."
        return
    }
    if ($code -ne 0) { throw "winget.exe terminou com codigo $code." }
}

function Get-AppExecutable([string] $Name) {
    $candidates = switch ($Name) {
        'Bitwarden'    { @("$env:LOCALAPPDATA\Programs\Bitwarden\Bitwarden.exe", "$env:ProgramFiles\Bitwarden\Bitwarden.exe") }
        'Microsoft Edge' { @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") }
        'Firefox'      { @("$env:ProgramFiles\Mozilla Firefox\firefox.exe", "${env:ProgramFiles(x86)}\Mozilla Firefox\firefox.exe") }
        'Google Drive' { @("$env:ProgramFiles\Google\Drive File Stream\launch.bat", "$env:ProgramFiles\Google\Drive File Stream\GoogleDriveFS.exe") }
        'Discord'      { @("$env:LOCALAPPDATA\Discord\Update.exe") }
        'Notion'       { @("$env:LOCALAPPDATA\Programs\Notion\Notion.exe") }
        'Claude'       { @("$env:LOCALAPPDATA\AnthropicClaude\claude.exe") }
        'Steam'        { @("${env:ProgramFiles(x86)}\Steam\steam.exe", "$env:ProgramFiles\Steam\steam.exe") }
        'Nuvio'        { @("$env:ProgramFiles\Nuvio\Nuvio.exe") }
        'Playnite'     { @("$env:LOCALAPPDATA\Playnite\Playnite.DesktopApp.exe", "$env:ProgramFiles\Playnite\Playnite.DesktopApp.exe") }
        default        { @() }
    }
    return $candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
}

function Start-AppIfKnown([string] $Name) {
    $startApp = Get-StartApps | Where-Object { $_.Name -eq $Name } | Select-Object -First 1
    if ($startApp) {
        try {
            Start-Process -FilePath "shell:AppsFolder\$($startApp.AppID)" | Out-Null
            return
        } catch {
            Write-Warn "Nao consegui abrir $Name automaticamente."
        }
    }

    $executable = Get-AppExecutable $Name
    if ($executable) {
        try {
            # Abrir pelo shell desacopla stdout/stderr do console do bootstrap.
            $windowsShell = New-Object -ComObject Shell.Application
            $windowsShell.ShellExecute($executable, '', '', 'open', 1)
            return
        } catch {
            Write-Warn "Nao consegui abrir $Name automaticamente."
        }
    }

    Write-Info "Abra $Name pelo menu Iniciar."
}

function Configure-BitwardenWindows {
    $storeBuild = Get-AppxPackage -Name '*Bitwarden*' -ErrorAction SilentlyContinue
    if ($storeBuild) {
        Wait-ManualConfirmation @'
Uma versao Microsoft Store/Appx do Bitwarden foi detectada. Desinstale-a em
Configuracoes > Aplicativos e mantenha o build standalone instalado pelo WinGet.
O build da Store nao suporta Windows Hello.
'@ 'ms-settings:appsfeatures'
    }

    Start-AppIfKnown 'Bitwarden'
    Wait-ManualConfirmation @'
No Bitwarden Desktop:
  1. Entre na conta que sera usada neste computador e desbloqueie o cofre.
  2. File > Settings > Security: habilite "Unlock with Windows Hello".
  3. Habilite "SSH Agent" nas configuracoes.
  4. Confirme que as chaves SSH esperadas aparecem no cofre.
'@

    $service = Get-Service -Name ssh-agent -ErrorAction SilentlyContinue
    if ($service) {
        if ($service.Status -ne 'Stopped') { Stop-Service -Name ssh-agent -Force }
        Set-Service -Name ssh-agent -StartupType Disabled
        Write-Ok 'Agente OpenSSH do Windows parado e desativado para evitar conflito.'
    }
    $sshAdd = Join-Path $env:WINDIR 'System32\OpenSSH\ssh-add.exe'
    if (Test-Path -LiteralPath $sshAdd) {
        & $sshAdd -l
        if ($LASTEXITCODE -ne 0) { Write-Warn 'Desbloqueie o Bitwarden e repita ssh-add -l depois.' }
    }
}

function Configure-GoogleRemoteDesktop {
    Wait-ManualConfirmation @'
No site do Google Remote Desktop:
  1. Entre na conta Google que sera usada neste computador.
  2. Em Acesso remoto, escolha Configurar acesso remoto e baixe o instalador do host.
  3. Instale o host, defina o nome do computador e crie um PIN forte.
Em computador corporativo, conclua somente se o acesso remoto for permitido pela empresa.
'@ 'https://remotedesktop.google.com/access'
}

function Get-WslDistributions {
    $output = & wsl.exe --list --quiet 2>$null
    if ($LASTEXITCODE -ne 0) { return @() }
    return @($output | ForEach-Object { ($_ -replace "`0", '').Trim() } | Where-Object { $_ })
}

function Get-WslDistributionVersion([string] $Distribution) {
    $output = & wsl.exe --list --verbose 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }

    $escapedName = [regex]::Escape($Distribution)
    foreach ($line in @($output)) {
        $clean = ($line -replace "`0", '').Trim()
        if ($clean -match "^\*?\s*$escapedName\s+.*\s+([12])\s*$") {
            return [int] $Matches[1]
        }
    }

    return $null
}

function Assert-WslUsername {
    $username = [string]$Config.Wsl.Username
    if ([string]::IsNullOrWhiteSpace($username) -and $script:State.Data.ContainsKey('WslUsername')) {
        $username = [string]$script:State.Data.WslUsername
    }
    while ($username -notmatch '^[a-z_][a-z0-9_-]{0,31}$') {
        $username = (Read-Host 'Nome do usuario Linux (minusculas, sem espacos)').Trim()
        if ($username -notmatch '^[a-z_][a-z0-9_-]{0,31}$') { Write-Warn 'Nome invalido.' }
    }
    $script:State.Data.WslUsername = $username
    Save-State
    return $username
}

function Invoke-WslBootstrapScript {
    param([string] $LinuxUser, [string[]] $ScriptArguments)
    $distribution = [string]$Config.Wsl.Distribution

    # Enviar o conteudo pelo pipeline do PowerShell acrescenta CRLF ao final,
    # mesmo quando o arquivo .sh esta em LF. O Bash interpreta esse CR como
    # um comando extra ($'\r'), por isso usamos --cd e executamos o arquivo diretamente.
    $scriptDirectory = Split-Path -Parent $WslScriptPath
    $scriptName = Split-Path -Leaf $WslScriptPath
    $arguments = @(
        '-d', $distribution, '-u', $LinuxUser,
        '--cd', $scriptDirectory, '--', 'bash', "./$scriptName"
    ) + $ScriptArguments
    & wsl.exe @arguments
    if ($LASTEXITCODE -ne 0) { throw "Bootstrap WSL terminou com codigo $LASTEXITCODE." }
}

function Invoke-WindowsPowerShellInstaller([string] $InstallerName, [string] $ScriptContent) {
    $shell = Get-Command pwsh.exe -ErrorAction SilentlyContinue
    if (-not $shell) { $shell = Get-Command powershell.exe -ErrorAction SilentlyContinue }
    if (-not $shell) { throw 'PowerShell nao encontrado para executar o instalador oficial.' }

    $scriptPath = Join-Path ([System.IO.Path]::GetTempPath()) ('w11-bootstrap-installer-' + [guid]::NewGuid().ToString('N') + '.ps1')
    try {
        [System.IO.File]::WriteAllText($scriptPath, $ScriptContent, [System.Text.UTF8Encoding]::new($false))
        Write-Info "Executando o instalador de $InstallerName em um processo PowerShell limpo..."
        Invoke-Native $shell.Source @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $scriptPath)
    } finally {
        Remove-Item -LiteralPath $scriptPath -Force -ErrorAction SilentlyContinue
    }
}

function Add-UserPathEntry([string] $PathEntry) {
    $normalizedEntry = $PathEntry.Trim().Trim('"').TrimEnd([char]'\')
    if ([string]::IsNullOrWhiteSpace($normalizedEntry)) { return }

    $userPath = [Environment]::GetEnvironmentVariable('Path', [EnvironmentVariableTarget]::User)
    $userPathEntries = @($userPath -split ';' | Where-Object { $_ })
    $alreadyInUserPath = @($userPathEntries | Where-Object {
        $_.Trim().Trim('"').TrimEnd([char]'\') -ieq $normalizedEntry
    }).Count -gt 0
    if (-not $alreadyInUserPath) {
        $userPathEntries += $normalizedEntry
        [Environment]::SetEnvironmentVariable('Path', ($userPathEntries -join ';'), [EnvironmentVariableTarget]::User)
    }

    $processPathEntries = @($env:Path -split ';' | Where-Object { $_ })
    $alreadyInProcessPath = @($processPathEntries | Where-Object {
        $_.Trim().Trim('"').TrimEnd([char]'\') -ieq $normalizedEntry
    }).Count -gt 0
    if (-not $alreadyInProcessPath) { $env:Path = (($processPathEntries + $normalizedEntry) -join ';') }
}

function Install-CodingAgentClis {
    $installers = @(
        @{ Name = 'Codex CLI'; Command = 'codex'; Uri = 'https://chatgpt.com/codex/install.ps1' }
        @{ Name = 'Claude Code CLI'; Command = 'claude'; Uri = 'https://claude.ai/install.ps1' }
    )

    foreach ($installer in $installers) {
        if (-not (Get-Command -Name $installer.Command -ErrorAction SilentlyContinue)) {
            Write-Info "Instalando $($installer.Name) no Windows pelo instalador oficial..."
            $scriptContent = Invoke-RestMethod -Uri $installer.Uri
            if ([string]::IsNullOrWhiteSpace([string]$scriptContent)) {
                throw "O instalador oficial de $($installer.Name) retornou um arquivo vazio."
            }
            Invoke-WindowsPowerShellInstaller $installer.Name ([string]$scriptContent)
        } else {
            Write-Info "$($installer.Name) ja esta instalado no Windows."
        }

        $localBin = Join-Path $env:USERPROFILE '.local\bin'
        if (Test-Path -LiteralPath $localBin -PathType Container) {
            $localCommand = Get-ChildItem -LiteralPath $localBin -File -ErrorAction SilentlyContinue |
                Where-Object BaseName -eq $installer.Command | Select-Object -First 1
            if ($localCommand) { Add-UserPathEntry $localBin }
        }

        $userPath = [Environment]::GetEnvironmentVariable('Path', [EnvironmentVariableTarget]::User)
        foreach ($pathEntry in @($userPath -split ';' | Where-Object { $_ })) {
            if (($env:Path -split ';') -notcontains $pathEntry) { $env:Path += ";$pathEntry" }
        }

        $command = Get-Command -Name $installer.Command -ErrorAction SilentlyContinue
        if (-not $command) {
            throw "$($installer.Name) foi instalado, mas nao esta no PATH. Feche e reabra o PowerShell e retome o bootstrap."
        }
        Invoke-Native $command.Source @('--version')
    }

    $username = Assert-WslUsername
    Invoke-WslBootstrapScript $username @('coding-agents')

    Wait-ManualConfirmation @"
Os CLIs do Codex e do Claude Code estao instalados no Windows e no WSL.
Se ainda nao estiverem autenticados, abra um terminal em cada ambiente e inicie:
  codex   (entre com sua conta ChatGPT se solicitado)
  claude  (use /login se solicitado)
Feche as sessoes e volte aqui para continuar.
"@
}

function Initialize-WslDistribution([string] $Distribution) {
    Write-Info "Abrindo o primeiro boot oficial do $Distribution."
    try {
        # Sem usuario nem comando, para permitir que o WSL execute o OOBE da imagem.
        Start-Process -FilePath 'wsl.exe' -ArgumentList @('-d', $Distribution) | Out-Null
    } catch {
        throw "Nao foi possivel abrir o primeiro boot de '$Distribution': $($_.Exception.Message)"
    }

    Wait-ManualConfirmation @"
Na janela do ${Distribution}:
  1. Aguarde o setup inicial terminar completamente.
  2. Quando aparecer o prompt do Linux, digite exit ou feche a janela.
  3. Volte a este bootstrap e confirme para continuar.
"@
}

function Install-WslArch {
    $distribution = [string]$Config.Wsl.Distribution
    Invoke-Native wsl.exe @('--update')
    Invoke-Native wsl.exe @('--set-default-version', '2')
    if ((Get-WslDistributions) -notcontains $distribution) {
        & wsl.exe --install $distribution --no-launch
        if ($LASTEXITCODE -ne 0) {
            throw "Instalacao do WSL/Arch falhou. Reinicie se solicitado e tente novamente. Codigo: $LASTEXITCODE"
        }
    }
    if ((Get-WslDistributions) -notcontains $distribution) {
        throw 'O Arch ainda nao aparece em wsl --list. Reinicie o Windows e retome o script.'
    }
    $installedVersion = Get-WslDistributionVersion $distribution
    if ($installedVersion -eq 2) {
        Write-Ok "$distribution ja esta configurado como WSL2; conversao ignorada."
    }
    else {
        # Uma distribuicao em execucao pode fazer o WSL retornar
        # WSL_E_VM_MODE_INVALID_STATE durante a conversao.
        & wsl.exe --terminate $distribution 2>$null

        & wsl.exe --set-version $distribution 2
        $conversionExitCode = $LASTEXITCODE
        $confirmedVersion = Get-WslDistributionVersion $distribution

        if ($confirmedVersion -ne 2) {
            throw "Nao foi possivel configurar '$distribution' como WSL2 (codigo $conversionExitCode)."
        }

        if ($conversionExitCode -ne 0) {
            Write-Warn "O WSL retornou o codigo $conversionExitCode, mas confirmou '$distribution' na versao 2."
        }
        else {
            Write-Ok "$distribution foi configurado como WSL2."
        }
    }

    Initialize-WslDistribution $distribution
}

function Configure-WslBase {
    $username = Assert-WslUsername
    $passwordless = if ([bool]$Config.Wsl.PasswordlessPacman) { 'true' } else { 'false' }
    Invoke-WslBootstrapScript 'root' @(
        'root', $username, [string]$Config.Wsl.Locale, [string]$Config.Wsl.ExtraLocale, $passwordless
    )
    Invoke-Native wsl.exe @('--terminate', [string]$Config.Wsl.Distribution)
}

function Configure-WslPasswords {
    $username = Assert-WslUsername
    $distribution = [string]$Config.Wsl.Distribution
    if ([bool]$Config.Wsl.PromptForRootPassword) {
        Write-Info 'Defina a senha root diretamente no passwd; o PowerShell nao a le.'
        Invoke-Native wsl.exe @('-d', $distribution, '-u', 'root', '--', 'passwd', 'root')
    }
    Write-Info "Defina a senha de $username diretamente no passwd."
    Invoke-Native wsl.exe @('-d', $distribution, '-u', 'root', '--', 'passwd', $username)
}

function Configure-WslUserEnvironment {
    $username = Assert-WslUsername
    $stow = @($Config.Wsl.StowPackages)
    $packages = @($Config.Wsl.EnvironmentPackages)
    foreach ($value in @($stow + $packages)) {
        if ([string]$value -notmatch '^[A-Za-z0-9@._+-]+$') { throw "Pacote invalido no config: $value" }
    }
    Invoke-WslBootstrapScript $username @(
        'user', [string]$Config.Wsl.DotfilesRepository, ($stow -join ','), ($packages -join ',')
    )
    $distribution = [string]$Config.Wsl.Distribution
    Invoke-Native wsl.exe @('-d', $distribution, '-u', 'root', '--', 'chsh', '-s', '/usr/bin/zsh', $username)
    & wsl.exe --manage $distribution --set-default-user $username
    if ($LASTEXITCODE -ne 0) { Write-Warn 'Usando /etc/wsl.conf como fallback para o usuario padrao.' }
    Invoke-Native wsl.exe @('--terminate', $distribution)
}

function Enable-WindowsClaudeAutoMemory {
    $settingsPath = Join-Path $HOME '.claude\settings.json'
    $settingsDirectory = Split-Path -Parent $settingsPath
    if (-not (Test-Path -LiteralPath $settingsDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $settingsDirectory -Force | Out-Null
    }

    if (Test-Path -LiteralPath $settingsPath -PathType Leaf) {
        $settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
        if ($null -eq $settings -or $settings -isnot [pscustomobject]) {
            throw 'O settings.json do Claude Code precisa conter um objeto JSON.'
        }
    } else {
        $settings = [pscustomobject]@{}
    }

    if ($settings.PSObject.Properties.Name -contains 'autoMemoryEnabled') {
        $settings.autoMemoryEnabled = $true
    } else {
        $settings | Add-Member -NotePropertyName 'autoMemoryEnabled' -NotePropertyValue $true
    }

    $json = ConvertTo-Json -InputObject $settings -Depth 100
    [System.IO.File]::WriteAllText($settingsPath, $json + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))

    $verified = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
    if ($verified.autoMemoryEnabled -ne $true) { throw 'Nao foi possivel ativar a memoria nativa do Claude Code no Windows.' }
    Write-Info 'Memoria nativa do Claude Code ativada no Windows.'
}

function Install-CodexSkillsBundle {
    $distribution = [string]$Config.Wsl.Distribution
    $username = Assert-WslUsername
    $defaultUser = & wsl.exe -d $distribution --exec id -un
    if ($LASTEXITCODE -ne 0 -or ([string]$defaultUser).Trim() -ne $username) {
        throw "Configure '$username' como usuario padrao da distribuicao '$distribution' antes de instalar o bundle."
    }

    Invoke-Native wsl.exe @('-d', $distribution, '-u', 'root', '--', 'pacman', '-S', '--needed', '--noconfirm', 'python', 'git', 'curl')

    $git = Get-Command git.exe -ErrorAction SilentlyContinue
    if (-not $git) {
        Install-WinGetPackage -Id 'Git.Git' -Name 'Git for Windows'
        $gitDirectory = @("$env:ProgramFiles\Git\cmd", "$env:LOCALAPPDATA\Programs\Git\cmd") |
            Where-Object { Test-Path -LiteralPath (Join-Path $_ 'git.exe') } | Select-Object -First 1
        if (-not $gitDirectory) { throw 'Git for Windows nao encontrado. Reabra o bootstrap e tente novamente.' }
        $env:Path = "$gitDirectory;$env:Path"
        $git = Get-Command git.exe -ErrorAction Stop
    }

    $code = Get-Command code.cmd -ErrorAction SilentlyContinue
    $codePath = if ($code) { $code.Source } else {
        @("$env:LOCALAPPDATA\Programs\Microsoft VS Code\bin\code.cmd", "$env:ProgramFiles\Microsoft VS Code\bin\code.cmd") |
            Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    }
    if (-not $codePath) { throw 'VS Code nao encontrado. Conclua a instalacao na fase Apps.' }
    Invoke-Native $codePath @('--install-extension', 'ms-vscode-remote.remote-wsl')

    $runtime = Join-Path $HOME '.cache\codex-runtimes\codex-primary-runtime\dependencies'
    $runtimePython = Join-Path $runtime 'python\python.exe'
    $runtimeNode = Join-Path $runtime 'node\bin\node.exe'
    if (-not (Test-Path -LiteralPath $runtimePython -PathType Leaf) -or
        -not (Test-Path -LiteralPath $runtimeNode -PathType Leaf)) {
        throw 'O runtime do Codex App ainda nao esta pronto. Abra o Codex App do Windows, conclua a configuracao inicial e retome esta etapa; a instalacao do bundle sera automatica.'
    }
    Write-Info 'Runtime do Codex App detectado; instalando o bundle automaticamente no Windows e no WSL...'

    $tempRoot = (Resolve-Path -LiteralPath $env:TEMP).Path
    $checkout = (New-Item -ItemType Directory -Path (Join-Path $tempRoot ('w11-bootstrap-skills-' + [guid]::NewGuid()))).FullName
    try {
        Invoke-Native $git.Source @('clone', '--depth', '1', 'https://github.com/guilhermehpmoraes/skills-bundle.git', $checkout)
        $installer = Join-Path $checkout 'install.ps1'
        Invoke-Native powershell.exe @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $installer, '-Distro', $distribution, '-Claude')
        Enable-WindowsClaudeAutoMemory
    } finally {
        $resolvedCheckout = (Resolve-Path -LiteralPath $checkout).Path
        if ((Split-Path -Parent $resolvedCheckout) -eq $tempRoot -and $resolvedCheckout -eq $checkout) {
            Remove-Item -LiteralPath $resolvedCheckout -Recurse -Force
        }
    }
}

function Install-VsCodeAgentExtensions {
    $distribution = [string]$Config.Wsl.Distribution
    $code = Get-Command code.cmd -ErrorAction SilentlyContinue
    $codePath = if ($code) { $code.Source } else {
        @("$env:LOCALAPPDATA\Programs\Microsoft VS Code\bin\code.cmd", "$env:ProgramFiles\Microsoft VS Code\bin\code.cmd") |
            Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    }
    if (-not $codePath) { throw 'VS Code nao encontrado. Conclua a instalacao na fase Apps.' }

    foreach ($extensionId in @('openai.chatgpt', 'anthropic.claude-code')) {
        Write-Info "Instalando a extensao $extensionId no VS Code do Windows e no WSL..."
        Invoke-Native $codePath @('--install-extension', $extensionId)
        Invoke-Native $codePath @('--remote', "wsl+$distribution", '--install-extension', $extensionId)
    }
}

function Configure-WslGitHubCli {
    $distribution = [string]$Config.Wsl.Distribution
    $username = Assert-WslUsername
    $wslArgs = @('-d', $distribution, '-u', $username, '--')
    Invoke-Native wsl.exe ($wslArgs + @('yay', '-S', '--needed', '--noconfirm', 'github-cli'))
    & wsl.exe @wslArgs gh auth status --hostname github.com
    if ($LASTEXITCODE -ne 0) {
        Write-Info 'Entre na conta GitHub pelo fluxo interativo do gh.'
        Invoke-Native wsl.exe ($wslArgs + @('gh', 'auth', 'login', '--hostname', 'github.com'))
        Invoke-Native wsl.exe ($wslArgs + @('gh', 'auth', 'status', '--hostname', 'github.com'))
    }
}

function Configure-WorkGitIdentity {
    $username = Assert-WslUsername
    Invoke-WslBootstrapScript $username @('git-identity', 'dotfiles')
    $script:State.Data.WorkGitIdentityMode = 'dotfiles'
    Save-State
    Write-Ok 'A identidade Git pessoal continua como padrao. Modulos de trabalho aplicam suas identidades somente nas pastas correspondentes.'
}

function Configure-GitDirectoryIdentity([string] $ModuleId, [string] $Directory) {
    Write-Info "Configurando Git para ~/$Directory/."
    $gitName = (Read-Host 'Nome para commits de trabalho').Trim()
    $gitEmail = (Read-Host 'E-mail para commits de trabalho').Trim()
    $authKey = (Read-Host 'Caminho da chave PUBLICA SSH de autenticacao relativo ao home (ex.: .ssh/trabalho.pub)').Trim()
    $signingKey = (Read-Host 'Cole a chave PUBLICA SSH de assinatura de trabalho').Trim()
    Invoke-WslBootstrapScript (Assert-WslUsername) @('git-directory-identity', $ModuleId, $Directory, $gitName, $gitEmail, $authKey, $signingKey)
    Write-Info 'Comandos gh usam a conta ativa; alterne com gh auth switch quando necessario.'
}

function Configure-ChefAiGitDirectory {
    $choice = Read-Choice 'Configurar Git de trabalho para ~/development/chefai/?' ([ordered]@{
        S = 'Sim, usar identidade e chave SSH de trabalho nessa pasta'
        N = 'Nao, manter a configuracao atual'
    })
    if ($choice -eq 'N') { Write-Info 'Configuracao Git por pasta nao alterada.'; return }
    Configure-GitDirectoryIdentity 'chef-ai' 'development/chefai'
}

function Read-ChefAiWireGuardConfigPath {
    $driveConfigs = @(
        foreach ($drive in (Get-PSDrive -PSProvider FileSystem | Where-Object Description -eq 'Google Drive')) {
            foreach ($driveFolder in @('Meu Drive', 'My Drive')) {
                $chefAiFolder = Join-Path $drive.Root "$driveFolder\trabalho\chefai"
                if (Test-Path -LiteralPath $chefAiFolder -PathType Container) {
                    Get-ChildItem -LiteralPath $chefAiFolder -File | Where-Object Name -match '\.conf(?:\.txt)?$'
                }
            }
        }
    )
    if ($driveConfigs.Count -eq 1) {
        Write-Info "Configuracao encontrada no Google Drive: $($driveConfigs[0].FullName)"
        $choice = Read-Choice 'Este arquivo foi fornecido para este dispositivo?' ([ordered]@{
            U = 'Usar este arquivo'
            O = 'Informar outro arquivo'
            P = 'Deixar para depois'
        })
        if ($choice -eq 'U') { return $driveConfigs[0].FullName }
        if ($choice -eq 'P') { return '' }
    } elseif ($driveConfigs.Count -gt 1) {
        Write-Info 'Ha mais de uma configuracao em trabalho/chefai no Google Drive. Informe o caminho do arquivo deste dispositivo.'
    }

    return (Read-Host 'Caminho do arquivo WireGuard do ChefAI para este PC (Enter para adiar)').Trim().Trim('"')
}

function Configure-ChefAiWireGuard {
    $tunnelPattern = '^chef-?ai(?:$|[-_.=+])'
    $servicePrefix = 'WireGuardTunnel$'
    $existingService = Get-Service -Name ($servicePrefix + '*') -ErrorAction SilentlyContinue |
        Where-Object { $_.Name.Substring($servicePrefix.Length) -match $tunnelPattern } |
        Select-Object -First 1
    if ($existingService) {
        Write-Info 'Tunel ChefAI ja registrado no WireGuard.'
        return
    }

    $wireGuardDirectory = Join-Path ${env:ProgramW6432} 'WireGuard'
    $wireGuardExe = Join-Path $wireGuardDirectory 'wireguard.exe'
    $configDirectory = Join-Path $wireGuardDirectory 'Data\Configurations'
    if (Test-Path -LiteralPath $configDirectory -PathType Container) {
        $existingConfig = Get-ChildItem -LiteralPath $configDirectory -Filter '*.conf.dpapi' -File |
            Where-Object { ($_.Name -replace '\.conf\.dpapi$', '') -match $tunnelPattern } |
            Select-Object -First 1
        if ($existingConfig) {
            Write-Info 'Tunel ChefAI ja importado no WireGuard.'
            return
        }
    }

    if (-not (Test-Path -LiteralPath $wireGuardExe -PathType Leaf)) {
        Install-WinGetPackage -Id 'WireGuard.WireGuard' -Name 'WireGuard'
    }
    if (-not (Test-Path -LiteralPath $wireGuardExe -PathType Leaf)) {
        throw 'Nao encontrei o executavel do WireGuard depois da instalacao.'
    }

    $sourcePath = Read-ChefAiWireGuardConfigPath
    if ($sourcePath -eq '') {
        throw [OperationCanceledException]::new('Importacao do tunel ChefAI deixada para depois.')
    }
    if ($sourcePath -notmatch '\.conf(?:\.txt)?$' -or -not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
        throw 'Informe um arquivo .conf ou .conf.txt existente fornecido pelo ChefAI.'
    }
    $sourcePath = (Get-Item -LiteralPath $sourcePath).FullName

    $manager = Get-Service -Name 'WireGuardManager' -ErrorAction SilentlyContinue
    if (-not $manager) {
        $process = Start-Process -FilePath $wireGuardExe -ArgumentList '/installmanagerservice' -WindowStyle Hidden -Wait -PassThru
        if ($process.ExitCode -ne 0) { throw 'Nao consegui iniciar o gerenciador do WireGuard.' }
    } elseif ($manager.Status -eq 'Stopped') {
        Start-Service -InputObject $manager
    }
    (Get-Service -Name 'WireGuardManager').WaitForStatus('Running', [TimeSpan]::FromSeconds(15))

    # O gerenciador importa arquivos .conf neste diretorio e os substitui por .conf.dpapi.
    $pending = Join-Path $configDirectory 'chefai.conf'
    $encrypted = "$pending.dpapi"
    $staging = Join-Path $configDirectory ("chefai-" + [guid]::NewGuid() + '.tmp')
    $submitted = $false
    try {
        [IO.File]::Copy($sourcePath, $staging)
        if (Test-Path -LiteralPath $encrypted -PathType Leaf) { return }
        [IO.File]::Move($staging, $pending)
        $submitted = $true

        for ($attempt = 0; $attempt -lt 30; $attempt++) {
            if ((Test-Path -LiteralPath $encrypted -PathType Leaf) -and -not (Test-Path -LiteralPath $pending)) {
                Write-Info 'Tunel ChefAI importado. Quando precisar conectar, abra o WireGuard e ative chefai.'
                return
            }
            Start-Sleep -Milliseconds 500
        }
        throw 'O WireGuard nao confirmou a importacao. Confira se o arquivo .conf esta valido.'
    } finally {
        if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Force }
        if ($submitted -and (Test-Path -LiteralPath $pending)) {
            Remove-Item -LiteralPath $pending -Force
        }
    }
}

function Configure-ChefAiClaudeDesktop {
    $installedPackage = Get-AppxPackage -Name 'Claude' -ErrorAction SilentlyContinue |
        Where-Object PackageFamilyName -eq 'Claude_pzs8sxrjxfjjc' | Select-Object -First 1
    if ($installedPackage -or (Get-AppExecutable 'Claude')) {
        Write-Info 'Claude Desktop ja instalado.'
    } else {
        Install-WinGetPackage -Id 'Anthropic.Claude' -Name 'Claude Desktop'
    }

    Start-AppIfKnown 'Claude'
    Wait-ManualConfirmation @'
No Claude Desktop:
  1. Entre com a conta usada no ChefAI.
  2. Se houver mais de uma organizacao, selecione a do ChefAI no menu da conta.
  3. Confira as preferencias e conecte os servicos de trabalho necessarios,
     caso estejam disponiveis na sua conta.
  4. Confirme que o aplicativo abre e que a conta de trabalho esta ativa.
'@
}

function Invoke-WorkModules {
    $modules = [ordered]@{
        '1' = @{
            Name = 'ChefAI'
            Steps = @(
                @{ Id = 'work.module.chef-ai.vpn'; Title = 'Configurar VPN WireGuard do ChefAI'; Action = { Configure-ChefAiWireGuard } }
                @{ Id = 'work.module.chef-ai-git-directory'; Title = 'Configurar Git do ChefAI'; Action = { Configure-GitDirectoryIdentity 'chef-ai' 'development/chefai' } }
                @{ Id = 'work.module.chef-ai.repositories'; Title = 'Clonar repositorios do ChefAI no WSL'; Action = { Invoke-WslBootstrapScript (Assert-WslUsername) @('chefai-repositories') } }
                @{ Id = 'work.module.chef-ai.claude-desktop'; Title = 'Instalar e configurar Claude Desktop do ChefAI'; Action = { Configure-ChefAiClaudeDesktop } }
            )
        }
        '2' = @{
            Name = 'Outserv'
            Steps = @(
                @{
                    Id = 'work.module.outserv.teams'
                    Title = 'Instalar e configurar Microsoft Teams do Outserv'
                    Action = {
                        Install-WinGetPackage -Id 'Microsoft.Teams' -Name 'Microsoft Teams'
                        Start-AppIfKnown 'Microsoft Teams'
                        Wait-ManualConfirmation 'Entre no Microsoft Teams com a conta do Outserv e confirme que consegue acessar a organizacao.'
                    }
                }
            )
        }
    }

    Write-Title 'Modulos de trabalho'
    foreach ($entry in $modules.GetEnumerator()) {
        $pending = @($entry.Value.Steps | Where-Object { -not (Test-StepComplete $_.Id) })
        $status = if ($entry.Value.Steps.Count -eq 0) { 'sem etapas' } elseif ($pending.Count -eq 0) { 'concluido' } else { 'pendente' }
        Write-Host "  [$($entry.Key)] $($entry.Value.Name) ($status)"
    }
    Write-Host '  [Enter] Deixar para depois'

    while ($true) {
        $answer = (Read-Host 'Quais modulos deseja configurar? Separe os numeros por virgula').Trim()
        if ($answer -eq '') { return }
        $selected = @($answer -split ',' | ForEach-Object { $_.Trim() } | Select-Object -Unique)
        $invalid = @($selected | Where-Object { -not $modules.Contains($_) })
        if ($invalid.Count -eq 0) { break }
        Write-Warn 'Escolha os numeros exibidos no menu.'
    }

    foreach ($selection in $selected) {
        $module = $modules[$selection]
        if ($module.Steps.Count -eq 0) {
            Write-Info "$($module.Name) ainda nao possui etapas de configuracao."
            continue
        }
        foreach ($step in $module.Steps) {
            Invoke-Step $step.Id $step.Title $step.Action
        }
    }
}

function Get-NpiperelayPath {
    $command = Get-Command npiperelay.exe -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    $packagesRoot = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
    if (Test-Path -LiteralPath $packagesRoot) {
        return Get-ChildItem -LiteralPath $packagesRoot -Filter 'npiperelay.exe' -File -Recurse -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match 'albertony\.npiperelay' } |
            Select-Object -ExpandProperty FullName -First 1
    }
    return $null
}

function Convert-WindowsFilePathToWsl {
    param([string] $Path, [string] $Distribution, [string] $LinuxUser)
    $resolvedPath = (Resolve-Path -LiteralPath $Path).Path
    $windowsDirectory = Split-Path -Parent $resolvedPath
    $fileName = Split-Path -Leaf $resolvedPath
    $wslDirectory = & wsl.exe -d $Distribution -u $LinuxUser --cd $windowsDirectory -- pwd -P
    if ($LASTEXITCODE -ne 0) { throw "Falha ao converter o diretorio de '$resolvedPath' para WSL." }
    $wslDirectory = (($wslDirectory -replace "`0", '') | Select-Object -First 1).Trim().TrimEnd('/')
    if ([string]::IsNullOrWhiteSpace($wslDirectory)) { throw 'O WSL retornou um diretorio vazio.' }
    return "$wslDirectory/$fileName"
}

function Configure-BitwardenWslBridge {
    if (-not [bool]$Config.Wsl.ConfigureBitwardenSshBridge) { Write-Info 'Bridge desabilitado no config.'; return }
    $npiperelay = Get-NpiperelayPath
    if ($npiperelay) {
        Write-Info "Reutilizando npiperelay ja instalado no escopo do usuario: $npiperelay"
    } else {
        Install-WinGetPackage -Id 'albertony.npiperelay' -Name 'npiperelay'
        $npiperelay = Get-NpiperelayPath
    }
    if (-not $npiperelay) { throw 'npiperelay.exe instalado, mas nao localizado.' }

    $distribution = [string]$Config.Wsl.Distribution
    $username = Assert-WslUsername
    $wslPath = Convert-WindowsFilePathToWsl -Path $npiperelay -Distribution $distribution -LinuxUser $username
    Invoke-WslBootstrapScript 'root' @('bridge', $username, $wslPath)
    Invoke-Native wsl.exe @('--terminate', $distribution)

    Start-AppIfKnown 'Bitwarden'
    Wait-ManualConfirmation 'Desbloqueie o Bitwarden, confirme que Settings > SSH Agent esta ativado e continue. A autorizacao pode aparecer durante o teste, conforme a preferencia do Bitwarden.'

    $windowsSshAdd = Get-Command ssh-add.exe -ErrorAction SilentlyContinue
    if ($windowsSshAdd) {
        $windowsAgentOutput = @(& $windowsSshAdd.Source -l 2>&1)
        if ($LASTEXITCODE -ne 0) {
            throw 'O SSH Agent do Bitwarden nao respondeu no Windows. Em Settings, ative SSH Agent, confira se ha chaves SSH no cofre e reinicie o Bitwarden.'
        }
        Write-Info 'Bitwarden SSH Agent respondeu no Windows.'
        $windowsAgentOutput | ForEach-Object { Write-Host $_ }
    }
    else {
        Write-Warn 'ssh-add.exe do Windows nao foi encontrado; pulando o teste direto do agente Windows.'
    }

    $wslAgentOutput = @()
    for ($attempt = 1; $attempt -le 10; $attempt++) {
        $wslAgentOutput = @(& wsl.exe -d $distribution -u $username -- zsh -lc 'ssh-add -l' 2>&1)
        if ($LASTEXITCODE -eq 0) {
            Write-Info 'Bitwarden SSH Agent respondeu dentro do WSL.'
            $wslAgentOutput | ForEach-Object { Write-Host $_ }
            return
        }
        Start-Sleep -Seconds 1
    }

    & wsl.exe -d $distribution -u $username -- systemctl --user --no-pager --full status 'bitwarden-ssh-agent.service'
    $lastAgentError = ($wslAgentOutput | Out-String).Trim()
    throw "A bridge abriu o socket, mas nao conseguiu falar com o Bitwarden. Ultimo retorno: $lastAgentError"
}

function Configure-GitSigning {
    $distribution = [string]$Config.Wsl.Distribution
    $username = Assert-WslUsername

    if (Test-ProfileFeature 'WorkGitIdentity') {
        if (-not $script:State.Data.ContainsKey('WorkGitIdentityMode')) {
            throw [OperationCanceledException]::new('Escolha primeiro qual conta GitHub sera usada neste notebook.')
        }

        if ([string]$script:State.Data.WorkGitIdentityMode -eq 'dotfiles') {
            Write-Info 'Mantendo identidade e assinatura definidas no .gitconfig dos dotfiles, sem alteracoes.'
            & wsl.exe -d $distribution -u $username -- git config --global --get user.email
            if ($LASTEXITCODE -ne 0) { Write-Warn 'Os dotfiles nao informaram user.email; configure-o antes de criar commits.' }
            & wsl.exe -d $distribution -u $username -- git config --global --get user.signingkey
            if ($LASTEXITCODE -ne 0) { Write-Warn 'Os dotfiles nao informaram user.signingkey; commits podem ficar sem assinatura.' }
            return
        }

        $choice = Read-Choice 'Configurar assinatura SSH automatica de commits?' ([ordered]@{ S = 'Sim'; N = 'Nao, deixar pendente' })
        if ($choice -eq 'N') { throw [OperationCanceledException]::new('Assinatura deixada para depois.') }

        $publicKey = (Read-Host 'Cole somente a chave PUBLICA de assinatura de trabalho').Trim()
        if ($publicKey -notmatch '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-[^ ]+) [A-Za-z0-9+/=]+(?: .*)?$' -or $publicKey.Contains("`n")) {
            throw 'Formato invalido. Nunca cole a chave privada.'
        }
        Invoke-WslBootstrapScript $username @('git-work-signing', $publicKey)
        Wait-ManualConfirmation @'
Cadastre a mesma chave PUBLICA no provedor Git da empresa como Signing Key.
Se a empresa usa GitHub e ela ja estiver cadastrada, apenas confirme.
'@
        & wsl.exe -d $distribution -u $username -- git config --global --get user.email
        & wsl.exe -d $distribution -u $username -- git config --global --get gpg.format
        & wsl.exe -d $distribution -u $username -- git config --global --get commit.gpgsign
        return
    }

    $choice = Read-Choice 'Configurar assinatura SSH automatica de commits?' ([ordered]@{
        S = 'Sim'
        N = 'Nao, deixar pendente'
    })
    if ($choice -eq 'N') { throw [OperationCanceledException]::new('Assinatura Git deixada para depois.') }

    $publicKey = (Read-Host 'Cole somente a chave PUBLICA de assinatura (uma linha)').Trim()
    if ($publicKey -notmatch '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-[^ ]+) [A-Za-z0-9+/=]+(?: .*)?$' -or $publicKey.Contains("`n")) {
        throw 'Formato de chave publica invalido. Nunca cole a chave privada.'
    }

    Invoke-Native wsl.exe @('-d', $distribution, '-u', 'root', '--', 'git', 'config', '--system', 'gpg.format', 'ssh')
    Invoke-Native wsl.exe @('-d', $distribution, '-u', 'root', '--', 'git', 'config', '--system', 'user.signingkey', $publicKey)
    Invoke-Native wsl.exe @('-d', $distribution, '-u', 'root', '--', 'git', 'config', '--system', 'commit.gpgsign', 'true')

    Wait-ManualConfirmation @'
No GitHub, abra Settings > SSH and GPG keys > New SSH key:
  - Key type: Signing Key
  - Cole a mesma chave PUBLICA.
Se ela ja estiver cadastrada como Signing Key, apenas confirme.
'@ 'https://github.com/settings/keys'

    Write-Info 'Teste sugerido no WSL: git commit --allow-empty -m "teste de assinatura SSH"'
    & wsl.exe -d $distribution -u $username -- zsh -lc 'git config --get gpg.format && git config --get commit.gpgsign'
}

function Get-WindowsTerminalSettingsPath {
    $stable = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
    $unpackaged = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal\settings.json'
    foreach ($candidate in @($stable, $unpackaged)) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return $null
}

function Download-MesloLgsNfFonts {
    $fontDirectory = Join-Path $env:USERPROFILE 'Downloads\MesloLGS-NF'
    New-Item -ItemType Directory -Path $fontDirectory -Force | Out-Null

    $sourceRevision = '145eb9fbc2f42ee408dacd9b22d8e6e0e553f83d'
    $sourceRoot = "https://raw.githubusercontent.com/romkatv/powerlevel10k-media/$sourceRevision"
    $fonts = @(
        @{ Name = 'MesloLGS NF Regular.ttf';     UrlName = 'MesloLGS%20NF%20Regular.ttf';     Sha256 = 'd97946186e97f8d7c0139e8983abf40a1d2d086924f2c5dbf1c29bd8f2c6e57d' }
        @{ Name = 'MesloLGS NF Bold.ttf';        UrlName = 'MesloLGS%20NF%20Bold.ttf';        Sha256 = 'b6c0199cf7c7483c8343ea020658925e6de0aeb318b89908152fcb4d19226003' }
        @{ Name = 'MesloLGS NF Italic.ttf';      UrlName = 'MesloLGS%20NF%20Italic.ttf';      Sha256 = '6f357bcbe2597704e157a915625928bca38364a89c22a4ac36e7a116dcd392ef' }
        @{ Name = 'MesloLGS NF Bold Italic.ttf'; UrlName = 'MesloLGS%20NF%20Bold%20Italic.ttf'; Sha256 = '56b4131adecec052c4b324efb818dd326d586dbc316fc68f98f1cae2eb8d1220' }
    )

    foreach ($font in $fonts) {
        $destination = Join-Path $fontDirectory ([string]$font.Name)
        if (Test-Path -LiteralPath $destination) {
            $currentHash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($currentHash -eq [string]$font.Sha256) {
                Write-Ok "$($font.Name) ja foi baixada e verificada."
                continue
            }
            Write-Warn "$($font.Name) existe, mas o hash nao confere; baixando novamente."
        }

        $temporary = "$destination.download"
        try {
            Invoke-WebRequest -Uri "$sourceRoot/$($font.UrlName)" -OutFile $temporary -UseBasicParsing
            $downloadHash = (Get-FileHash -LiteralPath $temporary -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($downloadHash -ne [string]$font.Sha256) {
                throw "Hash SHA-256 inesperado para $($font.Name)."
            }
            Move-Item -LiteralPath $temporary -Destination $destination -Force
            Write-Ok "$($font.Name) baixada e verificada."
        }
        finally {
            if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
        }
    }

    Start-Process -FilePath $fontDirectory | Out-Null
    Wait-ManualConfirmation @'
Na pasta aberta, selecione os quatro arquivos MesloLGS NF, clique com o botao direito e instale as fontes.
Se necessario, use Mostrar mais opcoes > Instalar para todos os usuarios.
'@

    try { Start-Process 'wt.exe' | Out-Null } catch { Write-Warn 'Abra o Windows Terminal manualmente.' }
    Wait-ManualConfirmation @'
No Windows Terminal, abra Settings > Profiles > Arch > Appearance:
  - Font face: MesloLGS NF
  - Background opacity: 80%
Salve as configuracoes e feche todas as janelas do Windows Terminal.
'@
}

function Set-WindowsTerminalDracula {
    $settingsPath = Get-WindowsTerminalSettingsPath
    if (-not $settingsPath) {
        try { Start-Process 'wt.exe' | Out-Null } catch {}
        Wait-ManualConfirmation 'Abra o Windows Terminal, abra uma aba Arch e feche TODAS as janelas do Terminal.'
        $settingsPath = Get-WindowsTerminalSettingsPath
    } else {
        Wait-ManualConfirmation 'Abra uma aba Arch pelo menos uma vez e feche TODAS as janelas do Windows Terminal.'
    }
    if (-not $settingsPath) { throw 'settings.json do Windows Terminal nao encontrado.' }

    $settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
    $dracula = [pscustomobject][ordered]@{
        name = 'Dracula'; black = '#000000'; red = '#ff5555'; green = '#50fa7b'; yellow = '#f1fa8c'
        blue = '#bd93f9'; purple = '#ff79c6'; cyan = '#8be9fd'; white = '#bbbbbb'
        brightBlack = '#555555'; brightRed = '#ff5555'; brightGreen = '#50fa7b'; brightYellow = '#f1fa8c'
        brightBlue = '#bd93f9'; brightPurple = '#ff79c6'; brightCyan = '#8be9fd'; brightWhite = '#ffffff'
        background = '#1e1f29'; foreground = '#f8f8f2'; selectionBackground = '#44475a'; cursorColor = '#bbbbbb'
    }
    $existing = if ($settings.PSObject.Properties.Name -contains 'schemes') { @($settings.schemes) } else { @() }
    $schemes = @($existing | Where-Object { $_.name -ne 'Dracula' }) + @($dracula)
    if ($settings.PSObject.Properties.Name -contains 'schemes') { $settings.schemes = $schemes }
    else { $settings | Add-Member -NotePropertyName schemes -NotePropertyValue $schemes }

    if (-not $settings.profiles -or -not $settings.profiles.list) { throw 'Lista de perfis nao encontrada.' }
    $archProfiles = @($settings.profiles.list | Where-Object {
        $profileName = if ($_.PSObject.Properties.Name -contains 'name') { [string]$_.name } else { '' }
        $profileSource = if ($_.PSObject.Properties.Name -contains 'source') { [string]$_.source } else { '' }
        $profileCommand = if ($_.PSObject.Properties.Name -contains 'commandline') { [string]$_.commandline } else { '' }
        $profileName -match '(?i)arch' -or ($profileSource -eq 'Windows.Terminal.Wsl' -and $profileCommand -match '(?i)archlinux')
    })
    if ($archProfiles.Count -eq 0) { throw 'Perfil Arch nao encontrado. Abra uma aba Arch, feche o Terminal e tente novamente.' }
    foreach ($profile in $archProfiles) {
        if ($profile.PSObject.Properties.Name -contains 'colorScheme') { $profile.colorScheme = 'Dracula' }
        else { $profile | Add-Member -NotePropertyName colorScheme -NotePropertyValue 'Dracula' }
    }

    $backupPath = "$settingsPath.bootstrap-backup-$(Get-Date -Format yyyyMMdd-HHmmss)"
    Copy-Item -LiteralPath $settingsPath -Destination $backupPath
    $temporary = "$settingsPath.tmp"
    $json = $settings | ConvertTo-Json -Depth 100
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($temporary, $json, $utf8)
    Move-Item -LiteralPath $temporary -Destination $settingsPath -Force
    Write-Ok "Dracula aplicado. Backup: $backupPath"
}

function Invoke-FinalChecks {
    $distribution = [string]$Config.Wsl.Distribution
    $username = Assert-WslUsername
    Write-Info 'PowerShell:'
    $pwsh = Get-Command pwsh.exe -ErrorAction SilentlyContinue
    if ($pwsh) { & $pwsh.Source -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' } else { Write-Warn 'pwsh.exe nao encontrado.' }
    Write-Info 'WSL:'
    & wsl.exe --list --verbose
    & wsl.exe -d $distribution -u $username -- zsh -lc 'printf "user=%s shell=%s lang=%s\n" "$USER" "$SHELL" "$LANG"; command -v yay; command -v stow; command -v neofetch'
    Write-Info 'Bitwarden SSH Agent no WSL:'
    & wsl.exe -d $distribution -u $username -- systemctl --user --no-pager --full status 'bitwarden-ssh-agent.service'
    & wsl.exe -d $distribution -u $username -- zsh -lc 'ssh-add -l'
    if ($LASTEXITCODE -ne 0) { Write-Warn 'Desbloqueie/reinicie o Bitwarden e repita ssh-add -l.' }
    if ($IsPersonal) {
        Write-Warn 'Confira: Windows Update, driver Game Ready, aplicativos logados, Playnite configurado e fonte MesloLGS NF selecionada no Terminal.'
    } else {
        Write-Warn 'Confira: Windows Update, aplicativos logados, politica corporativa, VPN/certificados e fonte MesloLGS NF selecionada no Terminal.'
    }
    Write-Host "`nAtualizacao do Arch: yay -Syu" -ForegroundColor Green
}

Write-Title "Windows 11 bootstrap - perfil $ProfileLabel"
Write-Info "Perfil: $Profile ($ProfileLabel)"
Write-Info "Configuracao: $ConfigPath"
Write-Info "Estado: $StatePath"
Write-Info "Fase: $Stage"

if (Test-Phase 'Preflight') {
    if (Test-ProfileFeature 'WorkPolicy') {
        Invoke-Step 'preflight.policy' 'Confirmar autorizacao no notebook de trabalho' {
            Wait-ManualConfirmation 'Confirme que a politica da empresa permite configurar o DNS da Cloudflare, instalar estes aplicativos, habilitar WSL2 e alterar o servico SSH Agent.'
        }
    }
    Invoke-Step 'preflight.windows11' 'Validar Windows 11' {
        $os = Get-CimInstance Win32_OperatingSystem
        if ([int]$os.BuildNumber -lt 22000) { throw "Windows 11 exigido; build detectado: $($os.BuildNumber)." }
        Write-Ok "$($os.Caption), build $($os.BuildNumber)."
    }
    Invoke-Step 'preflight.keyboard-us-international' 'Configurar teclado US International e remover outros layouts' {
        Set-InternationalKeyboard
    }
    Invoke-Step 'preflight.cloudflare-dns' 'Configurar DNS da Cloudflare no Wi-Fi e Ethernet conectados' {
        Set-CloudflareDns
    }
    Invoke-Step 'preflight.debloat' 'Confirmar debloat/limpeza manual' {
        if ($IsWork) {
            Wait-ManualConfirmation @'
Confirme que a limpeza/debloat permitida pela empresa ja foi revisada e executada.
O Win-Debloat-Tools foi arquivado em 03/10/2025 e nao deve ser usado sem revisar cada tweak.
'@ 'https://github.com/LeDragoX/Win-Debloat-Tools'
        } else {
            Wait-ManualConfirmation @'
Confirme que o debloat/limpeza inicial ja foi revisado e executado manualmente.
O Win-Debloat-Tools foi arquivado em 03/10/2025 e algumas remocoes podem nao ser facilmente revertidas.
'@ 'https://github.com/LeDragoX/Win-Debloat-Tools'
        }
    }
    Invoke-Step 'preflight.winget' 'Validar WinGet' {
        Assert-WinGet
        Invoke-Native winget.exe @('--version')
        Invoke-Native winget.exe @('source', 'update')
    }
    Invoke-Step 'preflight.powershell7' 'Instalar PowerShell mais recente' {
        Install-WinGetPackage -Id 'Microsoft.PowerShell' -Name 'PowerShell 7'
        $pwsh = Get-Command pwsh.exe -ErrorAction SilentlyContinue
        if (-not $pwsh -and -not (Test-Path -LiteralPath "$env:ProgramFiles\PowerShell\7\pwsh.exe")) {
            throw 'PowerShell 7 instalado, mas pwsh.exe nao foi encontrado.'
        }
    }
}

if (Test-Phase 'Apps') {
    foreach ($app in @($Config.Apps)) {
        $appName = [string]$app.Name
        $appId = if ($app.ContainsKey('Id')) { [string]$app.Id } else { '' }
        $appSource = if ($app.ContainsKey('Source')) { [string]$app.Source } else { 'winget' }
        $stepKey = if ([string]::IsNullOrWhiteSpace($appId)) { $appName } else { $appId }
        $stepId = 'apps.' + ($stepKey.ToLowerInvariant() -replace '[^a-z0-9.-]', '-')
        Invoke-Step $stepId "Instalar e preparar $appName" {
            if (-not [string]::IsNullOrWhiteSpace($appId)) {
                Install-WinGetPackage -Id $appId -Name $appName -Source $appSource
            }
            if ($appName -eq 'Bitwarden') {
                Configure-BitwardenWindows
            } elseif ($appName -eq 'Google Remote Desktop') {
                Configure-GoogleRemoteDesktop
            } elseif ($IsPersonal -and $appId -eq 'NuvioMedia.NuvioDesktop') {
                Start-AppIfKnown 'Nuvio'
                Wait-ManualConfirmation @'
Entre na sua conta Nuvio ou crie uma conta. Se ja usa o Nuvio em outro dispositivo,
selecione seu perfil e confira a biblioteca e os complementos. Na primeira configuracao,
escolha os complementos e as preferencias de idioma e legendas que deseja usar.
'@
            } elseif ([bool]$app.Login) {
                Start-AppIfKnown $appName
                Wait-ManualConfirmation "Entre na conta que sera usada no $appName e finalize a configuracao inicial."
            }
        }
    }

    Invoke-Step 'apps.outlook-accounts' 'Configurar contas no Outlook desktop' {
        Start-AppIfKnown 'Outlook'
        Wait-ManualConfirmation 'No Outlook desktop, adicione as contas de e-mail desejadas e conclua a configuracao.'
    }
    Invoke-Step 'apps.postman-setup' 'Configurar Postman' {
        Start-AppIfKnown 'Postman'
        Wait-ManualConfirmation 'No Postman, entre na conta, ative o salvamento automatico e escolha o tema.'
    }
    if ($IsPersonal) {
        Invoke-Step 'apps.msi-afterburner-setup' 'Configurar MSI Afterburner' {
            Start-AppIfKnown 'MSI Afterburner'
            Wait-ManualConfirmation 'Configure o MSI Afterburner conforme suas preferencias.'
        }
    }
    if (Test-ProfileFeature 'NvidiaGameReady') {
        Invoke-Step 'apps.nvidia-game-ready' 'Instalar NVIDIA App e Game Ready Driver' {
            $nvidiaGpu = Get-CimInstance Win32_VideoController | Where-Object { $_.Name -match 'NVIDIA' } | Select-Object -First 1
            if (-not $nvidiaGpu) {
                Write-Warn 'Nenhuma GPU NVIDIA foi detectada. Esta etapa sera considerada concluida sem instalar driver.'
                return
            }
            Write-Info "GPU detectada: $($nvidiaGpu.Name); driver atual: $($nvidiaGpu.DriverVersion)"
            Wait-ManualConfirmation @'
Baixe a NVIDIA App somente do site oficial. Dentro dela, escolha o Game Ready Driver,
conclua a instalacao e reinicie se for solicitado. Nao existe pacote oficial desse driver no WinGet.
'@ 'https://www.nvidia.com/software/nvidia-app/'
        }
    }
}

if (Test-Phase 'WSL') {
    Invoke-Step 'wsl.install' 'Instalar/atualizar WSL2 e Arch Linux oficial' { Install-WslArch }
    Invoke-Step 'wsl.base' 'Configurar locale, pacotes-base, usuario e sudo' { Configure-WslBase }
    Invoke-Step 'wsl.docker-ripgrep' 'Instalar Docker, Compose e ripgrep' {
        $username = Assert-WslUsername
        Invoke-WslBootstrapScript 'root' @('docker', $username)
        Invoke-Native wsl.exe @('-d', [string]$Config.Wsl.Distribution, '-u', $username, '--', 'docker', 'version')
        Invoke-Native wsl.exe @('-d', [string]$Config.Wsl.Distribution, '-u', $username, '--', 'docker', 'compose', 'version')
    }
    Invoke-Step 'wsl.passwords' 'Definir senhas do root e usuario WSL' { Configure-WslPasswords }
    Invoke-Step 'wsl.bitwarden' 'Configurar SSH Agent Bitwarden no WSL' { Configure-BitwardenWslBridge }
    Invoke-Step 'wsl.environment' 'Instalar yay, Zsh e aplicar dotfiles' { Configure-WslUserEnvironment }
    Invoke-Step 'wsl.github-cli' 'Instalar GitHub CLI e autenticar' { Configure-WslGitHubCli }
    if (Test-ProfileFeature 'WorkGitIdentity') {
        Invoke-Step 'wsl.git-identity-personal' 'Manter a identidade Git pessoal como padrao' { Configure-WorkGitIdentity }
    }
    $signingTitle = if ($IsWork) { 'Configurar assinatura Git SSH de trabalho' } else { 'Configurar assinatura Git com chave SSH' }
    Invoke-Step 'wsl.git-signing' $signingTitle { Configure-GitSigning }
    if ($IsPersonal) {
        Invoke-Step 'wsl.git-chefai-directory' 'Configurar identidade Git ChefAI por pasta' { Configure-ChefAiGitDirectory }
    }
    Invoke-Step 'wsl.coding-agent-clis' 'Instalar Codex CLI e Claude Code CLI no Windows e WSL' { Install-CodingAgentClis }
    Invoke-Step 'wsl.skills-bundle-cli' 'Instalar skills do Codex e Claude Code' { Install-CodexSkillsBundle }
    Invoke-Step 'wsl.vscode-agent-extensions' 'Instalar integracoes de IDE do Codex e Claude Code no VS Code e WSL' { Install-VsCodeAgentExtensions }
}

if (Test-Phase 'Final') {
    Invoke-Step 'final.disable-web-search' 'Desativar sugestoes de pesquisa na Web no menu Iniciar' {
        $path = 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\Explorer'
        New-Item -Path $path -Force | Out-Null
        New-ItemProperty -Path $path -Name 'DisableSearchBoxSuggestions' -PropertyType DWord -Value 1 -Force | Out-Null
        Write-Info 'Reinicie a sessao do Windows para aplicar a politica de pesquisa.'
    }
    Invoke-Step 'final.meslo-font' 'Baixar e preparar a fonte MesloLGS NF' { Download-MesloLgsNfFonts }
    Invoke-Step 'final.dracula' 'Aplicar Dracula ao perfil Arch no Windows Terminal' { Set-WindowsTerminalDracula }
    Invoke-Step 'final.checks' 'Executar verificacoes finais' { Invoke-FinalChecks }
}

if ($IsWork -and $Stage -eq 'All') { Invoke-WorkModules }

Write-Title "Bootstrap $ProfileLabel encerrado"
$pendingMessage = if ($Stage -eq 'All') {
    'Etapas puladas continuam pendentes; execute .\OpenTerminalHere.cmd novamente para retomar.'
} else {
    "Fase $Stage encerrada. Use -Stage All para percorrer todo o checklist."
}
Write-Info $pendingMessage
