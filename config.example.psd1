# Configuracao publica dos perfis pessoal e de trabalho.
@{
    # Copie para config.local.psd1 se quiser alterar valores. Nao coloque segredos aqui.
    Profiles = @{
        Personal = @{
            Features = @{
                WorkPolicy = $false
                WorkGitIdentity = $false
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
                    'ripgrep'
                    'neofetch'
                    'gitflow-cjs'
                    'postgresql-libs'
                )
                PasswordlessPacman = $true
                ConfigureBitwardenSshBridge = $true
                PromptForRootPassword = $true
            }
            Apps = @(
                @{ Name = 'WinRAR';                Id = 'RARLab.WinRAR';              Login = $false }
                @{ Name = 'Bitwarden';        Id = 'Bitwarden.Bitwarden';        Login = $true  }
                @{ Name = 'Microsoft Edge';   Id = 'Microsoft.Edge';             Login = $true  }
                @{ Name = 'DBeaver';          Id = 'DBeaver.DBeaver.Community'; Login = $false }
                @{ Name = 'Postman';          Id = 'Postman.Postman';            Login = $false }
                @{ Name = 'WhatsApp';              Id = '9NKSQGP7F2NH';                Source = 'msstore'; Login = $true  }
                @{ Name = 'Google Remote Desktop';                                  Login = $false }
                @{ Name = 'ChatGPT';               Id = '9PLM9XGG6VKS';                Source = 'msstore'; Login = $true  }
                @{ Name = 'Google Drive';     Id = 'Google.GoogleDrive';         Login = $true  }
                @{ Name = 'Discord';          Id = 'Discord.Discord';            Login = $true  }
                @{ Name = 'Notion';           Id = 'Notion.Notion';              Login = $true  }
                @{ Name = 'Steam';            Id = 'Valve.Steam';                Login = $true  }
                @{ Name = 'Nuvio';            Id = 'NuvioMedia.NuvioDesktop';  Login = $true  }
                @{ Name = 'Playnite';         Id = 'Playnite.Playnite';          Login = $false }
                @{ Name = 'VS Code';          Id = 'Microsoft.VisualStudioCode'; Login = $false }
                @{ Name = 'Windows Terminal'; Id = 'Microsoft.WindowsTerminal';  Login = $false }
                @{ Name = 'MSI Afterburner';  Id = 'Guru3D.Afterburner';          Login = $false }
            )
        }

        Work = @{
            Features = @{
                WorkPolicy = $true
                WorkGitIdentity = $true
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
                    'ripgrep'
                    'neofetch'
                    'gitflow-cjs'
                    'postgresql-libs'
                )
                PasswordlessPacman = $true
                ConfigureBitwardenSshBridge = $true
                PromptForRootPassword = $true
            }
            Apps = @(
                @{ Name = 'WinRAR';                Id = 'RARLab.WinRAR';              Login = $false }
                @{ Name = 'Bitwarden';        Id = 'Bitwarden.Bitwarden';        Login = $true  }
                @{ Name = 'Microsoft Edge';   Id = 'Microsoft.Edge';             Login = $true  }
                @{ Name = 'DBeaver';          Id = 'DBeaver.DBeaver.Community'; Login = $false }
                @{ Name = 'Postman';          Id = 'Postman.Postman';            Login = $false }
                @{ Name = 'WhatsApp';              Id = '9NKSQGP7F2NH';                Source = 'msstore'; Login = $true  }
                @{ Name = 'Google Remote Desktop';                                  Login = $false }
                @{ Name = 'ChatGPT';               Id = '9PLM9XGG6VKS';                Source = 'msstore'; Login = $true  }
                @{ Name = 'Google Drive';     Id = 'Google.GoogleDrive';         Login = $true  }
                @{ Name = 'Notion';           Id = 'Notion.Notion';              Login = $true  }
                @{ Name = 'VS Code';          Id = 'Microsoft.VisualStudioCode'; Login = $false }
                @{ Name = 'Windows Terminal'; Id = 'Microsoft.WindowsTerminal';  Login = $false }
            )
        }
    }
}
