#!/usr/bin/env bash
# ==============================================================================
# bootstrap.sh
# Purpose: Idempotent bootstrap for Declarative Nix & Home Manager across machines
# Targets: WSL2 (Ubuntu), CachyOS / Arch Linux, macOS (Darwin)
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ACTION="switch"
INSTALL_HOST_DEPS=false
INSTALL_OFFICE=false
UNINSTALL_OFFICE=false
INSTALL_LLM=false
INSTALL_HERDR=false
NODE_ROLE="${NODE_ROLE:-}"
FORCE_TAKEOVER="${FORCE_TAKEOVER:-false}"
PURGE_CONTROL_PLANE="${PURGE_CONTROL_PLANE:-false}"
ENABLE_TS_METRICS=false
TARGET_OVERRIDE=""
CLEANUP_MODE="prompt" # options: "prompt", "auto", "skip"

# Parse arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run|--build)
      ACTION="build"
      shift
      ;;
    --with-host-deps|--host-deps|--all)
      INSTALL_HOST_DEPS=true
      shift
      ;;
    --with-llm|--llm)
      INSTALL_LLM=true
      shift
      ;;
    --with-herdr|--herdr)
      INSTALL_HERDR=true
      shift
      ;;
    --with-office|--office)
      INSTALL_OFFICE=true
      shift
      ;;
    --uninstall-office)
      UNINSTALL_OFFICE=true
      shift
      ;;
    --clean|--cleanup)
      CLEANUP_MODE="auto"
      shift
      ;;
    --no-cleanup|--skip-cleanup)
      CLEANUP_MODE="skip"
      shift
      ;;
    --profile)
      TARGET_OVERRIDE="$2"
      shift 2
      ;;
    --role)
      NODE_ROLE="${2:?--role requires 'control-plane' or 'worker'}"
      shift 2
      ;;
    --force-takeover)
      FORCE_TAKEOVER="true"
      shift
      ;;
    --purge-control-plane)
      PURGE_CONTROL_PLANE="true"
      shift
      ;;
    --with-tailscale-metrics)
      ENABLE_TS_METRICS=true
      shift
      ;;
    -h|--help)
      echo "Usage: ./bootstrap.sh [OPTIONS] [PROFILE]"
      echo ""
      echo "Options:"
      echo "  --build, --dry-run          Build the Home Manager generation without activating it"
      echo "  --with-host-deps, --all     Install host system prerequisites (Podman, port 80 sysctl, mkcert CA)"
      echo "  --with-llm, --llm           Launch local Ollama LLM inference service (https://ollama.localhost)"
      echo "  --with-herdr, --herdr       Install Herdr AI coding agent multiplexer & supervisor (hc)"
      echo "  --with-office, --office     Install local office suite (ONLYOFFICE Desktop Editors & Microsoft fonts)"
      echo "  --uninstall-office          Uninstall ONLYOFFICE Desktop Editors and Microsoft fonts"
      echo "  --role <control-plane|worker> Configure node role (v2.5 agentic lab: single control-plane or worker)"
      echo "  --force-takeover            Allow taking over control-plane role even if another Tailnet peer holds tag:control-plane"
      echo "  --purge-control-plane       With --role worker: also delete archived kanban.db, Hermes units, and control-plane volumes"
      echo "  --with-tailscale-metrics    Enable read-only Tailscale client metrics (tailscale web --readonly on <ts-ip>:5253)"
      echo "  --cleanup, --clean          Automatically clean up detected legacy artifacts after verification"
      echo "  --no-cleanup                Skip detection and cleanup of legacy deployment artifacts"
      echo "  --profile <name>            Manually specify profile (wsl, wsl-thsieh, cachyos, cachyos-thsieh01, darwin)"
      echo "  -h, --help                  Show this help message"
      exit 0
      ;;
    -*)
      echo "❌ Error: Unrecognized option '$1'"
      # If passed with a single hyphen like -herdr, suggest the double-hyphen equivalent
      if [[ "$1" =~ ^-[a-zA-Z0-9_-]{2,}$ ]]; then
        SUGGESTION="-${1}"
        case "$SUGGESTION" in
          --herdr|--with-herdr|--llm|--with-llm|--office|--with-office|--build|--dry-run|--all|--host-deps|--with-host-deps|--cleanup|--clean|--profile|--role|--force-takeover|--purge-control-plane|--with-tailscale-metrics|--help)
            echo "👉 Did you mean '$SUGGESTION'?"
            ;;
        esac
      fi
      echo "👉 Run './bootstrap.sh --help' for available options."
      exit 1
      ;;
    *)
      TARGET_OVERRIDE="$1"
      shift
      ;;
  esac
done

if [[ -n "$NODE_ROLE" && "$NODE_ROLE" != "control-plane" && "$NODE_ROLE" != "worker" ]]; then
  echo "❌ Error: Invalid --role '$NODE_ROLE'. Use 'control-plane' or 'worker'." >&2
  exit 1
fi

echo "==> ❄️  Starting Declarative Nix Environment Bootstrap..."

# 0. Optional: Install host system prerequisites (Podman, rootless sockets, sysctl, Tailscale)
install_host_dependencies() {
  echo "==> Setting up host system prerequisites (Podman, container runtime & Tailscale)..."
  if [ "$(uname)" = "Darwin" ]; then
    if command -v brew >/dev/null 2>&1; then
      echo "==> Installing podman, podman-compose, and tailscale via Homebrew..."
      brew install podman podman-compose tailscale
      brew install --cask font-hack-nerd-font 2>/dev/null || true
      if ! podman machine list 2>/dev/null | grep -q "Running"; then
        echo "==> Initializing Podman Machine on macOS..."
        if ! podman machine list 2>/dev/null | grep -q "podman-machine-default"; then
          podman machine init
        fi
        podman machine start
      fi
    else
      echo "⚠️ Warning: Homebrew not found. Please install Homebrew to install Podman on macOS."
    fi
  elif command -v pacman >/dev/null 2>&1; then
    echo "==> Synchronizing pacman databases and installing podman, podman-compose, tailscale, krdp & ttf-hack-nerd..."
    if ! sudo pacman -Sy --needed --noconfirm podman podman-compose tailscale krdp ttf-hack-nerd; then
      echo "⚠️ Pacman download failed (stale mirrors or database). Refreshing mirrorlist and retrying..."
      if command -v cachyos-rate-mirrors >/dev/null 2>&1; then
        sudo cachyos-rate-mirrors || true
      elif command -v rate-mirrors >/dev/null 2>&1; then
        sudo rate-mirrors arch | sudo tee /etc/pacman.d/mirrorlist || true
      fi
      sudo pacman -Syy --needed --noconfirm podman podman-compose tailscale krdp ttf-hack-nerd
    fi
    fc-cache -f >/dev/null 2>&1 || true
  elif command -v apt-get >/dev/null 2>&1; then
    echo "==> Installing podman, podman-compose, and tailscale..."
    sudo apt-get update -y
    sudo apt-get install -y podman podman-compose
    if ! command -v tailscale >/dev/null 2>&1; then
      curl -fsSL https://tailscale.com/install.sh | sh || true
    fi
  fi

  # Linux & WSL: Enable user-level Podman socket and unprivileged ports
  if [ "$(uname)" != "Darwin" ]; then
    echo "==> Enabling rootless Podman user systemd socket..."
    systemctl --user enable --now podman.socket 2>/dev/null || true

    if command -v sysctl >/dev/null 2>&1; then
      echo "==> Enabling unprivileged port binding (port 80 & 443 for Traefik)..."
      if [ -w /etc/sysctl.d ]; then
        echo "net.ipv4.ip_unprivileged_port_start=80" > /etc/sysctl.d/99-podman-ports.conf 2>/dev/null || true
        sysctl --system >/dev/null 2>&1 || true
      elif command -v sudo >/dev/null 2>&1; then
        echo "net.ipv4.ip_unprivileged_port_start=80" | sudo tee /etc/sysctl.d/99-podman-ports.conf >/dev/null 2>&1 || true
        sudo sysctl --system >/dev/null 2>&1 || true
      fi
    fi
  fi
}

# 0.5. Optional: Install local office suite (ONLYOFFICE Desktop Editors & Microsoft TrueType fonts)
install_office_suite() {
  echo "==> Setting up local office suite (ONLYOFFICE Desktop Editors & Microsoft TrueType fonts)..."
  if [ "$(uname)" = "Darwin" ]; then
    if command -v brew >/dev/null 2>&1; then
      echo "==> Installing ONLYOFFICE via Homebrew Cask..."
      brew install --cask onlyoffice font-microsoft-office 2>/dev/null || brew install --cask onlyoffice
    else
      echo "⚠️ Homebrew not found. Please install ONLYOFFICE manually on macOS."
    fi
  elif command -v pacman >/dev/null 2>&1; then
    if command -v paru >/dev/null 2>&1; then
      echo "==> Installing ONLYOFFICE & Microsoft TrueType fonts via paru..."
      paru -S --needed --noconfirm --skipreview onlyoffice-bin ttf-ms-fonts
    elif command -v yay >/dev/null 2>&1; then
      echo "==> Installing ONLYOFFICE & Microsoft TrueType fonts via yay..."
      yay -S --needed --noconfirm onlyoffice-bin ttf-ms-fonts
    else
      echo "==> Installing onlyoffice-bin via pacman..."
      sudo pacman -S --needed --noconfirm onlyoffice-bin
      echo "👉 Tip: Install paru or yay to automatically install ttf-ms-fonts from AUR."
    fi
    # Refresh font cache so new Microsoft fonts are immediately available
    if command -v fc-cache >/dev/null 2>&1; then
      echo "==> Refreshing system font cache (fc-cache)..."
      fc-cache -f >/dev/null 2>&1 || true
    fi
    echo "🎉 ONLYOFFICE Desktop Editors and Microsoft fonts successfully installed!"
  elif command -v apt-get >/dev/null 2>&1; then
    echo "==> Setting up ONLYOFFICE and Microsoft Core fonts on Debian/Ubuntu..."
    echo ttf-mscorefonts-installer msttcorefonts/accepted-mscorefonts-eula select true | sudo debconf-set-selections 2>/dev/null || true
    sudo apt-get update -y
    sudo apt-get install -y ttf-mscorefonts-installer
    if command -v flatpak >/dev/null 2>&1; then
      flatpak install -y flathub org.onlyoffice.extra.DesktopEditors
    elif command -v snap >/dev/null 2>&1; then
      sudo snap install onlyoffice-desktopeditors
    else
      echo "👉 For ONLYOFFICE on Debian/Ubuntu, install via Flatpak or download the .deb from https://www.onlyoffice.com/download-desktop.aspx"
    fi
  fi
}

# 0.6. Optional: Uninstall local office suite
uninstall_office_suite() {
  echo "==> Uninstalling ONLYOFFICE Desktop Editors and Microsoft TrueType fonts..."
  if [ "$(uname)" = "Darwin" ]; then
    if command -v brew >/dev/null 2>&1; then
      brew uninstall --cask onlyoffice font-microsoft-office 2>/dev/null || brew uninstall --cask onlyoffice 2>/dev/null || true
    fi
  elif command -v pacman >/dev/null 2>&1; then
    if command -v paru >/dev/null 2>&1; then
      paru -R --noconfirm onlyoffice-bin ttf-ms-fonts 2>/dev/null || true
    else
      sudo pacman -R --noconfirm onlyoffice-bin 2>/dev/null || true
    fi
    command -v fc-cache >/dev/null 2>&1 && fc-cache -f >/dev/null 2>&1 || true
    echo "🎉 ONLYOFFICE and Microsoft fonts successfully uninstalled."
  elif command -v apt-get >/dev/null 2>&1; then
    command -v flatpak >/dev/null 2>&1 && flatpak uninstall -y org.onlyoffice.extra.DesktopEditors 2>/dev/null || true
    command -v snap >/dev/null 2>&1 && sudo snap remove onlyoffice-desktopeditors 2>/dev/null || true
    sudo apt-get remove -y ttf-mscorefonts-installer 2>/dev/null || true
  fi
}

# 0.7. Optional: Install Herdr AI Agent Multiplexer & Supervisor (hc)
setup_herdr_config() {
  mkdir -p "$HOME/.config/herdr"
  if [ -f "$SCRIPT_DIR/dotfiles/herdr/config.toml" ]; then
    if [ ! -f "$HOME/.config/herdr/config.toml" ]; then
      echo "==> Scaffolding initial Herdr configuration with Ctrl-a prefix (~/.config/herdr/config.toml)..."
      cp "$SCRIPT_DIR/dotfiles/herdr/config.toml" "$HOME/.config/herdr/config.toml"
    elif ! grep -q "prefix =" "$HOME/.config/herdr/config.toml" 2>/dev/null; then
      echo "==> Updating Herdr configuration with Ctrl-a prefix (~/.config/herdr/config.toml)..."
      cat << 'EOF' >> "$HOME/.config/herdr/config.toml"

[keys]
# Prefix key configured to Ctrl-a to avoid collision with Tmux's default Ctrl-b
prefix = "ctrl+a"
split_vertical = ["prefix+%", "prefix+v"]
split_horizontal = ["prefix+\"", "prefix+-"]
detach = ["prefix+d", "prefix+q"]
EOF
    fi
  fi
}

install_herdr() {
  echo ""
  echo "==> 🐾 Setting up Herdr AI agent multiplexer & supervisor runtime (hc)..."
  mkdir -p "$HOME/.local/bin"

  if command -v herdr >/dev/null 2>&1 || command -v hc >/dev/null 2>&1 || [ -x "$HOME/.local/bin/herdr" ] || [ -x "$HOME/.local/bin/hc" ]; then
    echo "✅ Herdr is already installed."
    setup_herdr_config
    return 0
  fi

  ARCH="$(uname -m)"
  OS="$(uname -s | tr '[:upper:]' '[:lower:]')"
  INSTALLED=false
  REPO="herdrdev/herdr"
  TARGET=""

  if [ "$OS" = "linux" ] && [ "$ARCH" = "x86_64" ]; then
    TARGET="linux-x86_64"
  elif [ "$OS" = "linux" ] && [ "$ARCH" = "aarch64" ]; then
    TARGET="linux-aarch64"
  elif [ "$OS" = "darwin" ] && [ "$ARCH" = "arm64" ]; then
    TARGET="macos-aarch64"
  elif [ "$OS" = "darwin" ] && [ "$ARCH" = "x86_64" ]; then
    TARGET="macos-x86_64"
  fi

  # 1. Attempt pre-compiled binary download from GitHub releases
  if [ -n "$TARGET" ] && command -v curl >/dev/null 2>&1; then
    echo "==> Checking for latest GitHub release binary (herdr-$TARGET)..."
    LATEST_TAG="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" 2>/dev/null | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/' || true)"
    if [ -n "$LATEST_TAG" ]; then
      DOWNLOAD_URL="https://github.com/$REPO/releases/download/$LATEST_TAG/herdr-${TARGET}"
      TMP_BIN="$(mktemp)"
      if curl -fsSL "$DOWNLOAD_URL" -o "$TMP_BIN" 2>/dev/null; then
        chmod +x "$TMP_BIN"
        if "$TMP_BIN" --version >/dev/null 2>&1; then
          mv "$TMP_BIN" "$HOME/.local/bin/herdr"
          ln -sf "$HOME/.local/bin/herdr" "$HOME/.local/bin/hc"
          INSTALLED=true
        fi
      fi
      rm -f "$TMP_BIN"
    fi
  fi

  # 2. Fallback to Cargo build if binary release wasn't found or failed
  if [ "$INSTALLED" = false ]; then
    if command -v cargo >/dev/null 2>&1; then
      echo "==> Building herdr from source via Cargo (fallback)..."
      if cargo install --git "https://github.com/$REPO" --root "$HOME/.local" 2>/dev/null; then
        INSTALLED=true
      fi
    fi
  fi

  # 3. Create convenient helper symlink
  if [ "$INSTALLED" = true ] || [ -f "$HOME/.local/bin/herdr" ] || [ -f "$HOME/.local/bin/herdr-core" ]; then
    [ -f "$HOME/.local/bin/herdr" ] && [ ! -f "$HOME/.local/bin/hc" ] && ln -sf "$HOME/.local/bin/herdr" "$HOME/.local/bin/hc"
    [ -f "$HOME/.local/bin/herdr-core" ] && [ ! -f "$HOME/.local/bin/hc" ] && ln -sf "$HOME/.local/bin/herdr-core" "$HOME/.local/bin/hc"
    setup_herdr_config
    echo "🎉 Herdr successfully installed into ~/.local/bin/ (accessible via 'herdr' or 'hc')."
    return 0
  else
    echo "❌ Error: Failed to download pre-compiled Herdr binary or compile via Cargo."
    echo "   To build manually: cargo install --git https://github.com/herdrdev/herdr"
    return 1
  fi
}

if [ "$UNINSTALL_OFFICE" = true ]; then
  uninstall_office_suite
  exit 0
fi

if [ "$INSTALL_HOST_DEPS" = true ]; then
  install_host_dependencies
fi

if [ "$INSTALL_OFFICE" = true ]; then
  install_office_suite
fi

# 1. Ensure Nix is installed and available in PATH
# Unset any inherited guard so profile scripts can re-export PATH if needed
unset __ETC_PROFILE_NIX_SOURCED 2>/dev/null || true

# Explicitly ensure multi-user and user nix profile bin directories are in PATH
if [ -d "/nix/var/nix/profiles/default/bin" ]; then
  export PATH="/nix/var/nix/profiles/default/bin:$PATH"
fi
if [ -d "$HOME/.nix-profile/bin" ]; then
  export PATH="$HOME/.nix-profile/bin:$PATH"
fi

# Source Nix profile for current execution session if present
if [ -f /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
  # shellcheck source=/dev/null
  . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
elif [ -f "$HOME/.nix-profile/etc/profile.d/nix.sh" ]; then
  # shellcheck source=/dev/null
  . "$HOME/.nix-profile/etc/profile.d/nix.sh"
elif [ -f /etc/profile.d/nix.sh ]; then
  # shellcheck source=/dev/null
  . /etc/profile.d/nix.sh
fi

if ! command -v nix >/dev/null 2>&1; then
  echo "==> Nix not found. Installing Nix via Determinate Systems Installer..."
  curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix | sh -s -- install --no-confirm \
    --extra-conf "trusted-users = root $USER @sudo @wheel" \
    --extra-conf "extra-substituters = https://cache.numtide.com" \
    --extra-conf "extra-trusted-public-keys = niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
  if [ -d "/nix/var/nix/profiles/default/bin" ]; then
    export PATH="/nix/var/nix/profiles/default/bin:$PATH"
  fi
  if [ -f /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
    . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
  fi
else
  echo "   ✓ Nix installation detected ($(command -v nix))."
fi

# 1.5. Ensure Nix Flakes and nix-command are enabled permanently
mkdir -p "$HOME/.config/nix"
if [ ! -f "$HOME/.config/nix/nix.conf" ] || ! grep -q "experimental-features" "$HOME/.config/nix/nix.conf"; then
  echo "experimental-features = nix-command flakes" >> "$HOME/.config/nix/nix.conf"
fi
export NIX_CONFIG="experimental-features = nix-command flakes"

# 1.52. Ensure administrative users and binary caches are trusted by the multi-user Nix daemon
setup_nix_daemon_trust() {
  local conf_file="/etc/nix/nix.conf"
  local custom_conf_file="/etc/nix/nix.custom.conf"

  # Only apply when a multi-user Nix daemon is present (e.g. Determinate Nix installer or NixOS/systemd daemon)
  if [ -e /nix/var/nix/daemon-socket/socket ] || [ -d "/etc/nix" ] || pgrep -x nix-daemon >/dev/null 2>&1 || pgrep -x determinate-nixd >/dev/null 2>&1; then
    # Dynamically verify if the current user SHOULD be trusted (belongs to administrative groups or has sudo access)
    local user_should_be_trusted=false
    if [ "$EUID" -eq 0 ] || groups 2>/dev/null | grep -qE '\b(sudo|wheel|admin)\b'; then
      user_should_be_trusted=true
    elif command -v sudo >/dev/null 2>&1; then
      if sudo -n true 2>/dev/null || ( [ -t 0 ] && sudo -v 2>/dev/null ); then
        user_should_be_trusted=true
      fi
    fi

    if [ "$user_should_be_trusted" = false ]; then
      return 0
    fi

    local current_conf=""
    if [ -f "$conf_file" ]; then
      current_conf="$(cat "$conf_file" 2>/dev/null || sudo -n cat "$conf_file" 2>/dev/null || true)"
    fi
    if [ -f "$custom_conf_file" ]; then
      current_conf="$current_conf $(cat "$custom_conf_file" 2>/dev/null || sudo -n cat "$custom_conf_file" 2>/dev/null || true)"
    fi

    local lines_to_add=()
    # Explicitly trust the dynamic local machine user ($USER) as well as admin groups
    # Note: On Linux, Nix daemon checks primary GID for @groups; explicit $USER ensures trusted access regardless of primary group
    if ! echo "$current_conf" | grep -q "trusted-users.*$USER"; then
      lines_to_add+=("trusted-users = root $USER @sudo @wheel @admin")
    fi
    if ! echo "$current_conf" | grep -q "cache.numtide.com"; then
      # Numtide binary cache: "niks3.numtide.com-1" is standard Nix cache key format (<signer>-<key_id>), safe and verified
      lines_to_add+=("extra-substituters = https://cache.numtide.com")
      lines_to_add+=("extra-trusted-public-keys = niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=")
    fi

    local need_restart=false
    if [ ${#lines_to_add[@]} -gt 0 ]; then
      echo "==> Detected administrative user ($USER). Configuring multi-user Nix daemon trust (/etc/nix/nix.conf)..."
      local append_text
      append_text="$(printf "%s\n" "${lines_to_add[@]}")"

      local targets=("$conf_file")
      if [ -f "$custom_conf_file" ]; then
        targets+=("$custom_conf_file")
      fi

      for tgt in "${targets[@]}"; do
        if [ -w /etc/nix ] || [ -w "$tgt" ]; then
          mkdir -p /etc/nix 2>/dev/null || true
          printf "\n%s\n" "$append_text" >> "$tgt"
          need_restart=true
        elif command -v sudo >/dev/null 2>&1; then
          sudo mkdir -p /etc/nix 2>/dev/null || true
          printf "\n%s\n" "$append_text" | sudo tee -a "$tgt" >/dev/null
          need_restart=true
        fi
      done
    fi

    if [ "$need_restart" = true ]; then
      echo "==> Restarting Nix daemon to apply updated daemon trust settings..."
      if command -v systemctl >/dev/null 2>&1; then
        if sudo -n true 2>/dev/null || [ -t 0 ]; then
          sudo systemctl restart nix-daemon.socket nix-daemon.service 2>/dev/null || \
          sudo systemctl restart nix-daemon 2>/dev/null || \
          sudo systemctl restart determinate-nixd 2>/dev/null || true
        fi
      fi
    fi
  fi
}
setup_nix_daemon_trust

# 1.55. Ensure ~/.config/home-manager points to this repository for repeatable 'home-manager switch'
mkdir -p "$HOME/.config"
if [ ! -e "$HOME/.config/home-manager" ] || [ -L "$HOME/.config/home-manager" ]; then
  CURRENT_LINK="$(readlink -f "$HOME/.config/home-manager" 2>/dev/null || true)"
  if [ "$CURRENT_LINK" != "$SCRIPT_DIR" ]; then
    echo "==> Linking ~/.config/home-manager -> $SCRIPT_DIR..."
    ln -sfn "$SCRIPT_DIR" "$HOME/.config/home-manager"
  fi
fi

# Global detection state
DETECTED_DUPLICATE_BINS=()
DETECTED_DOTFILE_BACKUPS=()
DETECTED_LEGACY_DIRS=()
DETECTED_NIX_PROFILE_PKGS=()
DETECTED_STALE_MCP=()
DETECTED_OLD_GENERATIONS=0

detect_existing_deployments() {
  echo "==> 🔍 Scanning for existing / legacy deployment artifacts..."
  DETECTED_DUPLICATE_BINS=()
  DETECTED_DOTFILE_BACKUPS=()
  DETECTED_LEGACY_DIRS=()
  DETECTED_NIX_PROFILE_PKGS=()
  DETECTED_STALE_MCP=()
  DETECTED_OLD_GENERATIONS=0

  # 1. Check for legacy/duplicate binaries in /usr/local/bin and ~/.local/bin
  local candidate_bins=(
    argocd flux minikube nvim k9s sops kind yq kubectl starship hermes ha opencode oc devenv herdr hc claude copilot
  )
  for b in "${candidate_bins[@]}"; do
    if [ -f "/usr/local/bin/$b" ]; then
      DETECTED_DUPLICATE_BINS+=("/usr/local/bin/$b")
    fi
    if [ -f "$HOME/.local/bin/$b" ]; then
      DETECTED_DUPLICATE_BINS+=("$HOME/.local/bin/$b")
    fi
  done

  # 2. Check for legacy dotfile backups
  for f in "$HOME/.bashrc.bak" "$HOME/.tmux.conf.bak" "$HOME/.config/starship.toml.bak"; do
    if [ -f "$f" ]; then
      DETECTED_DOTFILE_BACKUPS+=("$f")
    fi
  done
  while IFS= read -r f; do
    if [ -n "$f" ]; then
      DETECTED_DOTFILE_BACKUPS+=("$f")
    fi
  done < <(find "$HOME" -maxdepth 1 \( -name ".bashrc.backup-*" -o -name ".tmux.conf.backup-*" \) 2>/dev/null || true)

  # 3. Check for obsolete residue directories superseded by declarative Nix
  local legacy_dirs=(
    "$HOME/.local/share/blesh"
    "$HOME/.tmux/plugins/tpm"
    "$HOME/.local/share/lunarvim"
    "$HOME/.config/lvim"
  )
  for d in "${legacy_dirs[@]}"; do
    if [ -d "$d" ]; then
      DETECTED_LEGACY_DIRS+=("$d")
    fi
  done

  # 4. Check for imperative nix profile packages (e.g. devenv)
  if command -v nix >/dev/null 2>&1; then
    while IFS= read -r line; do
      if [ -n "$line" ]; then
        DETECTED_NIX_PROFILE_PKGS+=("$line")
      fi
    done < <(nix profile list 2>/dev/null | grep -E "devenv" | awk '{print $1}' || true)
  fi

  # 5. Check for existing Home Manager generations
  if command -v home-manager >/dev/null 2>&1; then
    DETECTED_OLD_GENERATIONS=$(home-manager generations 2>/dev/null | wc -l || echo 0)
  fi

  # 6. Check for stale ephemeral MCP containers (e.g. created/exited playwright)
  if command -v podman >/dev/null 2>&1; then
    while IFS= read -r cid; do
      if [ -n "$cid" ]; then
        DETECTED_STALE_MCP+=("$cid")
      fi
    done < <(podman ps -a --filter "ancestor=mcr.microsoft.com/playwright/mcp" --filter "status=created" --filter "status=exited" -q 2>/dev/null || true)
  fi

  local total_found=$(( ${#DETECTED_DUPLICATE_BINS[@]} + ${#DETECTED_DOTFILE_BACKUPS[@]} + ${#DETECTED_LEGACY_DIRS[@]} + ${#DETECTED_NIX_PROFILE_PKGS[@]} + ${#DETECTED_STALE_MCP[@]} ))
  if [ "$total_found" -gt 0 ]; then
    echo "   ⚠️  Detected $total_found legacy / existing artifact(s) from previous installations."
  else
    echo "   ✓ No conflicting legacy artifacts found."
  fi
}

verify_deployment() {
  echo ""
  echo "==> 🧪 Running self-test to verify new Declarative Nix & Home Manager environment..."
  local test_failures=0

  # Check core CLI binaries in ~/.nix-profile/bin
  local tools_to_check=(starship git tmux nvim direnv just)
  for tool in "${tools_to_check[@]}"; do
    if [ -x "$HOME/.nix-profile/bin/$tool" ]; then
      local version_str
      version_str=$("$HOME/.nix-profile/bin/$tool" --version 2>/dev/null | head -n1 || echo "ready")
      echo "   ✓ Tool verified: $tool ($version_str)"
    else
      echo "   ⚠️ Warning: $tool not found in ~/.nix-profile/bin"
      test_failures=$((test_failures + 1))
    fi
  done

  # Check shell dotfiles
  if [ -L "$HOME/.bashrc" ] || grep -qi "home-manager" "$HOME/.bashrc" 2>/dev/null; then
    echo "   ✓ Shell configuration: ~/.bashrc managed by Home Manager"
  elif [ -f "$HOME/.bashrc" ]; then
    echo "   ✓ Shell configuration: ~/.bashrc active"
  fi

  # Check Tier 2 container mesh configs
  if [ -f "$HOME/.local/share/local-services/docker-compose.yml" ]; then
    echo "   ✓ Container mesh: ~/.local/share/local-services/docker-compose.yml linked"
  else
    echo "   ⚠️ Warning: Local services compose file missing from ~/.local/share/local-services"
    test_failures=$((test_failures + 1))
  fi

  if [ -f "$HOME/.local/share/local-services/justfile" ]; then
    echo "   ✓ Local services task runner: ~/.local/share/local-services/justfile linked"
  fi

  # Check optional office suite if installed
  if command -v onlyoffice-desktopeditors >/dev/null 2>&1; then
    echo "   ✓ Office suite: ONLYOFFICE Desktop Editors ready"
  elif command -v libreoffice >/dev/null 2>&1; then
    echo "   ✓ Office suite: LibreOffice ready"
  fi

  # Check Herdr AI agent supervisor if requested or installed
  if [ "$INSTALL_HERDR" = true ]; then
    if [ -x "$HOME/.local/bin/herdr" ] || command -v herdr >/dev/null 2>&1 || [ -x "$HOME/.local/bin/hc" ] || command -v hc >/dev/null 2>&1; then
      local herdr_ver
      herdr_ver="$("$HOME/.local/bin/herdr" --version 2>/dev/null || herdr --version 2>/dev/null || echo "ready")"
      echo "   ✓ AI Agent Supervisor: herdr ($herdr_ver) ready"
    else
      echo "   ❌ Error: Herdr requested via --herdr but binary missing from ~/.local/bin/herdr"
      test_failures=$((test_failures + 1))
    fi
  elif [ -x "$HOME/.local/bin/herdr" ] || command -v herdr >/dev/null 2>&1; then
    local herdr_ver
    herdr_ver="$("$HOME/.local/bin/herdr" --version 2>/dev/null || herdr --version 2>/dev/null || echo "ready")"
    echo "   ✓ AI Agent Supervisor: herdr ($herdr_ver) ready"
  fi

  if [ "$test_failures" -eq 0 ]; then
    echo "🎉 Verification passed! All core tools and configurations are active and healthy."
    return 0
  else
    echo "⚠️ Environment verification completed with $test_failures warning(s)."
    return 1
  fi
}

offer_and_run_cleanup() {
  local current_backup="${1:-}"

  # If running in build/dry-run mode, report only
  if [ "$ACTION" = "build" ]; then
    local total_found=$(( ${#DETECTED_DUPLICATE_BINS[@]} + ${#DETECTED_DOTFILE_BACKUPS[@]} + ${#DETECTED_LEGACY_DIRS[@]} + ${#DETECTED_STALE_MCP[@]} ))
    if [ "$total_found" -gt 0 ]; then
      echo ""
      echo "ℹ️  Dry-run build mode: Skipping cleanup. The following legacy artifacts were detected:"
      for b in "${DETECTED_DUPLICATE_BINS[@]}"; do echo "   - Binary: $b"; done
      for f in "${DETECTED_DOTFILE_BACKUPS[@]}"; do echo "   - Backup: $f"; done
      for d in "${DETECTED_LEGACY_DIRS[@]}"; do echo "   - Directory: $d"; done
      for c in "${DETECTED_STALE_MCP[@]}"; do echo "   - Stale MCP Container: $c"; done
    fi
    return 0
  fi

  if [ "$CLEANUP_MODE" = "skip" ]; then
    echo ""
    echo "ℹ️  Legacy cleanup skipped per command-line flag (--no-cleanup)."
    return 0
  fi

  # Filter out the backup just created in this run from cleanup list
  local backups_to_clean=()
  for f in "${DETECTED_DOTFILE_BACKUPS[@]}"; do
    if [ -n "$current_backup" ] && [[ "$f" == *"$current_backup"* ]]; then
      continue
    fi
    backups_to_clean+=("$f")
  done

  local total_detected=$(( ${#DETECTED_DUPLICATE_BINS[@]} + ${#backups_to_clean[@]} + ${#DETECTED_LEGACY_DIRS[@]} + ${#DETECTED_STALE_MCP[@]} ))
  if [ "$total_detected" -eq 0 ]; then
    echo ""
    echo "==> 🧹 No legacy deployment residue detected. System is clean!"
    return 0
  fi

  echo ""
  echo "======================================================================"
  echo "🧹 Existing / Legacy Deployment Artifacts Detected"
  echo "======================================================================"
  echo "The new declarative environment is verified and operational."
  echo "The following legacy files/directories from prior setups were found:"
  echo ""

  if [ ${#DETECTED_DUPLICATE_BINS[@]} -gt 0 ]; then
    echo "📦 Duplicate / Shadowed Host Binaries (can conflict with Nix packages):"
    for b in "${DETECTED_DUPLICATE_BINS[@]}"; do
      echo "   • $b"
    done
  fi

  if [ ${#backups_to_clean[@]} -gt 0 ]; then
    echo "📄 Stale Dotfile Backups:"
    for f in "${backups_to_clean[@]}"; do
      echo "   • $f"
    done
  fi

  if [ ${#DETECTED_LEGACY_DIRS[@]} -gt 0 ]; then
    echo "📁 Obsolete Residue Directories (superseded by Nix):"
    for d in "${DETECTED_LEGACY_DIRS[@]}"; do
      echo "   • $d"
    done
  fi

  if [ ${#DETECTED_STALE_MCP[@]} -gt 0 ]; then
    echo "🐳 Stale Ephemeral MCP Containers (${#DETECTED_STALE_MCP[@]} containers):"
    for c in "${DETECTED_STALE_MCP[@]}"; do
      echo "   • $c"
    done
  fi

  if [ "$DETECTED_OLD_GENERATIONS" -gt 1 ]; then
    echo "🔄 Existing Nix Generations: $DETECTED_OLD_GENERATIONS generations exist."
  fi
  echo "======================================================================"

  local do_cleanup=false
  if [ "$CLEANUP_MODE" = "auto" ]; then
    do_cleanup=true
  elif [ -t 0 ]; then
    echo ""
    read -rp "Would you like to clean up these legacy / duplicate artifacts now? (y/N) " confirm_cleanup
    if [[ "$confirm_cleanup" =~ ^[Yy]$ ]]; then
      do_cleanup=true
    fi
  else
    echo ""
    echo "ℹ️  Non-interactive session detected. Skipping cleanup prompt."
    echo "👉 To clean up detected legacy artifacts automatically, re-run with: ./bootstrap.sh --cleanup"
    return 0
  fi

  if [ "$do_cleanup" = true ]; then
    echo "==> Cleaning up detected legacy deployment artifacts..."

    # 1. Clean dotfile backups
    for f in "${backups_to_clean[@]}"; do
      if [ -f "$f" ]; then
        rm -f "$f"
        echo "   ✓ Removed: $f"
      fi
    done

    # 2. Clean obsolete directories
    for d in "${DETECTED_LEGACY_DIRS[@]}"; do
      if [ -d "$d" ]; then
        rm -rf "$d"
        echo "   ✓ Removed directory: $d"
      fi
    done

    # 3. Clean duplicate binaries in ~/.local/bin and /usr/local/bin
    local user_bins=()
    local sudo_bins=()
    for b in "${DETECTED_DUPLICATE_BINS[@]}"; do
      if [[ "$b" == "$HOME"* ]]; then
        user_bins+=("$b")
      else
        sudo_bins+=("$b")
      fi
    done

    for ub in "${user_bins[@]}"; do
      if [ -f "$ub" ]; then
        rm -f "$ub"
        echo "   ✓ Removed: $ub"
      fi
    done

    if [ ${#sudo_bins[@]} -gt 0 ]; then
      echo "==> Removing duplicate system binaries in /usr/local/bin (requires sudo)..."
      if command -v sudo >/dev/null 2>&1; then
        sudo rm -f "${sudo_bins[@]}"
        echo "   ✓ Removed: ${sudo_bins[*]}"
      else
        echo "⚠️ Sudo not available. Please remove manually: rm -f ${sudo_bins[*]}"
      fi
    fi

    # 4. Clean stale ephemeral MCP containers (playwright / ephemeral)
    if [ ${#DETECTED_STALE_MCP[@]} -gt 0 ]; then
      echo "==> Removing stale ephemeral MCP containers..."
      podman rm "${DETECTED_STALE_MCP[@]}" >/dev/null 2>&1 || true
      echo "   ✓ Removed ${#DETECTED_STALE_MCP[@]} stale MCP container(s)"
    fi

    echo ""
    echo "🎉 Cleanup completed successfully! Your system is now running cleanly on Declarative Nix."
  else
    echo ""
    echo "==> Skipping cleanup. All legacy files and backups have been preserved."
    echo "👉 You can run cleanup at any time using: ./bootstrap.sh --cleanup"
  fi
}

# 1.6. Clean up legacy imperative 'nix profile' packages to prevent Home Manager collisions
if nix profile list 2>/dev/null | grep -q "devenv"; then
  echo "==> Cleaning up legacy imperative devenv from nix profile (now managed declaratively)..."
  nix profile remove devenv 2>/dev/null || true
fi

# 2. Auto-detect environment profile if not manually overridden
if [ -n "${TARGET_OVERRIDE:-}" ]; then
  TARGET_PROFILE="$TARGET_OVERRIDE"
elif [ "$(uname)" = "Darwin" ]; then
  TARGET_PROFILE="darwin"
elif grep -qsi Microsoft /proc/version 2>/dev/null; then
  if [ "$USER" = "thsieh" ]; then
    TARGET_PROFILE="wsl-thsieh"
  else
    TARGET_PROFILE="wsl"
  fi
elif [ "$USER" = "thsieh01" ]; then
  TARGET_PROFILE="cachyos-thsieh01"
elif [ "$USER" = "thsieh" ] || command -v pacman >/dev/null 2>&1; then
  TARGET_PROFILE="cachyos"
else
  TARGET_PROFILE="wsl"
fi

echo "   ✓ Target Profile: '$TARGET_PROFILE' (User: $USER, Host: $(hostname))"

# 2.5 Scan for existing deployments before making changes
detect_existing_deployments

# 3. Ensure Git tracks new files in the workspace (Nix Flakes ignores untracked files)
if [ -d "$SCRIPT_DIR/.git" ]; then
  echo "==> Updating Git index for Nix Flake evaluation..."
  git -C "$SCRIPT_DIR" add -N flake.nix home/ modules/ templates/ dotfiles/ local-services/ scripts/ secrets/ .sops.yaml 2>/dev/null || true
fi

# 4. Execute Home Manager action (build or switch)
echo "==> Running Home Manager ($ACTION) for profile: .#${TARGET_PROFILE}..."
echo "    ℹ️  Note on Binary Cache prompt: If Nix asks to allow 'extra-substituters' or"
echo "       'extra-trusted-public-keys' for 'niks3.numtide.com-1:DTx8wZd...':"
echo "       - Please ACCEPT ('y' or 'a' for always). This is 100% legitimate and safe."
echo "       - 'niks3.numtide.com-1' is NOT a suspicious domain; '-1' is the standard Nix"
echo "         cryptographic key identifier (<cache-domain>-<key_id>) for Numtide."
echo "       - Accepting allows downloading pre-built binaries for AI tools (Claude Code,"
echo "         OpenCode, Herdr) instead of compiling from source for hours."
if [ "$ACTION" = "build" ]; then
  nix run --extra-experimental-features "nix-command flakes" home-manager -- build --flake "${SCRIPT_DIR}#${TARGET_PROFILE}"
  echo ""
  echo "🎉 Dry-run build successful! Result symlink created at ./result"
  offer_and_run_cleanup ""
else
  BACKUP_EXT="backup-$(date +%Y%m%d%H%M%S)"
  nix run --extra-experimental-features "nix-command flakes" home-manager -- switch --flake "${SCRIPT_DIR}#${TARGET_PROFILE}" -b "$BACKUP_EXT"

  # 5. Bootstrap LazyVim starter if Neovim config is not yet initialized
  if [ ! -f "$HOME/.config/nvim/init.lua" ]; then
    echo "==> Bootstrapping LazyVim starter template into ~/.config/nvim..."
    git clone https://github.com/LazyVim/starter "$HOME/.config/nvim" 2>/dev/null || true
    rm -rf "$HOME/.config/nvim/.git"
  fi

  # 6. Bootstrap SOPS age key pair if missing
  AGE_KEY_DIR="$HOME/.config/sops/age"
  AGE_KEY_FILE="$AGE_KEY_DIR/keys.txt"
  if [ ! -f "$AGE_KEY_FILE" ]; then
    if command -v age-keygen >/dev/null 2>&1 || [ -x "$HOME/.nix-profile/bin/age-keygen" ]; then
      echo "==> Generating age key pair for SOPS at $AGE_KEY_FILE..."
      mkdir -p "$AGE_KEY_DIR"
      chmod 700 "$AGE_KEY_DIR"
      "${HOME}/.nix-profile/bin/age-keygen" -o "$AGE_KEY_FILE" 2>/dev/null || age-keygen -o "$AGE_KEY_FILE"
      chmod 600 "$AGE_KEY_FILE"
    fi
  fi

  # 7. Host SSL CA Trust & Local Service Certificates (if mkcert is available)
  if command -v mkcert >/dev/null 2>&1 || [ -x "$HOME/.nix-profile/bin/mkcert" ]; then
    echo "==> Registering local mkcert CA with system trust store..."
    "${HOME}/.nix-profile/bin/mkcert" -install 2>/dev/null || mkcert -install 2>/dev/null || true

    # Automatically generate *.localhost SSL certificates if local-services mesh is present
    if [ -f "$HOME/.local/share/local-services/justfile" ]; then
      echo "==> Ensuring local wildcard SSL certificates exist (*.localhost)..."
      "${HOME}/.nix-profile/bin/just" -f "$HOME/.local/share/local-services/justfile" certs 2>/dev/null || true
    fi

    # Register Root CA in Firefox profiles (especially XDG paths on Arch / CachyOS)
    ROOT_CA="$("${HOME}/.nix-profile/bin/mkcert" -CAROOT 2>/dev/null || mkcert -CAROOT 2>/dev/null || echo "$HOME/.local/share/mkcert")/rootCA.pem"
    if [ -f "$ROOT_CA" ] && command -v certutil >/dev/null 2>&1; then
      if [ -d "$HOME/.config/mozilla/firefox" ] && [ ! -e "$HOME/.mozilla/firefox" ]; then
        mkdir -p "$HOME/.mozilla"
        ln -s "$HOME/.config/mozilla/firefox" "$HOME/.mozilla/firefox" 2>/dev/null || true
      fi

      while IFS= read -r db_path; do
        prof_dir="$(dirname "$db_path")"
        if ! certutil -L -d "sql:$prof_dir" 2>/dev/null | grep -q "mkcert development CA"; then
          echo "==> Registering mkcert Root CA in Firefox profile ($prof_dir)..."
          certutil -A -d "sql:$prof_dir" -t "C,," -n "mkcert development CA" -i "$ROOT_CA" 2>/dev/null || true
        fi
      done < <(find "$HOME/.mozilla/firefox" "$HOME/.config/mozilla/firefox" -name "cert9.db" 2>/dev/null || true)
    fi

    # Register Root CA in Windows Trust Store if running in WSL2
    if grep -qsi Microsoft /proc/version 2>/dev/null; then
      if [ -f "$ROOT_CA" ] && command -v wslpath >/dev/null 2>&1; then
        WIN_CA="$(wslpath -w "$ROOT_CA" 2>/dev/null || true)"
        WIN_PS="/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe"
        if [ -n "$WIN_CA" ] && [ -x "$WIN_PS" ]; then
          echo "==> Attempting to register Root CA in Windows Certificate Store (UAC prompt may appear)..."
          "$WIN_PS" -NoProfile -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile','-Command','Import-Certificate -FilePath \"$WIN_CA\" -CertStoreLocation Cert:\LocalMachine\Root'" 2>/dev/null || true
        fi
      fi
    fi
  fi

  # 7.5. Bootstrap local secret overrides (~/.bashrc.local) template if missing
  if [ ! -f "$HOME/.bashrc.local" ]; then
    echo "==> Creating initial ~/.bashrc.local credential stubs template..."
    cat << 'EOF' > "$HOME/.bashrc.local"
# ~/.bashrc.local - Machine-specific & Private Environment Overrides
# This file is sourced by ~/.bashrc and is ignored by Git.

# --- ☁️ Hosted AI Agent Providers (OpenCode & Hermes) ---
# OpenAI (https://platform.openai.com/api-keys)
# export OPENAI_API_KEY="sk-proj-..."

# Anthropic (https://console.anthropic.com/settings/keys)
# export ANTHROPIC_API_KEY="sk-ant-..."

# Google Gemini (https://aistudio.google.com/app/apikey)
# export GEMINI_API_KEY="AIzaSy..."
# export GOOGLE_GENERATIVE_AI_API_KEY="$GEMINI_API_KEY"

# OpenRouter Unified Multi-Model Gateway (https://openrouter.ai/keys)
# export OPENROUTER_API_KEY="sk-or-v1-..."

# Groq Ultra-Low Latency Inference (https://console.groq.com/keys)
# export GROQ_API_KEY="gsk_..."

# --- 🦙 Local Containerized LLM (Ollama / LocalAI / llama.cpp) ---
# To direct OpenCode or LiteLLM agents to your local mesh, uncomment:
# export OPENAI_BASE_URL="http://localhost:11434/v1"
# export OPENAI_API_KEY="ollama"
EOF
    chmod 600 "$HOME/.bashrc.local"
  fi

  # 7.6. Bootstrap OpenCode configuration (~/.config/opencode/opencode.json) if missing
  if [ ! -f "$HOME/.config/opencode/opencode.json" ] && [ -f "$SCRIPT_DIR/dotfiles/opencode/opencode.json" ]; then
    echo "==> Scaffolding initial OpenCode configuration (~/.config/opencode/opencode.json)..."
    mkdir -p "$HOME/.config/opencode"
    cp "$SCRIPT_DIR/dotfiles/opencode/opencode.json" "$HOME/.config/opencode/opencode.json"
  fi

  # 7.7. Bootstrap Herdr configuration (~/.config/herdr/config.toml) with Ctrl-a prefix to prevent Tmux conflict
  setup_herdr_config

  # 7.8. Bootstrap local-services machine identity (.env) if missing
  PROJECT_LOCAL_ENV="$SCRIPT_DIR/local-services/.env"
  XDG_LOCAL_ENV="$HOME/.local/share/local-services/.env"

  if [ ! -f "$PROJECT_LOCAL_ENV" ] && [ ! -f "$XDG_LOCAL_ENV" ]; then
    AUTO_MACHINE_ID="$(bash "$SCRIPT_DIR/scripts/detect-machine-id.sh" 2>/dev/null || echo "laptop")"

    CONFIRMED_MACHINE_ID="${AUTO_MACHINE_ID}"
    if [ -t 0 ] || [ -e /dev/tty ]; then
      echo ""
      echo "==> 🏷️  Configuring Local Machine Identity (TS_MACHINE_ID)..."
      echo "    Auto-detected machine nickname: [${AUTO_MACHINE_ID}]"
      echo -n "    Press [Enter] to accept [${AUTO_MACHINE_ID}], or enter custom nickname (timeout 15s): "
      USER_INPUT_ID=""
      if [ -e /dev/tty ]; then
        read -r -t 15 USER_INPUT_ID < /dev/tty 2>/dev/null || true
      elif [ -t 0 ]; then
        read -r -t 15 USER_INPUT_ID 2>/dev/null || true
      fi
      echo ""
      CLEAN_INPUT="$(echo "${USER_INPUT_ID:-}" | tr '[:upper:]' '[:lower:]' | tr -cd '[:alnum:]' | cut -c1-10)"
      if [ -n "$CLEAN_INPUT" ]; then
        CONFIRMED_MACHINE_ID="$CLEAN_INPUT"
      fi
    fi

    echo "==> Saving local machine identity (TS_MACHINE_ID=${CONFIRMED_MACHINE_ID})..."
    mkdir -p "$SCRIPT_DIR/local-services" "$HOME/.local/share/local-services"
    cat << EOF > "$PROJECT_LOCAL_ENV"
# Local Services Environment Configuration (Zero Secrets On Disk)
TS_MACHINE_ID=${CONFIRMED_MACHINE_ID}
EOF
    chmod 600 "$PROJECT_LOCAL_ENV"
    cp "$PROJECT_LOCAL_ENV" "$XDG_LOCAL_ENV"
  elif [ -f "$PROJECT_LOCAL_ENV" ] && [ ! -f "$XDG_LOCAL_ENV" ]; then
    mkdir -p "$HOME/.local/share/local-services"
    cp "$PROJECT_LOCAL_ENV" "$XDG_LOCAL_ENV"
    chmod 600 "$XDG_LOCAL_ENV"
  elif [ ! -f "$PROJECT_LOCAL_ENV" ] && [ -f "$XDG_LOCAL_ENV" ]; then
    mkdir -p "$SCRIPT_DIR/local-services"
    cp "$XDG_LOCAL_ENV" "$PROJECT_LOCAL_ENV"
    chmod 600 "$PROJECT_LOCAL_ENV"
  fi

  # 7.8.5. Bootstrap Git author identity in ~/.gitconfig if not yet configured
  if command -v git >/dev/null 2>&1; then
    CURRENT_GIT_NAME="$(git config --get user.name 2>/dev/null || true)"
    CURRENT_GIT_EMAIL="$(git config --get user.email 2>/dev/null || true)"

    if [ -z "$CURRENT_GIT_NAME" ] || [ -z "$CURRENT_GIT_EMAIL" ]; then
      echo ""
      echo "==> 🪪 Configuring Global Git Identity (~/.gitconfig)..."
      echo "    ℹ️  Nix/Home Manager manages ~/.config/git/config as a read-only symlink into"
      echo "       /nix/store (for shared aliases & defaults from home/git.nix), so"
      echo "       'git config --global' fails with Permission denied."
      echo "       Git reads both files, so personal identity is stored in writable ~/.gitconfig."

      if [ -t 0 ] || [ -e /dev/tty ]; then
        if [ -z "$CURRENT_GIT_NAME" ]; then
          echo -n "    GitHub/Git user.name (press Enter to skip): "
          INPUT_GIT_NAME=""
          if [ -e /dev/tty ]; then
            read -r INPUT_GIT_NAME < /dev/tty 2>/dev/null || true
          elif [ -t 0 ]; then
            read -r INPUT_GIT_NAME 2>/dev/null || true
          fi
          if [ -n "$INPUT_GIT_NAME" ]; then
            git config --file "$HOME/.gitconfig" user.name "$INPUT_GIT_NAME"
            CURRENT_GIT_NAME="$INPUT_GIT_NAME"
          fi
        fi

        if [ -z "$CURRENT_GIT_EMAIL" ]; then
          echo -n "    GitHub/Git user.email (press Enter to skip): "
          INPUT_GIT_EMAIL=""
          if [ -e /dev/tty ]; then
            read -r INPUT_GIT_EMAIL < /dev/tty 2>/dev/null || true
          elif [ -t 0 ]; then
            read -r INPUT_GIT_EMAIL 2>/dev/null || true
          fi
          if [ -n "$INPUT_GIT_EMAIL" ]; then
            git config --file "$HOME/.gitconfig" user.email "$INPUT_GIT_EMAIL"
            CURRENT_GIT_EMAIL="$INPUT_GIT_EMAIL"
          fi
        fi
      fi

      if [ -n "$CURRENT_GIT_NAME" ] && [ -n "$CURRENT_GIT_EMAIL" ]; then
        echo "   ✓ Saved Git identity in ~/.gitconfig ($CURRENT_GIT_NAME <$CURRENT_GIT_EMAIL>)."
      else
        echo "   ⚠️  Git identity is not fully configured yet. Set it anytime with:"
        [ -z "$CURRENT_GIT_NAME" ] && echo "      git config --file ~/.gitconfig user.name \"Your Name\""
        [ -z "$CURRENT_GIT_EMAIL" ] && echo "      git config --file ~/.gitconfig user.email \"your-github-email@example.com\""
      fi
    fi
  fi

  # 7.8. Authorize host SSH key in .sops.yaml for zero-trust secret decryption
  if [ -x "$SCRIPT_DIR/scripts/register-host-key.sh" ]; then
    echo "==> Verifying host SSH key authorization in .sops.yaml..."
    "$SCRIPT_DIR/scripts/register-host-key.sh" || true
  fi

  # 7.9. Sync Tailscale auth key from encrypted SOPS repository if available
  if [ -f "$SCRIPT_DIR/secrets/tailscale.enc.yaml" ] && [ -x "$SCRIPT_DIR/scripts/sync-tailscale-key.sh" ]; then
    echo "==> Attempting to sync Tailscale credentials from SOPS secret repository..."
    "$SCRIPT_DIR/scripts/sync-tailscale-key.sh" || true
  fi

  # 7.9.5. Optionally initialize host Tailscale (enable tailscaled & browser login as user)
  if command -v tailscale >/dev/null 2>&1 && [ -x "$SCRIPT_DIR/scripts/init-tailscale.sh" ]; then
    if ! tailscale status >/dev/null 2>&1; then
      if [ -t 0 ] || [ -e /dev/tty ]; then
        echo ""
        echo "==> 🌐 Host Tailscale Setup..."
        echo "    Host Tailscale is not connected yet (required for MagicDNS *.ts.net & ssh)."
        echo "    Signs in via browser so this laptop joins as your user (autogroup:member)."
        echo -n "    Enable tailscaled and join your Tailnet now? [Y/n]: "
        JOIN_TS_ANS=""
        if [ -e /dev/tty ]; then
          read -r JOIN_TS_ANS < /dev/tty 2>/dev/null || true
        elif [ -t 0 ]; then
          read -r JOIN_TS_ANS 2>/dev/null || true
        fi
        case "${JOIN_TS_ANS:-Y}" in
          [nN]|[nN][oO])
            echo "    ℹ️  Skipped Tailscale host setup. Run 'jl init-tailscale' anytime later."
            ;;
          *)
            "$SCRIPT_DIR/scripts/init-tailscale.sh" || true
            ;;
        esac
      else
        echo "ℹ️  Host Tailscale is not connected yet. Run 'jl init-tailscale' when ready."
      fi
    fi
  fi

  # 7.10. Install optional post-switch tools (Herdr AI agent supervisor)
  if [ "$INSTALL_HERDR" = true ]; then
    install_herdr || true
  fi

  # 7.11. v2.5 Control-Plane / Worker Role Orchestration & Optional Tailscale Metrics
  assert_single_control_plane() {
    local my_host existing_lead
    my_host="$(hostname -s)"

    if ! command -v tailscale >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
      echo "❌ ERROR: 'tailscale' and 'jq' are required to verify control-plane leadership." >&2
      exit 1
    fi

    existing_lead="$(tailscale status --json 2>/dev/null | jq -r '
      [.Peer[]? | select(.Tags[]? == "tag:control-plane") | .HostName] | first // empty
    ' || true)"

    if [[ -n "$existing_lead" && "$existing_lead" != "$my_host" && "$FORCE_TAKEOVER" != "true" ]]; then
      echo "❌ ERROR: Control plane is already assigned to '$existing_lead' on this Tailnet." >&2
      echo "  -> To configure this host as a worker:   ./bootstrap.sh --role worker" >&2
      echo "  -> To intentionally migrate leadership:  ./bootstrap.sh --role control-plane --force-takeover" >&2
      exit 1
    fi
  }

  cleanup_control_plane_on_worker() {
    echo ""
    echo "==> 🧹 Enforcing worker role: safe-demoting local control-plane services..."

    if command -v systemctl >/dev/null 2>&1; then
      for unit in hermes-gateway.service hermes-dashboard.service; do
        if systemctl --user list-unit-files "$unit" >/dev/null 2>&1; then
          systemctl --user disable --now "$unit" 2>/dev/null || true
          if [[ "$PURGE_CONTROL_PLANE" == "true" ]]; then
            rm -f "${HOME}/.config/systemd/user/${unit}"
            rm -rf "${HOME}/.config/systemd/user/${unit}.d"
          fi
        fi
      done
      systemctl --user daemon-reload 2>/dev/null || true
    fi

    if [[ -f "${HOME}/.hermes/kanban.db" ]]; then
      local ts
      ts="$(date +%Y%m%d-%H%M%S)"
      if [[ "$PURGE_CONTROL_PLANE" == "true" ]]; then
        rm -f "${HOME}/.hermes/kanban.db"*
        echo "   ✓ Purged local ~/.hermes/kanban.db* (--purge-control-plane)"
      else
        mv "${HOME}/.hermes/kanban.db" "${HOME}/.hermes/kanban.db.archived-${ts}"
        echo "   ✓ Archived local kanban.db -> ~/.hermes/kanban.db.archived-${ts}"
      fi
    elif [[ "$PURGE_CONTROL_PLANE" == "true" ]]; then
      rm -f "${HOME}/.hermes/kanban.db.archived-"* 2>/dev/null || true
    fi

    local compose_cmd=""
    if command -v podman >/dev/null 2>&1; then
      compose_cmd="podman compose"
    elif command -v docker >/dev/null 2>&1; then
      compose_cmd="docker compose"
    fi

    if [[ -n "$compose_cmd" && -f "${SCRIPT_DIR}/local-services/docker-compose.yml" ]]; then
      if [[ "$PURGE_CONTROL_PLANE" == "true" ]]; then
        (cd "${SCRIPT_DIR}/local-services" && $compose_cmd --profile control-plane --profile control-plane-remote down -v 2>/dev/null || true)
      else
        (cd "${SCRIPT_DIR}/local-services" && $compose_cmd --profile control-plane --profile control-plane-remote down 2>/dev/null || true)
      fi
    fi

    # Reset host-level tailscale serve routes for control-plane services if any exist
    if command -v tailscale >/dev/null 2>&1 && tailscale serve status 2>/dev/null | grep -qE "litellm|git|affine|hermes|grafana|9120|4000|3010"; then
      echo "   ℹ️  Detected host Tailscale Serve rules; run 'sudo tailscale serve reset' if this host previously served control-plane endpoints."
    fi

    mkdir -p "${HOME}/.config/setup-linux"
    echo "NODE_ROLE=worker" > "${HOME}/.config/setup-linux/node-role.env"
    echo "   ✓ Node role recorded: worker (~/.config/setup-linux/node-role.env)"
  }

  provision_control_plane() {
    assert_single_control_plane
    echo ""
    echo "==> 🏛️  Provisioning control-plane role on $(hostname -s)..."

    mkdir -p "${HOME}/.config/setup-linux"
    echo "NODE_ROLE=control-plane" > "${HOME}/.config/setup-linux/node-role.env"
    echo "   ✓ Node role recorded: control-plane (~/.config/setup-linux/node-role.env)"

    if command -v just >/dev/null 2>&1 || [ -x "$HOME/.nix-profile/bin/just" ]; then
      local just_bin
      just_bin="$(command -v just 2>/dev/null || echo "$HOME/.nix-profile/bin/just")"
      if ! (cd "${SCRIPT_DIR}/local-services" && "$just_bin" control-plane-up); then
        echo "   ⚠️  'just control-plane-up' did not complete (ensure required SOPS/.env secrets are loaded, then run 'jl control-plane-up')."
      fi
    fi

    if command -v systemctl >/dev/null 2>&1 && systemctl --user list-unit-files hermes-gateway.service >/dev/null 2>&1; then
      systemctl --user enable --now hermes-gateway.service 2>/dev/null || true
    fi
  }

  setup_tailscale_client_metrics() {
    if ! command -v tailscale >/dev/null 2>&1; then
      echo "⚠️  tailscale not found; skipping read-only client metrics setup."
      return 0
    fi
    local ts_ip
    ts_ip="$(tailscale ip -4 2>/dev/null | head -n1 || true)"
    if [[ -z "$ts_ip" ]]; then
      echo "⚠️  Tailscale IPv4 not available yet. Once connected, run:"
      echo "   tailscale web --readonly --listen \"\$(tailscale ip -4):5253\""
      return 0
    fi

    local ts_bin
    ts_bin="$(command -v tailscale)"
    if command -v systemctl >/dev/null 2>&1 && systemctl --user is-system-running >/dev/null 2>&1; then
      mkdir -p "${HOME}/.config/systemd/user"
      cat << EOF > "${HOME}/.config/systemd/user/tailscale-metrics.service"
[Unit]
Description=Tailscale Read-Only Client Metrics (Prometheus Scrape Target)
After=network-online.target

[Service]
ExecStart=${ts_bin} web --readonly --listen ${ts_ip}:5253
Restart=on-failure
RestartSec=10

[Install]
WantedBy=default.target
EOF
      systemctl --user daemon-reload
      systemctl --user enable --now tailscale-metrics.service
      echo "   ✓ Enabled systemd user unit 'tailscale-metrics.service' on ${ts_ip}:5253 (read-only)"
    else
      echo "   ℹ️  Start read-only Tailscale client metrics manually:"
      echo "      tailscale web --readonly --listen ${ts_ip}:5253"
    fi
  }

  setup_node_exporter_metrics() {
    local ne_bin ts_ip
    ne_bin="$(command -v node_exporter 2>/dev/null || echo "$HOME/.nix-profile/bin/node_exporter")"
    if [[ ! -x "$ne_bin" ]]; then
      echo "⚠️  node_exporter not found; skipping host resource metrics setup."
      return 0
    fi
    if ! command -v tailscale >/dev/null 2>&1; then
      echo "⚠️  tailscale not found; skipping Tailscale-bound node_exporter setup."
      return 0
    fi
    ts_ip="$(tailscale ip -4 2>/dev/null | head -n1 || true)"
    if [[ -z "$ts_ip" ]]; then
      echo "⚠️  Tailscale IPv4 not available yet. Once connected, run 'jl init-metrics'."
      return 0
    fi

    if command -v systemctl >/dev/null 2>&1 && systemctl --user is-system-running >/dev/null 2>&1; then
      mkdir -p "${HOME}/.config/systemd/user"
      cat << EOF > "${HOME}/.config/systemd/user/node-exporter.service"
[Unit]
Description=Prometheus Node Exporter (Tailscale-Bound Read-Only Host Metrics)
After=network-online.target

[Service]
ExecStart=${ne_bin} --web.listen-address=${ts_ip}:9100
Restart=on-failure
RestartSec=10

[Install]
WantedBy=default.target
EOF
      systemctl --user daemon-reload
      systemctl --user enable --now node-exporter.service
      echo "   ✓ Enabled systemd user unit 'node-exporter.service' on ${ts_ip}:9100 (Tailscale-only)"
    else
      echo "   ℹ️  Start node_exporter manually on Tailscale IP:"
      echo "      ${ne_bin} --web.listen-address=${ts_ip}:9100"
    fi
  }

  if [[ "$NODE_ROLE" == "control-plane" ]]; then
    provision_control_plane
  elif [[ "$NODE_ROLE" == "worker" ]]; then
    cleanup_control_plane_on_worker
  fi

  if [[ "$ENABLE_TS_METRICS" == "true" ]]; then
    setup_tailscale_client_metrics
    setup_node_exporter_metrics
  fi

  echo ""
  echo "🎉 Environment successfully activated via Nix Home Manager!"
  echo "👉 Your declarative CLI packages are now linked into ~/.nix-profile/bin"
  echo "👉 Existing dotfiles backed up with extension: .$BACKUP_EXT"

  # 8. Run Verification Self-Test
  verify_deployment

  # 9. Offer to clean up detected legacy / existing artifacts
  offer_and_run_cleanup "$BACKUP_EXT"

  echo ""
  echo "👉 Reload your shell to enjoy the updated environment: exec bash"
  if [ "$DETECTED_OLD_GENERATIONS" -gt 1 ]; then
    echo "👉 Disk tip: To prune old Nix generations and reclaim store disk space, run: nix-collect-garbage -d"
  fi
  if grep -qsi Microsoft /proc/version 2>/dev/null; then
    ROOT_CA="$HOME/.local/share/mkcert/rootCA.pem"
    if [ -f "$ROOT_CA" ] && command -v wslpath >/dev/null 2>&1; then
      WIN_CA="$(wslpath -w "$ROOT_CA" 2>/dev/null || true)"
      echo "👉 Windows SSL Notice: If browser shows untrusted certs, run this in Admin PowerShell:"
      echo "   Import-Certificate -FilePath \"$WIN_CA\" -CertStoreLocation Cert:\LocalMachine\Root"
    fi
    echo "👉 Windows Terminal Font: For Starship & LazyVim icons, install Hack Nerd Font in PowerShell:"
    echo "   & ([scriptblock]::Create((iwr -UseBasicParsing 'https://to.loredo.me/Install-NerdFont.ps1'))) -Name Hack"
    echo "   (Or download https://github.com/ryanoasis/nerd-fonts/releases/latest/download/Hack.zip and click Install)"
  fi
  if [ "$INSTALL_LLM" = true ]; then
    echo ""
    echo "==> 🦙 Launching local Ollama LLM service via justfile..."
    if [ -f "$HOME/.local/share/local-services/justfile" ] && command -v just >/dev/null 2>&1; then
      just -f "$HOME/.local/share/local-services/justfile" up-llm || true
    elif [ -f "$SCRIPT_DIR/local-services/justfile" ] && command -v just >/dev/null 2>&1; then
      just -f "$SCRIPT_DIR/local-services/justfile" up-llm || true
    fi
  fi

  if command -v podman >/dev/null 2>&1; then
    echo "👉 Local container mesh ready: run 'jl up' to start Traefik, BentoPDF, & Postgres!"
  else
    echo "👉 Tip: To enable the local container mesh (Traefik, BentoPDF, Postgres), run: ./bootstrap.sh --with-host-deps"
  fi
fi
