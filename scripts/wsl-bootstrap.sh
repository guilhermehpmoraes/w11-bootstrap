#!/usr/bin/env bash
# Bootstrap WSL compartilhado pelos perfis pessoal e de trabalho.
set -Eeuo pipefail

log()  { printf '\n==> %s\n' "$*"; }
warn() { printf '\nAVISO: %s\n' "$*" >&2; }
die()  { printf '\nERRO: %s\n' "$*" >&2; exit 1; }

valid_user() {
  [[ "$1" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || die "Nome de usuario Linux invalido: $1"
}

valid_locale() {
  [[ "$1" =~ ^[A-Za-z_]+\.UTF-8$ ]] || die "Locale invalido: $1"
}

ensure_ini_value() {
  local file="$1" section="$2" key="$3" value="$4" tmp
  tmp="$(mktemp)"
  awk -v wanted_section="$section" -v wanted_key="$key" -v wanted_value="$value" '
    BEGIN { in_section=0; section_seen=0; key_written=0 }
    /^\[/ {
      if (in_section && !key_written) {
        print wanted_key "=" wanted_value
        key_written=1
      }
      in_section = ($0 == "[" wanted_section "]")
      if (in_section) section_seen=1
    }
    {
      if (in_section && $0 ~ "^[[:space:]]*" wanted_key "[[:space:]]*=") {
        if (!key_written) print wanted_key "=" wanted_value
        key_written=1
        next
      }
      print
    }
    END {
      if (!section_seen) {
        print ""
        print "[" wanted_section "]"
        print wanted_key "=" wanted_value
      } else if (in_section && !key_written) {
        print wanted_key "=" wanted_value
      }
    }
  ' "$file" > "$tmp"
  install -m 0644 "$tmp" "$file"
  rm -f -- "$tmp"
}

ensure_pacman_keyring() {
  log "Inicializando o keyring do pacman"
  pacman-key --init
  pacman-key --populate archlinux
}

ensure_wsl_interop() {
  local registration=':WSLInterop:M::MZ::/init:PF'

  # Algumas versoes do WSL com systemd deixam de registrar o interpretador
  # de executaveis Windows. Sem ele, qualquer .exe falha com ENOEXEC e o
  # npiperelay nao consegue alcancar o named pipe do Bitwarden.
  install -d -m 0755 /etc/binfmt.d
  printf '%s\n' "$registration" > /etc/binfmt.d/WSLInterop.conf
  [[ -e /proc/sys/fs/binfmt_misc/register ]] || die "binfmt_misc nao esta disponivel no WSL."
  if [[ ! -e /proc/sys/fs/binfmt_misc/WSLInterop ]]; then
    printf '%s\n' "$registration" > /proc/sys/fs/binfmt_misc/register
  elif ! grep -qx 'enabled' /proc/sys/fs/binfmt_misc/WSLInterop; then
    printf '1\n' > /proc/sys/fs/binfmt_misc/WSLInterop
  fi
}

root_phase() {
  local username="$1" locale_main="$2" locale_extra="$3" passwordless_pacman="$4"
  valid_user "$username"
  valid_locale "$locale_main"
  valid_locale "$locale_extra"
  [[ "$(id -u)" -eq 0 ]] || die "A fase root precisa ser executada como root."

  # A imagem oficial do Arch para WSL pode vir sem o keyring local criado.
  # O pacman nao consegue validar nem mesmo a atualizacao do
  # archlinux-keyring enquanto /etc/pacman.d/gnupg nao for inicializado.
  # Ambos os comandos sao seguros em novas tentativas da etapa.
  ensure_pacman_keyring

  log "Atualizando o Arch e instalando pacotes essenciais"
  pacman -Syu --noconfirm
  pacman -S --needed --noconfirm sudo git base-devel stow nano openssh socat zsh curl ca-certificates

  log "Configurando locales"
  sed -i -E "s|^#[[:space:]]*(${locale_main//./\.}[[:space:]]+UTF-8)|\1|" /etc/locale.gen
  sed -i -E "s|^#[[:space:]]*(${locale_extra//./\.}[[:space:]]+UTF-8)|\1|" /etc/locale.gen
  locale-gen
  printf 'LANG=%s\n' "$locale_main" > /etc/locale.conf

  log "Configurando usuario $username"
  if ! id -u "$username" >/dev/null 2>&1; then
    useradd -m -G wheel -s /bin/bash "$username"
  else
    usermod -aG wheel "$username"
  fi

  printf '%%wheel ALL=(ALL:ALL) ALL\n' > /etc/sudoers.d/10-wheel
  chmod 0440 /etc/sudoers.d/10-wheel
  if [[ "$passwordless_pacman" == "true" ]]; then
    printf '%s ALL=(ALL:ALL) NOPASSWD: /usr/bin/pacman\n' "$username" > /etc/sudoers.d/20-package-manager
    chmod 0440 /etc/sudoers.d/20-package-manager
  else
    rm -f -- /etc/sudoers.d/20-package-manager
  fi
  visudo -cf /etc/sudoers >/dev/null

  touch /etc/wsl.conf
  ensure_ini_value /etc/wsl.conf boot systemd true
  ensure_ini_value /etc/wsl.conf interop enabled true
  ensure_ini_value /etc/wsl.conf user default "$username"
}

docker_phase() {
  local username="$1"
  valid_user "$username"
  [[ "$(id -u)" -eq 0 ]] || die "A fase Docker precisa ser executada como root."
  pacman -S --needed --noconfirm docker docker-compose ripgrep
  usermod -aG docker "$username"
  systemctl enable --now docker.service
  systemctl is-active --quiet docker.service || die "O servico Docker nao iniciou."
}

safe_remove_temp() {
  local candidate="${1:-}"
  if [[ -n "$candidate" && "$candidate" == /tmp/tmp.* && -d "$candidate" ]]; then
    rm -rf -- "$candidate"
  fi
}

user_phase() {
  local dotfiles_url="$1" stow_csv="$2" packages_csv="$3"
  local yay_tmp="" package
  local -a stow_packages=() environment_packages=() failed_packages=()
  IFS=',' read -r -a stow_packages <<< "$stow_csv"
  IFS=',' read -r -a environment_packages <<< "$packages_csv"
  [[ "$(id -u)" -ne 0 ]] || die "A fase de usuario nao deve ser executada como root."
  export SSH_AUTH_SOCK="$HOME/.ssh/agent.sock"

  log "Instalando yay a partir do codigo-fonte"
  if ! command -v yay >/dev/null 2>&1; then
    yay_tmp="$(mktemp -d)"
    trap 'safe_remove_temp "$yay_tmp"' EXIT
    git clone --depth 1 https://aur.archlinux.org/yay.git "$yay_tmp/yay"
    (
      cd "$yay_tmp/yay"
      makepkg -si --needed --noconfirm
    )
    safe_remove_temp "$yay_tmp"
    yay_tmp=""
    trap - EXIT
  fi

  log "Instalando pacotes do ambiente"
  for package in "${environment_packages[@]}"; do
    [[ "$package" =~ ^[A-Za-z0-9@._+-]+$ ]] || die "Nome de pacote invalido: $package"
    if ! yay -S --needed --noconfirm "$package"; then
      failed_packages+=("$package")
    fi
  done
  if ((${#failed_packages[@]})); then
    warn "Pacotes opcionais que falharam: ${failed_packages[*]}. O restante continuara."
  fi

  log "Aplicando dotfiles"
  if [[ ! "$dotfiles_url" =~ ^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(\.git)?$ ]] && \
     [[ ! "$dotfiles_url" =~ ^git@github\.com:[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(\.git)?$ ]]; then
    die "Use uma URL HTTPS ou SSH valida do GitHub para os dotfiles."
  fi

  if [[ -d "$HOME/dotfiles" && ! -d "$HOME/dotfiles/.git" ]] && \
     [[ -z "$(ls -A "$HOME/dotfiles")" ]]; then
    rmdir -- "$HOME/dotfiles"
  fi

  if [[ -d "$HOME/dotfiles/.git" ]]; then
    git -C "$HOME/dotfiles" remote set-url origin "$dotfiles_url"
    if ! GIT_TERMINAL_PROMPT=0 git -C "$HOME/dotfiles" pull --ff-only; then
      warn "Nao foi possivel atualizar os dotfiles sem merge. Mantendo o checkout atual."
    fi
  elif [[ -e "$HOME/dotfiles" ]]; then
    die "$HOME/dotfiles ja existe, mas nao e um repositorio Git."
  else
    if ! GIT_TERMINAL_PROMPT=0 git clone "$dotfiles_url" "$HOME/dotfiles"; then
      die "Falha ao clonar os dotfiles. Para repositorio privado, use a URL SSH e confirme que o SSH Agent tem uma chave com acesso."
    fi
  fi

  local backup_dir="$HOME/.bootstrap-backup/$(date +%Y%m%d-%H%M%S)"
  local relative target
  for relative in .zshrc .p10k.zsh .gitconfig .ssh/config; do
    target="$HOME/$relative"
    if [[ -e "$target" && ! -L "$target" ]]; then
      mkdir -p "$backup_dir/$(dirname "$relative")"
      mv -- "$target" "$backup_dir/$relative"
    fi
  done

  cd "$HOME/dotfiles"
  for package in "${stow_packages[@]}"; do
    [[ "$package" =~ ^[A-Za-z0-9._+-]+$ ]] || die "Pacote Stow invalido: $package"
    [[ -d "$package" ]] || die "O pacote Stow '$package' nao existe em $HOME/dotfiles."
    stow --restow "$package"
  done
  mkdir -p "$HOME/.ssh"
  chmod 0700 "$HOME/.ssh"
  [[ ! -e "$HOME/.ssh/config" ]] || chmod 0600 "$HOME/.ssh/config"
}

backup_gitconfig() {
  local backup_dir="$HOME/.bootstrap-backup/$(date +%Y%m%d-%H%M%S)-git-identity-$$"
  mkdir -p "$backup_dir"
  if [[ -L "$HOME/.gitconfig" ]]; then
    if [[ -e "$HOME/.gitconfig" ]]; then
      cp --dereference -- "$HOME/.gitconfig" "$backup_dir/.gitconfig"
    else
      readlink "$HOME/.gitconfig" > "$backup_dir/.gitconfig.symlink-target"
    fi
    rm -- "$HOME/.gitconfig"
  else
    mv -- "$HOME/.gitconfig" "$backup_dir/.gitconfig"
  fi
  log "Backup do .gitconfig anterior salvo em $backup_dir"
}

git_identity_phase() {
  local mode="$1" git_name="${2:-}" git_email="${3:-}"
  local dotfile_gitconfig="$HOME/dotfiles/git/.gitconfig"
  [[ "$(id -u)" -ne 0 ]] || die "A identidade Git deve ser configurada como usuario comum."
  [[ -f "$dotfile_gitconfig" ]] || die "O .gitconfig dos dotfiles nao existe em $dotfile_gitconfig."

  case "$mode" in
    dotfiles)
      if [[ -L "$HOME/.gitconfig" ]] && \
         [[ "$(readlink -f "$HOME/.gitconfig")" == "$(readlink -f "$dotfile_gitconfig")" ]]; then
        log "O .gitconfig ja aponta para os dotfiles pessoais"
      else
        if [[ -e "$HOME/.gitconfig" || -L "$HOME/.gitconfig" ]]; then
          backup_gitconfig
        fi
        (
          cd "$HOME/dotfiles"
          stow --restow git
        )
      fi
      ;;
    work)
      [[ -n "$git_name" && "$git_name" != *$'\n'* && "$git_name" != *$'\r'* ]] || die "Nome Git de trabalho invalido."
      [[ "$git_email" =~ ^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$ ]] || die "E-mail Git de trabalho invalido."

      local managed="false"
      if [[ -f "$HOME/.gitconfig" && ! -L "$HOME/.gitconfig" ]] && \
         [[ "$(git config --file "$HOME/.gitconfig" --get bootstrap.workIdentity 2>/dev/null || true)" == "true" ]]; then
        managed="true"
      fi
      if [[ "$managed" != "true" && ( -e "$HOME/.gitconfig" || -L "$HOME/.gitconfig" ) ]]; then
        backup_gitconfig
      fi

      touch "$HOME/.gitconfig"
      chmod 0600 "$HOME/.gitconfig"
      git config --file "$HOME/.gitconfig" --replace-all include.path "$dotfile_gitconfig"
      git config --file "$HOME/.gitconfig" --replace-all bootstrap.workIdentity true
      git config --file "$HOME/.gitconfig" --replace-all user.name "$git_name"
      git config --file "$HOME/.gitconfig" --replace-all user.email "$git_email"
      if [[ "$managed" != "true" ]]; then
        # Nao herdar acidentalmente a chave pessoal antes da etapa de assinatura corporativa.
        git config --file "$HOME/.gitconfig" --replace-all user.signingkey ''
        git config --file "$HOME/.gitconfig" --replace-all commit.gpgsign false
      fi
      log "Identidade Git de trabalho aplicada apenas em $HOME/.gitconfig"
      ;;
    *)
      die "Modo de identidade Git invalido: $mode"
      ;;
  esac
}

git_work_signing_phase() {
  local public_key="$1"
  [[ "$(id -u)" -ne 0 ]] || die "A assinatura Git deve ser configurada como usuario comum."
  [[ "$public_key" =~ ^(ssh-ed25519|ssh-rsa|ecdsa-sha2-[^[:space:]]+)[[:space:]]+[A-Za-z0-9+/=]+([[:space:]].*)?$ ]] || \
    die "Chave publica de assinatura invalida."
  [[ -f "$HOME/.gitconfig" && ! -L "$HOME/.gitconfig" ]] || die "O .gitconfig local de trabalho nao foi encontrado."
  [[ "$(git config --file "$HOME/.gitconfig" --get bootstrap.workIdentity 2>/dev/null || true)" == "true" ]] || \
    die "O .gitconfig atual nao e a excecao local gerenciada pelo bootstrap."

  git config --file "$HOME/.gitconfig" --replace-all gpg.format ssh
  git config --file "$HOME/.gitconfig" --replace-all user.signingkey "$public_key"
  git config --file "$HOME/.gitconfig" --replace-all commit.gpgsign true
}

git_directory_identity_phase() {
  local module_id="$1" directory="$2" git_name="$3" git_email="$4" auth_key="$5" signing_key="$6"
  [[ "$(id -u)" -ne 0 ]] || die "Execute esta etapa como usuario comum."
  [[ "$module_id" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || die "Identificador de modulo invalido."
  [[ "$directory" =~ ^[A-Za-z0-9._/-]+$ && "$directory" != /* && "$directory" != *..* ]] || die "Diretorio invalido."
  [[ -n "$git_name" && "$git_name" != *$'\n'* && "$git_name" != *$'\r'* ]] || die "Nome Git invalido."
  [[ "$git_email" =~ ^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$ ]] || die "E-mail Git invalido."
  [[ "$auth_key" =~ ^[A-Za-z0-9._/-]+$ && "$auth_key" != /* && "$auth_key" != *..* ]] || die "Caminho da chave invalido."
  [[ -f "$HOME/$auth_key" ]] || die "Chave publica SSH nao encontrada: $HOME/$auth_key"
  [[ "$signing_key" =~ ^(ssh-ed25519|ssh-rsa|ecdsa-sha2-[^[:space:]]+)[[:space:]]+[A-Za-z0-9+/=]+([[:space:]].*)?$ ]] || die "Chave publica de assinatura invalida."
  local target="$HOME/.gitconfig-$module_id" gitconfig="$HOME/.gitconfig" dotfile="$HOME/dotfiles/git/.gitconfig"
  if [[ -L "$gitconfig" ]]; then
    [[ "$(readlink -f "$gitconfig")" == "$(readlink -f "$dotfile")" && -f "$dotfile" ]] || die "O .gitconfig aponta para um destino inesperado."
    backup_gitconfig
    touch "$gitconfig"
    chmod 0600 "$gitconfig"
    git config --file "$gitconfig" --add include.path "$dotfile"
  fi
  touch "$gitconfig" "$target"
  chmod 0600 "$gitconfig" "$target"
  git config --file "$target" --replace-all user.name "$git_name"
  git config --file "$target" --replace-all user.email "$git_email"
  git config --file "$target" --replace-all user.signingkey "$signing_key"
  git config --file "$target" --replace-all gpg.format ssh
  git config --file "$target" --replace-all commit.gpgsign true
  git config --file "$target" --replace-all core.sshCommand "ssh -o IdentitiesOnly=yes -i $HOME/$auth_key"
  git config --file "$gitconfig" --replace-all "includeIf.gitdir:$HOME/$directory/.path" "$target"
  if [[ "$module_id" == 'chef-ai' ]]; then
    git config --file "$gitconfig" --replace-all "includeIf.gitdir:$HOME/development/chef-ai/.path" "$target"
  fi
  log "Identidade Git configurada para $HOME/$directory/"
}

chefai_repositories_phase() {
  [[ "$(id -u)" -ne 0 ]] || die "Execute esta etapa como usuario comum."
  local organization='Chefai-Solucoes' directory="$HOME/development/chefai" legacy="$HOME/development/chef-ai"
  local identity="$HOME/.gitconfig-chef-ai" gitconfig="$HOME/.gitconfig" ssh_command repositories repository name path origin expected staging
  [[ -f "$identity" && -f "$gitconfig" && ! -L "$gitconfig" ]] || die "Conclua a etapa de identidade Git do ChefAI primeiro."
  ssh_command=$(git config --file "$identity" --get core.sshCommand) || die "Configure a chave SSH do ChefAI primeiro."
  [[ -n "$ssh_command" ]] || die "A chave SSH do ChefAI nao foi configurada."
  export SSH_AUTH_SOCK="${SSH_AUTH_SOCK:-$HOME/.ssh/agent.sock}"

  if [[ "$(gh api --hostname github.com "user/memberships/orgs/$organization" --jq .state 2>/dev/null)" != 'active' ]]; then
    log "Selecione a conta GitHub do ChefAI"
    gh auth switch --hostname github.com || gh auth login --hostname github.com
    [[ "$(gh api --hostname github.com "user/memberships/orgs/$organization" --jq .state)" == 'active' ]] || die "A conta GitHub ativa precisa ter acesso a organizacao $organization."
  fi

  repositories=$(gh api --hostname github.com --paginate "orgs/$organization/repos?type=all&per_page=100" --jq '.[].ssh_url') || \
    die "Nao consegui listar todos os repositorios do ChefAI."
  [[ -n "$repositories" ]] || die "Nenhum repositorio retornado. Confira o acesso da conta GitHub do ChefAI."

  mkdir -p "$HOME/development"
  if [[ -d "$legacy" && ! -e "$directory" && ! -L "$directory" ]]; then
    ln -s chef-ai "$directory"
  fi
  mkdir -p "$directory"
  git config --file "$gitconfig" --replace-all "includeIf.gitdir:$directory/.path" "$identity"
  git config --file "$gitconfig" --replace-all "includeIf.gitdir:$legacy/.path" "$identity"

  while IFS= read -r repository; do
    [[ "$repository" =~ ^git@github\.com:Chefai-Solucoes/[A-Za-z0-9._-]+\.git$ ]] || die "URL de repositorio inesperada: $repository"
    name=${repository##*/}
    name=${name%.git}
    [[ "$name" != '.' && "$name" != '..' ]] || die "Nome de repositorio invalido."
    path="$directory/$name"
    if [[ -e "$path" || -L "$path" ]]; then
      [[ -e "$path/.git" ]] || die "O caminho $path existe e nao e um repositorio Git."
      origin=$(git -C "$path" remote get-url origin) || die "O repositorio $path nao possui remote origin."
      expected=${repository#git@github.com:}
      expected=${expected%.git}
      case "${origin,,}" in
        "git@github.com:${expected,,}"|"git@github.com:${expected,,}.git"|"https://github.com/${expected,,}"|"https://github.com/${expected,,}.git"|"ssh://git@github.com/${expected,,}"|"ssh://git@github.com/${expected,,}.git") log "Ja clonado: $name" ;;
        *) die "O repositorio $path possui uma origem diferente da esperada." ;;
      esac
      continue
    fi
    staging=$(mktemp -d -- "$directory/.${name}.clone.XXXXXX")
    if ! git -c "core.sshCommand=$ssh_command" clone -- "$repository" "$staging"; then
      rm -rf -- "$staging"
      die "Falha ao clonar $name; tente novamente apos verificar o SSH do ChefAI."
    fi
    if ! mv -T -n -- "$staging" "$path" || [[ -e "$staging" ]]; then
      rm -rf -- "$staging"
      die "Nao consegui concluir a clonagem de $name; o destino foi alterado durante a etapa."
    fi
  done <<< "$repositories"
  log "Repositorios do ChefAI disponiveis em $directory/"
}

coding_agents_phase() {
  [[ "$(id -u)" -ne 0 ]] || die "Instale os CLIs como usuario comum no WSL."
  export PATH="$HOME/.local/bin:$PATH"

  if ! command -v codex >/dev/null 2>&1; then
    log "Instalando Codex CLI no WSL pelo instalador oficial"
    curl -fsSL https://chatgpt.com/codex/install.sh | sh
  else
    log "Codex CLI ja esta instalado no WSL"
  fi

  if ! command -v claude >/dev/null 2>&1; then
    log "Instalando Claude Code CLI no WSL pelo instalador oficial"
    curl -fsSL https://claude.ai/install.sh | bash
  else
    log "Claude Code CLI ja esta instalado no WSL"
  fi

  hash -r
  command -v codex >/dev/null 2>&1 || die "Codex CLI nao apareceu no PATH do WSL."
  command -v claude >/dev/null 2>&1 || die "Claude Code CLI nao apareceu no PATH do WSL."
  codex --version
  claude --version
}

bridge_phase() {
  local username="$1" npiperelay="$2" escaped_npiperelay
  valid_user "$username"
  [[ "$(id -u)" -eq 0 ]] || die "A fase bridge precisa ser executada como root."
  [[ "$npiperelay" == /mnt/*/Users/*/npiperelay.exe || "$npiperelay" == /mnt/*/ProgramData/*/npiperelay.exe ]] || \
    die "Caminho inesperado para npiperelay.exe: $npiperelay"
  [[ -x "$npiperelay" ]] || die "npiperelay.exe nao encontrado ou nao executavel em $npiperelay"

  log "Garantindo interoperabilidade com executaveis Windows"
  ensure_wsl_interop

  printf -v escaped_npiperelay '%q' "$npiperelay"
  log "Criando bridge Bitwarden SSH Agent como servico systemd"
  {
    printf '%s\n' '#!/usr/bin/env bash' 'set -Eeuo pipefail'
    printf 'NPIPERELAY=%s\n' "$escaped_npiperelay"
    printf '%s\n' 'exec "$NPIPERELAY" -ei -s //./pipe/openssh-ssh-agent'
  } > /usr/local/bin/bitwarden-ssh-relay-client
  chmod 0755 /usr/local/bin/bitwarden-ssh-relay-client

  {
    printf '%s\n' '#!/usr/bin/env bash' 'set -Eeuo pipefail'
    printf '%s\n' \
      'SOCK="${HOME}/.ssh/agent.sock"' \
      'exec /usr/bin/socat "UNIX-LISTEN:${SOCK},fork,unlink-early,mode=600,unlink-close" "EXEC:/usr/local/bin/bitwarden-ssh-relay-client,nofork"'
  } > /usr/local/bin/bitwarden-ssh-relay
  chmod 0755 /usr/local/bin/bitwarden-ssh-relay

  install -d -m 0755 /etc/systemd/user
  {
    printf '%s\n' \
      '[Unit]' \
      'Description=Bridge Bitwarden Windows SSH Agent para WSL' \
      '' \
      '[Service]' \
      'Type=simple' \
      'ExecStartPre=-/usr/bin/rm -f %h/.ssh/agent.sock' \
      'ExecStart=/usr/local/bin/bitwarden-ssh-relay' \
      'Restart=on-failure' \
      'RestartSec=2' \
      '' \
      '[Install]' \
      'WantedBy=default.target'
  } > /etc/systemd/user/bitwarden-ssh-agent.service

  install -d -m 0700 -o "$username" -g "$username" "/home/$username/.ssh"
  touch /etc/zsh/zshenv
  # Remove os marcadores usados pelas duas estruturas antigas antes de gravar o bloco unico.
  sed -i '/^# BEGIN windows-work-bootstrap Bitwarden SSH$/,/^# END windows-work-bootstrap Bitwarden SSH$/d' /etc/zsh/zshenv
  sed -i '/^# BEGIN windows-bootstrap Bitwarden SSH$/,/^# END windows-bootstrap Bitwarden SSH$/d' /etc/zsh/zshenv
  {
    printf '\n%s\n' '# BEGIN windows-bootstrap Bitwarden SSH'
    printf '%s\n' 'if [[ -n "${WSL_DISTRO_NAME:-}" ]]; then'
    printf '%s\n' '  export SSH_AUTH_SOCK="$HOME/.ssh/agent.sock"'
    printf '%s\n' '  systemctl --user import-environment WSL_INTEROP WSL_DISTRO_NAME >/dev/null 2>&1 || true'
    printf '%s\n' '  if ! systemctl --user is-active --quiet bitwarden-ssh-agent.service; then'
    printf '%s\n' '    systemctl --user start bitwarden-ssh-agent.service >/dev/null 2>&1 || true'
    printf '%s\n' '  fi'
    printf '%s\n' 'fi'
    printf '%s\n' '# END windows-bootstrap Bitwarden SSH'
  } >> /etc/zsh/zshenv

  # O servico precisa iniciar depois que WSL_INTEROP for importado pelo primeiro shell.
  systemctl --global disable bitwarden-ssh-agent.service >/dev/null 2>&1 || true
}

case "${1:-}" in
  root)
    shift
    [[ $# -eq 4 ]] || die "Uso: root USER LOCALE EXTRA_LOCALE PASSWORDLESS_PACMAN"
    root_phase "$@"
    ;;
  user)
    shift
    [[ $# -eq 3 ]] || die "Uso: user DOTFILES_URL STOW_CSV PACKAGES_CSV"
    user_phase "$@"
    ;;
  git-identity)
    shift
    [[ $# -ge 1 && $# -le 3 ]] || die "Uso: git-identity MODE [NAME EMAIL]"
    git_identity_phase "$@"
    ;;
  git-directory-identity)
    shift
    [[ $# -eq 6 ]] || die "Uso: git-directory-identity MODULO DIRETORIO NOME EMAIL CHAVE_AUTH CHAVE_ASSINATURA"
    git_directory_identity_phase "$@"
    ;;
  chefai-repositories)
    shift
    [[ $# -eq 0 ]] || die "Uso: chefai-repositories"
    chefai_repositories_phase
    ;;
  coding-agents)
    shift
    [[ $# -eq 0 ]] || die "Uso: coding-agents"
    coding_agents_phase
    ;;
  git-work-signing)
    shift
    [[ $# -eq 1 ]] || die "Uso: git-work-signing PUBLIC_KEY"
    git_work_signing_phase "$@"
    ;;
  docker)
    shift
    [[ $# -eq 1 ]] || die "Uso: docker USER"
    docker_phase "$@"
    ;;
  bridge)
    shift
    [[ $# -eq 2 ]] || die "Uso: bridge USER NPIPERELAY_WSL_PATH"
    bridge_phase "$@"
    ;;
  *)
    die "Fase desconhecida. Use root, user, git-identity, git-directory-identity, git-work-signing, chefai-repositories, coding-agents, docker ou bridge."
    ;;
esac
