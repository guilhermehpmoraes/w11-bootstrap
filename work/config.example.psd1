# Configuracao publica de exemplo do perfil de trabalho.
@{
    # Copie para config.local.psd1. Nao coloque senhas, tokens ou chaves privadas aqui.
    Wsl = @{
        Distribution = 'archlinux'
        Username = ''
        Locale = 'en_US.UTF-8'
        ExtraLocale = 'pt_BR.UTF-8'
        DotfilesRepository = 'git@github.com:guilhermehpmoraes/dotfiles.git'
        # O bootstrap perguntara se o pacote git deve permanecer ligado ou virar uma excecao local de trabalho.
        StowPackages = @('zsh', 'p10k', 'git', 'ssh')
        EnvironmentPackages = @(
            'zsh-theme-powerlevel10k-git'
            'zsh-autosuggestions'
            'zsh-syntax-highlighting'
            'ttf-meslo-nerd-font-powerlevel10k'
            'asdf-vm'
            'neofetch'
            'gitflow-cjs'
        )
        # O yay continua rodando como usuario comum; apenas pacman recebe esta excecao.
        PasswordlessPacman = $true
        ConfigureBitwardenSshBridge = $true
        PromptForRootPassword = $true
    }

    Apps = @(
        @{ Name = 'Bitwarden';        Id = 'Bitwarden.Bitwarden';        Login = $true  }
        @{ Name = 'Firefox';          Id = 'Mozilla.Firefox';            Login = $true  }
        @{ Name = 'Notion';           Id = 'Notion.Notion';              Login = $true  }
        @{ Name = 'VS Code';          Id = 'Microsoft.VisualStudioCode'; Login = $true  }
        @{ Name = 'Windows Terminal'; Id = 'Microsoft.WindowsTerminal';  Login = $false }
    )
}
