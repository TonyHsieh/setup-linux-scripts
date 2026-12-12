# 🚦 Local Services & Rootless Container Mesh Guide

**Target Runtime**: Rootless Podman & Podman Compose  
**Reverse Proxy**: Traefik v3 with dynamic SSL  
**Task Runner**: `just` (aliased as `jl`)  
**Security & Trust**: Local wildcard TLS via `mkcert` (`*.localhost`)  

---

## 🏛️ 1. Architecture Overview

The local services mesh provides a local, privacy-respecting development infrastructure running completely in **rootless user space**. Web applications and developer tools are mapped to clean `.localhost` subdomains with valid TLS/SSL certificates, eliminating the need to memorize custom port numbers.

```mermaid
flowchart TD
    Browser["Web Browser (Windows or Linux)"]
    DevClients["Dev Clients (psql, DBeaver, curl)"]
    Agents["AI Agents (OpenCode, Hermes, Claude)"]

    subgraph HostPorts["Host Port Bindings"]
        P80["Port 80 (HTTP)"]
        P443["Port 443 (HTTPS)"]
        P8088["Port 8088 (Dashboard)"]
        P5432["Port 5432 (Postgres)"]
    end

    subgraph Traefik["Traefik v3 Ingress (Rootless Container)"]
        RouterHTTP["HTTP -> HTTPS Redirect (80 -> 443)"]
        TLSTerm["TLS Termination (*.localhost)"]
        DockerProv["Podman Engine Socket Provider"]
        FileProv["Dynamic File Provider (/certs/local-cert.pem)"]
    end

    subgraph Mesh["Local Mesh Network (local-mesh)"]
        Bento["BentoPDF (pdf.localhost)"]
        Postgres["PostgreSQL 16 (local-postgres:5432)"]
    end

    subgraph OnDemand["On-Demand Agent Tooling"]
        PlaywrightMCP["Playwright MCP (podman run --rm -i ... stdio)"]
    end

    Browser -->|HTTP/HTTPS| P80 & P443
    DevClients -->|Direct TCP| P5432
    Agents -->|stdio I/O| PlaywrightMCP
    Agents -->|psql / TCP| P5432

    P80 --> RouterHTTP
    P443 --> TLSTerm
    RouterHTTP --> TLSTerm
    TLSTerm --> Bento
    P5432 --> Postgres
```

---

## 🌐 2. Active Services & Endpoints

| Service | Local Domain / URL | Profile | Port Binding | Purpose |
| :--- | :--- | :--- | :--- | :--- |
| **BentoPDF Web UI** | `https://pdf.localhost` | Default | 80/443 | Privacy-first PDF merger, split, OCR, and editor |
| **Traefik Dashboard** | `https://traefik.localhost/dashboard/` | Default | 80/443 & `localhost:8088` | Real-time reverse proxy routing & health metrics |
| **PostgreSQL Database** | `localhost:5432` | Default | `0.0.0.0:5432` | Local dev database (`devuser` / `devpassword` / `devdb`) |
| **Ollama Local LLM** | `https://ollama.localhost` | `llm` | `0.0.0.0:11434` | Offline LLM inference engine & OpenAI API endpoint |
| **Open WebUI** | `https://chat.localhost` | `llm` / `webui` | 80/443 (internal 8080) | ChatGPT-style browser chat UI for Ollama & cloud LLMs |
| **Ubooquity 3 Books** | `https://books.localhost` | `books` / `apps` | 80/443 (internal 2202/2203) | Folder-preserving e-book and comic server (mounts `$HOME/Books`) |
| **Plex Media Server** | `https://plex.localhost` | `media` | `0.0.0.0:32400` | Local media streaming server (mounts `$HOME/Media`) |
| **Playwright MCP** | Stdio (On-demand) | Agent Tool | None (zero idle RAM) | Headless Chromium automation & accessibility snapshots for AI agents |

> [!TIP]
> All HTTP requests (e.g. `http://pdf.localhost`, `http://ollama.localhost`, `http://chat.localhost`) automatically redirect to HTTPS with valid TLS certificates.

---

## ⚡ 3. Managing Services with the Task Runner (`jl`)

The task runner [`local-services/justfile`](../local-services/justfile) is linked to `~/.local/share/local-services/justfile` and aliased to **`jl`** in your shell.

| Command | Action |
| :--- | :--- |
| `jl status` | View container health, IDs, and mapped ports |
| `jl up` | Start default core container mesh (Traefik, BentoPDF, PostgreSQL) |
| `jl down` | Stop all containers without deleting data volumes |
| `jl restart` | Quick restart of the entire mesh |
| `jl logs` | Follow aggregate logs from all mesh containers |
| `jl logs <service>` | Follow logs for a specific service (e.g., `jl logs bentopdf`) |
| `jl certs` | Regenerate local wildcard SSL certificates via `mkcert` |
| `jl update` | Pull updated images for containers tagged `io.containers.autoupdate` |
| `jl mcp-info` | Display configuration snippets for OpenCode & Hermes |
| `jl up-llm` | Start Ollama service on `https://ollama.localhost` and port 11434 |
| `jl down-llm` | Stop Ollama container |
| `jl up-webui` | Start Open WebUI at `https://chat.localhost` (auto-starts Ollama) |
| `jl down-webui` | Stop Open WebUI container |
| `jl llm-pull <model>` | Download an LLM model into Ollama (e.g., `jl llm-pull qwen2.5-coder:7b`) |
| `jl llm-run <model>` | Start interactive terminal chat with an Ollama model |
| `jl llm-list` | List downloaded local models in Ollama |
| `jl llm-status` | Display available models and size via local API |
| `jl up-books` | Start Ubooquity 3 e-book server (`https://books.localhost` & `http://localhost:2203/ubooquity/admin`) |
| `jl down-books` | Stop Ubooquity container |
| `jl up-media` | Start Plex media server (`https://plex.localhost`) |
| `jl down-media` | Stop Plex container |
| `jl up-remote` | Start Tailscale private mesh container (exposes services to your Tailnet) |
| `jl down-remote` | Stop Tailscale remote mesh container |
| `jl remote-status`| Check Tailscale mesh connection status and tailnet IP |
| `jl remote-info` | Display active private HTTPS URLs and MagicDNS domain |
| `jl remote-auth` | Display one-time browser authorization link if not yet logged in |
| `jl up-all` | Start ALL services (core + LLM + WebUI + books + media) |


---

## 🐘 4. Using the Local PostgreSQL Database

The stack runs PostgreSQL 16 Alpine with persistent data stored in Podman volume `local-services_postgres-data`.

### Credentials
* **Host**: `localhost` (or `127.0.0.1`)
* **Port**: `5432`
* **Username**: `devuser`
* **Password**: `devpassword`
* **Database**: `devdb`
* **Connection String**: `postgresql://devuser:devpassword@localhost:5432/devdb`

### Connecting via Native Host CLI (`psql`)
The `psql` client is included in your global Nix environment (`home/packages.nix`):
```bash
PGPASSWORD=devpassword psql -h localhost -U devuser -d devdb
```

### Connecting via Container Shell
```bash
podman exec -it local-postgres psql -U devuser -d devdb
```

### Quick One-Line Health Check
```bash
podman exec local-postgres psql -U devuser -d devdb -c "SELECT version();"
```

---

## 🤖 5. Using Playwright MCP for AI Agents

Rather than running an idle Chromium browser container continuously in the background, Playwright MCP executes **on-demand** over stdio.

### OpenCode Configuration (`~/.config/opencode/opencode.json`)
```json
{
  "mcp": {
    "playwright": {
      "type": "local",
      "command": [
        "podman",
        "run",
        "-i",
        "--rm",
        "--init",
        "--network=host",
        "--label",
        "ephemeral=true",
        "mcr.microsoft.com/playwright/mcp"
      ]
    }
  }
}
```

### Hermes Agent Configuration (`~/.hermes/config.yaml`)
```yaml
mcp_servers:
  playwright:
    command: podman
    args: ["run", "-i", "--rm", "--init", "--network=host", "--label", "ephemeral=true", "mcr.microsoft.com/playwright/mcp"]
```

### Verifying Playwright MCP Functionality
Run this one-liner to verify the containerized MCP engine responds to JSON-RPC initialization:
```bash
echo '{"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "test", "version": "1.0"}}}' | podman run --rm -i mcr.microsoft.com/playwright/mcp
```

---

## 🦙 6. Using the Ollama Local LLM Inference Engine

The local inference engine runs under the `llm` profile so it only consumes RAM and GPU compute when you explicitly launch it.

> [!TIP]
> **Complete Dedicated Guide**: See [docs/ollama-guide.md](ollama-guide.md) for detailed terminal chat workflows, Open WebUI browser setup, OpenAI-compatible REST API examples, and model sizing tiers.

### Headless REST API vs. Web Interface
When accessing `https://ollama.localhost` or `http://localhost:11434`, Ollama returns plain text: `"Ollama is running"`. This is normal — Ollama is a headless backend engine designed for CLI interaction, agent tooling, and API requests.

### Lifecycle Management
```bash
jl up-llm       # Start Ollama on https://ollama.localhost and port 11434
jl status       # Verify container health and port bindings
jl down-llm     # Stop Ollama and release host memory
```

### Native Host CLI & Interactive Chat
A transparent wrapper function in `~/.bashrc` delegates `ollama` commands from your host shell directly into the container:
```bash
# Pull a fast coding model:
ollama pull qwen2.5-coder:1.5b    # or: jl llm-pull qwen2.5-coder:1.5b

# Start an interactive terminal chat REPL:
ollama run qwen2.5-coder:1.5b     # or: jl llm-run qwen2.5-coder:1.5b

# Check active models in RAM and disk:
ollama ps
ollama list                       # or: jl llm-list
```

### Connecting AI Agents to Local Ollama
Ollama exposes an OpenAI-compatible API at `http://localhost:11434/v1` and `https://ollama.localhost/v1`.

Enable local inference in `~/.bashrc.local`:
```bash
export OPENAI_BASE_URL="http://localhost:11434/v1"
export OPENAI_API_KEY="ollama"
```

In OpenCode:
```bash
oc --model qwen2.5-coder:1.5b
```


---

## 📚 7. Homelab On-Demand Services (Ubooquity & Plex)

Homelab services are isolated under the `books` and `media` profiles so they do not consume resources during daily coding sessions:

### Ubooquity 3 E-Book & Comic Server
* **Reader UI**: [https://books.localhost](https://books.localhost) (or `http://localhost:2202`)
* **Admin Panel**: `http://localhost:2203/ubooquity/admin` (or [https://books-admin.localhost](https://books-admin.localhost))
* **Library Directory**: `${BOOKS_DIR:-$HOME/Books}` (mapped directly into container as `/books:ro`)
* **Guide**: See [Book Server Architecture & Storage Guide](books-server.md) for full setup, admin configuration, and multi-platform path rules.
```bash
jl up-books     # Start Ubooquity service
jl down-books   # Stop Ubooquity service
```

### Plex Media Server
* **Web UI**: [https://plex.localhost](https://plex.localhost) or `http://localhost:32400/web`
* **Media Directory**: `${MEDIA_DIR:-$HOME/Media}`
```bash
jl up-media     # Start Plex service
jl down-media   # Stop Plex service
```

---

## ➕ 8. How to Add a New Service to the Mesh (Step-by-Step)

Adding custom developer tools or services (such as Redis, pgAdmin, MailHog, or custom web APIs) is fully declarative and repeatable.

### Example: Adding `pgAdmin` or `Redis`

#### Step 1: Add the Service to `local-services/docker-compose.yml`
Open [`local-services/docker-compose.yml`](file:///home/tonyh/_Projects/setup-linux-scripts/local-services/docker-compose.yml) and declare the service:

```yaml
  # 📊 pgAdmin 4 - Web UI for PostgreSQL
  pgadmin:
    image: docker.io/dpage/pgadmin4:latest
    container_name: pgadmin
    restart: unless-stopped
    environment:
      PGADMIN_DEFAULT_EMAIL: dev@localhost
      PGADMIN_DEFAULT_PASSWORD: devpassword
    networks:
      - local-mesh
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.pgadmin.rule=Host(`pgadmin.localhost`)"
      - "traefik.http.routers.pgadmin.entrypoints=web,websecure"
      - "traefik.http.routers.pgadmin.tls=true"
      - "traefik.http.services.pgadmin.loadbalancer.server.port=80"
```

#### Step 2: Include Subdomain in Wildcard Certificate (if necessary)
While `*.localhost` covers single-level subdomains, explicitly adding the subdomain ensures compatibility with all browsers and curl:
1. Open [`local-services/justfile`](file:///home/tonyh/_Projects/setup-linux-scripts/local-services/justfile) and add the new subdomain to the `certs` recipe:
   ```just
   mkcert -cert-file {{justfile_directory()}}/certs/local-cert.pem -key-file {{justfile_directory()}}/certs/local-key.pem "*.localhost" "localhost" "pdf.localhost" "traefik.localhost" "pgadmin.localhost" "127.0.0.1" "::1"
   ```
2. Run `jl certs`.

#### Step 3: Apply Declarative Changes & Deploy
Because `~/.local/share/local-services/` is managed declaratively by Home Manager, run `./bootstrap.sh` (or `jl restart` if running from repo clone):
```bash
jl up
```

#### Step 4: Access Your New Service
Navigate directly to [https://pgadmin.localhost](https://pgadmin.localhost) in your browser!

---

## 🌐 9. Secure Remote Access via Tailscale Private Mesh

To access your laptop services (Open WebUI, BentoPDF, Ollama, etc.) securely away from home or across different laptops and mobile devices without opening public router firewall ports, the stack includes an on-demand containerized **Tailscale** node.

### How It Works
* **Zero Root / Userspace WireGuard**: Tailscale runs completely within rootless Podman userspace (`TS_USERSPACE=true`), requiring no elevated host kernel TUN device privileges.
* **Automatic HTTPS Termination**: Tailscale Serve automatically obtains and renews trusted Let's Encrypt certificates for your machine's MagicDNS domain (`<service>-<machine>.<tailnet>.ts.net`) on standard **Port 443**.
* **Automatic HTTP $\rightarrow$ HTTPS 301 Redirection**: Port 80 is bound with `"HTTP": true` across all ingress sidecars, automatically issuing a `301 Moved Permanently` redirect to `https://` if someone navigates to plain `http://` or omits the protocol in their browser.
* **Dedicated Remote Endpoints (Standard Port 443 — `books-<machine-name>.komodo-sole.ts.net` Pattern)**:
  All dedicated Tailscale ingress sidecars follow our standardized machine-scoped naming pattern:
  * `https://books-<machine>.komodo-sole.ts.net` ➔ **Ubooquity E-Books** (e.g. `https://books-envy.komodo-sole.ts.net`, `https://books-asus.komodo-sole.ts.net`)
  * `https://chat-<machine>.komodo-sole.ts.net` ➔ **Open WebUI** (AI Chat)
  * `https://pdf-<machine>.komodo-sole.ts.net` ➔ **BentoPDF**
  * `https://plex-<machine>.komodo-sole.ts.net` ➔ **Plex Media Server**
  * `https://ollama-<machine>.komodo-sole.ts.net` ➔ **Ollama Local LLM API**
  * `https://traefik-<machine>.komodo-sole.ts.net` ➔ **Traefik Dashboard**
* **Zero Certificate Maintenance**:
  * **Local `*.localhost`**: 825-day validity generated by `mkcert` (run `jl certs` to manually refresh).
  * **Remote `*.ts.net`**: 90-day validity automatically renewed by Tailscale via ACME at day 60 with zero downtime.
* **Strictly Private**: `AllowFunnel` is set to `false`, meaning only devices logged into your Tailscale account can access these endpoints.

### Quick Start
1. **Start the Remote Mesh**:
   ```bash
   jl up-remote
   ```
2. **Authorize the Laptop (First-Time Only)**:
   If starting for the first time without a pre-configured auth key, `jl up-remote` prints an authorization link:
   ```
   To authenticate, visit: https://login.tailscale.com/a/xxxxxx
   ```
   Click the link in your browser to approve the laptop into your private tailnet. (State is saved in volume `tailscale-state`, so authorization persists across reboots).
3. **Inspect Active Endpoints**:
   ```bash
   jl remote-info
   ```
4. **Stop Remote Ingress**:
   ```bash
   jl down-remote
   ```

### Multi-Laptop Configuration
If running this setup across multiple laptops, customize the device name and optional reusable auth key in your `~/.bashrc.local`:
```bash
# In ~/.bashrc.local on Laptop A:
export TS_HOSTNAME="cachyos-laptop"
export TS_AUTHKEY="tskey-auth-..." # Optional: unattended registration

# In ~/.bashrc.local on Laptop B:
export TS_HOSTNAME="asus-laptop"
```

---

## 🔧 10. Troubleshooting & Maintenance

### Port 80 / 443 Permission Denied on Reboot
If WSL restarts and Traefik fails to start with:
`rootlessport cannot expose privileged port 80`

**Fix**:
Make sure `/etc/sysctl.d/99-podman-ports.conf` exists:
```bash
echo "net.ipv4.ip_unprivileged_port_start=80" | sudo tee /etc/sysctl.d/99-podman-ports.conf && sudo sysctl --system
jl up
```

### Windows Browser Reports "Certificate Authority Invalid"
**Fix**:
Import the WSL Root CA into the Windows Trusted Root store once using **Administrator PowerShell**:
```powershell
Import-Certificate -FilePath "\\wsl.localhost\Ubuntu-24.04\home\tonyh\.local\share\mkcert\rootCA.pem" -CertStoreLocation Cert:\LocalMachine\Root
```
*(Replace `Ubuntu-24.04` with your distro name if running on a different distribution).*

### Resolving `.localhost` Subdomains
Under modern Windows, macOS, and Linux systemd-resolved, all `*.localhost` domains automatically resolve to loopback `127.0.0.1` without needing `/etc/hosts` modifications.
If your local Linux resolver does not resolve subdomains, you can add them to `/etc/hosts`:
```
127.0.0.1 pdf.localhost traefik.localhost pgadmin.localhost
```
