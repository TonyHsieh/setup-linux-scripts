# ❄️ Declarative Developer Environment & Devenv Ecosystem (v2.0)

**Target Systems**: Ubuntu 24.04 (WSL2), CachyOS / Arch Linux, macOS (Darwin)  
**Core Technologies**: Nix Flakes, Home Manager, Devenv, direnv, Rootless Podman, Traefik v3  
**Status**: Declarative, Reproducible, Multi-Platform & Verified ✅  

---

## 🏛️ 1. Architecture Overview (v2.0)

Version 2.0 transforms this repository from imperative shell scripts into a **declarative 3-tier architecture**. Instead of mutating system directories with `apt`, `pacman`, or Homebrew, your entire environment is declared in version-controlled Nix expressions with atomic upgrades and instant rollbacks.

```mermaid
flowchart TD
    subgraph Tier0["Tier 0: Host Operating System & Privileged Daemons"]
        H1["Determinate Nix Installer"]
        H2["Rootless Podman Runtime (systemd user socket)"]
        H3["Unprivileged Port sysctl (80/443 for Traefik)"]
        H4["mkcert Local Root CA Registration"]
        H5["SOPS age-keygen & SSH Key Management"]
    end

    subgraph Tier1["Tier 1: Global User Environment (Nix Flakes + Home Manager)"]
        U1["Universal CLI Tools (git, jq, yq, ripgrep, btop, k9s, sops, psql)"]
        U2["Shell & Navigation (Bash, ble.sh anti-lag, custom aliases, Starship)"]
        U3["Terminal Multiplexer (tmux + declarative TPM plugins)"]
        U4["Editor Engine (Neovim v0.10+ & LazyVim modular configs)"]
        U5["AI Coding Agents (OpenCode, Hermes Agent, AGY skills)"]
        U6["Platform Modules (WSL clipboard/Wayland, macOS Keychain)"]
    end

    subgraph Tier2["Tier 2: Local Container Mesh & Ingress Reverse Proxy"]
        M1["Traefik v3 Ingress (Auto HTTP -> HTTPS, port 80/443)"]
        M2["Wildcard SSL (*.localhost certificates)"]
        M3["BentoPDF UI (https://pdf.localhost)"]
        M4["PostgreSQL 16 (localhost:5432 devdb)"]
        M5["On-Demand Playwright MCP (browser tool for agents)"]
        M6["Task Runner (jl status / jl up / jl down)"]
    end

    subgraph Tier3["Tier 3: Project Workspaces (devenv.nix + Reusable Flake Module)"]
        P1["Isolated Compilers (Rust toolchain, Node.js, Python venv, Go)"]
        P2["Directory Activation (direnv .envrc or 'devenv shell')"]
        P3["Git Pre-commit Hooks (treefmt, nixpkgs-fmt, linters, secret checks)"]
        P4["Project Background Services & Environment Variables"]
    end

    Tier0 --> Tier1
    Tier1 --> Tier2
    Tier1 --> Tier3
```

### 📜 1.1 Architectural Prime Directives

This repository adheres to strict architectural boundaries governing how tools and services are managed:

1. **The 90/10 Split**: 90% of user-space tools are managed declaratively via Nix; a thin 10% native host (kernel, GPU drivers, rootless Podman, Tailscale, secrets on disk) remains native.
2. **Never Install Global Compilers**: Language compilers (Rust, Go, Node, Python) live strictly inside per-project `devenv.nix` environments, never in global profiles.
3. **Unified AI Agent Suite (`numtide/llm-agents.nix`)**: All AI CLIs (OpenCode, Hermes, Claude Code, Herdr, Antigravity) are declared in Nix. The binary cache (`cache.numtide.com`) is preserved by never overriding `nixpkgs.follows`.
4. **Geoffrey Huntley 3-Layer Sandbox**: Enforces source-patched safe Git guardrails (no force pushes) and isolated worktrees (Layer 2) or Nix-built rootless Podman/gVisor containers (Layer 3) before granting agents execution access.
5. **MCP Boundaries**: Heavy browser tools (Playwright) run as Podman containers; local filesystem tools run as offline Nix store binaries.
6. **Multiplexer Harmony**: Tmux uses prefix `Ctrl-b`; Herdr uses prefix `Ctrl-a`.

👉 Essential Architectural Documentation:
- **[`AGENTS.md`](AGENTS.md)** — Repository operating rules & prompt injections for autonomous agents
- **[`docs/prime-directives.md`](docs/prime-directives.md)** — Architectural Prime Directives manifesto
- **[`docs/agent-skills-and-plugins.md`](docs/agent-skills-and-plugins.md)** — Declarative agent skills (`pstack`) & native lifecycle plugins (`ponytail`)
- **[`docs/agent-sandboxes-and-swarms.md`](docs/agent-sandboxes-and-swarms.md)** — 3-Layer sandboxing, gVisor containers, untrusted-model isolation, and Hermes Kanban swarms
- **[`docs/agent-sandbox-k8s-roadmap.md`](docs/agent-sandbox-k8s-roadmap.md)** — Evolution from local Podman to GitOps Kubernetes (ArgoCD + Kargo)
- **[`docs/hp-envy-cachyos.md`](docs/hp-envy-cachyos.md)** — HP ENVY Notebook (`envy`, CachyOS) Tier 0 Wi-Fi, lid-open `rfkill`, Intel 3165, and `systemd-resolved` hardware fixes

---

## 🚀 2. Quickstart: One-Line Bootstrap

The unified [`bootstrap.sh`](bootstrap.sh) script automatically detects your platform (WSL2, CachyOS, macOS), installs Determinate Nix if missing, and activates your Home Manager configuration.

### ⚙️ Step 0: Host System Preparation (Optional, Highly Recommended)

Before running the bootstrap script—especially on rolling-release systems like CachyOS/Arch or machines that haven't updated package databases recently—it is strongly recommended to refresh system mirrors and update host packages. This eliminates HTTP 404 package errors during container runtime and host tool setup:

#### CachyOS / Arch Linux
```bash
# 1. Update and rank mirrors to the fastest, active servers
sudo cachyos-rate-mirrors   # or: rate-mirrors arch | sudo tee /etc/pacman.d/mirrorlist

# 2. Synchronize databases & upgrade system packages
sudo pacman -Syu
```
> [!TIP]
> **HP ENVY Notebook (`envy`) Hardware Notes**: If setting up CachyOS on the HP ENVY Notebook (Intel Wireless 3165, board `816D`), apply the Tier 0 lid-open `rfkill` udev override, Wi-Fi power-save, IPv4 DHCP, and `systemd-resolved` fixes documented in **[`docs/hp-envy-cachyos.md`](docs/hp-envy-cachyos.md)**.

#### Ubuntu / Debian (WSL2)
```bash
sudo apt-get update && sudo apt-get upgrade -y
```

#### macOS (Darwin)
```bash
brew update && brew upgrade
```

---

### 🔤 Step 0.5: Host Terminal & Hack Nerd Font Setup

To render modern terminal UI glyphs (Git branch indicators, language versions, and timers in **Starship**, plus file tree icons in **LazyVim / Neovim**), your **host terminal emulator** must be configured with a [Nerd Font](https://www.nerdfonts.com/). **Hack Nerd Font** is the tested standard across all platforms:

#### 1. Windows / WSL2 (Windows Terminal)
Because WSL runs inside a virtual machine, terminal fonts must be installed on the **Windows host OS** (not inside the Linux guest):

* **Automated (PowerShell)**:
  ```powershell
  # Run in Windows PowerShell / Windows Terminal (No admin required):
  & ([scriptblock]::Create((iwr -UseBasicParsing 'https://to.loredo.me/Install-NerdFont.ps1'))) -Name Hack
  ```
* **Manual / Direct Download**:
  1. Download [**Hack.zip**](https://github.com/ryanoasis/nerd-fonts/releases/latest/download/Hack.zip) from the official Nerd Fonts repository.
  2. Extract the archive, select the `.ttf` font files, right-click and choose **Install** (or **Install for all users**).
* **If using Scoop or Chocolatey**:
  ```powershell
  scoop bucket add nerd-fonts && scoop install Hack-NF
  # or: choco install nerd-fonts-hack
  ```
* **Activate in Windows Terminal**:
  1. Open Windows Terminal `Settings` (`Ctrl+,`).
  2. Under `Profiles`, click **`Defaults`** (or your specific `Ubuntu` profile) → **`Appearance`**.
  3. Under **`Font face`**, select **`Hack Nerd Font`** (or `Hack NF`).
  4. Click **`Save`**.

#### 2. macOS (Darwin)
Install the font cask via Homebrew into your macOS font collection:
```bash
brew install --cask font-hack-nerd-font
```
* **Activate in Terminal**:
  * **iTerm2**: `Settings` (`Cmd+,`) → `Profiles` → `Text` → `Font` → select **`Hack Nerd Font`**.
  * **Ghostty / Alacritty / Kitty**: Set `font-family = "Hack Nerd Font"` in your terminal config file.

#### 3. Arch Linux / CachyOS
Install the official Nerd Font package via `pacman`:
```bash
sudo pacman -S --needed ttf-hack-nerd
fc-cache -fv
```
* **Activate in Terminal**:
  * **KDE Konsole**: `Settings` → `Edit Current Profile` → `Appearance` → `Font` → choose **`Hack Nerd Font`**.
  * **Ghostty / Alacritty**: Set `font-family = "Hack Nerd Font"`.

---

### 🌟 Recommended All-In-One Bootstrap Command

To deploy or upgrade your entire developer environment with host container prerequisites, local SSL ingress, automated self-tests, and legacy artifact cleanup in a single execution:

```bash
git clone https://github.com/TonyHsieh/setup-linux-scripts.git ~/setup-linux-scripts
cd ~/setup-linux-scripts

# Comprehensive bootstrap (Host dependencies + automated legacy cleanup verification):
./bootstrap.sh --with-host-deps --cleanup
```

#### What this combined command does:
1. **`--with-host-deps`**:
   - Synchronizes databases and installs Podman and container tools via host package managers (`pacman`, `apt`, `brew`).
   - Enables the rootless Podman user systemd socket (`podman.socket`).
   - Configures `/etc/sysctl.d/` unprivileged port start (`80`/`443`) for Traefik ingress.
   - Installs and registers the local root CA and generates wildcard `*.localhost` SSL certificates via `mkcert`.
2. **`--cleanup`** (or `--clean`):
   - Catalogs any legacy v1.x tools, duplicate binaries in `/usr/local/bin`, stale dotfile backups, and obsolete directories.
   - Atomically switches to the new declarative Nix Home Manager profile.
   - Executes an automated verification self-test on core tools (`starship`, `git`, `tmux`, `nvim`, `direnv`, `just`).
   - Automatically prunes confirmed legacy residue without requiring interactive prompts.

*(Optional dry-run preview)*: If you want to evaluate and verify flake generation without modifying `$HOME` or installing files:
```bash
./bootstrap.sh --build
```

### 🔄 Installing Over an Existing Version or Upgrading

If you are running `bootstrap.sh` on an existing machine—whether upgrading an active Nix Home Manager configuration or migrating from the legacy v1.x imperative shell scripts—`bootstrap.sh` safeguards your workflow through an automated 4-stage lifecycle:

```mermaid
flowchart LR
    A["1. Pre-Flight Detection\n(Scan legacy bins & dotfile backups)"] --> B["2. Atomic Switch\n(Home Manager build & auto-backup)"]
    B --> C["3. Self-Test Verification\n(Verify starship, git, nvim, direnv, mesh)"]
    C --> D["4. Safe Cleanup Offer\n(Prompt or --cleanup flag to prune residue)"]
```

1. **Pre-Flight Detection**:
   Scans for historical artifacts from previous installs without modifying them:
   - **Shadowed / Duplicate Host Binaries**: Stale binaries in `/usr/local/bin` or `~/.local/bin` (e.g., `nvim`, `k9s`, `starship`, `minikube`, `flux`, `argocd`, `sops`) that could shadow or collide with Nix packages.
   - **Stale Dotfile Backups**: Obsolete backup files (`~/.bashrc.bak`, `~/.tmux.conf.bak`, and older `~/.bashrc.backup-*`).
   - **Obsolete Residue Directories**: Legacy tool directories superseded by declarative Nix (e.g., `~/.tmux/plugins/tpm`, `~/.local/share/blesh`, `~/.local/share/lunarvim`).
   - **Imperative Nix Profile Collisions**: Packages imperatively installed via `nix profile install` (e.g., legacy `devenv`).

2. **Atomic Switch & Safe Backup**:
   Home Manager compiles your new environment first. Existing active dotfiles (`~/.bashrc`, `~/.tmux.conf`) are backed up automatically with a timestamp (`.$BACKUP_EXT`) before new declarative symlinks are applied.

3. **Self-Test Verification**:
   Before asking to delete any old files, `bootstrap.sh` executes an automated health check:
   - Verifies core CLI tools (`starship`, `git`, `tmux`, `nvim`, `direnv`, `just`) in `~/.nix-profile/bin`.
   - Verifies shell integration in `~/.bashrc`.
   - Verifies Tier 2 container mesh configs in `~/.local/share/local-services/`.

4. **Interactive or Automated Cleanup Offer**:
   - **Interactive Terminal**: Displays an itemized inventory of detected legacy files and offers an interactive confirmation prompt:
     ```bash
     Would you like to clean up these legacy / duplicate artifacts now? (y/N)
     ```
   - **Automatic Cleanup (`--cleanup` or `--clean`)**: Runs the switch, passes self-tests, and automatically cleans up detected legacy artifacts without prompting.
   - **Preserve All Backups (`--no-cleanup`)**: Skips the cleanup prompt and leaves all existing backups intact.

### Available Bootstrap Flags

| Flag | Purpose | Recommended Use |
| :--- | :--- | :--- |
| `./bootstrap.sh` | Standard declarative activation with interactive cleanup prompt | Upgrades and day-to-day sync |
| `./bootstrap.sh --with-host-deps` | Enables rootless Podman, port 80/443 sysctl, and local SSL CA trust | First-time machine setup |
| `./bootstrap.sh --with-office` (or `--office`) | Installs ONLYOFFICE Desktop Editors & Microsoft TrueType fonts | Local office suite setup |
| `./bootstrap.sh --uninstall-office` | Uninstalls ONLYOFFICE Desktop Editors and Microsoft TrueType fonts | Remove local office suite |
| `./bootstrap.sh --with-herdr` (or `--herdr`) | Installs Herdr agent supervisor runtime (`herdr`, `hc`) into `~/.local/bin` | Terminal AI agent orchestration |
| `./bootstrap.sh --cleanup` (or `--clean`) | Automatically cleans up detected legacy/duplicate artifacts after self-test verification | Automated installs & clean upgrades |
| `./bootstrap.sh --no-cleanup` | Skips legacy artifact detection and keeps all backups intact | Safe testing without touching old files |
| `./bootstrap.sh --build` (or `--dry-run`) | Dry-run build testing flake evaluation without mutating `$HOME` | CI, validation, syntax checks |
| `./bootstrap.sh --profile <name>` | Manually specify target profile (`wsl`, `cachyos`, `darwin`) | Testing cross-platform profiles |

After bootstrap completes, reload your shell:
```bash
exec bash
```

---

## 🛠️ 3. Creating New Projects with Devenv (Tier 3)

**Golden Rule of v2.0**: *Never install language compilers globally.*  
Instead, every repository declares its own isolated compilers and tools via [Devenv](https://devenv.sh/).

### Quick Project Initialization
Initialize a new project workspace using any of the built-in stack templates:

```bash
mkdir my-new-project && cd my-new-project

# 1. Standard Minimal Starter
nix flake init -t github:TonyHsieh/setup-linux-scripts

# 2. Node.js & TypeScript (Node 22, pnpm, Biome)
nix flake init -t github:TonyHsieh/setup-linux-scripts#node

# 3. Python AI / Backend (Python, uv, ruff)
nix flake init -t github:TonyHsieh/setup-linux-scripts#python

# 4. Systems Rust (Rust toolchain, cargo-watch, rust-analyzer)
nix flake init -t github:TonyHsieh/setup-linux-scripts#rust

# 5. Go Developer Environment (Go 1.23+, gopls, golangci-lint, delve)
nix flake init -t github:TonyHsieh/setup-linux-scripts#go

# 6. Rust & WebAssembly / WASM (wasm-pack, wasm-bindgen, binaryen, wabt)
nix flake init -t github:TonyHsieh/setup-linux-scripts#rust-wasm
# or alias:
nix flake init -t github:TonyHsieh/setup-linux-scripts#wasm

# 7. TypeScript & Effect-TS (Node 22, pnpm, tsx, Biome, Effect ecosystem)
nix flake init -t github:TonyHsieh/setup-linux-scripts#ts-effect
# or alias:
nix flake init -t github:TonyHsieh/setup-linux-scripts#effect

# 8. Scala 3 & ZIO (Java 21 LTS, sbt, scala-cli, Metals LSP)
nix flake init -t github:TonyHsieh/setup-linux-scripts#scala-zio
# or alias:
nix flake init -t github:TonyHsieh/setup-linux-scripts#zio

# 9. Kubernetes & CKAD (kubectl, minikube, helm, k9s, exam aliases)
nix flake init -t github:TonyHsieh/setup-linux-scripts#kubernetes
```

This creates three starter files in your project directory:
* **`flake.nix`**: The project Nix flake entry point.
* **`devenv.nix`**: Your declarative project dependencies, compilers, and tools.
* **`.envrc`**: Directs `direnv` to automatically load the project environment.

> [!TIP]
> **Detailed Template Catalog & Manifest Auto-Sync**:  
> For an in-depth breakdown of all 9 templates, toolchains, and auto-sync behaviors (`watch_file`, `go.mod`, `Cargo.toml`, `package.json`, `build.sbt`), read **[`docs/devenv.md#built-in-project-flake-templates-multi-language-stack-catalog`](docs/devenv.md#built-in-project-flake-templates-multi-language-stack-catalog)**.

---

### Working with Your Environment (Two Workflows)

#### Workflow A: Automatic Directory Activation with `direnv` (Recommended)
Allow `direnv` once inside the project:
```bash
direnv allow
```
Whenever you `cd` into the project directory, your language compilers, packages, and environment variables **instantly activate**. When you `cd` out, they leave your shell completely clean!

#### Workflow B: Manual Activation via `devenv shell`
If you prefer not to use `direnv`:
```bash
devenv shell
```
Drops you into an interactive subshell with all project tools loaded. Type `exit` to leave.

---

### Concrete `devenv.nix` Examples

#### Example 1: Full-Stack Node.js & TypeScript Project
```nix
{ pkgs, ... }:

{
  # 1. Isolated Language Toolchains
  languages.javascript = {
    enable = true;
    package = pkgs.nodejs_22;
    pnpm.enable = true;
  };
  languages.typescript.enable = true;

  # 2. CLI Utilities for this Project
  packages = with pkgs; [
    docker-compose
    jq
  ];

  # 3. Environment Variables
  env = {
    PORT = "3000";
    NODE_ENV = "development";
  };

  # 4. Git Pre-Commit Quality Checks
  pre-commit.hooks = {
    trailing-whitespace-fixer.enable = true;
    check-json.enable = true;
  };

  enterShell = ''
    echo "⚡ Node.js $(node --version) environment ready!"
  '';
}
```

#### Example 2: Python Machine Learning & AI Project (uv / venv / CUDA)
```nix
{ pkgs, ... }:

{
  # 1. Isolated Python Engine & Writable Virtualenv
  languages.python = {
    enable = true;
    venv.enable = true;
    uv.enable = true;
  };

  # 2. System Libraries for Native Wheels (PyTorch, Transformers, SentencePiece)
  packages = with pkgs; [
    ruff
    git
    jq
    stdenv.cc.cc.lib
    zlib
  ];

  enterShell = ''
    # WSL2 GPU Acceleration: expose Windows NVIDIA CUDA driver shims (/usr/lib/wsl/lib)
    if [ -d "/usr/lib/wsl/lib" ]; then
      export LD_LIBRARY_PATH="/usr/lib/wsl/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      if [[ ":$PATH:" != *":/usr/lib/wsl/lib:"* ]]; then
        export PATH="/usr/lib/wsl/lib:$PATH"
      fi
    fi

    # Ensure virtualenv activate script preserves WSL2 CUDA library path when sourced outside devenv
    if [ -n "''${VIRTUAL_ENV:-}" ] && [ -f "$VIRTUAL_ENV/bin/activate" ] && [ -d "/usr/lib/wsl/lib" ]; then
      if ! grep -q "/usr/lib/wsl/lib" "$VIRTUAL_ENV/bin/activate"; then
        echo "" >> "$VIRTUAL_ENV/bin/activate"
        echo "# WSL2 GPU Acceleration: expose Windows NVIDIA CUDA driver shims" >> "$VIRTUAL_ENV/bin/activate"
        echo 'if [ -d "/usr/lib/wsl/lib" ]; then' >> "$VIRTUAL_ENV/bin/activate"
        echo '    export LD_LIBRARY_PATH="/usr/lib/wsl/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"' >> "$VIRTUAL_ENV/bin/activate"
        echo 'fi' >> "$VIRTUAL_ENV/bin/activate"
      fi
    fi

    # Ensure pip executable is seeded for notebook '!pip install' compatibility
    if [ ! -f "$VIRTUAL_ENV/bin/pip" ]; then
      uv pip install pip --quiet 2>/dev/null || true
    fi

    # Auto-sync dependencies on directory entry via direnv
    if [ -f requirements.txt ]; then
      echo "📦 Syncing dependencies from requirements.txt via uv..."
      uv pip install -r requirements.txt
    fi

    echo "🐍 Python $(python3 --version 2>/dev/null) | uv ready!"
    echo "💡 Virtualenv active at: $VIRTUAL_ENV"
  '';
}
```

#### Example 3: Systems Rust & Cargo Project
```nix
{ pkgs, ... }:

{
  # 1. Rust Toolchain (Compiler + Linter + Formatter)
  languages.rust = {
    enable = true;
    channel = "stable";
    components = [ "rustc" "cargo" "clippy" "rustfmt" "rust-src" ];
  };

  # 2. Build Dependencies
  packages = with pkgs; [
    pkg-config
    openssl
  ];

  # 3. Pre-Commit Hooks
  pre-commit.hooks = {
    clippy.enable = true;
    rustfmt.enable = true;
  };

  enterShell = ''
    echo "🦀 Rust $(rustc --version) dev shell active"
  '';
}
```

#### Example 4: Kubernetes & CKAD Study Stack
```nix
{ pkgs, ... }:

{
  packages = with pkgs; [
    kubectl
    minikube
    kubernetes-helm
    k9s
    kustomize
    yq-go
    jq
  ];

  enterShell = ''
    alias k=kubectl
    complete -o default -F __start_kubectl k 2>/dev/null || true
    source <(kubectl completion bash 2>/dev/null) 2>/dev/null || true

    export do="--dry-run=client -o yaml"
    export now="--force --grace-period=0"

    echo "☸️  CKAD & Kubernetes Environment Loaded!"
  '';
}
```

> [!TIP]
> **Taking Kubernetes courses like Sander van Vugt's CKAD?**  
> Never run course scripts that mutate `/usr/local/bin` or `apt`. Follow our step-by-step case study in **[`docs/day-to-day-workflow.md`](docs/day-to-day-workflow.md)** to run course labs in an isolated Minikube + Podman container environment.

---

### 🎮 WSL2 NVIDIA & CUDA GPU Acceleration (PyTorch, Transformers, ML)

When developing inside **WSL2** with an NVIDIA GPU (e.g. RTX 4070 Laptop GPU), standard native Linux driver setups do not apply:
* **The Paravirtualized WSL Architecture**: Windows hosts the actual driver kernel (`/dev/dxg`) and mounts user-mode driver libraries into `/usr/lib/wsl/lib` inside WSL2 (providing `libcuda.so.1`, `libnvidia-ml.so.1`, and `nvidia-smi`).
* **The Nix Linker Problem**: While native Ubuntu host packages query `/etc/ld.so.cache` (populated by `/etc/ld.so.conf.d/ld.wsl.conf`), **Nix / Devenv binaries bypass host ldconfig completely**. Without explicit library path forwarding, PyTorch fails with `Found no NVIDIA driver on your system`.
* **Zero-Pollution Architecture**:
  1. **Template-Level Auto-Wiring**: Our [`templates/python`](templates/python) and project `devenv.nix` detect `/usr/lib/wsl/lib` on entry and inject it into `LD_LIBRARY_PATH`. When leaving the directory via `direnv`, the path is cleanly unloaded.
  2. **Standalone Virtualenv Compatibility**: `enterShell` automatically patches `.devenv/state/venv/bin/activate` with an `activate` / `deactivate` hook so sourcing the venv directly outside devenv preserves full CUDA access without leaking variables into the host shell.
  3. **Host-Wide Shell Integration** ([`home/wsl.nix`](home/wsl.nix)):
     * `nvidia-smi` aliased and guaranteed in PATH.
     * `wsl-cuda`: Function to enable WSL2 CUDA paths in any ad-hoc interactive session.
     * `patch-venv-cuda <venv_dir>`: Utility to patch any standalone virtual environment created outside Devenv (e.g., via `uv venv` or `python3 -m venv`).

**Verification Test**:
```bash
python -c 'import torch; print("CUDA Available:", torch.cuda.is_available(), "| Device:", torch.cuda.get_device_name(0))'
# Output: CUDA Available: True | Device: NVIDIA GeForce RTX 4070 Laptop GPU
```

---

## 🚦 4. Local Services & Rootless Container Mesh (Tier 2)

The repository provides a rootless Podman stack with Traefik v3 ingress and automatic `*.localhost` SSL routing.

### Available Services

| Service | Local Endpoint | Profile | Description |
| :--- | :--- | :--- | :--- |
| **BentoPDF UI** | [https://pdf.localhost](https://pdf.localhost) | Default | Privacy-first PDF merger, compressor, split, and editor |
| **Traefik Dashboard** | [https://traefik.localhost/dashboard/](https://traefik.localhost/dashboard/) | Default | Real-time proxy metrics, router rules, and health (port 8088) |
| **PostgreSQL Database** | `localhost:5432` | Default | Local dev DB (`devuser` / `devpassword` / `devdb`) |
| **Ollama Local LLM** | [https://ollama.localhost](https://ollama.localhost) | `llm` | Offline LLM inference engine & OpenAI-compatible endpoint (port 11434) |
| **llama.cpp CUDA (Qwen4)** | [https://llama.localhost](https://llama.localhost) | `qwen4` | On-demand hybrid CPU/GPU MoE inference server (`Qwen4-35B-A3B`, port 8080) |
| **Ubooquity 3 Books** | [https://books.localhost](https://books.localhost) | `books` / `apps` | Folder-preserving e-book and comic reader UI (mounts `$HOME/Books`) |
| **Plex Media Server** | [https://plex.localhost](https://plex.localhost) | `media` | Local media streaming server (mounts `$HOME/Media`, port 32400) |
| **Playwright MCP** | Stdio (On-demand) | Agent Tool | Headless browser automation & accessibility snapshots for AI agents (zero idle RAM) |

### Task Runner Commands (`jl` Alias)
Manage the local services using the `jl` task runner:

```bash
# Core Services
jl status       # View status of running container services
jl up           # Start core container mesh (Traefik, BentoPDF, PostgreSQL)
jl down         # Stop all local container services
jl restart      # Restart all container services
jl logs         # Follow real-time service logs (or: jl logs bentopdf)
jl certs        # Regenerate local wildcard SSL certificates (*.localhost)
jl mcp-info     # Show OpenCode & Hermes MCP connection snippets

# 🦙 On-Demand Local LLM & Web UI (Ollama & Open WebUI)
jl up-llm       # Start Ollama service on https://ollama.localhost & port 11434
jl down-llm     # Stop Ollama service
jl up-webui     # Start Open WebUI on https://chat.localhost (auto-starts Ollama)
jl down-webui   # Stop Open WebUI service
jl llm-pull <m> # Pull model into Ollama (e.g., jl llm-pull qwen2.5-coder:7b)
jl llm-run <m>  # Start interactive chat REPL (e.g., jl llm-run qwen2.5-coder:1.5b)
jl llm-list     # List downloaded local models
jl llm-status   # Display active models and memory footprint

# 🧠 On-Demand Hybrid CPU/GPU MoE Inference (Qwen4-35B-A3B via llama.cpp CUDA)
jl up-qwen4-32k       # Start Qwen4 (32K ctx, f16 KV cache; auto-stops Ollama for exclusive VRAM)
jl up-qwen4-64k       # Start Qwen4 (64K ctx, q8_0 KV cache; fits 8 GB VRAM)
jl up-qwen4-webui     # Start Qwen4 + Open WebUI on https://chat.localhost
jl down-qwen4         # Stop llama-cpp CUDA container
jl qwen4-status       # Check /health and /v1/models on http://127.0.0.1:8080
jl qwen4-logs         # Follow download progress, VRAM footprint, and tok/s logs


# 📚 On-Demand Homelab Services
jl up-books     # Start Ubooquity 3 e-book server (https://books.localhost)
jl down-books   # Stop Ubooquity server
jl up-media     # Start Plex media server (https://plex.localhost)
jl down-media   # Stop Plex server

# 🌐 On-Demand Tailscale Private Mesh Ingress (Access Away from Home)
jl up-remote     # Start all dedicated Tailscale ingress nodes on Port 443 (in-memory auth key)
jl down-remote   # Stop all Tailscale ingress nodes
jl test-remote   # Run automated regression test suite (verifies 51+ ingress & security rules)
jl remote-info   # Show active MagicDNS private HTTPS endpoints (pdf-<id>, chat-<id>, etc.)
jl remote-status # Check connection status across all dedicated nodes
jl remote-auth   # Display authorization link if any node needs first-time login
jl register-key  # Register host SSH key in .sops.yaml & re-encrypt secrets for this machine
jl sync-auth-key # Verify SOPS decryption & sanitize local disk (zero plaintext tokens)
jl rotate-auth-key # Manually rotate 90-day Tailscale auth key via scoped OAuth API

# 🔒 Tailscale SSH Host Management (Zero-Trust Terminal Access)
jl up-ssh        # Enable and configure host Tailscale SSH daemon (in-memory auth key)
jl status-ssh    # Check host Tailscale SSH status, MagicDNS address, and listener
jl down-ssh      # Disable Tailscale SSH on the host

# 🖥️ Remote Desktop Management (Native RDP & Web Gateway)
jl up-desktop    # Enable host Remote Desktop server (krdp on Linux / Screen Sharing on macOS)
jl status-desktop # Check Remote Desktop listening ports, addresses, and connection URLs
jl down-desktop  # Disable Remote Desktop on the host

# 🐂 Herdr Agent Supervisor Runtime (Layer 2 Orchestration)
jl herdr-up      # Start Herdr background daemon (hc daemon start)
jl herdr-status  # Check Herdr supervisor status and active agent panes
jl herdr-reload  # Reload Herdr configuration live (e.g., prefix key, keybindings)
jl herdr-down    # Stop Herdr background daemon
jl herdr-spawn <a> # Spawn agent pane in Herdr (e.g., jl herdr-spawn agy or claude)
jl update-agents # Surgically update AI CLI agents (llm-agents) without local compilation

# 🛡️ Autonomous Agent Sandboxes (Layer 2 & Layer 3)
jl agent-sandbox <a> [br] # Spawn agent in isolated worktree with safeGit & stripped secrets (L2)
jl build-agent-image     # Build declarative OCI image via Nix and load into Podman
jl agent-container <a> [br] [m] [rt] # Run agent in rootless Podman/gVisor container (L3, modes: cloud/local)

# 🐝 Hermes Kanban Multi-Agent Swarms
jl kanban-init-profiles           # Seed sample AI model profiles (agy-neon-medium, claude-api, local-opencode, local-ollama, openrouter-fast)
jl kanban-profiles                # List installed Hermes profiles & available repo templates
jl kanban-board [board]           # View active tasks and status on the Hermes Kanban board
jl kanban-triage [board]          # List board & auto-expand error details for every blocked card
jl herdr-kanban [board]           # Launch 3-pane Herdr Mission Control (Live Board + Logs + Triage Shell)
jl kanban-swarm <target> [board] [worker] [verifier] [synthesizer] # Dispatch swarm (defaults to agy-neon-medium)

jl up-all        # Start ALL core and optional profile services simultaneously
```

### 🌐 Multi-Device & Platform Differences (Arch/CachyOS vs WSL2 vs macOS)

When deploying across different environments (such as your `envy`, `asus`, WSL2, or macOS machines), the system automatically adapts to platform-specific networking and security configurations:

| Component / Requirement | Arch Linux / CachyOS (Bare Metal) | Ubuntu 24.04 (WSL2) | macOS (Darwin) |
| :--- | :--- | :--- | :--- |
| **Container Engine** | Native Rootless Podman via systemd user socket | Rootless Podman inside WSL2 distribution | Podman Machine (Linux VM via hypervisor) |
| **Rootless DNS & Let's Encrypt** | Host uses `systemd-resolved` (`127.0.0.53`). Home Manager writes `~/.config/containers/containers.conf` with `dns_servers = ["1.1.1.1", "8.8.8.8"]` to prevent ACME TLS handshake timeouts. | WSL automatically bridges Windows DNS; explicit `containers.conf` fallback ensures consistent resolution across vEthernet switches. | DNS is proxied via `gvproxy` bridging to macOS system resolvers; `containers.conf` applies inside VM. |
| **Tailscale Ingress (Port 443)** | Dedicated container sidecars per service; auto-detects `TS_MACHINE_ID` (`envy`, `asus`, etc.). | Supported via container sidecars; recommended to use WSL mirrored networking (`networkingMode=mirrored`). | Supported via container sidecars or host-level Tailscale macOS client. |
| **Remote SSH Terminal** | Host-level [Tailscale SSH](docs/tailscale-ssh.md) (`jl up-ssh`); allows `ssh thsieh@<machine>` with Tailnet identity authentication and zero open host ports. | Tailscale SSH in WSL2 distro or Windows host Tailscale (`jl up-ssh`). | Tailscale SSH via macOS system daemon (`jl up-ssh`). |
| **Remote Desktop Entrypoint** | [Remote Desktop Guide](docs/remote-desktop.md) (`jl up-desktop`): Native Wayland RDP (`krdp` on KDE Plasma 6 port 3389) + web client (`https://desktop-<id>.komodo-sole.ts.net`). | Windows Remote Desktop / WSLg (`jl up-desktop`). | Built-in macOS Screen Sharing over Tailscale (`jl up-desktop`). |
| **Port 80 $\rightarrow$ 443 Redirection** | Native HTTP 301 Permanent Redirect on Port 80 via `tailscale serve` to upgrade mobile browsers seamlessly. | Identical HTTP 301 behavior across all configurations. | Identical HTTP 301 behavior across all configurations. |
| **Auth Key Decryption** | In-memory ephemeral decryption via SOPS using native host `~/.ssh/id_ed25519`. Zero secrets stored on disk. | In-memory ephemeral decryption via WSL host `~/.ssh/id_ed25519`. Zero secrets stored on disk. | In-memory ephemeral decryption via macOS `~/.ssh/id_ed25519` or `age`. Zero secrets stored on disk. |
| **Adding a Machine to SOPS** | Run `jl register-key`, push `.sops.yaml`, and re-encrypt via GitHub Actions or peer `sops updatekeys -y secrets/tailscale.enc.yaml`. | Same across Linux, WSL2, and macOS ([step-by-step](docs/tailscale-auth-key-rotator.md#-step-by-step-onboarding-a-brand-new-machine)). | Same across Linux, WSL2, and macOS ([step-by-step](docs/tailscale-auth-key-rotator.md#-step-by-step-onboarding-a-brand-new-machine)). |
| **Regression Testing** | `jl test-remote` validates disk secret zero-exposure, DNS fallback, sidecars, and Port 80/443 schemas. | Supported via `jl test-remote`. | Supported via `jl test-remote`. |

### 🔒 Certificate Lifecycles & Automated Renewals

You do **not** need to manually renew certificates. Both local and remote layers feature automated lifecycle management:

| Certificate Domain | Authority | Validity | Renewal Mechanism | User Action Needed? |
| :--- | :--- | :--- | :--- | :--- |
| **`*.ts.net` (Remote Ingress)** | Let's Encrypt | 90 Days | Auto-renewed via ACME at **60 days** by the Tailscale sidecars | **No** (Fully hands-off) |
| **`*.localhost` (Local Mesh)** | `mkcert` Local CA | 825 Days (~2.3 yrs) | Auto-generated by `jl up` / `jl certs` | **No** (Auto-created if missing) |

* **Automatic HTTP $\rightarrow$ HTTPS 301 Redirection**: All remote Tailscale endpoints (`pdf-<id>`, `chat-<id>`, `books-<id>`, `plex-<id>`, `ollama-<id>`, `traefik-<id>`) bind Port 80 with `"HTTP": true` and issue an immediate `HTTP 301 Moved Permanently` redirect to HTTPS. Mobile browsers (like iOS Safari and Android Chrome) cache this rule and automatically upgrade future visits.
* **Persistent TLS Storage**: Tailscale TLS certificates and cryptographic keys are stored inside persistent Podman volumes (`tailscale-<service>-state:/var/lib/tailscale`), ensuring background renewals survive reboots and container upgrades.

### 🔑 First-Time New Machine Tailscale & SOPS Onboarding

On a freshly bootstrapped machine, complete these steps once so it can decrypt `secrets/tailscale.enc.yaml` in memory, join the host Tailnet, and start `jl up-remote` (note: `./bootstrap.sh` now also prompts interactively for Git identity in `~/.gitconfig` and host Tailscale onboarding `[Y/n]` if not yet configured):

```bash
# 1. Generate ~/.ssh/id_ed25519 (if missing) & append public key to .sops.yaml
jl register-key

# 2. Add the public key to GitHub (via gh CLI or https://github.com/settings/keys) & verify
gh ssh-key add ~/.ssh/id_ed25519.pub --title "$(hostname -s)-WSL"
ssh -T git@github.com

# 3. Switch remote from HTTPS to SSH (if cloned via HTTPS)
git remote set-url origin git@github.com:TonyHsieh/setup-linux-scripts.git

# 4. Set Git identity in ~/.gitconfig (not --global, since ~/.config/git/config is a read-only Nix symlink)
git config --file ~/.gitconfig user.name "Your Name"
git config --file ~/.gitconfig user.email "your-github-email@example.com"

# 5. Commit & push .sops.yaml (triggers GitHub Actions to re-encrypt, or run 'sops updatekeys -y secrets/tailscale.enc.yaml' on an authorized peer)
git add .sops.yaml && git commit -m "chore(sops): authorize $(hostname -s) SSH key" && git push

# 6. Pull re-encrypted secret, verify SOPS decryption, join host Tailnet & start ingress
git pull && jl sync-auth-key && jl init-tailscale && jl up-remote
```

> [!TIP]
> * **Tailscale & SOPS Deep Dive (What & Why)**: **[docs/tailscale-auth-key-rotator.md](docs/tailscale-auth-key-rotator.md)** (envelope encryption, GitHub Actions rotation, and [new-machine onboarding](docs/tailscale-auth-key-rotator.md#-step-by-step-onboarding-a-brand-new-machine)).
> * **Remote HTTPS Endpoints, Sidecars & Hermes Webapp**: **[docs/tailscale-ingress.md](docs/tailscale-ingress.md)** (Port 443 MagicDNS routing, `TS_MACHINE_ID`, and [Hermes Webapp over Tailscale Serve](docs/tailscale-ingress.md#-hermes-webapp--mobile-access-over-tailscale-serve)).
> * **Zero-Trust SSH & Remote Desktop**: **[docs/tailscale-ssh.md](docs/tailscale-ssh.md)** (`jl up-ssh`) and **[docs/remote-desktop.md](docs/remote-desktop.md)** (`jl up-desktop`).
> * **Local Services, Ollama & Qwen4 (`llama.cpp` CUDA)**: **[docs/local-services.md](docs/local-services.md)**, **[docs/ollama-guide.md](docs/ollama-guide.md)**, **[Hybrid CPU/GPU MoE Guide (Qwen4-35B-A3B)](docs/ollama-guide.md#-9-hybrid-cpugpu-moe-inference-via-llamacpp-qwen4-35b-a3b)**, and **[Local Model Supply-Chain & Chat-Template Security](docs/ollama-guide.md#-11-local-model-supply-chain--chat-template-security)**.

---

## 🤖 5. Terminal AI Agents & MCP Tooling

Modern AI developer agents and supervisors are provisioned and pre-configured out of the box:

* **[Herdr](https://github.com/herdrdev/herdr)** (`herdr` / shorthand `hc`): Agent supervisor and terminal multiplexer runtime.
  - Layer 2 terminal supervisor providing session persistence and an attention queue for multi-agent workflows.
  - Concurrently coordinates **Google Antigravity CLI (`agy`)**, **OpenCode (`oc`)**, and **Hermes Agent (`ha`)**.
  - Programmatic subagent delegation via CLI/socket API (`hc spawn`, `hc send`, `hc wait`).
  - Read the complete **[docs/herdr-guide.md](docs/herdr-guide.md)** for architecture, local Ollama vs. Google Gemini model routing, and multi-agent coordination examples.
* **[OpenCode](https://opencode.ai/)** (`opencode` / shorthand `oc`): Open-source pair programming agent.
  - Pre-configured with the **Google Antigravity (`agy`)** skill and `/agy` command.
  - Pre-configured with containerized on-demand **Playwright MCP**.
* **[Hermes Agent](https://nousresearch.com/)** (`hermes` / shorthand `ha`): Autonomous research and development agent by Nous Research.
  - Pre-configured with containerized on-demand **Playwright MCP**.
  - **Remote Web & Mobile Access**: Exposed privately over Tailscale Serve (`https://envy.komodo-sole.ts.net` $\rightarrow$ `127.0.0.1:9120`) with password auth (`hermes webapp password`). Telegram polling was intentionally disabled in `~/.hermes/.env` so prompts and tool outputs stay 100% inside the private WireGuard Tailnet instead of transiting Telegram's cloud servers. See **[docs/opencode-hermes-guide.md](docs/opencode-hermes-guide.md#54-remote-web--mobile-access-hermes-webapp-over-tailscale-serve)** and **[docs/tailscale-ingress.md](docs/tailscale-ingress.md#-hermes-webapp--mobile-access-over-tailscale-serve)**.
* **[Google Antigravity CLI](https://antigravity.google.com)** (`agy`): Deep reasoning and Google Cloud orchestration tool.

### Testing Playwright MCP
Agents run Playwright on-demand via container stdio (`podman run -i --rm --init --network=host --label ephemeral=true mcr.microsoft.com/playwright/mcp`). You can test the engine anytime:
```bash
echo '{"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "test", "version": "1.0"}}}' | podman run --rm -i mcr.microsoft.com/playwright/mcp
```

### Curated Agent Skills & Lifecycle Plugins
Portable `SKILL.md` workflows (curated [`pstack`](https://github.com/cursor/plugins/tree/main/pstack) skills: `correct`, `blast-radius`, `tdd`, `how`, `unslop`, `benchmark-checklist`) are pinned in [`flake.nix`](flake.nix) and fanned out declaratively across OpenCode, Antigravity, Claude Code, and Hermes via [`home/ai-agents.nix`](home/ai-agents.nix). Native lifecycle-hook plugins like [**Ponytail**](https://github.com/DietrichGebert/ponytail) are wired per agent to avoid duplicate prompt injection.
* Read the complete **[`docs/agent-skills-and-plugins.md`](docs/agent-skills-and-plugins.md)** for setup commands, skill catalog, and update workflows (`nix flake update ponytail cursor-plugins && ./bootstrap.sh`).

---

## ⚡ 6. Common Day-to-Day Commands Cheat Sheet

| Category | Command | Description |
| :--- | :--- | :--- |
| **Nix Environment** | `./bootstrap.sh` | Apply declarative changes from this repo |
| **Nix Flake Check** | `nix flake check` | Validate syntax and schema of flake definitions |
| **Devenv Info** | `devenv info` | View active compilers and packages in a project |
| **Devenv Processes** | `devenv up` | Start background services declared in `devenv.nix` |
| **Container Mesh** | `jl status` | View local container status |
| **Container Mesh** | `jl restart` | Restart Traefik, BentoPDF, and PostgreSQL |
| **PostgreSQL CLI** | `psql -h localhost -U devuser -d devdb` | Native host CLI connection to dev database |
| **AI Supervisor** | `hc` / `jl herdr-up` | Shorthand for Herdr supervisor and daemon start |
| **AI Agents** | `oc` / `ha` / `agy` | Shorthand for OpenCode, Hermes, and Google Antigravity |
| **Git Shorthands** | `gs`, `gd`, `gl`, `gc`, `gp` | Fast git status, diff, log graph, commit, push |
| **Kubernetes** | `k` | Shorthand for `kubectl` |

### 💡 Customizing Shell Aliases, Secrets & Git Settings

| Scope | Location | How to Apply | Tracked in Git? |
| :--- | :--- | :--- | :--- |
| **Permanent & Shared Aliases** | [`home/shell.nix`](home/shell.nix) (`shellAliases`) | Run `./bootstrap.sh` | ✅ Yes (replicated across all your machines) |
| **Declarative Git Settings** | [`home/git.nix`](home/git.nix) (`programs.git.settings`) | Run `./bootstrap.sh` | ✅ Yes (`push.autoSetupRemote`, `nvim` editor, aliases) |
| **Machine-Specific / Private** | `~/.bashrc.local` (aliases, secret tokens) | Takes effect immediately | ❌ No (safe for private keys & local paths) |

### 🔧 Declarative Git Setup & Automatic Remote Tracking (`home/git.nix`)

Global Git settings are declaratively managed in [`home/git.nix`](home/git.nix) and synchronized across all machines via Home Manager:
* **Automatic Remote Branch Setup (`push.autoSetupRemote = true`)**: Eliminates the need to remember `-u` or `--set-upstream` when pushing a newly created local branch. Running `git push` (or the `gp` alias) automatically creates and links the upstream tracking branch on `origin`.
* **Core Defaults**: `init.defaultBranch = "main"`, `pull.rebase = false`, and `core.editor = "nvim"`.
* **Native Git Aliases**: `s` (`status`), `l` (`log --oneline --decorate --graph`), `d` (`diff`), `co` (`checkout`), `br` (`branch`), `ci` (`commit`), working alongside shell aliases (`gs`, `gd`, `gl`, `gc`, `gp`).

> [!TIP]
> For detailed instructions on adding global CLI tools, routing new web services through Traefik, or configuring project environments, consult the complete **[`docs/day-to-day-workflow.md`](docs/day-to-day-workflow.md)**.

---

## 🔄 7. Rollback & Generation Management

Nix Home Manager keeps a history of every change made to your user profile:

```bash
# List all previous generations
home-manager generations

# Roll back to a specific generation ID
home-manager switch --generation <ID>
```

---

## ⚠️ 8. Legacy Scripts Archive (v1.x)

The original procedural scripts and templates are archived under [`legacy/`](legacy/README.md) for historical reference:
- [`legacy/install-dev-env.sh`](legacy/install-dev-env.sh)
- [`legacy/install-local-services.sh`](legacy/install-local-services.sh)
- [`legacy/uninstall-dev-env.sh`](legacy/uninstall-dev-env.sh)

> [!CAUTION]
> **Do not run `legacy/uninstall-dev-env.sh` on an active Nix installation.**  
> It was designed for the imperative v1.x setup and will delete or unlink active Home Manager symlinks. To safely detect and prune legacy v1.x artifacts without harming your declarative environment, simply run [`./bootstrap.sh --cleanup`](bootstrap.sh) (see [Section 2](#-installing-over-an-existing-version-or-upgrading)).

---

## 📝 9. Changes & Architectural Fixes (CHANGES)

### 2026-12-02: HP ENVY Notebook (CachyOS) Wi-Fi & Lid-Open `rfkill` Fixes
* **HP ENVY Hardware Guide**: Added [`docs/hp-envy-cachyos.md`](docs/hp-envy-cachyos.md) documenting Tier 0 native host fixes for the HP ENVY Notebook (`envy`, board `816D`, Intel Wireless 3165):
  * **Lid-Open `rfkill` Soft-Block**: Added `/etc/udev/hwdb.d/90-hp-envy-lid-rfkill.hwdb` to override generic HP `KEYBOARD_KEY_d7=wlan` (`e057`/`0xd7` on lid open, `e058`/`0xd8` on lid close).
  * **IPv4 Mesh Roam Stability**: Required IPv4 (`ipv4.may-fail no`, `ipv4.dhcp-timeout 60`) in NetworkManager to prevent getting stuck in an IPv6-only state after mesh AP roams.
  * **Intel 3165 Power Save & DNS Race**: Disabled Wi-Fi power saving (`/etc/NetworkManager/conf.d/wifi-powersave-off.conf`, `/etc/modprobe.d/iwlwifi.conf`) and switched `/etc/resolv.conf` to `/run/systemd/resolve/stub-resolv.conf` to eliminate NetworkManager/Tailscale `systemd-resolved` conflicts.

### 2026-11-11: Herdr Agent Supervisor Runtime Integration (Track A Phase 6)
* **Herdr Installer**: Added `--with-herdr` (or `--herdr`) opt-in flag to [`bootstrap.sh`](bootstrap.sh) that auto-detects system architecture (`x86_64`, `aarch64`), downloads the pre-compiled GitHub release from `herdrdev/herdr`, creates `hc` shorthand symlinks in `~/.local/bin/`, and falls back to `cargo install`.
* **Task Runner & Shell Aliases**: Added `jl herdr-up`, `jl herdr-status`, `jl herdr-down`, and `jl herdr-spawn` recipes to [`local-services/justfile`](local-services/justfile) and configured the `hc = "herdr"` shell alias in [`home/shell.nix`](home/shell.nix).
* **Comprehensive Herdr Guide**: Authored [`docs/herdr-guide.md`](docs/herdr-guide.md) addressing core operational questions: Google Antigravity CLI (`agy`) integration with PTY attachment, API vs. TUI terminal interfaces, local Ollama vs. hosted Google Gemini model routing, and automated multi-agent coordination pipelines.

### 2026-11-11: Track B Language Templates Completion & Ubooquity 3 Ingress
* **Track B Language Templates**: Implemented, verified, and cataloged 4 new declarative Devenv templates across [`flake.nix`](flake.nix) and [`templates/`](templates/):
  * **Go (`#go`)**: Go 1.23+, `gopls`, `golangci-lint`, Delve (`dlv`), and `go.mod` auto-sync.
  * **Rust & WebAssembly (`#wasm`, `#rust-wasm`)**: Stable Rust with `wasm32-unknown-unknown`, `wasm-pack`, `wasm-bindgen-cli`, `binaryen` (`wasm-opt`), and `wabt`.
  * **TypeScript & Effect-TS (`#effect`, `#ts-effect`)**: Node.js 22, pnpm, `tsx`, Biome, and Effect ecosystem guidance.
  * **Scala 3 & ZIO (`#zio`, `#scala-zio`)**: Eclipse Temurin Java 21 LTS, Scala 3, `sbt`, `scala-cli`, `scalafmt`, and Metals LSP.
* **Comprehensive Devenv Guide**: Added a dedicated template catalog and capabilities matrix in [`docs/devenv.md`](docs/devenv.md#built-in-project-flake-templates-multi-language-stack-catalog).
* **Ubooquity 3 Migration**: Replaced legacy Kavita with Ubooquity 3 (`books.localhost` and `books-<id>.komodo-sole.ts.net`), normalized root reverse proxy paths, enabled OPDS feeds (`/opds`), and verified on mobile e-readers (KyBook 3).

### 2026-11-02: Declarative Git Auto-Setup Remote Branch Tracking (`push.autoSetupRemote`)
* **Automatic Remote Branch Tracking**: Added `push.autoSetupRemote = true` to [`home/git.nix`](home/git.nix) (`programs.git.settings`) and host configuration (`git config --global push.autoSetupRemote true`). Pushing newly created branches with `git push` or `gp` automatically configures upstream tracking without requiring `git push -u origin <branch>`.
* **Documentation & Workflows**: Updated [`README.md`](README.md), [`docs/day-to-day-workflow.md`](docs/day-to-day-workflow.md), and [`docs/devenv.md`](docs/devenv.md) detailing declarative Git settings.

### 2026-10-23: ble.sh Restoration, Tmux Tiled Layout Fix & Ghost Session Elimination

#### 1. ble.sh Terminal Line Editor Restoration
* **Problem**: `ble.sh` stopped functioning completely across all interactive terminal sessions and tmux panes.
* **Root Cause**: Commit `3535c97` added `-z "${BLE_SESSION_ID:-}"` to guard against subshells. However, `ble.sh` explicitly executes `export BLE_SESSION_ID=...` on startup (line 9703 of `ble.sh`). Because this variable was exported into the environment, all child processes, subshells, new terminal tabs, and tmux panes inherited `$BLE_SESSION_ID`. The guard condition evaluated to false, completely preventing `ble.sh` from initializing anywhere.
* **Solution**:
  * **[`home/shell.nix`](home/shell.nix)**: Removed `-z "''${BLE_SESSION_ID:-}"` from both early initialization (`initExtra`) and late attachment blocks (`ble-attach`).
  * **Subshell Protection**: Preserved `-z "''${DEVENV_ROOT:-}"` and `-z "''${IN_NIX_SHELL:-}"` so that entering interactive `devenv shell` or `nix-shell` environments continues to cleanly suppress `ble.sh` and prevent PTY recursion loops.

#### 2. Tmux Multi-Pane Tiled Layout Restoration (3, 4, 6+ Panes)
* **Problem**: After restarting or recovering sessions via `tmux-resurrect` and `tmux-continuum`, multi-pane tiled layouts failed to restore properly, leaving panes vertically stacked or untiled.
* **Root Cause**: When `tmux-continuum` automatically restores sessions on server startup, the server runs in a headless/detached state with a fallback geometry of **80x24** (`default-size 80x24`). When `resurrect`'s `restore.sh` attempted to run `tmux select-layout "<layout>"`, the saved high-resolution tiled layout (e.g., 346x79 with multiple splits) was rejected because it exceeded the 80x24 canvas and minimum pane cell constraints. Because `restore.sh` suppresses layout errors (`>/dev/null 2>&1`), the command failed silently.
* **Solution**:
  * **[`home/tmux.nix`](home/tmux.nix)**: Added `set -g default-size 350x90`, allocating 31,500 virtual character cells to detached sessions. This ensures that arbitrary multi-pane tiled layouts (3, 4, 6+ panes) restore without geometry rejection.
  * **Preserving Custom Split Ratios**: Avoided forced equalize hooks (`select-layout -E`) so that custom vertical and horizontal height proportions (e.g. 55-line top pane vs 23-line bottom panes) remain intact on restore and attachment.
  * **Pane Contents**: Enabled `set -g @resurrect-capture-pane-contents 'on'`.
  * **Reload Keybinding**: Fixed `bind r` in [`home/tmux.nix`](home/tmux.nix) to source `~/.config/tmux/tmux.conf` (Home Manager XDG path) with a fallback to `~/.tmux.conf`.

#### 3. Ghost Session Elimination & Smart Session Launcher
* **Problem**: Invoking `tmux` without arguments repeatedly spawned empty single-pane numbered sessions (`3`, `4`, `5`, `6`). Continuum saved `state 6` (the latest single-pane ghost session), restoring the user into a blank pane and forcing manual `Ctrl-B s` navigation every time.
* **Solution**:
  * **[`home/shell.nix`](home/shell.nix)**: Added a smart `tmux()` shell wrapper and `t` alias. When invoked interactively with no arguments, it automatically re-attaches to the primary Session 0 (or creates it if absent) instead of spawning ghost sessions:
    ```bash
    tmux() {
      if [ $# -eq 0 ] && [ -t 0 ] && [ -z "''${TMUX:-}" ]; then
        command tmux attach -t 0 2>/dev/null || command tmux attach 2>/dev/null || command tmux new-session -s 0
      else
        command tmux "$@"
      fi
    }
    alias t="tmux"
    ```
  * **Snapshot Cleanup**: Pruned empty ghost sessions (3, 4, 5, 6) and refreshed `~/.tmux/resurrect/last` to cleanly target Session 0 with `state 0`.

#### 4. Package & Plugin Versions Audit (2026 vs 2022)
* **Tmux Core**: Running `tmux 3.7c` packaged from Nixpkgs unstable (locked to October 10, 2026).
* **Tmux Plugins**: `tmux-sensible` (2022-08-14), `tmux-resurrect` (2022-05-01), and `tmux-continuum` (2022-01-25) show "2022" in their Nix store paths because upstream GitHub repositories have had zero new releases since 2022–2024. These are mature, stable POSIX shell scripts considered feature-complete by upstream maintainers.

---

### 2026-10-28: Multi-Platform Tailscale SSH & Native Wayland Remote Desktop (KRDP)

#### 1. Zero-Trust Tailscale SSH Host Integration
* **Architecture**: Integrated host-level Tailscale SSH daemon (`jl up-ssh` / [`scripts/setup-tailscale-ssh.sh`](scripts/setup-tailscale-ssh.sh)) across Arch/CachyOS, WSL2, and macOS. Terminal connections (`ssh thsieh@<machine>`) authenticate purely via Tailnet WireGuard identity without open public ports or static SSH keys.
* **Ephemeral In-Memory Secrets**: Automatically decrypts the rotating 90-day Tailscale auth key into RAM via SOPS using the host's native SSH key (`~/.ssh/id_ed25519`).
* **Cross-Device Verified**: Verified end-to-end connectivity from iPhone (Termius), Asus laptop, and Windows clients. Full guide in [`docs/tailscale-ssh.md`](docs/tailscale-ssh.md).

#### 2. Native Wayland Remote Desktop (KRDP) & Ingress Gateway
* **Architecture**: Deployed KDE Plasma 6 Wayland native RDP server via `krdp` listening on Port 3389 (`jl up-desktop` / [`scripts/setup-remote-desktop.sh`](scripts/setup-remote-desktop.sh)) and dedicated Tailscale ingress sidecar (`tailscale-desktop`).
* **Root Cause: KDE Plasma 6 Certificate Generation Bug**: Resolved issue where automatic certificate generation left empty string paths `("")` in `krdpserverrc`. Pre-generates 10-year SSL keys in `~/.local/share/krdpserver/` and writes explicit configuration paths.
* **Root Cause: PAM Authentication Failure via NoNewPrivileges**: Resolved connection dropouts on login by provisioning a systemd user drop-in override (`~/.config/systemd/user/app-org.kde.krdpserver.service.d/override.conf`) declaring `NoNewPrivileges=false` to allow PAM `unix_chkpwd` to verify credentials.
* **Documentation & Client Guides**: Comprehensive troubleshooting, Windows host vs WSL2 network isolation, and client setup (Remmina, Microsoft Remote Desktop) documented in [`docs/remote-desktop.md`](docs/remote-desktop.md).

#### 3. Process Monitor Standardization (btop)
* Replaced `bottom` (`btm`) with `btop` across all declarative profiles ([`home/packages.nix`](home/packages.nix)), aligning with developer preferences across Linux, WSL2, and macOS.

---

### 2026-10-27: Automated Auth Key Rotator, In-Memory Ephemeral Decryption & DNS Handshake Fixes
* **Automated Tailscale Auth Key Rotator**: Implemented serverless 90-day auth key rotation via GitHub Actions and scoped Tailscale OAuth (`keys:write`). Secrets are encrypted with multi-recipient SOPS for host SSH keys (`ssh-ed25519`) and master age keys.
* **In-Memory Ephemeral Decryption**: Updated `jl up-remote` to decrypt `TS_AUTHKEY` on the fly directly into memory via SOPS, unsetting it immediately after container registration. Zero plaintext secrets are stored on disk.
* **Port 80 $\rightarrow$ 443 301 Redirection**: Added native HTTP 301 permanent redirection on Port 80 across all Tailscale Serve sidecars, ensuring mobile browsers immediately upgrade unencrypted requests to HTTPS.
* **Rootless Podman DNS Fallback**: Resolved2026-12-15 21:51:52  setup-linux-scripts   main  $
 ❯ jl update-agents
==> 🔄 Surgically updating AI agent suite (numtide/llm-agents.nix)...
warning: updating lock file "/home/thsieh/_Projects/setup-linux-scripts/flake.lock":
• Updated input 'llm-agents':
    'github:numtide/llm-agents.nix/92ed3c3' (2026-12-14)
  → 'github:numtide/llm-agents.nix/c7319fc' (2026-12-16)
==> Activating updated agents via Home Manager...
warning: Git tree '/home/thsieh/_Projects/setup-linux-scripts' has uncommitted changes
warning: Git tree '/home/thsieh/_Projects/setup-linux-scripts' has uncommitted changes
warning: Git tree '/home/thsieh/_Projects/setup-linux-scripts' has uncommitted changes
warning: Git tree '/home/thsieh/_Projects/setup-linux-scripts' has uncommitted changes
trace: warning: You are using

  Home Manager version 27.05 and
  Nixpkgs version 26.11.

Using mismatched versions is likely to cause errors and unexpected
behavior. It is therefore highly recommended to use a release of Home
Manager that corresponds with your chosen release of Nixpkgs.

If you insist then you can disable this warning by adding

  home.enableNixpkgsReleaseCheck = false;

to your configuration.

Starting Home Manager activation
Activating checkFilesChanged
Activating checkLinkTargets
Activating writeBoundary
Activating installPackages
replacing old 'home-manager-path'
installing 'home-manager-path'
building '/nix/store/ybbz48a9vk8gd651ighf729gpavb0svi-user-environment.drv'...
Activating linkGeneration
Cleaning up orphan links from /home/thsieh
Creating home file links in /home/thsieh
Activating onFilesChange
Activating reloadSystemd
warning: Git tree '/home/thsieh/_Projects/setup-linux-scripts' has uncommitted changes
trace: warning: You are using

  Home Manager version 27.05 and
  Nixpkgs version 26.11.

Using mismatched versions is likely to cause errors and unexpected
behavior. It is therefore highly recommended to use a release of Home
Manager that corresponds with your chosen release of Nixpkgs.

If you insist then you can disable this warning by adding

  home.enableNixpkgsReleaseCheck = false;

to your configuration.


There are 427 unread and relevant news items.
Read them by running the command "home-manager news".

🎉 AI CLI agent suite successfully updated to latest upstream releases!
[ble: elapsed 384.679s (CPU 4.1%)] jl update-agents Let's Encrypt ACME verification timeouts on `systemd-resolved` hosts by provisioning `~/.config/containers/containers.conf` with upstream fallback DNS (`1.1.1.1`, `8.8.8.8`).
* **Multi-Platform Matrix**: Documented platform differences (Arch/CachyOS vs WSL2 vs macOS) in [README.md](README.md) and [docs/tailscale-auth-key-rotator.md](docs/tailscale-auth-key-rotator.md).

---

### 2026-10-21: Multi-Device Host Parameterization & Port 443 Tailscale Ingress
* **Dedicated Port 443 Ingress**: Replaced custom port URLs (`:8443`, `:5000`) with dedicated MagicDNS hostnames (e.g. `https://pdf-asus.komodo-sole.ts.net`) using lightweight Tailscale ingress containers.
* **Mobile Safari Handshake**: Bound both Port 80 and Port 443 in Tailscale Serve configurations to prevent mobile TLS dropouts.
* **Multi-Machine Parameterization**: Parameterized machine ID via `TS_MACHINE_ID` across `.env.example`, [`bootstrap.sh`](bootstrap.sh), and [`flake.nix`](flake.nix) to support simultaneous deployments on Asus, Envy, Arch, and WSL2.
* **Automated Tailscale Auth Key Rotator**: Implemented serverless 90-day auth key rotation via GitHub Actions and scoped OAuth (`keys:write`). Encrypted with SOPS multi-recipient keys so each authorized laptop decrypts locally using its native SSH key (`~/.ssh/id_ed25519`) with lazy self-healing in `jl up-remote`. Full documentation in [`docs/tailscale-auth-key-rotator.md`](docs/tailscale-auth-key-rotator.md).


