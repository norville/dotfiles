# Dotfiles System Architecture

## Overview

BDB (Bassa's Dotfiles Bootstrapper) is a comprehensive, multi-phase dotfiles management
system built on [Chezmoi](https://www.chezmoi.io/). The system provides automated
installation, configuration, and maintenance of development environments across multiple
operating systems and architectures.

### Design Philosophy

1. **Separation of Concerns** — Bootstrap handles installation; Chezmoi handles configuration
2. **Idempotent Operations** — All scripts safely re-run: check before acting, skip if current
3. **Progressive Enhancement** — Core → Optional → Configuration → Updates
4. **Platform Abstraction** — OS-specific logic isolated in templates
5. **User-Centric Design** — Clear feedback, sensible defaults, optional prompts

## System Components

### 1. Bootstrap Phase (bdb_bootstrap.sh)

**Purpose**: Install Chezmoi and dependencies on fresh systems

**Location**: `dot_config/bdb/bdb_bootstrap.sh`

**Responsibilities**:
- Detect operating system and distribution
- Update system packages (with user confirmation)
- Install git and chezmoi
- Initialize dotfiles repository — `chezmoi init` then `chezmoi apply` as two
  separate calls (see note below)

**`init`/`apply` split**: bootstrap runs `chezmoi init` and `chezmoi apply` as two
calls rather than a single `chezmoi init --apply`. `init` renders
`.chezmoi.toml.tmpl`. Machine-type detection there no longer prompts, but chezmoi
writes any interactive prompt — and its raw-mode character echo — to **stdout**, and
`bdb_exec` pipes stdout through the logger (`… 2>&1 | _bdb_log_output`), which would
swallow it and leave it invisible while it blocked on input. A failed render (e.g. an
unsupported distro) must also show its message. So `init` is run with stdout and
stderr routed to the terminal (`>&3 2>&3`), and only `apply` — the phase that runs
the install scripts and produces log-worthy output — goes through `bdb_exec`.

**Does NOT**:
- Install application packages (handled by chezmoi scripts)
- Configure shell or applications (handled by chezmoi)
- Manage dotfile updates (handled by `chezmoi update`)

### 2. Helper Functions Library (bdb_helpers.sh)

**Purpose**: Provide consistent UI, logging, and utility functions

**Location**: `dot_config/bdb/bdb_helpers.sh`

**Key Features**:
- Dual-output logging (terminal FD3 + log file FD1/FD2)
- Color-coded status messages (`bdb_action`, `bdb_exec`, `bdb_success`, `bdb_warn`)
- Interactive prompts (`bdb_ask` — reads from `/dev/tty`, safe in chezmoi scripts)
- Command execution wrappers
- Error handling and cleanup traps
- Shared system package update (`bdb_update_packages`) — single implementation
  with runtime package-manager detection, called by both `bdb_bootstrap.sh`
  (pre-chezmoi) and `bdb_update.sh` (the `chezmoi update` post hook)

**Design Pattern**: Sourced by both bootstrap and chezmoi scripts via the `HELPERS`
environment variable set in `[scriptEnv]` of `.chezmoi.toml.tmpl`.

### 3. Package Matrix (.chezmoidata.toml)

**Purpose**: Single source of truth for all package data

**Location**: `.chezmoidata.toml`

Each entry declares `name`, `managers` (brew-formula/brew-cask/apt/snap/pacman/aur/dnf),
and `machines` (workstation/terminal/server). Install scripts and `brewfile.tmpl` filter
this data at template render time using `range .package` + `has $.machine .machines`.

GNOME-conditional packages (darkman, xdg-desktop-portal-gtk) are **not** in this file —
they depend on `XDG_CURRENT_DESKTOP` at render time, not just machine type. They are
installed by `07-install-darkman` (pacman and dnf only — neither package is available in
apt repos), which owns both their install and the service enable.

This file also holds `sshHosts` — the shared homelab host list (see [SSH Key
Management](#ssh-key-management)) — consumed by both `private_dot_ssh/private_config.tmpl`
and `dot_config/yazi/vfs.toml.tmpl`, and `sshTerminals`, the subset of those hosts
that are `terminal` machines (consumed by machine-type detection and the ssh client
config). It is loaded automatically as template data at apply time (but, like package
data, **not** during `chezmoi init` — so `.chezmoi.toml.tmpl` reads `sshTerminals`
with `include ".chezmoidata.toml" | fromToml` instead).

This file is a chezmoi special file (starts with `.chezmoi`) — not deployed to `~/`.

#### Package Manager Name Splits

Same logical tool delivered under a different name per manager:

| Logical Tool | brew-formula | brew-cask | apt | snap | pacman | aur | dnf |
|---|---|---|---|---|---|---|---|
| Brave Browser | — | `brave-browser` | `brave-browser` | — | `brave-bin` | `brave-bin` | `brave-browser` |
| fd | `fd` | — | `fd-find` | — | `fd` | — | `fd-find` |
| Go | `go` | — | `golang-go` | — | `go` | — | `golang` |
| Java JDK | `openjdk` | — | `default-jdk` | — | `jdk-openjdk` | — | `java-devel` |
| Neovim | `neovim` | — | — | `nvim` (RPi: upstream release) | `neovim` | — | `neovim` |
| tree-sitter CLI | `tree-sitter-cli` | — | `tree-sitter-cli` (RPi: upstream release) | — | `tree-sitter-cli` | — | — |
| Node.js | `node` | — | `nodejs` | — | `nodejs` | — | `nodejs` |
| OpenTofu | `opentofu` | — | `tofu` | — | `opentofu` | — | `opentofu` |
| rustup | `rustup` | — | — | `rustup` | `rustup` | — | `rustup` |
| Ruby dev headers | — | — | `ruby-dev` | — | (bundled) | — | `ruby-devel` |
| ffmpeg | `ffmpeg-full` | — | — | — | `ffmpeg` | — | — |
| ImageMagick | `imagemagick-full` | — | — | — | `imagemagick` | — | — |
| GnuPG | — | — | `gpg` | — | `gnupg` | — | `gnupg2` |
| 7-Zip | `sevenzip` | — | — | — | `7zip` | — | — |
| Zed | — | `zed` | — (official installer, `[linux]`) | — | — (official installer, `[linux]`) | — | — (official installer, `[linux]`) |

#### Raspberry Pi overrides (`isRPi`)

Raspberry Pi OS is Debian on ARM, so it resolves to `osid = linux-debian` /
`packageManager = apt`, and `.chezmoi.toml.tmpl` sets **`isRPi = true`**. The Pi is
kept **snap-free** (plain Debian ships no snapd, and we don't want to pull it in),
and it has no OpenTofu apt repo. Since the matrix is static data with no access to
`.isRPi`, `00-install-core` applies a small override from the **`[rpi]`** table in
`.chezmoidata.toml` when `isRPi`:

- **`aptSkip`** (`tofu`) — removed from the apt list; the OpenTofu repo setup is
  skipped too. OpenTofu has no Debian apt package without that repo.
- **`aptAdd`** (`lazygit`, `rustup`) — installed from apt instead of their snap
  entries (both exist natively in Debian apt).
- **`release`** (`nvim`) — installed from the upstream arm64 release instead of its
  snap entry, because Debian's build is too old: trixie ships Neovim 0.10, and
  LazyVim needs >= 0.11.2 (it clones its plugins, then aborts). The shared helper
  **`bdb_install_nvim_release`** (in `bdb_helpers.sh`) unpacks
  `nvim-linux-arm64.tar.gz` to `/opt/nvim-linux-arm64` and links
  `/usr/local/bin/nvim` (and restores the link if it goes missing). It runs only on
  an arm64 userland (`dpkg --print-architecture`; upstream has no armhf build).
  `00-install-core` runs it for the first install and the `chezmoi update` hook keeps
  it current; it is idempotent. It also removes Debian's
  `neovim` package if present, because that package registers itself as the `vim`
  alternative (same priority as `vim.basic`), so `vim` could start the old nvim
  with the LazyVim config.
- **`release`** (`tree-sitter-cli`) — trixie ships 0.22.6, which generates only ABI
  13–14 parsers, and nvim-treesitter needs >= 0.26.1 (ABI 15; otherwise parser
  installs fail with "can only generate parsers with ABI version 13 - 14"). It is
  dropped from the Pi's apt list, and **`bdb_install_tree_sitter_release`** installs
  the upstream single binary (`tree-sitter-linux-{arm64,arm,x64}.gz`) as
  `/usr/local/bin/tree-sitter`, then removes Debian's `tree-sitter-cli` if present.
  Run and refreshed like nvim (00 + update hook), idempotent and sudo-free when current.
- `aptAdd` and `release` entries carry their matrix entry's name (snap, or apt for
  `tree-sitter-cli`) and follow its `machines`, so a Pi server gets none of them
  (no nvim/lazygit/rustup/tree-sitter). A `release`
  entry with no helper in `bdb_helpers.sh` fails the render of `00-install-core`.
- The entire **snap pass is skipped**; the only remaining snap, **`chezmoi`**, is
  installed from its official **`.deb`** for the userland's architecture
  (`dpkg --print-architecture`: arm64, or armhf on 32-bit Raspberry Pi OS, whose
  64-bit kernel makes `uname -m` report aarch64; downloaded and handed to apt — no
  `curl | sh`, no snap), keeping it dpkg-managed. The shared helper
  **`bdb_install_chezmoi_deb`** (in `bdb_helpers.sh`) does this for both
  `bdb_bootstrap.sh` (initial install) and the `chezmoi update` hook (which keeps
  the binary current, since apt's system upgrade doesn't cover a standalone `.deb`).
  It is idempotent: it (re)installs only when chezmoi is absent or behind the latest release.

Package names stay in `.chezmoidata.toml` (`[rpi]`), never hardcoded in the script.

#### Linux official installers (`[linux]`)

Some tools are installed from their official installer on **every Linux machine**,
whatever its package manager. They are listed in **`[linux].release`** in
`.chezmoidata.toml` and their matrix entry's `managers` lists no Linux manager (macOS
still uses `managers`, e.g. `brew-cask`). `00-install-core` runs the installer after the
per-manager passes, on every Linux machine whose type is in the entry's `machines`. As
with `[rpi].release`, an entry with no helper in `bdb_helpers.sh` fails the render.

- **`zed`** (all Linux workstations): **`bdb_install_zed`** runs
  `https://zed.dev/install.sh`, which installs `~/.local/zed.app`, links
  `~/.local/bin/zed` and adds a `.desktop` entry (user-level, no sudo). It does nothing
  when `~/.local/bin/zed` exists. Zed updates itself, so the `chezmoi update` hook
  doesn't touch it: `modify_settings.json` sets `auto_update: true` only when
  `~/.local/bin/zed` exists at render time (so from the first apply after the installer
  ran); elsewhere (brew cask on macOS) it stays `false`. The niri `Mod+E` bind starts
  `$HOME/.local/bin/zed` by path, because the compositor's environment may not have `~/.local/bin` on `PATH`.
  - **Migration:** a distro package installed before the switch (pacman/dnf `zed`,
    binary `zeditor`) is **not** removed and doesn't count as installed, so the native
    Zed is installed next to it. Remove it by hand: `sudo pacman -Rns zed` or
    `sudo dnf remove zed`. Fedora machines also keep the Terra repo that was only
    added for Zed: `sudo dnf remove terra-release`.
  - **apt:** Zed has no official apt repo. The third-party `debian.griffo.io` repo,
    used before, now serves its index but answers 401 to every `.deb` download.
    Because it also shipped newer builds of eza, fzf, ripgrep, starship and others,
    apt chose those builds and the whole `apt-get install` failed. Machines that
    already have the griffo source need it removed by hand:
    `sudo rm /etc/apt/sources.list.d/debian.griffo.io.list /etc/apt/trusted.gpg.d/debian.griffo.io.gpg`.

Non-RPi apt machines (Ubuntu) are unaffected — they keep the snap + OpenTofu-repo path.

#### Dual-source packages (pacman + aur)

The matrix has no distro axis below `packageManager` — one `pacman` value covers
both plain Arch and CachyOS, whose repos differ. A package listed under **both**
`pacman` and `aur` means *"available from the official repos on some derivatives,
AUR-only on others; let the script decide."*

`00-install-core` renders such packages into a third array,
`REPO_OR_AUR_PACKAGES`, and routes each one at run time:

```bash
if pacman -Si "${_pkg}" &>/dev/null; then _repo_pkgs+=(…) ; else AUR_PACKAGES+=(…) ; fi
```

`pacman -Si` reads the local sync db, so the probe needs neither sudo nor
network. Repo builds are preferred; anything absent falls through to `paru`.
Packages listed under `pacman` **only** are never probed, and `aur`-only
packages always go to `paru`.

Current dual-source packages: `brave-bin` (in the `cachyos` repo, AUR-only on
plain Arch).

#### The AUR bootstrap (Arch / CachyOS)

The AUR helper is **`paru`** on all Arch-based distros — it is CachyOS's default
choice, and it replaced `yay` across this repo. `paru` is declared in
`.chezmoidata.toml` as `managers = ["aur"]`, `machines = ["workstation"]`. This
entry is load-bearing, not decorative:

- `00-install-core` only enters its AUR block when `${#AUR_PACKAGES[@]} -gt 0`,
  and that block is what installs `paru`. **An empty aur list means `paru` is
  never installed**, which in turn breaks `02-install-1password` (`1password`,
  `1password-cli`) and `03-install-vscode` (`visual-studio-code-bin`) — all three
  are AUR-only on Arch.
- Listing `paru` keeps that list non-empty. It bootstraps itself; the subsequent
  `paru -S --needed` over the list is then a no-op for it.
- The bootstrap probes `pacman -Si paru` first and installs the prebuilt package
  when present (CachyOS ships one), falling back to `git clone` + `makepkg -si`
  from the AUR on plain Arch. `makepkg -s` pulls paru's Rust toolchain makedepend
  via pacman (the old yay path pulled Go the same way). It is skipped entirely if
  `paru` is already on PATH.
- It stays `aur`-declared rather than dual-source: `paru` is the AUR helper
  itself, so it cannot be installed *by* `paru` and needs this dedicated path.
- Building it needs `base-devel` + `git`; both are already pacman packages, and
  `base-devel` is workstation-scoped, which is why `paru` is too.

`02` and `03` additionally gate their pacman branch on `bdb_has_cmd "paru"` and
skip with a warning if it is absent, so a partial apply degrades instead of
failing.

paru's user config is a static `dot_config/paru/paru.conf` (pacman.conf-style
INI — **not** yay's JSON `config.json`) that enables `BottomUp`, `CleanAfter`,
`CombinedUpgrade`, and `RemoveMake`; everything else is left at paru's defaults.

CachyOS's `cachy-update` (a symlink to `arch-update`) is pinned to paru via
`dot_config/arch-update/arch-update.conf` (`AURHelper=paru`) — its auto-detection
already prefers paru, but pinning keeps AUR support from silently changing if
another helper is later installed. The config is gated on `lookPath "arch-update"`.

#### Full Package Matrix

The full package list is **not** duplicated here — `.chezmoidata.toml` is the single
source of truth and is readable directly (one `[[package]]` entry per package with
`name`, `managers`, and `machines`). To see the resolved list for a given machine,
render an install script:

```bash
chezmoi execute-template < .chezmoiscripts/run_onchange_after_00-install-core.sh.tmpl
```

### 4. Chezmoi Configuration (.chezmoi.toml.tmpl)

**Purpose**: Configure chezmoi behavior and define template variables

**Location**: `.chezmoi.toml.tmpl`

**Key Responsibilities**:
- OS and distribution detection
- CPU architecture detection
- Machine type identification (`workstation` / `terminal` / `server`)
- Desktop environment detection (for GNOME-specific features)
- Package manager identification
- Template variable definition

**Note on package lists**: Package data lives in `.chezmoidata.toml`. `.chezmoi.toml.tmpl`
does not export package lists — `.chezmoidata.toml` is not available during `chezmoi init`
template processing (fresh machine), so list construction is deferred to script render time.

**Generated Variables** (available in all `.tmpl` files):

| Variable | Example Values | Purpose |
|----------|----------------|---------|
| `osid` | `darwin`, `linux-ubuntu`, `linux-rocky` | OS + distro identifier |
| `machine` | `workstation`, `terminal`, `server` | Machine type |
| `desktop` | `gnome`, `niri`, `""` | Lowercased XDG_CURRENT_DESKTOP |
| `packageManager` | `brew`, `apt`, `dnf`, `pacman` | Primary package manager |
| `cpuArch` | `amd64`, `arm64` | CPU architecture |
| `isARM` / `isIntel` / `isAppleSilicon` / `isRPi` | `true`/`false` | Architecture flags |
| `email` / `name` | — | User identity for git config etc. |
| `user` / `port` | `norville`, `25355` | Shared SSH login + port for the homelab hosts (consumed by `private_dot_ssh/private_config.tmpl` and `dot_config/yazi/vfs.toml.tmpl`) |

Package lists are **not** exported here — scripts and `brewfile.tmpl` filter `.package`
(from `.chezmoidata.toml`) directly at render time.

**`[edit]`** sets `hardlink = false`, so `chezmoi edit` opens the source file itself
instead of a temporary hard link outside the source dir, and chezlight.nvim (below)
still recognizes and highlights it. Like the rest of this file, it takes effect on a
machine after its next `chezmoi init`.

#### OS / Distro → Machine Type

| `osid` | workstation | terminal | server | Detection |
|---|:---:|:---:|:---:|---|
| `darwin` | ✓ | — | — | auto |
| `linux-arch` | ✓ | — | — | auto |
| `linux-cachyos` | ✓ | — | — | auto |
| `linux-fedora` | ✓ | — | — | auto |
| `linux-ubuntu` | ✓ | ✓ | ✓ | listed in `sshTerminals` → terminal; graphical session env vars → workstation; else server |
| `linux-debian` | — | ✓ | ✓ | listed in `sshTerminals` → terminal; else server |
| `linux-rocky` | — | ✓ | ✓ | listed in `sshTerminals` → terminal; else server |
| any other Linux | — | — | — | `chezmoi init` fails: unsupported distro |

#### OS / Distro → Package Manager

| `osid` | `packageManager` | Managers used |
|---|---|---|
| `darwin` | `brew` | brew-formula, brew-cask |
| `linux-arch` | `pacman` | pacman, aur |
| `linux-cachyos` | `pacman` | pacman, aur |
| `linux-ubuntu` | `apt` | apt, snap |
| `linux-debian` | `apt` | apt, snap |
| `linux-fedora` | `dnf` | dnf |
| `linux-rocky` | `dnf` | dnf |

**Machine type detection**: `darwin`, `linux-arch`, `linux-cachyos`, and `linux-fedora`
are always `workstation`. On `linux-debian`, `linux-rocky` and `linux-ubuntu`, a host
whose short hostname (`.chezmoi.hostname`) is listed in `.chezmoidata.toml`
`sshTerminals` is a `terminal`; otherwise `linux-ubuntu` resolves to `workstation` if a
graphical session is detected (via `XDG_SESSION_TYPE` / `DISPLAY` / `WAYLAND_DISPLAY`),
and everything else is a `server`. Detection is fully automatic — there is no prompt.
Any other Linux distro makes `chezmoi init` fail with a message naming the detected
`osid`, before any config is written. Init also fails if an `sshTerminals` entry is
missing from `sshHosts`.

The result is stored in the generated config, so a change to `sshTerminals` takes
effect on a host only at its next `chezmoi init`, not on `apply`. A host that answered
`terminal` at the old prompt but is not listed becomes a `server` when it re-inits.

**`terminal` and `server` are Linux-only.** `darwin` unconditionally resolves to
`workstation` (see the table above — no `✓` under terminal/server for `darwin`), so a
macOS host is never a `terminal` or `server`. Consequently any `darwin`/`brew` code path is
implicitly workstation-scoped, and a `terminal`/`server` conditional can never coincide with
`darwin` — a `{{ if eq .machine "terminal" }}` guard nested inside a `darwin` branch is dead
code and should be omitted.

**Note on desktop detection**: There is deliberately no `.desktop` data var.
`.chezmoi.toml.tmpl` is re-rendered only on `chezmoi init`, not on `chezmoi apply`, so a
captured value would go stale and — with `missingkey=error` — break `apply` on any machine
that hasn't re-run `chezmoi init`. Templates that need GNOME detection in active
conditionals (`.chezmoiignore`, scripts) read `env "XDG_CURRENT_DESKTOP" | lower` directly,
live at apply time.

### 5. Installation Scripts (.chezmoiscripts/)

**Purpose**: Install and configure packages and environment

**Execution**: Automatic during `chezmoi apply` (`run_onchange_after_` scripts).
The system-update script is **not** a chezmoi script — it is deployed to
`~/.config/bdb/bdb_update.sh` and registered as a `[hooks.update.post]` hook so it
runs only after `chezmoi update` (chezmoi has no update-only script class;
`run_after_` scripts would fire on every apply).

#### Idempotency pattern

All optional install scripts (`02`–`05`) check whether the tool is already installed
before prompting the user:

```bash
if bdb_has_cmd "docker"; then
  bdb_success "Docker already installed"
  bdb_end_section; exit 0
fi
bdb_ask "Do you want to install Docker?" || { … exit 0; }
# install…
```

Deployment scripts (`06-install-sddm`) write expected content to a temp directory, then compare
against deployed files with `cmp -s` before prompting — no sudo, no prompt if already current:

```bash
if cmp -s "$_TMP/sddm.conf" /etc/sddm.conf && …; then
  bdb_success "SDDM already up to date"; exit 0
fi
bdb_ask "Install SDDM configuration?" || …
sudo install -m 644 "$_TMP/sddm.conf" /etc/sddm.conf
```

Service scripts (`07-install-darkman`) check `is-enabled && is-active` before prompting:

```bash
if systemctl --user is-enabled darkman.service &>/dev/null \
   && systemctl --user is-active darkman.service &>/dev/null; then
  bdb_success "darkman.service already running"; exit 0
fi
```

#### Scripts

| Script | Trigger | W | T | S | Purpose |
|--------|---------|---|---|---|---------|
| `00-install-core` | onchange | ✅ | ✅ | ✅ | Platform packages (per-manager lists, machine-type filtered); macOS: `brew bundle` with up to 3 attempts for transient download errors, and the rendered Brewfile's hash embedded so package changes re-trigger it; font casks go to `/Library/Fonts` (`HOMEBREW_CASK_OPTS` in `brew.env`, because macOS 27 does not register fonts in `~/Library/Fonts` with CoreText), and font casks with files missing from there are reinstalled (asks for sudo) |
| `01-config-env` | onchange | ✅ | ✅ | — | Default shell, bat cache, font cache; Go GOPATH/GOBIN; Ruby gems (bundler, erb); Rust stable + rust-analyzer via rustup; macOS: pip-installs Python modules with no brew formula (termcolor) into the user site, using Homebrew's `python3` by absolute path (the `python` formula is in the Brewfile) |
| `02-install-1password` | onchange | ✅ | ✅ | — | Workstation: 1Password + op CLI; terminal: op CLI only (`1password-cli` from the official apt/dnf repo, amd64/arm64/armhf; authenticates with a service account token loaded from `~/.config/op/sat` — see "1Password Service Account"; on terminals it prints the token push command until the file exists). Auto-installed, no prompt; darwin: brew cask; ARM Linux workstations: app tarball + op zip; pacman: needs `paru`, skips if absent, and imports 1Password's signing key into the user's GnuPG keyring first — both AUR packages verify against it) |
| `03-install-vscode` | onchange | ✅ | — | — | VS Code (prompted; darwin: brew cask; pacman: needs `paru`, skips if absent) |
| `04-install-ansible` | onchange | ✅ | ✅ | — | Ansible (auto on workstation, prompted on terminal; never on servers) |
| `05-install-docker` | onchange | ✅ | — | — | Docker (linux only, workstation only; prompted) |
| `06-install-sddm` | onchange | ✅ | — | — | SDDM config + Tokyo Night Moon → /etc/ and /usr/share/ (requires `sddm` on PATH) |
| `07-install-darkman` | onchange | ✅ | — | — | Install darkman + xdg-desktop-portal-gtk, enable darkman.service (GNOME workstation; pacman/dnf only) |
| `08-install-ddcutil` | onchange | ✅ | — | — | ddcutil monitor brightness (linux workstation; auto-installed, not in matrix): install + load i2c-dev + join `i2c` group; GNOME reminder |
| `09-install-syncthing` | onchange | ✅ | ✅ | — | Syncthing file sync (workstation auto, terminal prompted; not in matrix): install **2.x** + enable user service on login (Debian/Ubuntu ship 1.x: adds the official `apt.syncthing.net` repo, `stable-v2` channel, pinned at 990, and upgrades a distro 1.x install, restarting the service; macOS: `syncthing-app` cask — no CLI on PATH, so it checks `/Applications/Syncthing.app` and adds a login item instead of `brew services`); web-GUI reminder |
| `10-install-virt-manager` | onchange | ✅ | — | — | QEMU/KVM + virt-manager (**CachyOS workstation only**, auto-installed, not in matrix): install qemu-full + virt-manager, libvirt iptables backend, `libvirt` group, enable libvirtd.socket, autostart default net, ufw route for `192.168.122.0/24` |
| `11-config-limine` | onchange | ✅ | — | — | Configure limine-snapper-sync (**CachyOS only**): set `MAX_SNAPSHOT_ENTRIES=10` and `SNAPSHOT_FORMAT_CHOICE=8` in `/etc/limine-snapper-sync.conf` (replace-or-append; skips if the file is absent) |
| `12-config-syncthing` | onchange | ✅ | ✅ | — | Enforce the `<defaults>` block (default folder/device + ignore patterns) in syncthing's `config.xml` (workstation + terminal): locate via `syncthing paths` (2.x CLI, installed by `09`; falls back to the default path; macOS: the daemon bundled in `Syncthing.app`; stop/start by quitting/opening the app), generate config if absent (`syncthing generate --home`: 2.x rejects `--config` alone), splice the canonical block, restart the service only when it changes; the rest of the file stays syncthing-owned |
| `13-config-macos` | onchange | ✅ | — | — | macOS system + app defaults (**darwin/workstation only**, machine-agnostic, idempotent): language, keyboard, trackpad, appearance, screenshots, Finder, dialogs, Dock, Mission Control, window management, Spotlight, shortcuts + per-app tweaks (organised by category); sets the desktop picture to `primary.jpg` (tracked in `Pictures/Wallpapers/`). No-op on Linux |
| `14-config-system` | onchange | ✅ | ✅ | ✅ | Host-level `/etc` tweaks (**Linux**, no blanket machine gate — each step self-guards): ufw LAN rules for syncthing/LocalSend (`.lanSubnet`, app-profile with explicit-port fallback, only if ufw+app present); systemd-resolved mDNS drop-in from source-only `system/` (**only when Avahi is active**, else `.local` would break); `btrfs-scrub@-.timer` on any btrfs root (**reaches servers**); `WIRELESS_REGDOM` (replace-or-append, only if `/etc/conf.d/wireless-regdom` exists). No-op on macOS |
| `bdb_update.sh` (hook) | `chezmoi update` only | ✅ | ✅ | ✅ | System packages (all); chezmoi `.deb` (RPi, all); Vim plugins via vim-plug (all); upstream Neovim release (RPi, non-server); ZSH plugins + Neovim (LazyVim) plugins — clones lazy.nvim first on a machine where nvim never ran — + caches + `rustup update` + `gem update bundler erb` (non-server) |

W = workstation, T = terminal, S = server.

### 6. System-Level Files (`sddm/`, `system/`)

Files that must live outside `~/` are stored in a source-only directory at the repo root
(`sddm/` for the SDDM config + theme; `system/` for `/etc` drop-ins such as the
systemd-resolved mDNS config deployed by script 14). `.chezmoiignore` excludes the
directory from home deployment. A `run_onchange_after_` script deploys them with
`sudo install`.

**Change detection**: text files use `{{ include "path" | sha256sum }}` in the script
header comment; binary files use `{{ output "sha256sum" (joinPath .chezmoi.sourceDir "path") }}`.
Chezmoi re-runs the script whenever those hashes change.

**Deployment pattern** (idempotent):
1. Write all expected content to `$(mktemp -d)` once
2. Compare every target with `cmp -s` (no sudo — targets are world-readable)
3. Exit 0 silently if all match; prompt and `sudo install` if any differ
4. Temp dir cleaned up by EXIT trap

## Execution Flow

### Initial Installation

```
User runs bootstrap
        │
        ▼
bdb_bootstrap.sh
  ├── Detect OS & distribution
  ├── Update system packages (prompted)
  ├── Install git + chezmoi
  ├── chezmoi init norville          (→ terminal: prompts/errors visible)
  └── chezmoi apply                  (→ bdb_exec: logged)
              │
              ▼
      Chezmoi Initialization
        ├── Clone repository → ~/.local/share/chezmoi      (init)
        ├── Process .chezmoi.toml.tmpl → ~/.config/chezmoi/chezmoi.toml      (init)
        ├── Deploy dotfiles (templates expanded, externals downloaded)      (apply)
        └── Run scripts in order:      (apply)
              ├── 00-install-core    (packages — machine-type filtered)
              ├── 01-config-env      (shell, caches, fonts — W+T only)
              ├── 02-install-1pw     (auto — workstation only)
              ├── 03-install-vscode  (prompted — workstation only)
              ├── 04-install-ansible (auto on W, prompted on T — never on servers)
              ├── 05-install-docker  (prompted — workstation only, linux)
              ├── 06-install-sddm    (SDDM theme — workstation with SDDM only)
              ├── 07-install-darkman (install + enable service — GNOME workstation only)
              ├── 08-install-ddcutil (monitor brightness — linux workstation only)
              ├── 09-install-syncthing (file sync — workstation + terminal)
              ├── 10-install-virt-manager (QEMU/KVM + virt-manager — CachyOS workstation only)
              ├── 11-config-limine   (limine-snapper-sync.conf — CachyOS only)
              └── 12-config-syncthing (syncthing config.xml <defaults> — workstation + terminal)
```

### Update Flow

```
chezmoi update
        │
        ▼
  Pull latest from GitHub
  Apply configuration changes
  Run [hooks.update.post]:
    └── ~/.config/bdb/bdb_update.sh
        (system packages for all; zinit + LazyVim + caches + rustup update + gem update for W+T only)
```

Plain `chezmoi apply` does **not** trigger the update hook.

## File Organization

### Repository Structure

```
dotfiles/
├── .chezmoiroot                    # Tells chezmoi to use home/ as source root
├── .shellcheckrc                   # ShellCheck config for repo scripts (outside home/, unmanaged)
├── install.sh                      # Bootstrap entry point — short URL wrapper for bdb_bootstrap.sh
├── CLAUDE.md                       # Context for Claude Code (not deployed, gitignored)
├── ARCHITECTURE.md                 # This file (not deployed)
├── README.md                       # User documentation (not deployed)
├── TODO.md                         # Open tasks (not deployed)
├── tools/                          # Repo helper scripts (outside home/, never deployed)
│   ├── fastfetch-dump.sh           # Dump every fastfetch module's format variables
│   └── cheatsheets/                # Keybinding cheatsheet generator → home/Pictures/Cheatsheets
└── home/                           # chezmoi source root (set by .chezmoiroot)
    ├── .chezmoi.toml.tmpl          # Chezmoi config + template variables (no package lists)
    ├── .chezmoidata.toml           # Canonical package matrix (never deployed)
    ├── .chezmoiexternal.toml.tmpl  # External resources (themes, fonts, yazi plugins, nvim Italian spell file)
    ├── .chezmoiignore              # OS/platform/machine exclusions
    ├── .chezmoiremove              # Stale targets to delete (left behind by source renames)
    ├── sddm/                       # Source-only: SDDM config + Tokyo Night Moon theme
    │   ├── etc/sddm.conf
    │   ├── etc/sddm.conf.d/tokyonight-moon.conf
    │   ├── etc/sddm/Xsetup
    │   └── themes/tokyonight-moon/ # metadata.desktop, Main.qml, LoginFormComponent.qml, background.jpg
    ├── system/                     # Source-only: /etc files deployed by script 14
    │   └── etc/systemd/resolved.conf.d/mdns.conf          # script 14
    ├── .chezmoiscripts/
    │   ├── run_onchange_after_00-install-core.sh.tmpl        # all machine types
    │   ├── run_onchange_after_01-config-env.sh.tmpl           # workstation + terminal
    │   ├── run_onchange_after_02-install-1password.sh.tmpl    # workstation (app + CLI), terminal (CLI)
    │   ├── run_onchange_after_03-install-vscode.sh.tmpl       # workstation only
    │   ├── run_onchange_after_04-install-ansible.sh.tmpl      # workstation + terminal
    │   ├── run_onchange_after_05-install-docker.sh.tmpl       # workstation only, linux only
    │   ├── run_onchange_after_06-install-sddm.sh.tmpl         # workstation only
    │   ├── run_onchange_after_07-install-darkman.sh.tmpl      # GNOME workstation only
    │   ├── run_onchange_after_08-install-ddcutil.sh.tmpl      # linux workstation only
    │   ├── run_onchange_after_09-install-syncthing.sh.tmpl    # workstation + terminal
    │   ├── run_onchange_after_10-install-virt-manager.sh.tmpl # CachyOS workstation only
    │   ├── run_onchange_after_11-config-limine.sh.tmpl        # CachyOS only
    │   ├── run_onchange_after_12-config-syncthing.sh.tmpl     # workstation + terminal
    │   ├── run_onchange_after_13-config-macos.sh.tmpl         # macOS/darwin workstation only
    │   └── run_onchange_after_14-config-system.sh.tmpl        # Linux, all machine types (per-step guards)
    ├── dot_config/
    │   ├── bdb/
    │   │   ├── bdb_bootstrap.sh        # Not deployed
    │   │   ├── bdb_helpers.sh
    │   │   └── executable_bdb_update.sh.tmpl  # post-update hook (system/toolchain updates)
    │   ├── 1Password/ssh/agent.toml        # 1Password SSH agent key order (workstation only)
    │   ├── codebook/                   # Codebook spell-check dictionaries for Zed (workstation only)
    │   ├── arch-update/                # cachy-update/arch-update — AURHelper=paru (lookPath "arch-update")
    │   ├── bat/                        # Bat config and Tokyo Night theme
    │   ├── btop/                       # Btop config and Tokyo Night theme
    │   ├── darkman/                    # darkman config.yaml (GNOME workstation only)
    │   ├── delta/                      # Delta pager Tokyo Night config
    │   ├── eza/                        # Eza color theme (downloaded via chezmoiexternal)
    │   ├── fastfetch/                  # System info screen (Tokyo Night Moon, workstation only; templated per OS)
    │   ├── git/                        # Git config, ignore, delta integration
    │   ├── kitty/                      # Kitty config, tab_bar.py, Tokyo Night theme, welcome.session (fastfetch), sessions/
    │   ├── lazygit/                    # Lazygit config with Tokyo Night theme
    │   ├── niri/                       # niri compositor config (workstation, niri installed)
    │   ├── noctalia/                   # Noctalia v5 shell config (workstation, noctalia installed)
    │   ├── nvim/                       # Neovim (LazyVim, workstation + terminal)
    │   ├── paru/                       # paru AUR helper config (paru.conf, pacman only)
    │   ├── starship/                   # Starship prompt config
    │   ├── yazi/                       # yazi file manager — yatline+git.yazi bars, init.lua (workstation only)
    │   └── zed/                        # Zed editor — modify_settings.json, keymap.json.tmpl (workstation only)
    ├── dot_local/share/darkman/
    │   └── executable_gtk3-theme.sh    # GTK3 dark/light switch script
    ├── dot_zsh/
    │   ├── plugins.zsh
    │   └── aliases.zsh             # incl. the op wrapper (service account token, terminals)
    ├── dot_zshrc.tmpl
    ├── dot_editorconfig
    ├── dot_vimrc
    ├── dot_vim/
    ├── Pictures/Cheatsheets/       # Generated keybinding cheatsheets (tools/cheatsheets)
    ├── Pictures/Wallpapers/        # primary.jpg, secondary.jpg (portrait), browser.jpg — tracked in git
    └── private_dot_ssh/
        ├── private_config.tmpl
        ├── private_norville_at_chikyu.pub.tmpl
        ├── private_ansible_at_chikyu.pub.tmpl
        ├── private_norville_at_github.pub.tmpl
        ├── private_norville_at_codeberg.pub.tmpl
        └── private_norville_at_kasm.pub.tmpl   # minato only
```

### Dotfiles Deployment Scope

Canonical table of which machine types receive each config directory.
Implemented via `.chezmoiignore` template conditionals. Source of truth: `.chezmoiignore`.

| Source path | Deployed path | W | T | S | Extra gates |
|---|---|:---:|:---:|:---:|---|
| `dot_config/arch-update` | `.config/arch-update/` | ✓ | ✓ | ✓ | `lookPath "arch-update"`; pins `AURHelper=paru` for cachy-update |
| `dot_config/bdb` | `.config/bdb/` | ✓ | ✓ | ✓ | |
| `dot_config/git` | `.config/git/` | ✓ | ✓ | ✓ | |
| `dot_vim` | `.vim/` | ✓ | ✓ | ✓ | |
| `dot_vimrc` | `.vimrc` | ✓ | ✓ | ✓ | |
| `dot_config/bat` | `.config/bat/` | ✓ | ✓ | — | |
| `dot_config/btop` | `.config/btop/` | ✓ | ✓ | — | |
| `dot_config/delta` | `.config/delta/` | ✓ | ✓ | — | |
| `dot_config/eza` | `.config/eza/` | ✓ | ✓ | — | |
| `dot_config/lazygit` | `.config/lazygit/` | ✓ | ✓ | — | |
| `dot_config/nvim` | `.config/nvim/` | ✓ | ✓ | — | |
| `dot_config/starship` | `.config/starship/` | ✓ | ✓ | — | |
| `dot_editorconfig` | `.editorconfig` | ✓ | ✓ | — | |
| `private_dot_ssh` | `.ssh/` (mode 700) | ✓ | ✓ | — | `.pub` keys: workstation + `lookPath "op"` only |
| `dot_zsh` | `.zsh/` | ✓ | ✓ | — | |
| `dot_zshrc.tmpl` | `.zshrc` | ✓ | ✓ | — | |
| `dot_config/darkman` | `.config/darkman/` | ✓ | — | — | GNOME desktop; pacman/dnf only (not available on apt) |
| `dot_config/1Password` | `.config/1Password/ssh/agent.toml` | ✓ | — | — | 1Password SSH agent key order + allowlist |
| `dot_config/codebook` | `.config/codebook/codebook.toml` | ✓ | — | — | Modify template: sets `dictionaries` (`en_us`, `it`), keeps added words |
| `dot_config/fastfetch` | `.config/fastfetch/` | ✓ | — | — | |
| `dot_config/homebrew` | `.config/homebrew/` | ✓ | — | — | macOS (workstation is always darwin or linux-arch/cachyos/fedora) |
| `dot_config/kitty` | `.config/kitty/` | ✓ | — | — | |
| `dot_config/niri` | `.config/niri/` | ✓ | — | — | `lookPath "niri"` |
| `dot_config/systemd/user/niri.service.d` | `.config/systemd/user/niri.service.d/` | ✓ | — | — | `lookPath "niri"`; drop-in `UnsetEnvironment=SHLVL` (niri-session leaks SHLVL via `import-environment`) |
| `dot_config/noctalia` | `.config/noctalia/` | ✓ | — | — | `lookPath "noctalia"` |
| `dot_config/paru` | `.config/paru/` | ✓ | — | — | AUR helper config (Arch/CachyOS) |
| `dot_config/yazi` | `.config/yazi/` | ✓ | — | — | |
| `dot_config/zed` | `.config/zed/` | ✓ | — | — | `settings.json` is a modify template: replaced on apply except `ssh_connections` |
| `Pictures/Cheatsheets` | `Pictures/Cheatsheets/` | ✓ | — | — | generated by `tools/cheatsheets`; `niri.png` / `noctalia.png` also gated on `lookPath` |
| `Pictures/Wallpapers` | `Pictures/Wallpapers/` | ✓ | — | — | tracked in git (not externals), so `apply` never depends on an image host |
| `dot_local/share/darkman` | `.local/share/darkman/` | ✓ | — | — | GNOME desktop; pacman/dnf only (not available on apt) |
| `dot_local/share/applications/com.anthropic.Claude.desktop` | `.local/share/applications/com.anthropic.Claude.desktop` | ✓ | — | — | CachyOS only (`osid = linux-cachyos`; claude-desktop ships in the cachyos repo, AUR-only elsewhere) |
| `sddm/` | (deployed by script 06) | ✓ | — | — | |
| `system/` | (deployed by script 14) | ✓ | ✓ | ✓ | source-only `/etc` drop-ins; only when the relevant service is present/active |

W = workstation, T = terminal, S = server.

### Naming Conventions

**Chezmoi Source Prefixes**:

| Prefix/Suffix | Deployed As |
|---------------|-------------|
| `dot_` | Leading `.` (e.g. `dot_zshrc` → `~/.zshrc`) |
| `private_` | `chmod 600` |
| `executable_` | Execute bit set |
| `.tmpl` | Go template expanded at apply time |

**Chezmoi Scripts**:

| Prefix | When it runs |
|--------|-------------|
| `run_onchange_after_NN-` | When script content changes, after file application |
| `run_after_NN-` | After **every** `chezmoi apply` (not used — update-only logic lives in `[hooks.update.post]`) |

Number prefix controls execution order within each group.

## Design Decisions

### Why Separate Bootstrap and Chezmoi?

**Bootstrap** solves the chicken-and-egg problem: a fresh system has no chezmoi.
It is the minimal installer (git + chezmoi only) that hands off immediately.

**Chezmoi** handles everything else: templating, idempotency, cross-platform file
deployment, state tracking, and native update mechanism.

### Why Dual Logging?

**Terminal** (FD3): Clean, color-coded status lines for the watching user.

**Log file**: Structured records for debugging — one line per event, every line
timestamped:

```
[2026-06-11 10:38:41] [CMD    ] Installing Pacman packages
[2026-06-11 10:38:41] [CMD    ] $ sudo pacman -S --needed --noconfirm bat eza …
[2026-06-11 10:38:41] [OUT    ] warning: bat-0.26.1-2.1 is up to date -- skipping
[2026-06-11 10:38:42] [OK     ] Installing Pacman packages (exit 0, 1s)
```

Levels: `START`/`END` (session), `SECTION`, `ACTION`, `CMD`/`OUT`/`OK`/`FAIL`
(command execution — every `[OUT]` line belongs to the `[CMD]` above it),
`INFO`/`WARN`/`ERROR`, `ASK` (prompt + response). Captured command output is
stripped of ANSI escapes; carriage-return progress redraws collapse to their
final state.

All chezmoi scripts detect an existing `BDB_LOG_FILE` from bootstrap and append
to it, producing a single audit trail for the entire installation.

### Why Machine Types?

Three types keep the same source tree deployable across full GUI environments, headless
dev machines, and minimal homelab servers:

| Concern | Workstation | Terminal | Server |
|---------|-------------|----------|--------|
| Editor | Neovim + Zed | Neovim + Vim | Vim |
| Terminal emulator | Kitty | (none) | (none) |
| File manager | yazi | (none) | (none) |
| Git TUI | lazygit | lazygit | (none) |
| System monitor | btop | btop | (none) |
| Dark mode | darkman (GNOME) | (none) | (none) |
| Vim config deployed | Yes | Yes | Yes |
| Neovim config deployed | Yes | Yes | No |

### Why EditorConfig as Single Source of Truth?

`~/.editorconfig` governs indent style/size, line endings, charset, and trailing-whitespace
across Vim, Neovim, VSCode, and Zed. Per-editor settings files (`settings.json`,
`options.lua`) only contain what EditorConfig cannot govern (e.g. vim mode, scrolloff).

#### Indentation in chezmoi templates

`.tmpl` files mix two languages, so two indentation rules coexist per file.
EditorConfig can only express **one width per file**, so it sets the *content*
width (rule 2 below); the *directive* width (rule 1) is what it cannot express
and is enforced by the indent-audit module instead:

1. **Go template directives** (lines that are entirely `{{ ... }}`) indent in
   **2-space steps, one per template nesting depth** — each enclosing
   `if`/`range`/`with` adds a level, `else`/`end` sit at the parent level, and
   comment directives (`{{ /* ... */ }}`) align with the directive they precede.
2. **All other lines follow the underlying filetype's rules** — shell in a
   `.sh.tmpl` uses 4 spaces, TOML/JSON content uses 2. The base name decides the
   type (`dot_zshrc.tmpl` → zsh).

A glob must match the whole filename, so `[*.{sh,bash,zsh}]` never matches a
`.tmpl` name. `dot_editorconfig` therefore sets a `[*.tmpl]` default of 2, then
restores 4 for embedded shell with compound-extension sections
(`[*.{sh,bash,zsh}.tmpl]` and a by-name `[dot_zshrc.tmpl]`) placed **after**
`[*.tmpl]` so they win (EditorConfig applies matching sections top-to-bottom,
last wins).

Chezmoi source files are detected and highlighted by **`chezlight.nvim`**
(`lua/plugins/chezlight.lua`, installed from
`ssh://git@codeberg.org/norville/chezlight.nvim.git`). It works in any dir with a
`.chezmoiroot` (the chezmoi clone and any other checkout), resolves each source file to
its target name (`dot_zshrc.tmpl` → `.zshrc` → `zsh`) and gives templates the compound
filetype `<base>.chezmoitmpl`, e.g. `sh.chezmoitmpl` or `zsh.chezmoitmpl`. Templates are
highlighted with the `gotmpl` treesitter parser, with the base language injected into the
text around the directives, so neither parser sees the other's syntax; bases without a
parser fall back to regex syntax plus a template layer. `lua/plugins/lang.lua` installs the
parsers the repo's templates need (`gotmpl`, `zsh`, `git_config`, `gitignore`,
`ssh_config`, `kitty`, on top of LazyVim's), and the spec's `init` maps two target names
Neovim doesn't know (`brewfile` → ruby, Zed's `*.json` → jsonc).

Terminals have no Codeberg key of their own: accept Codeberg's host key once in a session
with the agent forwarded (`ssh -T git@codeberg.org`). Until then lazy.nvim can't clone
chezlight there (the rest of the config still loads), and afterwards it updates only while
an agent is forwarded; `bdb_update.sh`'s `Lazy! sync` tolerates the failure (`|| true`).

The compound filetype also keeps language servers off template source: bashls is
registered for `sh`/`bash`/`zsh` only, so it attaches to real scripts but skips the
compound-filetype templates — no shellcheck parse errors on `{{ ... }}`,
without disabling bashls anywhere. As a backstop for cases where bashls still
attaches to a template (e.g. one opened outside any source root, which gets
Neovim's generic `template` filetype), a repo-root **`.shellcheckrc`** suppresses
three groups of codes. It sits outside `home/`, so chezmoi never
manages it, and ShellCheck finds it by searching parent directories from any
script in the repo.

| Group | Codes | Why |
| --- | --- | --- |
| Template parse errors | `SC1009/1036/1054/1056/1072/1073/1083` | `{{ ... }}` is not valid shell |
| Unfollowable `source` | `SC1090`, `SC1091` | every script does `source "${HELPERS}"`, injected via `[scriptEnv]` and unknowable statically |
| Unparseable zsh | `SC1071` | ShellCheck has no zsh parser; `dot_zshrc.tmpl` and `dot_zsh/*.zsh` are skipped, not checked as bash |

The `SC1090`/`SC1091` entries replace the per-file
`# shellcheck disable=SC1090,SC1091` headers that scripts used to carry; **no
shell file in the repo contains a `# shellcheck` directive any more.** The cost
is that a misspelled *static* source path is no longer reported.

Raw templates are instead validated by rendering them first — **from a directory
outside the repo**, so this `.shellcheckrc` does not apply and every disabled
code is restored:

```bash
cd /tmp && chezmoi execute-template < <script> | shellcheck -
```

ShellCheck resolves the rc from the checked file's own directory, or from the
current directory when reading stdin; run the same pipeline from the repo root
and the disables silently apply, hiding real findings. Because conform
still sees the base filetype, its `shfmt` formatter is given a `condition` that
skips `.tmpl` files (`lua/plugins/indent-audit.lua`) so it cannot choke on
directives; `chezmoi_indent` (keyed on the `.tmpl` filename) still runs via
`<leader>cf`. Non-LSP diagnostics such as indent-audit are unaffected.

Alignment-style continuation lines (e.g. `&& cmp -s` chains aligned under
`if cmp`) are exempt from the unit check.

**Enforcement** lives in the Neovim config as a local module,
`dot_config/nvim/lua/indent-audit/` (wired up by `lua/plugins/indent-audit.lua`):

- `:IndentAudit` — reports violations as buffer diagnostics (directive depth,
  tabs, off-unit indents)
- `:IndentFix` — reindents directive lines; content lines are only flagged,
  never rewritten (alignment continuations are legal)
- `<leader>cf` in a `.tmpl` buffer — same fix via the conform.nvim formatter
  `chezmoi_indent` (manual only; format-on-save is disabled)

### Why a Source-Only `sddm/` Directory?

Chezmoi targets `~/`. System-level files in `/etc/` and `/usr/share/` cannot be deployed
directly. The chosen pattern:

1. Store source in `sddm/` at the repo root (not `dot_config/`)
2. Exclude from home deployment via `.chezmoiignore`: `sddm/`
3. Deploy via `run_onchange_after_06-install-sddm.sh.tmpl` using `sudo install` (workstation only)
4. Embed text files as heredocs so their content hash drives change detection
5. Use `{{ include "…" | sha256sum }}` for binary files (background.jpg, tracked in git)

### Why the fastfetch Banner Runs from `~/.zshrc`

fastfetch's Shell module identifies the shell by walking up the process tree, but it **skips a
non-interactive `-c` wrapper** (`sh -c`, `zsh -c`) and attributes "Shell" to the next process up.
Run as `kitty → sh -c "fastfetch; exec zsh -l"`, fastfetch skips the wrapper and reports its
grandparent — kitty — as the shell (`Shell → kitty`). Making the wrapper interactive (`-ic`) does
not help; fastfetch skips any `-c` shell.

So the kitty welcome session (`kitty/sessions/welcome.kitty-session`) launches the login shell
directly with a marker — `launch --env KITTY_WELCOME=1 zsh -l` — and `~/.zshrc` runs fastfetch once
under that marker, then clears it. fastfetch's parent is then the interactive login zsh, so its
Shell module reports `zsh`, and no stray `sh` remains in the process tree.

## Variable Scopes and Lifecycles

### Bootstrap-Only Variables

Scope: `bdb_bootstrap.sh` only. Not exported to chezmoi scripts.

| Variable | Example | Purpose |
|----------|---------|---------|
| `PLATFORM` | `Darwin`, `Linux` | OS type from `uname -s` |
| `DISTRO` | `macos`, `ubuntu`, `arch` | Distribution identifier |
| `BDB_LOG_FILE` | `bdb_log_20260601_143022.txt` | Bootstrap log path |

### Script Environment Variables

Scope: all `.chezmoiscripts/` files. Defined in `[scriptEnv]` in `.chezmoi.toml.tmpl`.

| Variable | Purpose |
|----------|---------|
| `HELPERS` | Absolute path to `bdb_helpers.sh` |

Hooks (`bdb_update.sh`) do not receive `[scriptEnv]` — they fall back to the
deployed helpers path (`~/.config/bdb/bdb_helpers.sh`).

## SSH Key Management

SSH public keys are managed as chezmoi templates that call `onepasswordRead` at apply time.
To prevent failures on machines where 1Password is not yet installed, all the keys are
wrapped in a guard in `.chezmoiignore`: they deploy on workstations only, and only once
`op` is on PATH. Terminals also have `op` (service account, for vault access), but
rendering the keys there would make every apply depend on `op` being signed in, and
their ssh config doesn't use them.

`norville_at_kasm` is host-scoped: the Kasm VM sits on minato's libvirt NAT network
(`192.168.122.0/24`), reachable only from minato, so both its key (a second
`.chezmoiignore` gate on `.chezmoi.hostname`) and its `Host kasm` stanza in
`private_config.tmpl` are deployed on minato only.

After `run_onchange_after_02` installs 1Password, a second `chezmoi apply` deploys the keys.

### Shared homelab host list

The homelab hosts are defined **once** as `sshHosts` in `.chezmoidata.toml`, and the
shared login/port live **once** as `user`/`port` in `.chezmoi.toml.tmpl`'s `[data]`.
Two files consume them so nothing is duplicated:

- `private_dot_ssh/private_config.tmpl` — a single `Host {{ .sshHosts | join " " }}` stanza
  with `Port {{ .port }}` / `User {{ .user }}`.
- `dot_config/yazi/vfs.toml.tmpl` — one `[sftp.<host>]` block per host
  (`{{ range .sshHosts }}`), each with the shared `user`/`port`.

yazi's VFS does **not** read `~/.ssh/config` and has no host inheritance, so the two
configs must be kept structurally in sync — hence the shared data. yazi authenticates
via the SSH agent (`$SSH_AUTH_SOCK`, pointed at the 1Password agent per-OS by
`~/.zshrc`), so no `identity_agent`/key path is hard-coded in `vfs.toml.tmpl`. To
add/remove a homelab host, edit `sshHosts` only.

### 1Password agent key order (`agent.toml`)

yazi's VFS can't pick an agent key either (no `IdentitiesOnly` equivalent; `key_file`
needs a private key on disk), so it offers **every** key in the agent, in the agent's
order. The homelab sshd allows only `MaxAuthTries 2`: with the homelab key in third
place, the server disconnected yazi after two rejected keys, and yazi reported
`Channel send error` (its debug log: `Could not reach the event loop`). Plain `ssh` is
unaffected because `IdentitiesOnly` + `IdentityFile` send only the matching key.

`dot_config/1Password/ssh/agent.toml` (workstations only, `.chezmoiignore`) fixes the
order. 1Password offers keys in the order of its `[[ssh-keys]]` sections, so the file
lists each key **by item**, `norville_at_chikyu` first, then the other `chikyu.lan` keys,
then the Git forge keys from `Private`. Per-vault entries are avoided on purpose: they
add a vault's keys oldest first, so a new key could slip ahead of the homelab key. The
file also acts as an allowlist, because once it exists, unlisted keys are not offered.
It is fully managed: 1Password's "Configure for SSH Agent" and hand edits are
overwritten on the next apply. 1Password reloads it without a restart (lock and unlock
once when the file is first created).

### Agent forwarding to terminals

`terminal` machines are headless dev boxes that workstations log in to over ssh/sftp.
They are listed in `.chezmoidata.toml` as `sshTerminals` (each must also be in
`sshHosts`), and on workstations `private_config.tmpl` renders a
`Host {{ .sshTerminals | join " " }}` stanza with `ForwardAgent yes`, so onward hops
from the terminal (GitHub, other homelab hosts) sign with the workstation's
1Password agent. Root on the remote host can use a forwarded agent while the session
is open, so the agent is forwarded **only** to listed hosts.

A terminal has no 1Password app or agent (only the `op` CLI, authenticated with a
service account), so its `.pub` files are never deployed (workstation-only gate). Its `~/.ssh/config` therefore drops `IdentitiesOnly` and every `IdentityFile`
line, and ssh offers each key in the forwarded agent in turn, in the workstation's
`agent.toml` order (see above). Homelab hops work because `norville_at_chikyu` is
offered first, which the homelab's `MaxAuthTries 2` requires. `~/.zshrc` keeps a valid forwarded `$SSH_AUTH_SOCK` as-is.

### NAS hosts without post-quantum key exchange

OpenSSH 10.1+ warns when a connection doesn't use a post-quantum key exchange. The
Synology NAS hosts (`.chezmoidata.toml` `sshLegacyKexHosts`) bundle an older sshd
that offers none, and it can't be upgraded separately from DSM. Their `Host`
stanza sets `WarnWeakCrypto no-pq-kex`, which turns off only that warning (all other
weak-crypto warnings stay on). `IgnoreUnknown WarnWeakCrypto` at the top of the
config keeps older clients (e.g. macOS's bundled ssh) from rejecting the option.
Remove a host from the list once its firmware ships a post-quantum-capable sshd.

> **Caveat — `user`/`port` require re-init.** They live in `.chezmoi.toml.tmpl`, which
> re-renders **only on `chezmoi init`**, not `apply`. With `missingkey=error`, any
> machine that has not re-run `chezmoi init` since these were added will fail
> `apply`/`diff` on the two files above with a missing-key error. Run `chezmoi init`
> once (config-only re-render; no scripts run) before the next `apply`. `sshHosts`
> alone (a `.chezmoidata.toml` value) needs no re-init.

## 1Password Service Account (terminals)

Terminals have no desktop, so they can't run the 1Password app, and `op` can't sign in
through app integration there. `02-install-1password` installs only the CLI on them, and
`op` authenticates with a **service account** (`OP_SERVICE_ACCOUNT_TOKEN`, op >= 2.18).
The token is never part of the repo or of chezmoi's state: it is provisioned by hand,
once per terminal.

**Setup (1Password.com, once per terminal):**

1. Use a dedicated vault for terminals, holding only the items they need. Grant it
   **read-only**. Service accounts can't reach personal vaults; the dedicated vault keeps
   the blast radius small.
2. Create one service account per terminal, named after the host, with an expiry if your
   plan offers one. One account per machine means a lost or retired terminal can be
   revoked alone, and the activity log shows which machine read what.
3. Save the token as an item in **your own** vault (not the terminals' vault), so a
   workstation's `op` can read it and the terminal can't read its own token.

**Deliver the token from a workstation.** It goes straight from 1Password into the file on
the terminal: it is never typed, saved on the workstation or kept in shell history.

```bash
op read 'op://<vault>/<item>/credential' | \
    ssh <host> 'umask 077; mkdir -p ~/.config/op && cat > ~/.config/op/sat'
```

`02-install-1password` prints this command, with the host filled in, on any terminal that
has no `~/.config/op/sat` yet. Re-run it to replace the token after re-creating the account.

**On the terminal:**

- `~/.config/op/sat` is mode 600 in a 700 directory. It is **not** managed by chezmoi
  (chezmoi would need the token to fetch the token) and must stay out of Syncthing
  folders and backups. A Pi has no TPM, so the file is protected by the account's
  permissions only — another reason for a read-only, single-vault service account.
- `~/.zsh/aliases.zsh` defines an `op` wrapper when that file exists. It hands the token
  to each `op` call (`OP_SERVICE_ACCOUNT_TOKEN="$(<~/.config/op/sat)" command op …`) and
  **never exports it**, so no other process (tmux, scripts, anything that dumps its
  environment) inherits it. Workstations have no `sat` file and keep app integration.
- Non-interactive scripts don't load `aliases.zsh`: pass the token inline the same way.
  Never `export OP_SERVICE_ACCOUNT_TOKEN` in a shell — a shell started from it (e.g. an
  editor or agent session) inherits the token in its environment.
- Keep `OP_CONNECT_HOST`/`OP_CONNECT_TOKEN` unset: they take precedence over the token.
- Check with `op user get --me` → `Type: SERVICE_ACCOUNT`, `State: ACTIVE`.
- Service accounts have hourly and daily rate limits: pass item IDs rather than names in
  scripts.

**Revoke** by deleting the terminal's service account on 1Password.com: the token stops
working immediately. Then delete `~/.config/op/sat` on the terminal.

The terminal's SSH keys don't depend on any of this: the 1Password-backed `.pub` files
deploy on workstations only, and terminals use the agent forwarded from the workstation
(see SSH Key Management).

## Error Handling

All scripts share a common lifecycle via `bdb_script_init` from `bdb_helpers.sh`,
which sets up per-run logging, strict mode, and traps:

```bash
source "${HELPERS}"
bdb_script_init "${BASH_SOURCE[0]}"
# equivalent to: per-script log file + set -euo pipefail
#                + trap 'bdb_handle_error' ERR + trap 'bdb_cleanup' EXIT
```

`bdb_handle_error` captures the exit code, failed command, and line number, logs them,
and prints a user-friendly message. `bdb_cleanup` removes temp files and restores file
descriptors; it always succeeds.

Scripts that create temp directories extend the EXIT trap:

```bash
_TMP=$(mktemp -d)
trap 'rm -rf "$_TMP"; bdb_cleanup' EXIT
```

## Performance Considerations

- **Idempotent scripts**: Already-installed tools are detected and skipped, no reinstall.
- **`--needed` flag on pacman/paru**: Skip packages that are already up to date.
- **Zinit turbo mode**: Plugins load asynchronously after the shell prompt appears.
- **`lazy = true` default**: All custom Neovim plugins are lazy-loaded unless specified.
- **compinit cache**: `.zcompdump` is only regenerated once per day.

## Security Considerations

- Secrets are never stored in the repository. SSH keys are populated at apply time via `onepasswordRead`.
- Terminals' 1Password service account token lives only in `~/.config/op/sat` (mode 600, pushed from a workstation, not managed by chezmoi) and is passed to `op` per call, never exported.
- `private_` prefix on SSH key files ensures `chmod 600` on deployment.
- `allow_remote_control` is **not** enabled in Kitty — no remote control socket exposed.
- External resources are downloaded over HTTPS; content hashes are tracked by chezmoi.

## Common Workflows

### Adding a New App Configuration

1. Create `dot_config/<app>/` in the source directory
2. Add a `.chezmoiignore` gate if the app is not for all machines
3. If themes or plugins are downloadable: add an entry to `.chezmoiexternal.toml.tmpl`
   (e.g. yazi's `yatline.yazi`/`git.yazi` are fetched there as `git-repo`/`archive`,
   not via `ya pkg`, so a fresh workstation gets them on `chezmoi apply`)
4. Commit with `feat: track <app> configuration`

### Adding a System-Level File (e.g. new `/etc/` config)

1. Add the source file under `sddm/etc/` (or create a new source-only dir)
2. Add a `sha256sum` comment for the file to the header of the deploy script
3. Add a `cat > "$_TMP/file"` heredoc block
4. Add a `cmp -s "$_TMP/file" /target/path` condition to the idempotency check
5. Add a `sudo install -m MODE "$_TMP/file" /target/path` to the deploy block

### Adding a New Core Package

1. Add an entry to `.chezmoidata.toml` with `name`, `managers`, and `machines`
2. The install script and Brewfile pick it up automatically on next render (on macOS the Brewfile hash embedded in `00-install-core` re-runs it)
3. Commit with `feat: add <package> to package matrix`

### Adding a New Optional Package (prompted install)

1. Create `run_onchange_after_NN-install-<pkg>.sh.tmpl`
2. Start with a `bdb_has_cmd` idempotency check
3. Add `bdb_ask` prompt before installing
4. Commit with `feat: add <package> install script`

### Adding a New SSH Key

1. Store the key in 1Password
2. Add `private_dot_ssh/private_<name>.pub.tmpl` using `onepasswordRead`
3. Add the SSH config stanza to `private_dot_ssh/private_config.tmpl`
4. Add the target path to the 1Password guard in `.chezmoiignore`
5. Add an `[[ssh-keys]]` entry to `dot_config/1Password/ssh/agent.toml`, or the agent
   won't offer the key. Keep `norville_at_chikyu` first (homelab `MaxAuthTries 2`).
6. Commit all four files together

### Adding a Homelab Host

1. Add the hostname to `sshHosts` in `.chezmoidata.toml` (the only edit needed)
2. Both `private_dot_ssh/private_config.tmpl` and `dot_config/yazi/vfs.toml.tmpl` pick it up
   on next render — no per-host edits
3. Hosts share `user`/`port` and the `norville_at_chikyu.pub` key; a host needing a
   different login/port/key is not a `sshHosts` member — give it its own stanza
4. If the host is a `terminal` machine (headless dev box you log in to), also add it
   to `sshTerminals`: it is then detected as `terminal` at its next `chezmoi init`, and
   workstations forward their agent to it. Never add other hosts there
5. Commit with `feat(ssh): add <host> to homelab hosts`

### Updating the Keybinding Cheatsheets

`home/Pictures/Cheatsheets/*.png` (deployed to `~/Pictures/Cheatsheets`) is generated —
never edit the PNGs. After changing any keybinding source (kitty `map`, niri
`keybinds.kdl`, Neovim `keys`/`keymap.set`, a yazi `keymap.toml`, lazygit `keybinding:`,
btop `vim_keys`/`presets`, Noctalia `[keybinds]`/session actions, delta `navigate`):

```bash
tools/cheatsheets/generate.sh                 # all sheets
tools/cheatsheets/generate.sh kitty niri      # only some
```

It renders the dotfiles from the **source** with `chezmoi archive` (no apply needed),
takes defaults from the installed tools or their version-pinned docs, and writes PNGs
into the source tree. Commit them with the keybinding change. Three curated tables in
`build.py` (less keys, git `add -p` keys, Noctalia launcher keys) have no machine-readable
source — the build warns when the installed version moves past the one they record.

### Debugging Installation Issues

```bash
# Find the most recent log
ls -lt ~/.cache/chezmoi/*.log | head -3

# Scan for errors
grep -i "error\|exit code" ~/.cache/chezmoi/*.log

# Check chezmoi health
chezmoi doctor
chezmoi verify
chezmoi diff
```
