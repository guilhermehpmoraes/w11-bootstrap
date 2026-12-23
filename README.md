# Windows 11 bootstrap

Bootstrap publico, interativo e retomavel para configurar Windows 11 nos perfis **Pessoal** ou **Trabalho**.

Existe um unico script para os dois ambientes. A primeira tela pergunta qual perfil sera usado; depois disso, o perfil fica salvo localmente e pode ser confirmado ou trocado nas proximas execucoes.

| Perfil | Aplicativos e configuracoes |
| --- | --- |
| Pessoal | DNS da Cloudflare, PowerShell 7, WinRAR, Bitwarden, Edge, DBeaver, Postman, WhatsApp, Google Remote Desktop, ChatGPT/Codex, Google Drive, Discord, Notion, Steam, Nuvio, Playnite, VS Code, Windows Terminal/Dracula, MSI Afterburner, NVIDIA e Arch/WSL2 |
| Trabalho | DNS da Cloudflare, PowerShell 7, WinRAR, Bitwarden, Edge, DBeaver, Postman, WhatsApp, Google Remote Desktop, ChatGPT/Codex, Google Drive, Notion, VS Code, Windows Terminal/Dracula e Arch/WSL2 |

O script para nos pontos que exigem intervencao humana, como login, Windows Hello, instalacao da fonte, configuracao visual do Terminal, SSH Agent, reinicializacao e confirmacao do debloat. O VS Code e instalado sem abrir nem pedir login; a conta pode ser configurada depois no WSL. O progresso e salvo localmente.

## Estrutura

```text
windows-bootstrap/
|-- OpenTerminalHere.cmd
|-- bootstrap.ps1
|-- config.example.psd1
|-- README.md
`-- scripts/
    `-- wsl-bootstrap.sh
```

As diferencas entre os computadores ficam nos perfis de `config.example.psd1`. Toda a logica compartilhada permanece em um unico `bootstrap.ps1` e um unico `wsl-bootstrap.sh`.

## Como usar

1. Termine o Windows Update e reinicie o computador.
2. Execute manualmente apenas os ajustes de limpeza/debloat que voce revisou e considera seguros.
3. Baixe o ZIP deste repositorio ou clone-o.
4. Clique duas vezes em `OpenTerminalHere.cmd` e confirme o UAC.
5. Escolha **Pessoal** ou **Trabalho** na primeira tela.
6. Siga as instrucoes e confirme cada etapa.

Na proxima execucao, o bootstrap mostra o perfil salvo e permite continuar ou trocar. Tambem e possivel selecionar o perfil diretamente pelo PowerShell:

```powershell
.\bootstrap.ps1 -Profile Personal
.\bootstrap.ps1 -Profile Work
```

O perfil de trabalho pede uma confirmacao adicional de que a politica da empresa permite configurar o DNS da Cloudflare, instalar os aplicativos, habilitar WSL2 e alterar o servico SSH Agent.

### Teclado US International

Na fase `Preflight`, os dois perfis configuram o teclado **US International (Estados Unidos Internacional)** como padrao e deixam somente um idioma preferido: `pt-BR`, se ja estiver na lista, ou `en-US` como alternativa. Isso evita que o Windows restaure layouts padrao de outros idiomas. O layout vale para os teclados externos e embutidos; nao ha uma configuracao separada por teclado fisico. Saia e entre novamente na sessao para aplicar a mudanca nos aplicativos abertos. A etapa tambem fica disponivel ao retomar um bootstrap anterior.

### DNS da Cloudflare

Na fase `Preflight`, os dois perfis configuram os adaptadores fisicos conectados de Wi-Fi e Ethernet com `1.1.1.1` e `1.0.0.1` em IPv4 e `2606:4700:4700::1111` e `2606:4700:4700::1001` em IPv6. A etapa fica pendente se nao houver um adaptador conectado. Para voltar ao DNS atribuido pela rede, selecione **Automatico (DHCP)** na atribuicao de servidor DNS do adaptador nas Configuracoes do Windows. [Guia da Cloudflare para Windows](https://developers.cloudflare.com/1.1.1.1/setup/windows/)

## O que cada perfil faz

### Pessoal

1. Valida Windows 11, debloat, WinGet e PowerShell 7.
2. Instala WinRAR e Bitwarden primeiro e orienta login, Windows Hello e SSH Agent.
3. Instala Edge, DBeaver, Postman, WhatsApp, ChatGPT/Codex, Google Drive, Discord, Notion, Steam, Nuvio, Playnite, VS Code, Windows Terminal e MSI Afterburner. Orienta logins e configuracao do Postman, Outlook desktop e MSI Afterburner.
4. Abre o fluxo oficial do Google Remote Desktop para login, download do host e criacao do PIN.
5. Orienta a instalacao manual da NVIDIA App e do Game Ready Driver quando uma GPU NVIDIA e detectada.
6. Configura Arch/WSL2, locale, usuario, yay, Zsh, dotfiles, Stow e bridge SSH do Bitwarden.
7. Configura assinatura Git, baixa a MesloLGS NF, aplica Dracula e executa as verificacoes finais.

Ambos os perfis instalam Docker, Docker Compose e ripgrep no Arch e desativam sugestoes de pesquisa na Web no menu Iniciar. O Outlook desktop deve estar instalado; suas contas sao configuradas manualmente. O Edge substitui o Firefox na lista, sem desinstala-lo nem migrar dados automaticamente.

#### Configuracao do Nuvio

Na fase `Apps`, o bootstrap instala o Nuvio Desktop pelo WinGet (`NuvioMedia.NuvioDesktop`) e abre o aplicativo para login, selecao de perfil e configuracao de complementos, idioma e legendas. [Nuvio Desktop](https://github.com/NuvioMedia/NuvioDesktop)

### Trabalho

O fluxo inclui WinRAR, WhatsApp, Google Remote Desktop, o aplicativo unificado ChatGPT/Codex e Google Drive. Jogos, launchers, Nuvio, Playnite, NVIDIA e Afterburner ficam no perfil Pessoal. O WSL mantem Zsh/Powerlevel10k, autosuggestions, syntax highlighting, asdf, neofetch, gitflow, dotfiles, Stow e o bridge SSH do Bitwarden.

WhatsApp e ChatGPT sao instalados pelos IDs oficiais da Microsoft Store. O aplicativo atual do ChatGPT tambem inclui o Codex. Como o Google Remote Desktop exige vincular o host a uma conta e definir um PIN, o bootstrap abre o site oficial e aguarda a conclusao assistida.

Na fase `WSL`, o bootstrap instala o Codex CLI e o Claude Code CLI tanto no Windows quanto no Arch/WSL. No Windows usa os instaladores oficiais; no Arch, usa `yay` para instalar [`openai-codex` do Extra](https://archlinux.org/packages/extra/x86_64/openai-codex/) e [`claude-code` do AUR](https://aur.archlinux.org/packages/claude-code). A autenticacao e feita pelo primeiro uso de cada CLI em cada ambiente. Os CLIs usam os arquivos e memorias locais do proprio ambiente; Windows e WSL mantem perfis separados.

O perfil **Trabalho** mantem a identidade pessoal como padrao global em `~/.gitconfig`, gerenciada pelos dotfiles. Ele nao troca a identidade Git apenas por escolher o perfil. Ao selecionar o modulo **ChefAI**, o bootstrap configura `user.name`, `user.email`, assinatura e chave SSH de trabalho em `~/.gitconfig-chef-ai` e inclui essa configuracao somente nos repositorios de `~/development/chefai/` (e na antiga pasta `~/development/chef-ai/`). Os repositorios fora dessas pastas continuam usando a identidade pessoal. Os dotfiles pessoais nao sao alterados.

### Modulos de trabalho

Ao fim da execucao completa do perfil **Trabalho**, escolha os modulos que deseja configurar. Digite os numeros separados por virgula ou pressione Enter para deixar para depois. Cada modulo registra sua conclusao separadamente no estado do perfil. Para retomar um modulo pendente ou adicionar outro, execute o perfil Trabalho novamente.

O modulo **ChefAI** possui quatro etapas independentes:

- **VPN WireGuard:** reaproveita um tunel existente com nome `chefai` ou `chef-ai`, inclusive com sufixo separado por hifen. Em um PC novo, instala o WireGuard se necessario e pede o caminho do `.conf` fornecido pelo ChefAI para aquele dispositivo. O WireGuard importa e criptografa o tunel como `chefai`. Ative-o no aplicativo quando precisar conectar. O `.conf` contem a chave privada da VPN. Mantenha o arquivo fora do repositorio. [Documentacao do WireGuard para Windows](https://git.zx2c4.com/wireguard-windows/about/docs/enterprise.md)
- **Git por pasta:** ao selecionar o modulo, solicita nome, e-mail, o caminho de uma chave publica SSH de autenticacao ja existente no WSL e a chave publica de assinatura. Os repositorios em `~/development/chefai/` e na antiga pasta `~/development/chef-ai/` passam a usar esses dados; a identidade pessoal continua padrao fora dessas pastas. A chave privada correspondente deve estar disponivel no SSH Agent. Cadastre as chaves publicas na conta de trabalho como Authentication Key e Signing Key, respectivamente. As chaves podem ser diferentes.
- **Repositorios:** depois da identidade Git, consulta todas as paginas de repositorios acessiveis da organizacao `Chefai-Solucoes` pelo `gh` e clona por SSH em `~/development/chefai/<repositorio>`. Se a conta ativa nao tiver acesso a organizacao, a etapa orienta a troca ou o login. Em instalacoes anteriores, se existir somente `~/development/chef-ai/`, cria um link `chefai` para reaproveitar os clones. Repositorios existentes com a origem correta sao preservados; se a clonagem falhar, a etapa pode ser retomada e os clones existentes sao reaproveitados.
- **Claude Desktop:** reaproveita a instalacao existente ou instala pelo WinGet (`Anthropic.Claude`). Abre o aplicativo para login com a conta usada no ChefAI, selecao da organizacao, quando disponivel, e configuracao de preferencias e conectores de trabalho. A etapa e registrada como concluida apos a confirmacao manual. [Claude Desktop](https://support.claude.com/en/articles/10065433-install-claude-desktop)

Se o Google Drive estiver montado no Windows, o modulo procura em `Meu Drive/trabalho/chefai` e oferece o arquivo quando encontra um unico `.conf` ou `.conf.txt`. Confirme que a configuracao foi fornecida para este dispositivo. Se o Drive estiver disponivel apenas no navegador, baixe o arquivo e informe o caminho local.

O perfil **Pessoal** continua oferecendo a etapa opcional de Git por pasta para ChefAI na fase WSL. Em uma instalacao que ja usou a configuracao global de trabalho de uma versao anterior, o perfil Trabalho volta a identidade global para os dotfiles pessoais e mostra a etapa Git do ChefAI como pendente uma vez, para aplicar a excecao somente na pasta do modulo.

Se `~/.gitconfig` for o link dos dotfiles, ao configurar ChefAI a etapa faz backup do link e cria um arquivo local que inclui os dotfiles, sem modifica-los. O arquivo `~/.gitconfig-chef-ai` guarda a configuracao de trabalho. Repositorios fora da pasta continuam usando a configuracao global pessoal. O GitHub CLI (`gh`) mantem sua propria conta ativa: use `gh auth login` para cada conta e `gh auth switch` para alternar; o `gh` nao troca de conta automaticamente por pasta. Remotos HTTPS tambem nao usam a chave SSH e dependem das credenciais HTTPS ativas.

O modulo **Outserv** instala o Microsoft Teams pelo WinGet (`Microsoft.Teams`), abre o aplicativo e aguarda a confirmacao do login com a conta do Outserv. A etapa pode ser retomada pelo menu de trabalho.

## Configuracao local opcional

O bootstrap funciona mesmo sem preencher ou copiar `config.example.psd1`. Nesse caso, usa os valores publicos do perfil escolhido e pergunta durante a execucao o que estiver vazio, como o nome do usuario Linux.

Para personalizar uma maquina sem publicar os valores:

```powershell
Copy-Item .\config.example.psd1 .\config.local.psd1
notepad .\config.local.psd1
```

Edite apenas o bloco `Personal` ou `Work` desejado. `config.local.psd1` e ignorado pelo Git. Mesmo assim, nao coloque senhas, tokens ou chaves privadas nele. Senhas Linux sao solicitadas diretamente pelo `passwd`, e a chave publica de assinatura e solicitada durante a execucao.

Uma configuracao local existente substitui a lista de aplicativos padrao: atualize-a manualmente para incluir Edge, DBeaver e Postman. As novas etapas independentes continuam disponiveis ao retomar o bootstrap.

O repositorio de dotfiles usa SSH por padrao (`git@github.com:...`). Para um repositorio privado, desbloqueie o Bitwarden e garanta que a chave disponivel tenha permissao de leitura. Se a empresa proibir acesso ao repositorio pessoal, use no perfil de trabalho um repositorio separado e sanitizado.

## Retomar, trocar perfil ou executar uma fase

O progresso fica separado:

- `.bootstrap-state.personal.json`
- `.bootstrap-state.work.json`

Esses arquivos, o perfil salvo e a configuracao local sao ignorados pelo Git.

Para retomar, abra `OpenTerminalHere.cmd` novamente. Para zerar apenas o checklist do perfil selecionado, sem desinstalar programas:

```powershell
.\bootstrap.ps1 -Profile Work -ResetState
```

Para executar somente uma fase:

```powershell
.\bootstrap.ps1 -Profile Work -Stage Preflight
.\bootstrap.ps1 -Profile Work -Stage Apps
.\bootstrap.ps1 -Profile Work -Stage WSL
.\bootstrap.ps1 -Profile Work -Stage Final
```

Se `-Profile` for omitido, a tela interativa usa o perfil salvo ou permite escolher outro.

## Migracao da estrutura antiga

Quem atualizou uma versao que ainda possuia `personal/` e `work/` nao precisa recomecar:

- Depois da escolha do perfil, o script procura automaticamente o antigo `.bootstrap-state.json` correspondente.
- As identificacoes antigas de etapas equivalentes sao convertidas para as novas.
- Um antigo `personal/config.local.psd1` ou `work/config.local.psd1` continua sendo aceito quando ainda estiver no disco.
- Os arquivos locais antigos nao sao apagados automaticamente.

Para novas personalizacoes, prefira o `config.local.psd1` unico na raiz.

## WSL, dotfiles e SSH Agent

Os dois perfis usam a imagem oficial `archlinux`, configuram `en_US.UTF-8` e `pt_BR.UTF-8`, criam o usuario, instalam yay e aplicam os pacotes Stow `zsh`, `p10k`, `git` e `ssh`. O ambiente tambem instala `postgresql-libs` nos perfis pessoal e de trabalho.

Uma etapa independente instala `github-cli` com `yay` e, se necessario, executa `gh auth login` interativamente para `github.com`. Uma autenticacao existente e mantida; a etapa tambem aparece ao retomar um bootstrap anterior. Para adicionar outra conta, execute `gh auth login` novamente no WSL.

### Codex CLI, Claude Code CLI e skills (Pessoal e Trabalho)

Ao final da fase `WSL`, ambos os perfis instalam o [skills-bundle](https://github.com/guilhermehpmoraes/skills-bundle) no Windows nativo e no WSL2. A etapa instala os CLIs oficiais do Codex e do Claude Code no Windows e usa `yay` para instalar `openai-codex` e `claude-code` no Arch. Tambem prepara Python, Git e curl no Arch, instala o Git for Windows se necessario e instala a extensao WSL do VS Code no Windows para conectar o editor a distribuicao. As extensoes oficiais Codex (`openai.chatgpt`) e Claude Code (`anthropic.claude-code`) sao instaladas no VS Code do Windows e no host remoto do WSL para conectar os CLIs ao contexto do editor.

O bootstrap baixa e instala automaticamente a versao atual do bundle com o perfil de Claude Code habilitado. Na primeira execucao, conclua uma vez a configuracao inicial do runtime no Codex App do Windows; o bootstrap detecta se ele esta pronto antes de continuar. A instalacao executa nos dois ambientes do Codex e no perfil Claude do WSL, verifica skills e o plugin Superpowers, ativa as memorias nativas e aplica as regras de Git Flow no WSL. Tambem ativa explicitamente a auto memory nativa do Claude Code no Windows. Se algum CLI ainda precisar de autenticacao ou o instalador encontrar outro pre-requisito, a etapa fica pendente para retomar depois de corrigir a causa.

Os perfis do Codex no Windows e no WSL ficam separados, assim como suas memorias nativas. O bundle instala o perfil Claude no WSL, e o bootstrap ativa a auto memory nativa do Claude Code tanto no Windows quanto no WSL; cada ambiente mantem seus dados locais separados. A memoria do ChatGPT continua sendo gerida pelo proprio ChatGPT. No terminal integrado do VS Code, rode `codex` ou `claude`; a extensao Claude conecta a CLI automaticamente e o Codex aceita `/ide` para incluir a selecao e outros dados do editor no proximo prompt. Em terminal local do Windows, use os mesmos comandos para as instalacoes nativas.

### Configuracao do Arch e do SSH Agent

Docker e Compose sao instalados pelos pacotes oficiais do Arch; `docker.service` e habilitado no systemd e inicia quando a distribuicao WSL inicia. O usuario entra no grupo `docker`, que concede acesso equivalente a root; sessoes Linux ja abertas precisam ser reiniciadas para receber o grupo. O Compose atual e executado com `docker compose`. A etapa testa o daemon e o Compose com uma nova chamada WSL.

Antes de converter a distribuicao, o bootstrap consulta `wsl --list --verbose`. Se ela ja estiver na versao 2, a conversao e ignorada, evitando o falso erro `WSL_E_VM_MODE_INVALID_STATE`.

O script Bash e executado diretamente pelo caminho montado no WSL. Isso evita que o pipeline do PowerShell acrescente `CRLF` e cause `$'\r': command not found`.

Depois da instalacao, o bootstrap abre uma janela da distro sem usuario nem comando Linux e aguarda confirmacao. Nessa janela, o usuario acompanha o OOBE oficial do Arch, espera o prompt aparecer e entao sai do shell. Esse primeiro boot cria o keyring do `pacman`. Antes de atualizar os pacotes, a fase Linux tambem inicializa e popula o keyring de forma idempotente; isso recupera instalacoes que ja tenham parado com `Public keyring not found` ou `keyring is not writable`.

Quando um aplicativo ja esta instalado e nao possui atualizacao, o WinGet pode retornar `0x8A15002B` (`No applicable update found`). O bootstrap reconhece esse retorno como sucesso.

O `yay` sempre roda como usuario comum. A configuracao padrao libera sem senha somente `/usr/bin/pacman`, nunca `NOPASSWD: ALL`. Isso pode ser desativado no perfil desejado:

```powershell
PasswordlessPacman = $false
```

O bridge entre o Bitwarden no Windows e o WSL usa `albertony.npiperelay`, `socat` e um servico de usuario do systemd. Se `npiperelay` ja estiver instalado no escopo do usuario, o bootstrap reutiliza o executavel existente em vez de pedir ao WinGet elevado que tente atualiza-lo. O socket Linux fica em `~/.ssh/agent.sock`.

O servico e iniciado depois que o primeiro shell WSL importa `WSL_INTEROP`, necessario para executar o `npiperelay.exe`. O bootstrap testa primeiro `ssh-add -l` no Windows e depois tenta a bridge no WSL por ate dez segundos. A janela de autorizacao depende da opcao **Ask for authorization when using SSH agent** do Bitwarden.

O bootstrap tambem habilita explicitamente a interoperabilidade em `/etc/wsl.conf` e instala uma entrada persistente de `binfmt_misc` para `WSLInterop`. Isso recupera versoes do WSL com systemd nas quais executaveis Windows falham dentro do Linux com `Exec format error`.

## Dracula, MesloLGS NF e Powerlevel10k

Nos dois perfis, o bootstrap baixa e verifica as quatro variantes oficiais da MesloLGS NF em `%USERPROFILE%\Downloads\MesloLGS-NF`. Depois abre a pasta e aguarda a instalacao manual.

Em seguida, orienta a configurar manualmente no perfil Arch do Windows Terminal:

- Font face: `MesloLGS NF`
- Background opacity: `80%`

O script faz backup do `settings.json` e aplica automaticamente o esquema Dracula apenas ao perfil Arch. Os downloads da fonte usam uma revisao fixa do repositorio `romkatv/powerlevel10k-media` e validacao SHA-256.

## Seguranca para repositorio publico

- Estados, selecao de perfil, configuracao local e logs sao ignorados pelo Git.
- Nao ha senhas, tokens, chaves privadas ou chaves publicas pessoais nos arquivos versionados.
- Os aplicativos automaticos usam IDs exatos do catalogo WinGet.
- Bitwarden deve ser o build desktop standalone; o build da Microsoft Store nao oferece Windows Hello.
- O driver NVIDIA permanece manual porque nao existe pacote oficial do Game Ready Driver no catalogo comunitario do WinGet.
- O Win-Debloat-Tools foi arquivado em outubro de 2025. Revise os riscos e cada ajuste antes de usa-lo.

Antes de publicar, confira:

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
- [MesloLGS NF para Powerlevel10k](https://github.com/romkatv/powerlevel10k/blob/master/font.md)
- [Aplicativo do ChatGPT para desktop](https://learn.chatgpt.com/pt-BR/docs/app)
- [Google Remote Desktop](https://remotedesktop.google.com/access)
- [NVIDIA App](https://www.nvidia.com/software/nvidia-app/)
- [Win-Debloat-Tools arquivado](https://github.com/LeDragoX/Win-Debloat-Tools)
