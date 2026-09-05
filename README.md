# Windows 11 bootstraps

Repositorio publico com dois bootstraps interativos e retomaveis para Windows 11:

| Perfil | Aplicativos e configuracoes |
| --- | --- |
| `personal/` | PowerShell 7, Bitwarden, Firefox, Google Drive, Discord, Notion, Steam, Playnite com restore, VS Code, Windows Terminal/Dracula, MSI Afterburner, NVIDIA e Arch/WSL2 completo |
| `work/` | PowerShell 7, Bitwarden, Firefox, Notion, VS Code, Windows Terminal/Dracula e Arch/WSL2 completo |

Os dois scripts param nos pontos que exigem intervencao humana, como login, Windows Hello, SSH Agent, reinicializacao e confirmacao do debloat. O progresso e salvo localmente, portanto uma reinicializacao nao obriga a recomecar.

## Estrutura

```text
windows-bootstrap/
|-- README.md
|-- .gitignore
|-- .gitattributes
|-- personal/
|   |-- OpenTerminalHere.cmd
|   |-- bootstrap.ps1
|   |-- config.example.psd1
|   `-- scripts/wsl-bootstrap.sh
`-- work/
    |-- OpenTerminalHere.cmd
    |-- bootstrap.ps1
    |-- config.example.psd1
    `-- scripts/wsl-bootstrap.sh
```

Cada perfil e autocontido. Execute o `bootstrap.ps1` de dentro da pasta correspondente para que o estado e a configuracao local fiquem separados.

## Preparacao comum

1. Termine o Windows Update e reinicie o computador.
2. Baixe o ZIP deste repositorio ou clone-o.
3. Escolha `personal/` ou `work/`.
4. Opcionalmente, copie `config.example.psd1` para `config.local.psd1` e altere somente valores publicos, como nome do usuario WSL e URL dos dotfiles.
5. Na pasta escolhida, use um dos modos abaixo.

O perfil de trabalho tambem pede confirmacao de que a politica da empresa permite instalar aplicativos, habilitar WSL2 e alterar o servico SSH Agent.

## Executar o bootstrap pessoal

Modo simples: clique duas vezes em `personal\OpenTerminalHere.cmd`, confirme o UAC e aguarde o bootstrap iniciar.

Modo manual:

```powershell
cd .\personal
Set-ExecutionPolicy -Scope Process Bypass
.\bootstrap.ps1
```

Ordem geral:

1. Validacao do Windows 11, confirmacao do debloat, WinGet e PowerShell 7.
2. Bitwarden primeiro, com login, Windows Hello e SSH Agent.
3. Firefox, Google Drive, Discord, Notion, Steam, Playnite, VS Code, Windows Terminal e Afterburner.
4. Restore do backup `.zip` do Playnite sincronizado pelo Google Drive.
5. NVIDIA App e Game Ready Driver como etapa manual pelo site oficial.
6. Arch no WSL2, usuario, locale e bridge do SSH Agent do Bitwarden.
7. Yay, Zsh, dotfiles via SSH, Stow, assinatura Git, Dracula e verificacoes finais.

## Executar o bootstrap de trabalho

Modo simples: clique duas vezes em `work\OpenTerminalHere.cmd`, confirme o UAC e aguarde o bootstrap iniciar.

Modo manual:

```powershell
cd .\work
Set-ExecutionPolicy -Scope Process Bypass
.\bootstrap.ps1
```

O fluxo e semelhante ao pessoal, mas nao instala jogos, launchers, Google Drive, Playnite, NVIDIA, Afterburner ou ferramentas de overlay. O ambiente WSL mantem Zsh/Powerlevel10k, autosuggestions, syntax highlighting, asdf, neofetch, gitflow, dotfiles, Stow e o bridge SSH do Bitwarden.

Durante a configuracao dos dotfiles, o perfil de trabalho pergunta qual conta GitHub usar:

- **Pessoal:** mantem `~/.gitconfig` como link gerenciado pelo pacote `git` dos dotfiles.
- **Trabalho:** remove somente o link, preserva um backup e cria um `~/.gitconfig` local. Esse arquivo inclui as configuracoes pessoais como base, mas sobrescreve `user.name`, `user.email` e a assinatura com os dados corporativos. Ate a chave corporativa ser informada, a assinatura automatica fica desativada para impedir o uso acidental da chave pessoal. Nenhuma alteracao e escrita ou enviada ao repositorio pessoal de dotfiles.

A escolha configura a autoria dos commits. A autenticacao no GitHub continua usando as chaves disponibilizadas pelo SSH Agent do Bitwarden; a chave corporativa precisa estar cadastrada na conta de trabalho.

O repositorio de dotfiles usa SSH por padrao (`git@github.com:...`), portanto o bridge do Bitwarden e configurado antes do clone. Isso permite acessar repositorios privados sem senha ou token. Se existir um `config.local.psd1` antigo com URL `https://github.com/...`, troque apenas `DotfilesRepository` pela URL SSH. No notebook restrito a conta corporativa, essa conta precisa ter permissao de leitura no repositorio; caso isso nao seja permitido pela empresa, use um repositorio separado e sanitizado para o trabalho.

O `OpenTerminalHere.cmd` usa o Windows PowerShell que ja acompanha o Windows 11 para abrir uma nova janela elevada na pasta correta. Ele aplica `ExecutionPolicy Bypass` somente a esse processo, executa o bootstrap e mantem a janela aberta para leitura do resultado.

Antes do debloat em um notebook corporativo, obtenha autorizacao explicita. O script apenas pede confirmacao: ele nao baixa nem executa nenhuma ferramenta de debloat.

## Retomar ou executar uma fase

Cada pasta cria seu proprio `.bootstrap-state.json`. Esse arquivo e ignorado pelo Git e registra etapas concluidas, o nome do usuario WSL e, no perfil de trabalho, apenas se a identidade Git escolhida e pessoal ou corporativa. Ele nao armazena nome Git, e-mail, senhas ou chaves.

Retomar:

```powershell
.\bootstrap.ps1
```

Zerar apenas o checklist, sem desinstalar programas:

```powershell
.\bootstrap.ps1 -ResetState
```

Executar uma fase especifica:

```powershell
.\bootstrap.ps1 -Stage Preflight
.\bootstrap.ps1 -Stage Apps
.\bootstrap.ps1 -Stage WSL
.\bootstrap.ps1 -Stage Final
```

## Configuracao local

O arquivo `config.example.psd1` pode permanecer publico. Para personalizar uma maquina sem publicar os valores:

```powershell
Copy-Item .\config.example.psd1 .\config.local.psd1
notepad .\config.local.psd1
```

`config.local.psd1` e ignorado pelo Git. Mesmo assim, nao coloque nele senhas, tokens ou chaves privadas. Senhas Linux sao solicitadas diretamente pelo `passwd`, e a chave publica de assinatura e solicitada durante a execucao.

## WSL, dotfiles e SSH Agent

Os dois perfis usam a imagem oficial `archlinux`, configuram `en_US.UTF-8` e `pt_BR.UTF-8`, criam o usuario, instalam yay e aplicam os pacotes Stow `zsh`, `p10k`, `git` e `ssh`.

Antes de converter a distribuicao, o bootstrap consulta `wsl --list --verbose`. Se ela ja estiver na versao 2, a conversao e ignorada; assim, a etapa pode ser retomada sem gerar o falso erro `WSL_E_VM_MODE_INVALID_STATE`.

Os scripts Bash sao executados diretamente pelo caminho montado no WSL. Isso evita que o pipeline do PowerShell acrescente `CRLF` e cause o erro `$'\r': command not found`, mesmo em clones feitos com conversao automatica de quebras de linha.

Quando um aplicativo ja esta instalado e nao possui atualizacao, o WinGet pode retornar `0x8A15002B` (`No applicable update found`). Os dois bootstraps reconhecem esse resultado como sucesso e continuam normalmente.

O `yay` sempre roda como usuario comum. A configuracao padrao libera sem senha somente `/usr/bin/pacman`, e nunca `NOPASSWD: ALL`. Isso pode ser desativado em `config.local.psd1`:

```powershell
PasswordlessPacman = $false
```

O bridge entre o Bitwarden no Windows e o WSL usa `albertony.npiperelay`, `socat` e um unico servico de usuario do systemd. O socket Linux fica em `~/.ssh/agent.sock`.

O servico e iniciado somente depois que o primeiro shell WSL importa `WSL_INTEROP`, necessario para executar o `npiperelay.exe`. Um wrapper Linux separado evita problemas quando o nome do usuario Windows possui espacos. O bootstrap testa primeiro `ssh-add -l` no Windows e depois tenta a bridge no WSL por ate dez segundos. A janela de autorizacao do Bitwarden depende da opcao **Ask for authorization when using SSH agent**; se estiver configurada como `Never` ou ja autorizada ate o cofre ser bloqueado, nenhuma janela adicional aparecera.

## Dracula, MesloLGS NF e Powerlevel10k

O script faz backup do `settings.json` do Windows Terminal e aplica Dracula somente ao perfil Arch. No perfil de trabalho, ele tambem baixa e verifica as quatro variantes oficiais da fonte em `%USERPROFILE%\Downloads\MesloLGS-NF`, abre a pasta e aguarda a instalacao manual. Depois, orienta a selecionar `MesloLGS NF` e opacidade de `80%` na aparencia do perfil Arch; essas duas preferencias nao sao alteradas automaticamente.

Os downloads usam uma revisao fixa do repositorio `romkatv/powerlevel10k-media` e cada arquivo e validado por SHA-256 antes de ser disponibilizado para instalacao.

## Seguranca para repositorio publico

- `.bootstrap-state.json`, `config.local.psd1` e logs sao ignorados pelo Git.
- Nao ha senhas, tokens, chaves privadas ou chaves publicas pessoais nos arquivos versionados.
- Os aplicativos automaticos usam IDs exatos do catalogo WinGet.
- Bitwarden deve ser o build desktop standalone; o build da Microsoft Store nao oferece Windows Hello.
- O restore do Playnite mostra o backup encontrado e exige confirmacao antes de alterar os dados.
- O driver NVIDIA permanece manual, pois nao existe pacote oficial do Game Ready Driver no catalogo comunitario do WinGet.
- O Win-Debloat-Tools foi arquivado em outubro de 2025. Revise os riscos e cada tweak antes de usa-lo.

Antes de publicar, confira o que sera enviado:

```powershell
git status
git diff --cached
```

## Referencias oficiais

- [Instalar WSL](https://learn.microsoft.com/windows/wsl/install)
- [Arch Linux oficial no WSL](https://wiki.archlinux.org/title/Install_Arch_Linux_on_WSL)
- [WinGet install](https://learn.microsoft.com/windows/package-manager/winget/install)
- [Bitwarden: Windows Hello](https://bitwarden.com/help/biometrics/)
- [Bitwarden SSH Agent](https://bitwarden.com/help/ssh-agent/)
- [Backup e restore do Playnite](https://api.playnite.link/docs/manual/library/backup.html)
- [NVIDIA App](https://www.nvidia.com/software/nvidia-app/)
- [Win-Debloat-Tools arquivado](https://github.com/LeDragoX/Win-Debloat-Tools)
