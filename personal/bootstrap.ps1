# Perfil pessoal.
[CmdletBinding()]
param(
    [ValidateSet('All', 'Preflight', 'Apps', 'WSL', 'Final')]
    [string] $Stage = 'All',

    [string] $ConfigPath = '',

    [switch] $ResetState
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$StatePath = Join-Path $ScriptRoot '.bootstrap-state.json'
$WslScriptPath = Join-Path $ScriptRoot 'scripts\wsl-bootstrap.sh'

function Write-Title([string] $Text) {
    Write-Host "`n============================================================" -ForegroundColor DarkCyan
    Write-Host " $Text" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor DarkCyan
}

function Write-Info([string] $Text) { Write-Host "[INFO] $Text" -ForegroundColor Cyan }
function Write-Ok([string] $Text)   { Write-Host "[ OK ] $Text" -ForegroundColor Green }
function Write-Warn([string] $Text) { Write-Host "[WARN] $Text" -ForegroundColor Yellow }

function Test-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-Administrator)) {
    Write-Host 'Este script precisa de um PowerShell aberto como Administrador.' -ForegroundColor Yellow
    Write-Host 'Clique com o botao direito no PowerShell, escolha "Executar como administrador" e rode novamente.'
    exit 1
}

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $localConfig = Join-Path $ScriptRoot 'config.local.psd1'
    $ConfigPath = if (Test-Path -LiteralPath $localConfig) {
        $localConfig
    } else {
        Join-Path $ScriptRoot 'config.example.psd1'
    }
}

$ConfigPath = (Resolve-Path -LiteralPath $ConfigPath).Path
$Config = Import-PowerShellDataFile -LiteralPath $ConfigPath

function New-EmptyState {
    return @{
        Completed = @()
        Data = @{}
    }
}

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
        throw "O estado local esta corrompido. Rode com -ResetState. Detalhe: $($_.Exception.Message)"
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

if ($ResetState -and (Test-Path -LiteralPath $StatePath)) {
    Remove-Item -LiteralPath $StatePath -Force
}
$script:State = Read-State

function Test-StepComplete([string] $Id) {
    return $script:State.Completed -contains $Id
}

function Complete-Step([string] $Id) {
    if (-not (Test-StepComplete $Id)) {
        $script:State.Completed += $Id
        Save-State
    }
}

function Read-Choice {
    param(
        [string] $Prompt,
        [System.Collections.IDictionary] $Choices
    )

    while ($true) {
        Write-Host ''
        foreach ($entry in $Choices.GetEnumerator()) {
            Write-Host "  [$($entry.Key)] $($entry.Value)"
        }
        $answer = (Read-Host $Prompt).Trim().ToUpperInvariant()
        if ($Choices.Contains($answer)) { return $answer }
        Write-Warn 'Opcao invalida.'
    }
}

function Wait-ManualConfirmation {
    param(
        [string] $Instruction,
        [string] $OpenTarget = ''
    )

    Write-Host "`n$Instruction" -ForegroundColor White
    if (-not [string]::IsNullOrWhiteSpace($OpenTarget)) {
        try { Start-Process $OpenTarget | Out-Null } catch { Write-Warn "Nao consegui abrir automaticamente: $OpenTarget" }
    }

    $choice = Read-Choice 'Confirme a etapa' ([ordered]@{
        C = 'Conclui; continuar'
        L = 'Deixar para a proxima execucao'
        S = 'Sair agora'
    })
    if ($choice -eq 'L') { throw [OperationCanceledException]::new('Etapa deixada para depois.') }
    if ($choice -eq 'S') { Save-State; exit 0 }
}

function Invoke-Step {
    param(
        [string] $Id,
        [string] $Title,
        [scriptblock] $Action
    )

    if (Test-StepComplete $Id) {
        Write-Ok "$Title (ja concluido)"
        return
    }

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

function Test-Phase([string] $Name) {
    return $Stage -eq 'All' -or $Stage -eq $Name
}

function Invoke-Native {
    param(
        [string] $FilePath,
        [string[]] $Arguments,
        [int[]] $SuccessCodes = @(0)
    )
    & $FilePath @Arguments
    $code = $LASTEXITCODE
    if ($SuccessCodes -notcontains $code) {
        throw "$FilePath terminou com codigo $code."
    }
}

function Assert-WinGet {
    if (Get-Command winget.exe -ErrorAction SilentlyContinue) { return }

    Write-Warn 'WinGet nao foi encontrado. Ele vem no App Installer da Microsoft Store.'
    Wait-ManualConfirmation `
        'Instale/atualize o App Installer na Microsoft Store e aguarde o comando winget ficar disponivel.' `
        'ms-windows-store://pdp/?ProductId=9NBLGGH4NNS1'

    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
        throw 'winget ainda nao esta disponivel. Feche e abra o PowerShell e tente novamente.'
    }
}

function Install-WinGetPackage {
    param(
        [string] $Id,
        [string] $Name,
        [string[]] $ExtraArguments = @()
    )

    Assert-WinGet
    Write-Info "Validando $Name ($Id) no catalogo winget..."
    Invoke-Native winget.exe @('show', '--id', $Id, '--exact', '--source', 'winget', '--accept-source-agreements', '--disable-interactivity')

    $arguments = @(
        'install', '--id', $Id, '--exact', '--source', 'winget',
        '--accept-source-agreements', '--accept-package-agreements',
        '--disable-interactivity', '--silent'
    ) + $ExtraArguments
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
        'Firefox'      { @("$env:ProgramFiles\Mozilla Firefox\firefox.exe", "${env:ProgramFiles(x86)}\Mozilla Firefox\firefox.exe") }
        'Google Drive' { @("$env:ProgramFiles\Google\Drive File Stream\launch.bat", "$env:ProgramFiles\Google\Drive File Stream\GoogleDriveFS.exe") }
        'Discord'      { @("$env:LOCALAPPDATA\Discord\Update.exe") }
        'Notion'       { @("$env:LOCALAPPDATA\Programs\Notion\Notion.exe") }
        'Steam'        { @("${env:ProgramFiles(x86)}\Steam\steam.exe", "$env:ProgramFiles\Steam\steam.exe") }
        'Playnite'     { @("$env:LOCALAPPDATA\Playnite\Playnite.DesktopApp.exe", "$env:ProgramFiles\Playnite\Playnite.DesktopApp.exe") }
        default        { @() }
    }
    return $candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
}

function Start-AppIfKnown([string] $Name) {
    $executable = Get-AppExecutable $Name
    if ($executable) {
        try { Start-Process -FilePath $executable | Out-Null } catch { Write-Warn "Abra $Name pelo menu Iniciar." }
    } else {
        Write-Info "Abra $Name pelo menu Iniciar."
    }
}

function Configure-BitwardenWindows {
    $storeBuild = Get-AppxPackage -Name '*Bitwarden*' -ErrorAction SilentlyContinue
    if ($storeBuild) {
        Wait-ManualConfirmation @'
Uma versao Appx/Microsoft Store do Bitwarden foi detectada. Desinstale-a em
Configuracoes > Aplicativos > Aplicativos instalados e mantenha apenas o build
desktop standalone instalado pelo WinGet. O build da Store nao suporta Windows Hello.
'@ 'ms-settings:appsfeatures'
    }

    Start-AppIfKnown 'Bitwarden'
    Wait-ManualConfirmation @'
No Bitwarden Desktop:
  1. Entre na sua conta e desbloqueie o cofre.
  2. File > Settings > Security: habilite "Unlock with Windows Hello".
  3. Settings: habilite "SSH Agent".
  4. Confirme que suas chaves SSH aparecem no cofre.

Se o Windows Hello ainda nao estiver configurado, abra Configuracoes > Contas > Opcoes de entrada.
'@

    $service = Get-Service -Name ssh-agent -ErrorAction SilentlyContinue
    if ($service) {
        if ($service.Status -ne 'Stopped') { Stop-Service -Name ssh-agent -Force }
        Set-Service -Name ssh-agent -StartupType Disabled
        Write-Ok 'OpenSSH Authentication Agent do Windows foi parado e desativado para evitar conflito com o Bitwarden.'
    }

    $sshAdd = Join-Path $env:WINDIR 'System32\OpenSSH\ssh-add.exe'
    if (Test-Path -LiteralPath $sshAdd) {
        & $sshAdd -l
        if ($LASTEXITCODE -ne 0) {
            Write-Warn 'O Bitwarden ainda nao respondeu ao ssh-add. Desbloqueie o cofre e teste novamente mais tarde.'
        }
    }
}

function Restore-PlayniteBackup {
    $candidate = [string]$Config.Playnite.BackupPath
    while ($true) {
        if ([string]::IsNullOrWhiteSpace($candidate)) {
            $candidate = (Read-Host 'Cole o caminho completo do backup .zip do Playnite ou da pasta que o contem').Trim().Trim('"')
        }
        if ([string]::IsNullOrWhiteSpace($candidate)) {
            throw [OperationCanceledException]::new('Nenhum backup informado.')
        }

        if (Test-Path -LiteralPath $candidate -PathType Container) {
            $backup = Get-ChildItem -LiteralPath $candidate -Filter 'PlayniteBackup-*.zip' -File |
                Sort-Object LastWriteTime -Descending | Select-Object -First 1
        } elseif (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $backup = Get-Item -LiteralPath $candidate
        } else {
            $backup = $null
        }

        if ($backup -and $backup.Extension -ieq '.zip') { break }
        Write-Warn 'Nao encontrei um backup .zip valido nesse caminho.'
        $candidate = ''
    }

    $playnite = Get-AppExecutable 'Playnite'
    if (-not $playnite) { throw 'Playnite.DesktopApp.exe nao foi encontrado.' }

    Write-Host "Backup selecionado: $($backup.FullName)" -ForegroundColor Yellow
    Wait-ManualConfirmation 'Feche o Playnite. Confirme para restaurar configuracoes, biblioteca, midia, extensoes e temas desse backup.'

    $dataDir = Join-Path $env:APPDATA 'Playnite'
    $restoreConfigPath = Join-Path ([IO.Path]::GetTempPath()) ("playnite-restore-{0}.json" -f [guid]::NewGuid())
    $restoreConfig = [ordered]@{
        BackupFile = $backup.FullName
        DataDir = $dataDir
        LibraryDir = (Join-Path $dataDir 'library')
        RestoreItems = @(0, 1, 2, 3, 4, 5)
        ClosedWhenDone = $true
        CancelIfGameRunning = $true
    }

    try {
        $json = $restoreConfig | ConvertTo-Json -Depth 5
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [IO.File]::WriteAllText($restoreConfigPath, $json, $utf8)
        $quotedRestoreConfig = '"' + $restoreConfigPath + '"'
        $process = Start-Process -FilePath $playnite -ArgumentList @('--restorebackup', $quotedRestoreConfig) -PassThru -Wait
        if ($process.ExitCode -ne 0) { throw "Restore do Playnite terminou com codigo $($process.ExitCode)." }
    } finally {
        if (Test-Path -LiteralPath $restoreConfigPath) { Remove-Item -LiteralPath $restoreConfigPath -Force }
    }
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
    param(
        [string] $LinuxUser,
        [string[]] $ScriptArguments
    )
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

function Install-WslArch {
    $distribution = [string]$Config.Wsl.Distribution
    Invoke-Native wsl.exe @('--update')
    Invoke-Native wsl.exe @('--set-default-version', '2')

    if ((Get-WslDistributions) -notcontains $distribution) {
        Write-Info "Instalando a imagem oficial $distribution..."
        & wsl.exe --install $distribution --no-launch
        $code = $LASTEXITCODE
        if ($code -ne 0) {
            throw "A instalacao do WSL/Arch terminou com codigo $code. Reinicie o Windows se ele tiver solicitado e execute o bootstrap novamente."
        }
    }

    if ((Get-WslDistributions) -notcontains $distribution) {
        throw 'O Arch ainda nao aparece em wsl --list. Reinicie o Windows e execute o bootstrap novamente.'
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

    Invoke-Native wsl.exe @('-d', $distribution, '-u', 'root', '--', 'true')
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
        Write-Info 'Defina a senha do root diretamente no passwd (ela nao passa pelo PowerShell).'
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
        if ([string]$value -notmatch '^[A-Za-z0-9@._+-]+$') { throw "Nome de pacote invalido no config: $value" }
    }

    Invoke-WslBootstrapScript $username @(
        'user', [string]$Config.Wsl.DotfilesRepository, ($stow -join ','), ($packages -join ',')
    )

    $distribution = [string]$Config.Wsl.Distribution
    Invoke-Native wsl.exe @('-d', $distribution, '-u', 'root', '--', 'chsh', '-s', '/usr/bin/zsh', $username)

    & wsl.exe --manage $distribution --set-default-user $username
    if ($LASTEXITCODE -ne 0) {
        Write-Warn 'wsl --manage --set-default-user nao esta disponivel; /etc/wsl.conf ja contem o fallback.'
    }
    Invoke-Native wsl.exe @('--terminate', $distribution)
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
    if ($LASTEXITCODE -ne 0) { throw "Nao foi possivel converter o diretorio de '$resolvedPath' para WSL." }
    $wslDirectory = (($wslDirectory -replace "`0", '') | Select-Object -First 1).Trim().TrimEnd('/')
    if ([string]::IsNullOrWhiteSpace($wslDirectory)) { throw 'O WSL retornou um diretorio vazio.' }
    return "$wslDirectory/$fileName"
}

function Configure-BitwardenWslBridge {
    if (-not [bool]$Config.Wsl.ConfigureBitwardenSshBridge) {
        Write-Info 'Bridge Bitwarden/WSL desabilitado no config.'
        return
    }

    Install-WinGetPackage -Id 'albertony.npiperelay' -Name 'npiperelay'
    $npiperelay = Get-NpiperelayPath
    if (-not $npiperelay) { throw 'npiperelay.exe foi instalado, mas o caminho nao foi encontrado.' }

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

function Set-WindowsTerminalDracula {
    $settingsPath = Get-WindowsTerminalSettingsPath
    if (-not $settingsPath) {
        try { Start-Process 'wt.exe' | Out-Null } catch {}
        Wait-ManualConfirmation 'Abra o Windows Terminal uma vez, abra uma aba do Arch e feche TODAS as janelas do Terminal.'
        $settingsPath = Get-WindowsTerminalSettingsPath
    } else {
        Wait-ManualConfirmation 'Feche TODAS as janelas do Windows Terminal para que ele nao sobrescreva a configuracao durante esta etapa.'
    }
    if (-not $settingsPath) { throw 'settings.json do Windows Terminal nao foi encontrado.' }

    $settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
    $dracula = [pscustomobject][ordered]@{
        name = 'Dracula'
        black = '#000000'
        red = '#ff5555'
        green = '#50fa7b'
        yellow = '#f1fa8c'
        blue = '#bd93f9'
        purple = '#ff79c6'
        cyan = '#8be9fd'
        white = '#bbbbbb'
        brightBlack = '#555555'
        brightRed = '#ff5555'
        brightGreen = '#50fa7b'
        brightYellow = '#f1fa8c'
        brightBlue = '#bd93f9'
        brightPurple = '#ff79c6'
        brightCyan = '#8be9fd'
        brightWhite = '#ffffff'
        background = '#1e1f29'
        foreground = '#f8f8f2'
        selectionBackground = '#44475a'
        cursorColor = '#bbbbbb'
    }

    $existingSchemes = if ($settings.PSObject.Properties.Name -contains 'schemes') { @($settings.schemes) } else { @() }
    $schemes = @($existingSchemes | Where-Object { $_.name -ne 'Dracula' }) + @($dracula)
    if ($settings.PSObject.Properties.Name -contains 'schemes') {
        $settings.schemes = $schemes
    } else {
        $settings | Add-Member -NotePropertyName schemes -NotePropertyValue $schemes
    }

    if (-not $settings.profiles -or -not $settings.profiles.list) { throw 'Lista de perfis do Windows Terminal nao encontrada.' }
    $archProfiles = @($settings.profiles.list | Where-Object {
        $profileName = if ($_.PSObject.Properties.Name -contains 'name') { [string]$_.name } else { '' }
        $profileSource = if ($_.PSObject.Properties.Name -contains 'source') { [string]$_.source } else { '' }
        $profileCommand = if ($_.PSObject.Properties.Name -contains 'commandline') { [string]$_.commandline } else { '' }
        $profileName -match '(?i)arch' -or ($profileSource -eq 'Windows.Terminal.Wsl' -and $profileCommand -match '(?i)archlinux')
    })
    if ($archProfiles.Count -eq 0) {
        throw 'Perfil Arch nao encontrado. Abra uma aba Arch no Terminal, feche o Terminal e tente novamente.'
    }
    foreach ($profile in $archProfiles) {
        if ($profile.PSObject.Properties.Name -contains 'colorScheme') {
            $profile.colorScheme = 'Dracula'
        } else {
            $profile | Add-Member -NotePropertyName colorScheme -NotePropertyValue 'Dracula'
        }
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

    Write-Info 'Versao do PowerShell:'
    $pwsh = Get-Command pwsh.exe -ErrorAction SilentlyContinue
    if ($pwsh) { & $pwsh.Source -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' } else { Write-Warn 'pwsh.exe nao encontrado.' }

    Write-Info 'Distribuicoes WSL:'
    & wsl.exe --list --verbose

    Write-Info 'Usuario, shell e locale do Arch:'
    & wsl.exe -d $distribution -u $username -- zsh -lc 'printf "user=%s shell=%s lang=%s\n" "$USER" "$SHELL" "$LANG"; command -v yay; command -v stow'

    Write-Info 'Estado do bridge Bitwarden:'
    & wsl.exe -d $distribution -u $username -- systemctl --user --no-pager --full status 'bitwarden-ssh-agent.service'
    & wsl.exe -d $distribution -u $username -- zsh -lc 'ssh-add -l'
    if ($LASTEXITCODE -ne 0) { Write-Warn 'Desbloqueie/reinicie o Bitwarden e repita ssh-add -l no Windows e no WSL.' }

    Write-Warn 'Confira manualmente: Windows Update sem pendencias, driver Game Ready atual, apps logados, Playnite restaurado e fonte MesloLGS NF instalada no Windows.'
    Write-Host "`nComando de manutencao no Arch: yay -Syu" -ForegroundColor Green
}

Write-Title 'Windows 11 bootstrap interativo'
Write-Info "Configuracao: $ConfigPath"
Write-Info "Estado local: $StatePath"
Write-Info "Fase solicitada: $Stage"

if (Test-Phase 'Preflight') {
    Invoke-Step 'preflight.windows11' 'Validar Windows 11' {
        $operatingSystem = Get-CimInstance Win32_OperatingSystem
        if ([int]$operatingSystem.BuildNumber -lt 22000) {
            throw "Este bootstrap exige Windows 11 (build detectado: $($operatingSystem.BuildNumber))."
        }
        Write-Ok "$($operatingSystem.Caption), build $($operatingSystem.BuildNumber)."
    }

    Invoke-Step 'preflight.debloat-confirmed' 'Confirmar limpeza/debloat manual' {
        Wait-ManualConfirmation @'
Confirme que o debloat/limpeza inicial ja foi revisado e executado manualmente.

ATENCAO: LeDragoX/Win-Debloat-Tools foi arquivado em 03/10/2025 e nao e mais mantido.
O proprio projeto avisa que algumas remocoes podem nao ser facilmente revertidas.
'@ 'https://github.com/LeDragoX/Win-Debloat-Tools'
    }

    Invoke-Step 'preflight.winget' 'Validar WinGet' {
        Assert-WinGet
        Invoke-Native winget.exe @('--version')
        Invoke-Native winget.exe @('source', 'update')
    }

    Invoke-Step 'preflight.powershell7' 'Instalar o PowerShell mais recente' {
        Install-WinGetPackage -Id 'Microsoft.PowerShell' -Name 'PowerShell 7'
        $pwsh = Get-Command pwsh.exe -ErrorAction SilentlyContinue
        if (-not $pwsh) {
            $candidate = "$env:ProgramFiles\PowerShell\7\pwsh.exe"
            if (-not (Test-Path -LiteralPath $candidate)) { throw 'PowerShell 7 foi instalado, mas pwsh.exe nao foi encontrado.' }
        }
    }
}

if (Test-Phase 'Apps') {
    foreach ($app in @($Config.Apps)) {
        $appName = [string]$app.Name
        $appId = [string]$app.Id
        $stepId = 'apps.' + ($appId.ToLowerInvariant() -replace '[^a-z0-9.-]', '-')
        Invoke-Step $stepId "Instalar e preparar $appName" {
            Install-WinGetPackage -Id $appId -Name $appName
            if ($appName -eq 'Bitwarden') {
                Configure-BitwardenWindows
            } elseif ([bool]$app.Login) {
                Start-AppIfKnown $appName
                $extra = if ($appName -eq 'Google Drive') { ' Aguarde a sincronizacao da pasta do backup do Playnite.' } else { '' }
                Wait-ManualConfirmation "Entre na sua conta do $appName e finalize a configuracao inicial.$extra"
            }
        }
    }

    Invoke-Step 'apps.playnite-restore' 'Restaurar backup do Playnite pelo Google Drive' {
        Restore-PlayniteBackup
    }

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

if (Test-Phase 'WSL') {
    Invoke-Step 'wsl.install-arch' 'Instalar/atualizar WSL2 e Arch Linux oficial' {
        Install-WslArch
    }

    Invoke-Step 'wsl.base' 'Configurar Arch: locale, pacotes-base, usuario e sudo' {
        Configure-WslBase
    }

    Invoke-Step 'wsl.passwords' 'Definir senhas do root e do usuario WSL' {
        Configure-WslPasswords
    }

    Invoke-Step 'wsl.bitwarden-bridge' 'Configurar SSH Agent Bitwarden no WSL' {
        Configure-BitwardenWslBridge
    }

    Invoke-Step 'wsl.environment' 'Instalar yay, ambiente Zsh e aplicar dotfiles' {
        Configure-WslUserEnvironment
    }

    Invoke-Step 'wsl.git-signing' 'Configurar assinatura Git com chave SSH' {
        Configure-GitSigning
    }
}

if (Test-Phase 'Final') {
    Invoke-Step 'final.terminal-dracula' 'Aplicar Dracula ao perfil Arch no Windows Terminal' {
        Set-WindowsTerminalDracula
    }

    Invoke-Step 'final.checks' 'Executar verificacoes finais' {
        Invoke-FinalChecks
    }
}

Write-Title 'Bootstrap encerrado'
$pendingMessage = if ($Stage -eq 'All') {
    'Etapas puladas continuam pendentes; execute .\bootstrap.ps1 novamente para retomar.'
} else {
    "Fase $Stage encerrada. Use -Stage All para percorrer todo o checklist."
}
Write-Info $pendingMessage
