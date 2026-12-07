#!/usr/bin/env bash
# =============================================================================
# BDB Bootstrap — Bassa's Dotfiles Bootstrapper
# =============================================================================
# Installs chezmoi and syncs dotfiles across machines and operating systems.
#
# Supported Systems:
# - macOS (Intel and Apple Silicon)
# - Linux: Arch, CachyOS, Debian, Ubuntu, Fedora, Rocky Linux
#
# Usage:
#   bash -c "$(curl -fsSL https://raw.githubusercontent.com/norville/dotfiles/main/home/dot_config/bdb/bdb_bootstrap.sh)"
#   bash -c "$(wget -qO- https://raw.githubusercontent.com/norville/dotfiles/main/home/dot_config/bdb/bdb_bootstrap.sh)"
#   ./bdb_bootstrap.sh
#
# Repository: https://github.com/norville/dotfiles
# =============================================================================

# =============================================================================
# GLOBAL CONFIGURATION
# =============================================================================

readonly GITHUB_USER="norville"
readonly GITHUB_REPO="dotfiles"
readonly CHEZMOI_BRANCH="main"

# Not readonly — must be unset-able during cleanup (bdb_cleanup uses unset -v)
BDB_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BDB_HELPERS="${BDB_SCRIPT_DIR}/bdb_helpers.sh"
BDB_HELPERS_URL="https://raw.githubusercontent.com/${GITHUB_USER}/${GITHUB_REPO}/${CHEZMOI_BRANCH}/home/dot_config/bdb/bdb_helpers.sh"

# Not readonly — bdb_init_logging re-exports it; .txt distinguishes bootstrap
# logs from chezmoi script logs (.log)
BDB_LOG_FILE="${BDB_SCRIPT_DIR}/bdb_log_$(date +%Y%m%d_%H%M%S).txt"

BDB_TEMP_FILES=""

readonly LSB_RELEASE_PATH="/etc/os-release"

# =============================================================================
# HELPER FUNCTION LOADING
# =============================================================================

# Load bdb_helpers.sh from the local repo or download it from GitHub.
# Must succeed before any bdb_* function is called.
load_helpers() {
    local helpers_exist=false
    local was_downloaded=false

    if [[ -f "${BDB_HELPERS}" ]]; then
        helpers_exist=true
        echo "[INFO] Using local helper functions from ${BDB_HELPERS}"
    else
        echo "[INFO] Downloading helper functions from ${BDB_HELPERS_URL}"

        if command -v curl >/dev/null 2>&1; then
            if curl -fsSL "${BDB_HELPERS_URL}" -o "${BDB_HELPERS}"; then
                helpers_exist=true
                was_downloaded=true
            fi
        elif command -v wget >/dev/null 2>&1; then
            if wget -qO "${BDB_HELPERS}" "${BDB_HELPERS_URL}"; then
                helpers_exist=true
                was_downloaded=true
            fi
        else
            echo "[ERROR] Neither curl nor wget is available. Cannot download helpers." >&2
            exit 1
        fi

        if [[ "$was_downloaded" == true ]]; then
            BDB_TEMP_FILES="${BDB_TEMP_FILES} ${BDB_HELPERS}"
            echo "[INFO] Helper file will be removed on exit"
        fi
    fi

    if [[ "$helpers_exist" != true ]] || [[ ! -f "${BDB_HELPERS}" ]]; then
        echo "[ERROR] Failed to obtain helper functions from ${BDB_HELPERS_URL}" >&2
        exit 1
    fi

    source "${BDB_HELPERS}"
}

load_helpers

# =============================================================================
# SYSTEM DETECTION FUNCTIONS
# =============================================================================

detect_os() {
    local platform distro arch

    bdb_action "Detecting system"

    platform="$(uname -s)"
    arch="$(uname -m)"

    case "${platform}" in
    Darwin)
        distro="macos"
        ;;
    Linux)
        if [[ -f "${LSB_RELEASE_PATH}" ]]; then
            distro="$(grep -E '^ID=' "${LSB_RELEASE_PATH}" | cut -d'=' -f2 | tr -d '"' | tr '[:upper:]' '[:lower:]')"

            # Fall back to ID_LIKE for derivatives (e.g. Pop!_OS has ID_LIKE=ubuntu)
            if [[ -z "${distro}" ]]; then
                distro="$(grep -E '^ID_LIKE=' "${LSB_RELEASE_PATH}" | cut -d'=' -f2 | tr -d '"' | awk '{print $1}' | tr '[:upper:]' '[:lower:]')"
            fi
        else
            distro="unknown"
        fi
        ;;
    *)
        bdb_error "Unsupported operating system: ${platform}"
        return 1
        ;;
    esac

    bdb_var "Platform" "${platform}"
    bdb_var "Distribution" "${distro}"
    bdb_var "Architecture" "${arch}"

    export PLATFORM="${platform}"
    export DISTRO="${distro}"
    export ARCH="${arch}"
    return 0
}

# =============================================================================
# SYSTEM UPDATE
# =============================================================================
# Package updates are implemented once in bdb_update_packages (bdb_helpers.sh),
# shared with the chezmoi update hook (~/.config/bdb/bdb_update.sh).

update_system() {
    if ! bdb_ask "Update the system now"; then
        bdb_warn "Skipping system update"
        return 0
    fi

    if [[ "${DISTRO}" == "macos" ]]; then
        # Homebrew is not installed yet at this stage — update the OS itself;
        # brew packages are kept current later by the chezmoi update hook.
        bdb_exec "Updating macOS system" sudo softwareupdate --install --recommended
    else
        bdb_update_packages
    fi

    bdb_success "System updated successfully"
}

# =============================================================================
# DEPENDENCY INSTALLATION FUNCTIONS
# =============================================================================

# -----------------------------------------------------------------------------
# Arch / CachyOS / Fedora / Rocky — git and chezmoi from native repos
# -----------------------------------------------------------------------------
install_deps_native() {
    local packages_to_install=()

    if bdb_test_cmd "git"; then
        bdb_success "Git already installed"
    else
        packages_to_install+=("git")
    fi

    if bdb_test_cmd "chezmoi"; then
        bdb_success "Chezmoi already installed"
    else
        packages_to_install+=("chezmoi")
    fi

    [[ ${#packages_to_install[@]} -eq 0 ]] && return 0

    if bdb_has_cmd "pacman"; then
        # --needed: skip reinstall if already up to date
        bdb_exec "Installing dependencies (pacman)" sudo pacman -S --needed --noconfirm "${packages_to_install[@]}"
    else
        bdb_exec "Installing dependencies (dnf)" sudo dnf install -y "${packages_to_install[@]}"
    fi
}

# -----------------------------------------------------------------------------
# Raspberry Pi OS is Debian on ARM. We keep it snap-free (no snapd), matching
# the dotfiles' .isRPi path, and install chezmoi from its official arm64 .deb
# (via bdb_install_chezmoi_deb in bdb_helpers.sh — the same helper the update
# hook uses to keep the binary current). (nvim/lazygit/rustup come from apt
# later, in 00-install-core.)
# -----------------------------------------------------------------------------
_bdb_is_rpi() {
    [[ -r /etc/os-release ]] || return 1
    [[ "$(. /etc/os-release && echo "${ID:-}")" == "debian" ]] || return 1
    case "$(uname -m)" in
        aarch64 | arm64 | armv7l | armv6l | arm) return 0 ;;
        *) return 1 ;;
    esac
}

# -----------------------------------------------------------------------------
# Debian / Ubuntu — git via apt; chezmoi via snap (--classic) on non-RPi,
# avoiding a remote script piped into a shell. Follows the official Debian snap
# guide: https://snapcraft.io/docs/tutorials/install-the-daemon/debian/
# Raspberry Pi takes the snap-free branch above (chezmoi from its .deb).
# -----------------------------------------------------------------------------
install_deps_apt() {
    local packages_to_install=()

    # git (and curl, needed to fetch the chezmoi .deb on RPi) are required on all
    # apt machines.
    if bdb_test_cmd "git"; then
        bdb_success "Git already installed"
    else
        packages_to_install+=("git")
    fi

    if _bdb_is_rpi; then
        # --- Raspberry Pi: snap-free; chezmoi from its official .deb ---
        if ! bdb_test_cmd "curl"; then
            packages_to_install+=("curl")
        fi
        if [[ ${#packages_to_install[@]} -gt 0 ]]; then
            bdb_exec "Installing dependencies" sudo apt-get install -y "${packages_to_install[@]}"
        fi
        # Idempotent: installs when absent, no-ops when already current.
        bdb_install_chezmoi_deb
        return
    fi

    # --- Other Debian / Ubuntu: snapd + chezmoi via snap ---
    local snapd_freshly_installed=false
    if bdb_test_cmd "snap"; then
        bdb_success "Snapd already installed"
    else
        packages_to_install+=("snapd")
        snapd_freshly_installed=true
    fi

    if [[ ${#packages_to_install[@]} -gt 0 ]]; then
        bdb_exec "Installing dependencies" sudo apt-get install -y "${packages_to_install[@]}"
    fi

    # After a fresh snapd install, snap core must be installed to bring the
    # snapd daemon to its latest version before other snaps are added
    if [[ "${snapd_freshly_installed}" == true ]]; then
        bdb_exec "Installing snap core" sudo snap install core
    fi

    if bdb_test_cmd "chezmoi"; then
        bdb_success "Chezmoi already installed"
    else
        bdb_exec "Installing chezmoi via snap" sudo snap install chezmoi --classic
    fi
}

# -----------------------------------------------------------------------------
# macOS
# -----------------------------------------------------------------------------

# Put brew on PATH for the rest of this run. The prefix differs between Apple
# Silicon (/opt/homebrew) and Intel (/usr/local). No-op if neither exists.
_bdb_load_brew_env() {
    local prefix
    for prefix in /opt/homebrew /usr/local; do
        if [[ -x "${prefix}/bin/brew" ]]; then
            eval "$("${prefix}/bin/brew" shellenv)"
            _bdb_log INFO "Loaded Homebrew environment from ${prefix}"
            return 0
        fi
    done
}

install_deps_macos() {
    # --- Step 1: Xcode Command Line Tools ---
    # Provides gcc, make, git, etc. — required before Homebrew can be installed.

    bdb_action "Checking Xcode Command Line Tools"

    if xcode-select -p &>/dev/null; then
        bdb_success "Xcode Command Line Tools already installed"
    else
        bdb_warn "Xcode Command Line Tools not installed"

        # Install headlessly via softwareupdate — the same method Homebrew's
        # installer uses. Avoids the interactive `xcode-select --install` GUI
        # (dialog + license click) and the busy-wait loop that follows it.
        # The placeholder file makes softwareupdate list the CLT package.
        local clt_placeholder="/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress"
        sudo touch "${clt_placeholder}"

        local clt_label
        clt_label="$(softwareupdate -l 2>/dev/null | grep -B1 'Command Line Tools' |
            awk -F'*' '/^ *\*/ {print $2}' | sed -e 's/^ *Label: //' -e 's/^ *//' |
            sort -V | tail -n1)"

        if [[ -n "${clt_label}" ]]; then
            bdb_exec "Installing Xcode Command Line Tools" sudo softwareupdate -i "${clt_label}"
            sudo rm -f "${clt_placeholder}"
            bdb_success "Xcode Command Line Tools installed"
        else
            # Fallback: no CLT label found (rare) — use the interactive installer.
            sudo rm -f "${clt_placeholder}"
            bdb_warn "Could not find a Command Line Tools update; falling back to GUI installer"
            bdb_exec "Installing Xcode Command Line Tools" xcode-select --install
            bdb_action "Waiting for Xcode installation to complete"
            until xcode-select -p &>/dev/null; do
                sleep 5
            done
            bdb_success "Xcode Command Line Tools installed"
        fi
    fi

    # --- Step 2: Homebrew ---

    bdb_action "Checking Homebrew"

    # brew may be installed but not on PATH yet: a shell opened before the
    # dotfiles' .zshrc exists does not add /opt/homebrew/bin. Load its
    # environment from the known prefixes before deciding it is missing.
    if ! bdb_has_cmd "brew"; then
        _bdb_load_brew_env
    fi

    if bdb_has_cmd "brew"; then
        bdb_success "Homebrew already installed"
        bdb_exec "Updating Homebrew" brew update
        bdb_exec "Upgrading Homebrew packages" brew upgrade
    else
        bdb_warn "Homebrew not installed"

        # Download the installer to a file and run that, rather than passing
        # its whole source as a `bash -c` argument — bdb_exec logs the command
        # line, which would dump ~1,250 lines of installer code into the log.
        local brew_installer
        brew_installer="$(mktemp)"
        BDB_TEMP_FILES="${BDB_TEMP_FILES} ${brew_installer}"
        bdb_exec "Downloading Homebrew installer" \
            curl -fsSL -o "${brew_installer}" https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh

        # NONINTERACTIVE=1 skips the installer's "Press RETURN to continue"
        # prompt and makes its own CLT check headless (no GUI fallback).
        bdb_exec "Installing Homebrew" env NONINTERACTIVE=1 /bin/bash "${brew_installer}"

        _bdb_load_brew_env
        if ! bdb_has_cmd "brew"; then
            bdb_error "Homebrew installed but brew was not found in /opt/homebrew or /usr/local"
            return 1
        fi

        bdb_success "Homebrew installed"
    fi

    # --- Step 3: Git ---

    if bdb_test_cmd "git"; then
        bdb_success "Git already installed"
    else
        bdb_exec "Installing git via Homebrew" brew install git
    fi

    # --- Step 4: Chezmoi ---

    if bdb_test_cmd "chezmoi"; then
        bdb_success "Chezmoi already installed"
    else
        bdb_exec "Installing chezmoi via Homebrew" brew install chezmoi
    fi
}

install_dependencies() {
    case "${DISTRO}" in
    arch | cachyos | fedora | rocky)
        install_deps_native
        ;;
    debian | ubuntu)
        install_deps_apt
        ;;
    macos)
        install_deps_macos
        ;;
    *)
        bdb_error "Unsupported distribution for dependency installation: ${DISTRO}"
        return 1
        ;;
    esac

    # /snap/bin is not on PATH by default in a fresh Debian/Ubuntu session;
    # add it so the chezmoi snap is visible for the rest of this script run.
    if [[ -d "/snap/bin" ]] && [[ ":${PATH}:" != *":/snap/bin:"* ]]; then
        export PATH="/snap/bin:${PATH}"
        _bdb_log INFO "Added /snap/bin to PATH"
    fi

    if ! bdb_test_cmd "chezmoi"; then
        bdb_error "Chezmoi installation failed"
        return 1
    fi

    bdb_success "Dependencies installed successfully"
}

# =============================================================================
# DOTFILES INITIALIZATION
# =============================================================================

init_dotfiles() {
    bdb_begin_section "Dotfiles Installation"

    bdb_info "Ready to clone dotfiles and apply configuration"
    bdb_var "Repository" "${GITHUB_USER}/${GITHUB_REPO}"
    bdb_var "Branch" "${CHEZMOI_BRANCH}"

    if ! bdb_ask "Clone dotfiles from ${GITHUB_USER}/${GITHUB_REPO} and apply now"; then
        bdb_warn "Dotfile initialization skipped"
        bdb_info "Run this command when ready:"
        bdb_info "  chezmoi init --branch ${CHEZMOI_BRANCH} --apply ${GITHUB_USER}"
        bdb_end_section
        return 0
    fi

    # init renders .chezmoi.toml.tmpl. Machine-type detection there no longer
    # prompts, but init stays on the terminal (fd 3) rather than in bdb_exec's
    # log pipe: chezmoi writes any interactive prompt (and its raw-mode echo)
    # to stdout, which the pipe would swallow, and a failed render (e.g. an
    # unsupported distro) must show its message. apply runs the install
    # scripts and is logged.
    bdb_action "Initializing chezmoi with dotfiles"
    if chezmoi init --branch "${CHEZMOI_BRANCH}" "${GITHUB_USER}" >&3 2>&3 &&
        bdb_exec "Applying dotfiles configuration" chezmoi apply; then
        bdb_success "Dotfiles cloned and applied successfully"
    else
        bdb_error "Failed to initialize dotfiles"
        bdb_info "You can try manually with:"
        bdb_info "  chezmoi init --branch ${CHEZMOI_BRANCH} ${GITHUB_USER}"
        bdb_info "  chezmoi apply"
        bdb_end_section
        return 1
    fi

    bdb_end_section
}

# =============================================================================
# MAIN BOOTSTRAP FUNCTION
# =============================================================================

bdb_bootstrap() {
    # --- Welcome ---

    bdb_begin_section "Bassa's Dotfiles Bootstrapper (BDB)"
    bdb_info "This script will set up your system with dotfiles from GitHub"
    bdb_var "Repository" "https://github.com/${GITHUB_USER}/${GITHUB_REPO}"
    bdb_end_section

    # --- Sudo Privileges ---
    # Request early and keep alive so the password is only prompted once.

    bdb_action "Requesting administrator privileges"
    if bdb_has_cmd "sudo"; then
        sudo -v
        bdb_success "Administrator privileges granted"

        # Background loop refreshes sudo timestamp every 60 seconds.
        # kill -0 "$$" exits automatically when the parent script ends.
        while true; do
            sudo -n true
            sleep 60
            kill -0 "$$" 2>/dev/null || exit
        done 2>/dev/null &
    else
        bdb_warn "sudo not available, some operations may fail"
    fi

    # --- System Detection ---

    bdb_begin_section "System Detection"
    detect_os || exit 1
    bdb_end_section

    # --- System Update ---

    bdb_begin_section "System Update"
    update_system || exit 1
    bdb_end_section

    # --- Dependency Installation ---

    bdb_begin_section "Installing Dependencies"
    install_dependencies || exit 1
    bdb_end_section

    # --- Dotfiles ---

    init_dotfiles || exit 1

    # --- Done ---

    bdb_begin_section "Bootstrap Complete"
    bdb_success "Bootstrap process completed successfully"
    bdb_var "Log file" "${BDB_LOG_FILE}"
    bdb_info "Please log out and log back in to load your dotfiles"
    bdb_end_section

    return 0
}

# =============================================================================
# SCRIPT INITIALIZATION
# =============================================================================

set -euo pipefail

trap 'bdb_handle_error' ERR
trap 'bdb_cleanup' EXIT

bdb_init_logging "${BDB_LOG_FILE}"

# =============================================================================
# START BOOTSTRAP
# =============================================================================

bdb_bootstrap

exit 0
