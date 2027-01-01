# Dotfiles Repository

A comprehensive, cross-platform dotfiles management system using [Chezmoi](https://www.chezmoi.io/). This repository provides automated setup and configuration for development environments across macOS, Linux (Debian/Ubuntu, Fedora, Rocky Linux, Arch/CachyOS), with consistent tooling and shell configuration.

## Features

- **Cross-Platform Support**: macOS, Debian, Ubuntu, Fedora, Rocky Linux, Arch, and CachyOS
- **Automated Bootstrap**: One-command installation script for fresh systems
- **Idempotent Scripts**: All install scripts safely re-run — skip what is already installed
- **macOS Defaults**: System Settings and app preferences applied automatically via `defaults` (machine-agnostic, idempotent)
- **Package Management**: Automatic installation of essential development tools
- **Shell Configuration**: Enhanced ZSH setup with Zinit plugin manager
- **Modern CLI Tools**: eza, bat, fzf, ripgrep, neovim, yazi, zed, and more
- **Consistent Themes**: Tokyo Night Moon color scheme across all applications
- **SSH Management**: Integrated 1Password SSH agent support
- **Session Management**: Kitty terminal sessions saved/loaded with F1/F4

## Requirements

- **Internet connection** for downloading packages and repositories
- **curl** or **wget** (at least one must be installed)
- **sudo privileges** for system package installation
- **Git** (will be installed by bootstrap if missing)

## Quick Start

### Bootstrap a Fresh System

**1. Download `install.sh` from this repository**

```bash
wget -qO install.sh https://bit.ly/4gm2dU8
# or with curl:
curl -fsSL https://bit.ly/4gm2dU8 -o install.sh
```

**2. Make it executable, and run it**

```bash
chmod +x install.sh && ./install.sh
```

The bootstrap script will:
1. Detect your operating system
2. Install Chezmoi and dependencies
3. Prompt to update your system
4. Clone this dotfiles repository
5. Apply all configurations automatically

### Manual Installation

Install chezmoi, clone the dotfiles, and apply — all in one command. Everything
after `--` is handed to the freshly installed chezmoi binary, so this works
without chezmoi already being on `PATH`:

```bash
sh -c "$(curl -fsLS get.chezmoi.io)" -- init --apply norville
```

Unlike the bootstrap, this does not update the system or pre-install
dependencies — git must already be present (see [Requirements](#requirements)),
and the chezmoi scripts install the rest on first apply.

## Repository Structure

### Repository Layout

The repo root holds documentation, the chezmoi root pointer and helper tools:

| File | Description |
|------|-------------|
| `.chezmoiroot` | Tells chezmoi to use `home/` as the source root |
| `.shellcheckrc` | ShellCheck config for editing repo scripts (outside `home/`, so not managed by chezmoi) |
| `install.sh` | Bootstrap entry point — short URL wrapper for `bdb_bootstrap.sh` |
| `README.md` | This file |
| `ARCHITECTURE.md` | System architecture reference |
| `TODO.md` | Open tasks |
| `tools/` | Repo helper scripts, never deployed: `fastfetch-dump.sh`, `cheatsheets/` (keybinding cheatsheet generator) |

All chezmoi-managed files live under `home/`:

| File | Description |
|------|-------------|
| `home/.chezmoi.toml.tmpl` | Chezmoi config: OS/machine/packageManager detection, template variables |
| `home/.chezmoidata.toml` | Canonical package matrix — single source of truth for all package data |
| `home/.chezmoiignore` | Files excluded from deployment based on OS/platform/machine type |
| `home/.chezmoiremove` | Stale targets chezmoi deletes on apply (files left behind by source renames) |
| `home/.chezmoiexternal.toml.tmpl` | External resources (Tokyo Night themes, fonts, yazi plugins, Neovim Italian spell file) downloaded by chezmoi |

### Bootstrap Scripts (`.config/bdb/`)

| File | Description |
|------|-------------|
| `bdb_bootstrap.sh` | Main bootstrap script for fresh system setup (not deployed) |
| `bdb_helpers.sh` | Helper functions: colored output, user prompts, logging, error handling |
| `bdb_update.sh` | System/toolchain update — runs as a chezmoi `[hooks.update.post]` hook |

### Installation Scripts (`home/.chezmoiscripts/`)

These scripts run automatically during `chezmoi apply` or `chezmoi update`:

| File | Trigger | Description |
|------|---------|-------------|
| `run_onchange_after_00-install-core.sh.tmpl` | on change | Essential packages: zsh, neovim/vim, bat, eza, fzf, ripgrep, lazygit, kitty, Go, Ruby, Rust, Java, OpenTofu… |
| `run_onchange_after_01-config-env.sh.tmpl` | on change | Default shell, themes/fonts; Go GOPATH/GOBIN; Ruby gems (bundler, erb); Rust stable toolchain + rust-analyzer via rustup |
| `run_onchange_after_02-install-1password.sh.tmpl` | on change | Installs 1Password + CLI on workstations; only the CLI (`op`, service account auth) on terminals. No prompt |
| `run_onchange_after_03-install-vscode.sh.tmpl` | on change | Prompts for and installs VS Code (workstation only) |
| `run_onchange_after_04-install-ansible.sh.tmpl` | on change | Installs Ansible (auto on workstation, prompted on terminal; never on servers) |
| `run_onchange_after_05-install-docker.sh.tmpl` | on change | Prompts for and installs Docker (workstation only, Linux) |
| `run_onchange_after_06-install-sddm.sh.tmpl` | on change | Deploy SDDM config + Tokyo Night Moon theme to `/etc/` and `/usr/share/` |
| `run_onchange_after_07-install-darkman.sh.tmpl` | on change | Install + enable darkman.service (GNOME workstations only) |
| `run_onchange_after_08-install-ddcutil.sh.tmpl` | on change | Install + configure ddcutil monitor brightness (Linux workstations only) |
| `run_onchange_after_09-install-syncthing.sh.tmpl` | on change | Install + enable Syncthing 2.x (workstation auto, terminal prompted; Debian/Ubuntu via the official apt repo) |
| `run_onchange_after_10-install-virt-manager.sh.tmpl` | on change | Install QEMU/KVM + virt-manager and configure libvirt (CachyOS workstations only) |
| `run_onchange_after_11-config-limine.sh.tmpl` | on change | Set snapshot options in `/etc/limine-snapper-sync.conf` (CachyOS only) |
| `run_onchange_after_12-config-syncthing.sh.tmpl` | on change | Enforce the `<defaults>` block (folder/device + ignore patterns) in Syncthing's `config.xml` (workstation + terminal) |

System and toolchain updates (`~/.config/bdb/bdb_update.sh`) run as a chezmoi
`[hooks.update.post]` hook — only after `chezmoi update`, never on plain
`chezmoi apply`. The hook updates system packages (on Raspberry Pi also the
chezmoi `.deb` and the upstream Neovim release), Vim plugins (vim-plug, on every
machine type), ZSH plugins, Neovim (LazyVim)
plugins — installing lazy.nvim first on a machine where nvim has never run —
bat theme cache, font cache, `rustup update`, and `gem update bundler erb`.

### Shell Configuration (`home/.zsh/`)

| File | Description |
|------|-------------|
| `plugins.zsh` | Zinit plugin manager: load order, plugin list, fzf-tab, syntax highlighting |
| `aliases.zsh` | Shell aliases for modern CLI tools and convenience shortcuts; on terminals, an `op` wrapper that passes the service account token per call |

### Application Configurations

| Directory | Description | Condition |
|-----------|-------------|-----------|
| `.config/1Password/` | 1Password SSH agent — which keys it offers, homelab key first | workstation |
| `.config/codebook/` | Codebook spell checker (Zed) — US English + Italian dictionaries | workstation |
| `.config/arch-update/` | cachy-update/arch-update — pins `AURHelper=paru` | Arch/CachyOS (arch-update installed) |
| `.config/bat/` | Bat syntax highlighter — config and Tokyo Night theme | workstation + terminal |
| `.config/btop/` | Btop system monitor — config and Tokyo Night theme | workstation + terminal |
| `.config/darkman/` | darkman auto dark/light mode — config and switch scripts | GNOME workstation (pacman/dnf only) |
| `.config/delta/` | Delta git diff pager — Tokyo Night theme | workstation + terminal |
| `.config/eza/` | Eza (modern ls) — Tokyo Night color theme | workstation + terminal |
| `.config/git/` | Git config, global ignore, delta integration | all |
| `.config/kitty/` | Kitty terminal — config, tab bar, Tokyo Night theme, session management | workstation |
| `.config/lazygit/` | Lazygit TUI — Tokyo Night theme | workstation + terminal |
| `.config/niri/` | niri tiling compositor | workstation (niri installed) |
| `.config/noctalia/` | Noctalia desktop shell (v5) — Tokyo Night colors | workstation (noctalia installed) |
| `.config/nvim/` | Neovim (LazyVim + Tokyo Night Moon, transparent bg; chezlight.nvim highlights chezmoi templates) | workstation + terminal |
| `.config/paru/` | paru AUR helper — `paru.conf` | workstation (Arch/CachyOS) |
| `.config/starship/` | Starship cross-shell prompt | workstation + terminal |
| `.config/yazi/` | yazi file manager — Tokyo Night theme, lualine-style status line + kitty-style tab bar (yatline.yazi), git status signs (git.yazi), SFTP remotes to the homelab hosts (vfs.toml) | workstation |
| `.config/zed/` | Zed editor — settings aligned with nvim, LSP formatting, spell check + markdownlint, keymap, Tokyo Night theme | workstation |
| `.config/homebrew/` | Homebrew bundle file | macOS (workstation) |

## Installed Tools

### Core Tools

- **Version Control**: Git (all machine types)
- **Editor**: Vim (all) + Neovim (workstation + terminal)
- **Shell**: ZSH with Zinit plugin manager (workstation + terminal)
- **Prompt**: Starship cross-shell prompt (workstation + terminal)

### Workstation + Terminal Tools

| Traditional | Modern Alternative | Description |
|-------------|-------------------|-------------|
| `ls` | `eza` | Modern ls with colors, git integration, icons |
| `cat` | `bat` | Syntax highlighting and line numbers |
| `find` | `fd` | Fast and user-friendly file finder |
| `grep` | `ripgrep` | Extremely fast recursive search |
| `top` | `btop` | Beautiful system monitor |
| `man` | `batman` | Man pages with bat syntax highlighting |
| `cd` | `zoxide` | Frecency-based directory jumping (`z` / `zi`) |

Also: lazygit, fzf, git-delta, jq, resvg, tree-sitter-cli (RPi: upstream release), Node.js + npm, shellcheck.

### Language Runtimes (Workstation + Terminal)

| Language | Runtime | Toolchain notes |
|----------|---------|-----------------|
| Go | `go` | GOPATH (`~/.go`) and GOBIN (`~/.go/bin`) configured via `go env -w` |
| Ruby | `ruby` | `bundler` and `erb` gems installed to user gem dir (`GEM_HOME`) |
| Rust | `rustup` | Stable toolchain + `rust-analyzer` component installed via rustup |
| Java | JDK | `jdk-openjdk` / `openjdk` / `default-jdk` / `java-devel` per platform |
| Terraform/OpenTofu | `opentofu` (`tofu` on apt) | LazyVim terraform extra redirected to `tofu` binary |

### Workstation-Only Tools

- **Kitty**: GPU-accelerated terminal (workstation only)
- **yazi**: Terminal file manager with image previews (requires Kitty)
- **zed**: Modern code editor (Tokyo Night Moon theme, aligned with nvim settings)
- **Brave Browser**: Web browser
- **darkman**: Automatic dark/light mode switching by geographic position (GNOME only; pacman/dnf only — not available in apt repos)

### Optional Tools (Installed by Dedicated Scripts)

All optional installs are idempotent — skipped if the tool is already present:

- **1Password**: Password manager with SSH agent (workstation only, auto-installed); `op` CLI on terminals too, authenticated with a service account
- **Visual Studio Code**: Code editor (workstation only, prompted)
- **Docker**: Container platform (workstation only, Linux; prompted)
- **Ansible**: IT automation platform (workstation auto, terminal prompted; never on servers)

## Themes & Appearance

All applications use the **Tokyo Night Moon** color scheme for consistency:

Bat · Btop · Delta · Eza · FZF · Kitty · lazygit · Neovim · SDDM · Starship · yazi · Zed

Themes are downloaded automatically by chezmoi from authoritative sources (mainly
`folke/tokyonight.nvim` extras and `ssaunderss/zed-tokyo-night`) — no manual theme
installation required.

## SSH Keys

SSH keys are managed via 1Password and deployed as templates, on workstations only. They
are skipped during `chezmoi apply` when the `op` CLI is not installed:

| Key | Host |
|-----|------|
| `norville_at_chikyu` | Personal machine |
| `ansible_at_chikyu` | Ansible automation |
| `norville_at_github` | GitHub |
| `norville_at_codeberg` | Codeberg |

The homelab hosts share one login, port, and key, defined once as `sshHosts` in
`.chezmoidata.toml` (plus `user`/`port` in `.chezmoi.toml.tmpl`) and consumed by both
`~/.ssh/config` and yazi's SFTP config (`~/.config/yazi/vfs.toml`). Add or remove a host
by editing `sshHosts` alone. See ARCHITECTURE.md → SSH Key Management for details,
including the `chezmoi init` re-render needed after changing `user`/`port`.

### 1Password CLI on Terminals

Terminals get only the `op` CLI, authenticated with a 1Password **service account** (one
per terminal, read-only on a dedicated vault). Push its token from a workstation:

```bash
op read 'op://<vault>/<item>/credential' | \
    ssh <host> 'umask 077; mkdir -p ~/.config/op && cat > ~/.config/op/sat'
```

The `op` wrapper in `~/.zsh/aliases.zsh` hands the token to each `op` call without
exporting it. Check with `op user get --me` (`Type: SERVICE_ACCOUNT`). Never
`export OP_SERVICE_ACCOUNT_TOKEN` in a shell. See ARCHITECTURE.md → 1Password Service
Account for the full setup and revocation.

## Package Managers

The dotfiles automatically detect and use the appropriate package manager:

| OS/Distribution | Package Manager |
|-----------------|-----------------|
| macOS | Homebrew (formulae + casks) |
| Debian/Ubuntu | APT + Snap |
| Raspberry Pi OS | APT (no Snap); Neovim from its upstream arm64 release, chezmoi from its `.deb` |
| Fedora/Rocky Linux | DNF |
| Arch/CachyOS | Pacman + AUR (paru) |

## Machine Types

Three machine types are supported. `workstation` is auto-detected on macOS, Arch, CachyOS,
and Fedora, or when a graphical session is detected on Ubuntu. On Debian, Rocky Linux, and
headless Ubuntu, a host listed in `sshTerminals` (`.chezmoidata.toml`) is a `terminal`
and every other host is a `server` — there is no prompt. Other Linux distros are
unsupported: `chezmoi init` stops with an error. Workstations forward their SSH agent
to `sshTerminals` hosts, so your keys are available there. The type is decided at
`chezmoi init`, so re-run it on a host after changing the list.

`terminal` and `server` are **Linux-only** — macOS always resolves to `workstation`.

| Type | Description | Dev tools | GUI tools |
|------|-------------|-----------|-----------|
| `workstation` | Full setup: Neovim, Zed, Kitty, lazygit, yazi, btop, Brave, 1Password, VS Code | ✅ | ✅ |
| `terminal` | CLI dev environment: Neovim, lazygit, btop, bat, eza, ripgrep, 1Password CLI — no GUI tools | ✅ | ❌ |
| `server` | Minimal homelab setup: git, vim, curl, wget, chezmoi only | ❌ | ❌ |

## Updating

### Update Dotfiles and System

```bash
chezmoi update
```

This will:
1. Pull the latest changes from the repository
2. Apply any configuration updates
3. Run the post-update hook (`~/.config/bdb/bdb_update.sh`)
4. Update system packages
5. Update Vim plugins via vim-plug (all machine types)
6. Update ZSH plugins via Zinit and Neovim plugins via LazyVim
7. Rebuild bat theme cache and font cache
8. Update Rust toolchain (`rustup update`)
9. Update Ruby user gems (`bundler`, `erb`)

### Apply Config Changes Only (No System Updates)

```bash
chezmoi apply
```

### Manual Package Updates

```bash
# macOS
brew update && brew upgrade

# Debian/Ubuntu
sudo apt update && sudo apt upgrade -y

# Fedora/Rocky Linux
sudo dnf upgrade -y

# Arch/CachyOS (paru -Syu upgrades repo + AUR in one pass)
paru -Syu
```

## Customization

### Modify a Managed File

```bash
# Edit (opens in $EDITOR, applies on save)
chezmoi edit ~/.zshrc

# Or edit the source directly
nvim ~/.local/share/chezmoi/home/dot_zshrc.tmpl
chezmoi apply
```

### Add a New File

```bash
chezmoi add ~/.config/myapp/config.yml
cd $(chezmoi source-path)
git add .
git commit -m "feat: add myapp configuration"
git push
```

## Useful Commands

### Chezmoi

```bash
chezmoi diff          # Preview pending changes
chezmoi apply         # Apply source → home
chezmoi update        # Pull from repo and apply
chezmoi edit ~/.zshrc # Edit a managed file
chezmoi managed       # List all managed files
chezmoi doctor        # Check for problems
chezmoi verify        # Verify deployed files match source
```

### Zinit

```bash
zinit update --all    # Update all plugins and Zinit itself
zinit self-update     # Update only Zinit
zinit list            # List loaded plugins and snippets
zinit times           # Show per-plugin load times (profiling)
```

## Troubleshooting

### Bootstrap Fails

1. Check internet connection
2. Ensure curl or wget is installed
3. Verify sudo privileges
4. Check the log file: `bdb_log_YYYYMMDD_HHMMSS.txt`

### Chezmoi Issues

```bash
chezmoi doctor                       # Verify chezmoi installation
chezmoi init --apply --force norville # Rebuild from scratch
chezmoi verify                       # Check for conflicts
```

### Font Issues (Linux)

```bash
fc-cache -fv
fc-list | grep "JetBrainsMono Nerd Font"
```

## Resources

- [Chezmoi Documentation](https://www.chezmoi.io/)
- [Zinit Plugin Manager](https://github.com/zdharma-continuum/zinit)
- [LazyVim](https://www.lazyvim.org/)
- [Starship Prompt](https://starship.rs/)
- [Tokyo Night Theme](https://github.com/folke/tokyonight.nvim)
- [yazi File Manager](https://yazi-rs.github.io/)
- [Zed Editor](https://zed.dev/)

---

**Repository**: https://github.com/norville/dotfiles
**Author**: Norville
**Contact**: ing.norville@proton.me
