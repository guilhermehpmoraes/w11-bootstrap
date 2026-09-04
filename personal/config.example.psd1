# Configuracao publica de exemplo do perfil pessoal.
@{
    # Copie este arquivo para config.local.psd1. Nao coloque senhas, tokens ou chaves privadas aqui.
    Wsl = @{
        Distribution = 'archlinux'
        # Vazio = o script pergunta durante a execucao e guarda apenas no estado local ignorado pelo Git.
        Username = ''
        Locale = 'en_US.UTF-8'
        ExtraLocale = 'pt_BR.UTF-8'
        DotfilesRepository = 'https://github.com/guilhermehpmoraes/dotfiles.git'
        StowPackages = @('zsh', 'p10k', 'git', 'ssh')
        EnvironmentPackages = @(
            'zsh'
            'zsh-theme-powerlevel10k-git'
            'zsh-autosuggestions'
            'zsh-syntax-highlighting'
            'ttf-meslo-nerd-font-powerlevel10k'
            'powerline-fonts'
            'awesomterminal-fonts'
            'asdf-vm'
            'neofetch'
            'gitflow-cjs'
        )
        # Mais restrito que NOPASSWD: ALL. O yay nao deve ser executado com sudo;
        # ele chama pacman quando precisa elevar privilegios.
        PasswordlessPacman = $true
        ConfigureBitwardenSshBridge = $true
        PromptForRootPassword = $true
    }

    Apps = @(
        @{ Name = 'Bitwarden';        Id = 'Bitwarden.Bitwarden';        Login = $true  }
        @{ Name = 'Firefox';          Id = 'Mozilla.Firefox';            Login = $true  }
        @{ Name = 'Google Drive';     Id = 'Google.GoogleDrive';         Login = $true  }
        @{ Name = 'Discord';          Id = 'Discord.Discord';            Login = $true  }
        @{ Name = 'Notion';           Id = 'Notion.Notion';              Login = $true  }
        @{ Name = 'Steam';            Id = 'Valve.Steam';                Login = $true  }
        @{ Name = 'Playnite';         Id = 'Playnite.Playnite';          Login = $false }
        @{ Name = 'VS Code';          Id = 'Microsoft.VisualStudioCode'; Login = $false }
        @{ Name = 'Windows Terminal'; Id = 'Microsoft.WindowsTerminal';  Login = $false }
        @{ Name = 'MSI Afterburner';  Id = 'Guru3D.Afterburner';         Login = $false }
    )

    Playnite = @{
        # Vazio = perguntar o arquivo .zip (ou a pasta que o contem) depois do login no Google Drive.
        BackupPath = ''
    }
}
