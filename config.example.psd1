# Configuracao publica dos perfis pessoal e de trabalho.
@{
    # Copie para config.local.psd1 se quiser alterar valores. Nao coloque segredos aqui.
    Profiles = @{
        Personal = @{
            Features = @{
                WorkPolicy = $false
                WorkGitIdentity = $false
                PlayniteRestore = $true
                NvidiaGameReady = $true
            }
            Wsl = @{
                Distribution = 'archlinux'
                # Vazio = perguntar e guardar somente no estado local ignorado pelo Git.
                Username = ''
                Locale = 'en_US.UTF-8'
                ExtraLocale = 'pt_BR.UTF-8'
                DotfilesRepository = 'git@github.com:guilhermehpmoraes/dotfiles.git'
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
                @{ Name = 'VS Code';          Id = 'Microsoft.VisualStudioCode'; Login = $true  }
                @{ Name = 'Windows Terminal'; Id = 'Microsoft.WindowsTerminal';  Login = $false }
                @{ Name = 'MSI Afterburner';  Id = 'Guru3D.Afterburner';          Login = $false }
            )
            Playnite = @{
                # Vazio = perguntar o arquivo .zip ou a pasta depois do login no Google Drive.
                BackupPath = ''
            }
        }

        Work = @{
            Features = @{
                WorkPolicy = $true
                WorkGitIdentity = $true
                PlayniteRestore = $false
                NvidiaGameReady = $false
            }
            Wsl = @{
                Distribution = 'archlinux'
                Username = ''
                Locale = 'en_US.UTF-8'
                ExtraLocale = 'pt_BR.UTF-8'
                DotfilesRepository = 'git@github.com:guilhermehpmoraes/dotfiles.git'
                # O bootstrap perguntara se o pacote git deve virar uma excecao corporativa local.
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
    }
}
