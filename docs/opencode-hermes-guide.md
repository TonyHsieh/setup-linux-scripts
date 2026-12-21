# 🤖 OpenCode & Hermes Agent Setup and Starter Guide

This guide provides a comprehensive introduction to setting up, configuring, and effectively using **OpenCode** and **Hermes Agent** in your development environment.

Although both tools utilize large language models to assist you, they are designed to be **complementary** with distinct scopes of usage:

* 🛠️ **OpenCode (`opencode` / `oc`)**: **Repository-Centric AI Coding Partner**. Optimized for inline code editing, multi-file refactoring, test generation, git integration, and IDE/TUI pair programming.
* 🤖 **Hermes Agent (`hermes` / `ha`)**: **System-Wide Autonomous AI Operator**. Optimized for long-running background execution, persistent cross-session memory, automated web research, skill creation, and workflow automation.

---

## ⚡ 1. First-Time Setup & Credential Configuration

### Step 1: Configure Provider API Keys
Both agents require access to LLM model providers: hosted APIs (Google Gemini, OpenAI, Anthropic, OpenRouter, Groq) or local inference (Ollama running inside your local service mesh).

Add your API credentials to your local private overrides file (`~/.bashrc.local`), which is ignored by Git:

```bash
# Open ~/.bashrc.local in your editor
vim ~/.bashrc.local
```

#### A. Hosted Cloud Providers
```bash
# 1. Google Gemini (https://aistudio.google.com/app/apikey)
export GEMINI_API_KEY="AIzaSyYourGeminiApiKeyHere"
export GOOGLE_GENERATIVE_AI_API_KEY="$GEMINI_API_KEY"

# 2. OpenRouter Unified Gateway (DeepSeek, Claude, Llama 3.3 under 1 key)
export OPENROUTER_API_KEY="sk-or-v1-..."

# 3. Groq Ultra-Low Latency Inference
export GROQ_API_KEY="gsk_..."

# 4. Direct OpenAI & Anthropic
export OPENAI_API_KEY="sk-proj-your-openai-key"
export ANTHROPIC_API_KEY="sk-ant-your-anthropic-key"
```

#### B. Local Offline LLMs (Ollama via `local-services`)
If you want 100% private, zero-cost, offline AI assistance:
```bash
# 1. Start local Ollama container service
jl up-llm

# 2. Pull a recommended coding model (Qwen 2.5 Coder 7B or 1.5B)
jl llm-pull qwen2.5-coder:7b

# 3. Point agents to your local mesh in ~/.bashrc.local:
export OPENAI_BASE_URL="http://localhost:11434/v1"
export OPENAI_API_KEY="ollama"
```

Reload your shell session:
```bash
exec bash
```

### Step 2: Initialize OpenCode (`oc`)
Navigate to any git repository and run `opencode` (or shorthand `oc`):

```bash
cd ~/my-project
oc
```
* On first run, OpenCode will index your repository context and load provider models.
* **Selecting Hosted Models**:
  * Pass flag on launch: `oc --model gemini-2.5-pro` or `oc --model openrouter/deepseek/deepseek-chat`
  * Or switch interactively inside OpenCode with `/model`.
* **Selecting Local Models**:
  * With `OPENAI_BASE_URL` exported, run `oc --model qwen2.5-coder:7b`.
* Use `/help` inside the OpenCode TUI to explore interactive commands.

### Step 3: Initialize Hermes Agent (`ha`)
Run the Hermes onboarding wizard:

```bash
hermes setup --portal
```
* Follow the interactive prompts to link your account or select model backends.
* **Configuring Models in Hermes**:
  Hermes uses LiteLLM syntax under `~/.hermes/config.yaml`:
  * Gemini: `model: gemini/gemini-2.0-flash`
  * OpenRouter: `model: openrouter/deepseek/deepseek-chat`
  * Local Ollama: `model: ollama/qwen2.5-coder:7b`
* Verify your configuration by running:
```bash
hermes doctor
```

---

## 🛠️ 2. OpenCode (`oc`): Scope & Workflow

### Primary Scope
* Interactive pair programming inside active code repositories.
* Reading codebase structure, understanding context across multiple files.
* Autonomous code generation, refactoring, and test writing.
* Executing terminal build commands and fixing syntax/runtime errors iteratively.

---

### Recommended Sample Tasks for OpenCode

#### Task A: Implement a New Feature with Tests
```bash
oc "Add a new REST API endpoint /api/v1/health with unit tests in Go/Python/Rust"
```
* **What OpenCode does**: Analyzes existing routing and controller patterns in your codebase, generates the new endpoint handler file, updates router declarations, and creates corresponding test files.

#### Task B: Multi-File Refactoring & Deprecation Cleanup
```bash
oc "Refactor all usages of deprecated function `oldLogger()` to `newStructuredLogger()` across the src/ directory"
```
* **What OpenCode does**: Performs workspace-wide search, inspects signatures, applies code replacements, and runs `npm test` or `go test` to confirm clean compilation.

#### Task C: Interactive PR & Code Review
```bash
oc "Review git diff HEAD~1 and generate a summary of potential edge cases or security vulnerabilities"
```

---

### Recommended MCP (Model Context Protocol) Servers for OpenCode

OpenCode benefits from MCP tools that expose repository context, database schemas, and git metadata:

| MCP Server | Description | Best Use Case in OpenCode |
| :--- | :--- | :--- |
| **PostgreSQL / SQLite MCP** | Exposes live DB schema definitions | Allows OpenCode to generate accurate ORM models, SQL queries, and migrations matching your DB schema. |
| **Git / GitHub MCP** | Interacts with pull requests, issues, & commit history | Enables OpenCode to draft PR descriptions, pull context from open issues, or analyze git blame. |
| **Filesystem / Ripgrep MCP** | Advanced search & indexing | Speeds up multi-file navigation and large codebase dependency resolution. |

#### Default Pre-configured MCP Setup for OpenCode
Running `./install-dev-env.sh` automatically provisions default MCP servers in **`~/.config/opencode/opencode.json`**:

```json
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "filesystem": {
      "type": "local",
      "command": ["npx", "-y", "@modelcontextprotocol/server-filesystem", "."],
      "enabled": true
    },
    "git": {
      "type": "local",
      "command": ["npx", "-y", "@modelcontextprotocol/server-git"],
      "enabled": true
    },
    "postgres": {
      "type": "local",
      "command": ["npx", "-y", "@modelcontextprotocol/server-postgres"],
      "enabled": true
    }
  }
}
```

---

## 🤖 3. Hermes Agent (`ha`): Scope & Workflow

### Primary Scope
* Autonomous, system-wide task execution and workflow automation.
* Background job execution and scheduled cron monitoring.
* Learning and storing persistent "skills" (custom procedures) across developer sessions.
* External web research, documentation scraping, and multi-channel notification (Slack/Discord).

---

### Recommended Sample Tasks for Hermes Agent

#### Task A: Autonomous Web Research & Documentation Synthesis
```bash
ha "Search the web for the latest security advisories on Kubernetes v1.30 and create a summary report in ~/k8s-security.md"
```
* **What Hermes does**: Uses browser/fetch tools autonomously, browses release notes and advisories, synthesizes findings, and saves a markdown report.

#### Task B: Background Log Monitoring & Automated Alerting
```bash
ha "Monitor /var/log/app.log for any 'CRITICAL' errors every 15 minutes. If found, summarize the stack trace."
```
* **What Hermes does**: Schedules a recurring cron task using its native scheduler, monitors logs silently, and notifies you when anomalies occur.

#### Task C: Custom Skill Creation & Persistence
```bash
ha "Learn how to build and verify docker images in this repo, then save this as a reusable skill named 'build-container'"
```
* **What Hermes does**: Executes the build commands, analyzes success steps, and records an executable skill in `~/.hermes/skills/` for future instant reuse.

---

### Recommended MCP Servers & Integrations for Hermes

Hermes excels with MCP servers that extend web browsing, communication, and external API control:

| MCP Server | Description | Best Use Case in Hermes |
| :--- | :--- | :--- |
| **Puppeteer / Playwright MCP** | Headless browser automation | Enables Hermes to log into developer portals, fill forms, and render dynamic web pages. |
| **Fetch / REST API MCP** | HTTP client & webhooks | Allows Hermes to query external APIs (AWS, Azure, Cloudflare) and parse JSON metrics. |
| **GitHub MCP** | Issue & PR management | Allows Hermes to create, search, and update GitHub issues & release notes. |

#### Default Pre-configured MCP Setup for Hermes Agent
Running `./install-dev-env.sh` automatically provisions default MCP servers in **`~/.hermes/config.yaml`**:

```yaml
mcp_servers:
  puppeteer:
    command: "npx"
    args: ["-y", "@modelcontextprotocol/server-puppeteer"]
  fetch:
    command: "npx"
    args: ["-y", "@modelcontextprotocol/server-fetch"]
  github:
    command: "npx"
    args: ["-y", "@modelcontextprotocol/server-github"]
```

---

## 🔄 4. Complementary Workflow Blueprint: How They Work Together

By combining **Hermes Agent** and **OpenCode**, you create a powerful end-to-end development pipeline:

```mermaid
flowchart TD
    A["🤖 Hermes Agent (ha)"] -->|"1. Scrapes API docs & researches requirement"| B["📄 Specs & Research Document"]
    B --> C["🛠️ OpenCode (oc)"]
    C -->|"2. Implements features & tests inside codebase"| D["💻 Tested Code Changes"]
    D --> E["🤖 Hermes Agent (ha)"]
    E -->|"3. Runs integration pipeline & posts report to Slack"| F["🚀 Deployment & Notification"]
```

### Real-World Example Scenario: Upgrading an External Library
1. **Research Phase (Hermes)**:
   ```bash
   ha "Research breaking changes between Redis client v4 and v5, and write a migration checklist in ~/redis-upgrade.md"
   ```
2. **Implementation Phase (OpenCode)**:
   ```bash
   oc "Read ~/redis-upgrade.md and refactor our Redis connection pool in src/db/redis.ts to support v5"
   ```
3. **Verification & Alert Phase (Hermes)**:
   ```bash
   ha "Run docker-compose up, verify API health endpoints, and summarize test results."
   ```

---

## 🐾 5. Multi-Agent Supervision & Orchestration with Herdr

To run multiple concurrent coding and operator sessions without managing complex terminal multiplexers manually, the environment incorporates **Herdr** (`herdrdev/herdr`, written in Rust) as an agent-aware supervisor runtime:

### 5.1 How Herdr Fits into the Stack
**Herdr does NOT replace Hermes or OpenCode.** Instead, it serves as the **supervisor runtime and multiplexer (Layer 2)** that hosts and orchestrates both agents:

```mermaid
flowchart TD
    User["👨‍💻 Developer (CLI / Web / Ovis Mobile)"]
    
    subgraph HerdrRuntime["Layer 2: Herdr Multiplexer & Supervisor ('hc')"]
        Queue["📥 Attention Queue\n(Working • Blocked on Input • Done • Idle)"]
        Daemon["🐾 herdr-core Daemon (Persistent Sessions)"]
        InterAPI["🔌 Agent Delegation Socket API"]
    end
    
    subgraph Agents["Layer 1: Execution & Reasoning Agents"]
        HA["🤖 Hermes Agent ('ha')\n(Background Researcher & Operator)"]
        OC["🛠️ OpenCode ('oc')\n(Interactive Pair Programmer)"]
    end
    
    User --> HerdrRuntime
    HerdrRuntime --> HA
    HerdrRuntime --> OC
    HA <-->|"hc spawn / subagent delegation"| InterAPI
```

### 5.2 Key Advantages of Herdr for Hermes & OpenCode:
1. **Agent-Aware Attention Queue**: Unlike standard multiplexers (`tmux`, `zellij`) that only manage raw terminal buffers, Herdr detects agent states (`working`, `blocked on input`, `idle`, `done`). When OpenCode is blocked waiting for human approval or Hermes finishes a background benchmark, Herdr flags it in your unified inbox.
2. **Session & Process Persistence**: `herdr-core` runs as a headless background daemon, ensuring long-running sweeps and research tasks survive terminal exits and SSH disconnects.
3. **Subagent Delegation**: Hermes can programmatically invoke `hc spawn` to launch OpenCode in an isolated Git worktree, execute refactoring, and collect the resulting diff.
4. **Remote Mobile Ingress (Ovis)**: Connect from your iPhone or iPad over your Tailscale mesh (`*.komodo-sole.ts.net`) to check agent progress or approve tool executions on the go.

### 5.3 Hermes Kanban Swarms & Sandboxing
Hermes Agent natively includes a durable, SQLite-backed task board (`~/.hermes/kanban.db`) and swarm orchestrator (`hermes kanban swarm`):
- **Automated Role Decomposition**: Decomposes complex epics into parallel `coder` tasks, an automated `verifier` review step, and a final `synthesizer` PR pass.
- **Specification Files as Input**: You can pass Markdown/text specification files directly to `jl kanban-swarm <spec-file>`—the full content is injected into the root task and physically attached via `hermes kanban attach`.
- **True System Sandboxing (Layer 3)**: For untrusted runs, agents execute inside declarative, Nix-built OCI containers (`agent-sandbox:latest`) with optional gVisor (`runsc`) user-space kernel virtualization, air-gapped local networking, and stripped host credentials.

> [!TIP]
> **Complete Sandboxing & Swarms Guide**:  
> For complete instructions on running isolated worktree shells, launching gVisor containers, passing spec files to swarms, and the future Kubernetes GitOps roadmap, see:
> - **[`docs/agent-sandboxes-and-swarms.md`](agent-sandboxes-and-swarms.md)** — Complete Sandbox & Swarm Guide
> - **[`docs/agent-sandbox-k8s-roadmap.md`](agent-sandbox-k8s-roadmap.md)** — GitOps & Kubernetes Production Runway
> - **[`docs/herdr-guide.md`](herdr-guide.md)** — Herdr Multi-Agent Supervisor Guide

### 5.4 Remote Web & Mobile Access (`hermes webapp` over Tailscale Serve)

Instead of routing remote mobile/web prompts through third-party messaging clouds, Hermes Agent v1.0+ serves a full workspace UI (`hermes webapp`, replacing the deprecated `hermes dashboard`) over **loopback (`127.0.0.1:9120`)**, exposed privately to your Tailnet via host-level **Tailscale Serve**.

```mermaid
flowchart LR
    Client["📱 Hermes Mobile App / Browser\n(iPhone, Tablet, Laptop)"]
    Mesh["🔒 Tailscale WireGuard Mesh\n(https://envy.komodo-sole.ts.net)"]
    Serve["Host tailscaled\n(tailscale serve :443 -> 127.0.0.1:9120)"]
    Gateway["🤖 hermes-gateway.service\n(127.0.0.1:9120 + password auth gate)"]

    Client -->|"Encrypted Tailnet HTTPS"| Mesh
    Mesh --> Serve
    Serve -->|"Loopback only"| Gateway
```

#### Why Telegram Polling Was Disabled
Previously, `hermes-gateway.service` was configured with Telegram long-polling (`TELEGRAM_BOT_TOKEN` in `~/.hermes/.env`, locked to `TELEGRAM_ALLOWED_USERS`). Although outbound polling opens no inbound host ports, it was **intentionally disabled** (by commenting out `TELEGRAM_BOT_TOKEN` in `~/.hermes/.env`) for three reasons:
1. **Cloud Privacy Boundary**: Telegram bots are not end-to-end encrypted; every prompt, shell output, and code snippet transits Telegram's cloud servers.
2. **Account/Token Blast Radius**: Access depended on Telegram account and bot-token security rather than WireGuard device identity on your private Tailnet.
3. **Richer Native UX**: `hermes webapp` + the official Hermes Mobile App expose synced sessions, memories, skills, kanban boards, tool approvals, and voice directly against `envy`.

#### Setup on `envy`
1. **Disable Telegram** by commenting out `TELEGRAM_BOT_TOKEN` in `~/.hermes/.env`.
2. **Enable loopback Webapp** in `~/.hermes/config.yaml`:
   ```yaml
   webapp:
     enabled: true
     host: 127.0.0.1
     port: 9120
     public_url: https://envy.komodo-sole.ts.net
   ```
3. **Configure the mandatory auth gate** (Hermes v1.0.3 refuses to bind when `webapp.public_url` is set without an auth provider):
   ```bash
   hermes webapp password
   hermes gateway restart
   ```
4. **Publish privately to your Tailnet** via Tailscale Serve (zero public internet exposure):
   ```bash
   # Optional one-time setup so tailscale serve works without sudo:
   sudo tailscale set --operator="$USER"

   # Proxy Tailnet HTTPS :443 -> loopback 127.0.0.1:9120
   sudo tailscale serve --bg http://127.0.0.1:9120
   ```
5. **Nix `HERMES_WEBAPP_DIST` systemd drop-in** (required when installed via `numtide/llm-agents.nix`):
   `hermes gateway install` persists `HERMES_TUI_DIR` into `~/.config/systemd/user/hermes-gateway.service` but omits `HERMES_WEBAPP_DIST` and `HERMES_WEB_DIST`, causing `hermes webapp --status` to report `The Webapp is not built`. Add a systemd user drop-in at `~/.config/systemd/user/hermes-gateway.service.d/nix-webapp-dist.conf` (and re-run this after `jl update-agents` if the `hermes-frontend` `/nix/store` hash changes):
   ```bash
   mkdir -p ~/.config/systemd/user/hermes-gateway.service.d
   {
     echo "[Service]"
     grep -E '^export HERMES_(WEBAPP|WEB)_DIST=' ~/.nix-profile/bin/hermes \
       | sed -E "s/^export ([^=]+)='(.*)'/Environment=\"\1=\2\"/"
   } > ~/.config/systemd/user/hermes-gateway.service.d/nix-webapp-dist.conf
   systemctl --user daemon-reload && hermes -p default gateway restart
   ```
6. **Verify**:
   ```bash
   hermes webapp --status
   tailscale serve status
   ss -tulpn | grep 9120   # Should bind 127.0.0.1:9120 only (never 0.0.0.0)
   ```
   > **Note when testing from `envy` itself**: Because `traefik-ingress` binds `*:443` for `*.localhost`, curling `https://envy.komodo-sole.ts.net` *locally on `envy`* hairpins via `lo` to Traefik's `mkcert` cert. Use `http://127.0.0.1:9120` on `envy` itself, and `https://envy.komodo-sole.ts.net` from remote Tailnet devices (`iphone194`, `tonys-tab-s9-fe`, `asus-wsl`, etc.).

> [!NOTE]
> **Cross-References**: See **[`docs/tailscale-ingress.md`](tailscale-ingress.md#-hermes-webapp--mobile-access-over-tailscale-serve)** for the Tailscale Serve networking and security details, and **[`README.md`](../README.md#-5-terminal-ai-agents--mcp-tooling)** for the top-level AI agent overview.

---

## 📌 6. Quick Reference & Command Cheatsheet

| Action | OpenCode (`oc`) | Hermes Agent (`ha`) |
| :--- | :--- | :--- |
| **Primary Focus** | Codebase editing, refactoring, & debugging | System tasks, web research, cron & automation |
| **Session Lifetime** | Workspace-scoped interactive session | Persistent 24/7 background agent |
| **Launch Command** | `opencode` (or `oc`) | `hermes` (or `ha`) |
| **Interactive TUI** | Yes (`oc`) | Yes (`hermes tui`) |
| **Remote Web / Mobile UI** | N/A | `hermes webapp` via Tailscale Serve (`https://envy.komodo-sole.ts.net`) |
| **Isolated Sandbox (L2)** | `jl agent-sandbox opencode` | `jl agent-sandbox hermes` |
| **Container Sandbox (L3)** | `jl agent-container opencode` | `jl agent-container hermes` |
| **Kanban Board** | N/A | `jl kanban-board` |
| **Dispatch Swarm** | N/A | `jl kanban-swarm <goal-or-spec.md>` |
| **Config Directory** | `~/.config/opencode/` | `~/.config/hermes/` and `~/.hermes/` |
| **Onboarding Wizard**| Automatic on first run | `hermes setup --portal` |
| **Diagnostics** | `opencode --version` | `hermes doctor` |

---
