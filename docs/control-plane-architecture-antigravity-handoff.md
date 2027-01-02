# Control Plane Architecture, Implementation Plan & Roadmap

> **Purpose:** Single-source-of-truth architectural spec and implementation handoff for designating one always-on **Control Plane** host (**Envy**) and `N` intermittent **Worker** hosts (e.g., 8GB VRAM GPU laptop, WSL2, daily drivers) inside `setup-linux-scripts`.

---

## 0. Antigravity CLI Starter Prompt

Copy and paste the prompt below into **Antigravity CLI** (`agy`) from the root of `setup-linux-scripts`:

```text
Read AGENTS.md, .agents/skills/local-services-ops/SKILL.md, and docs/control-plane-plan.md.

We are implementing Phase 1 (and Phase 1.5 Observability) of the Always-On Control Plane
architecture in this repository. Before editing any files, inspect bootstrap.sh,
local-services/docker-compose.yml, local-services/justfile, local-services/traefik/dynamic.yml,
and local-services/tailscale/.

Execute in small, verifiable steps:
1. Add --role control-plane|worker, --force-takeover, and --purge-control-plane flags to
   bootstrap.sh, including the Tailscale `tag:control-plane` single-leader guard, the
   safe-demotion worker cleanup routine (disable local Hermes units, archive stray kanban.db,
   tear down control-plane containers), and optional read-only Tailscale client metrics
   (`tailscale web --readonly --listen <ts-ip>:5253`).
2. Add the `profiles: ["control-plane"]` services to local-services/docker-compose.yml:
   redis:7-alpine, pgvector/pgvector:pg16 (shared by AFFiNE and Forgejo), litellm,
   forgejo:15-rootless, affine_migration, affine, plus observability (prometheus, blackbox,
   tailscale-exporter, grafana).
3. Create local-services/litellm/config.yaml with:
   - `tier-local` -> Tailscale GPU laptop (allowed_fails: 1, cooldown_time: 120)
   - Configurable `tier-cloud` fallback supporting multiple providers via env/SOPS
     (both pay-per-token API keys and flat-rate $20/$100 subscription-backed OpenAI-compatible
     bridges/endpoints) with `callbacks: ["prometheus"]` enabled.
4. Create local-services/affine/config/config.json (BYOK enabled with allowCustomEndpoint and
   allowPrivateEndpoint, mounted to both /root/.affine/config/config.json and /app/config.json)
   and local-services/monitoring/{prometheus.yml,blackbox.yml}.
5. Add matching Traefik v3 routes, Tailscale Serve JSON configs (litellm, git, affine,
   hermes, grafana), and the role-aware recipes (control-plane-up, control-plane-down,
   control-plane-status, worker-cleanup, gate, backup-now, backup-check, restore-test) to
   local-services/justfile.
6. Validate YAML/JSON/shell syntax (bash -n, podman compose config) and summarize every
   file modified plus any secrets/env vars I need to add via SOPS.

Do NOT add StackStorm, do NOT couple Hermes to Forgejo's database, and do NOT use redis:latest.
```

---

## 1. Architecture Context & Decision Log

Keeping the **why** explicit prevents scope creep across future sessions and agent harnesses:

| Decision | Choice | Rejected Alternative(s) | Rationale |
| :--- | :--- | :--- | :--- |
| **Topology** | 1 Always-On Control Plane (**Envy**) + `N` Intermittent Workers (8GB VRAM GPU laptop, WSL2, etc.) | Equal peer laptops running local stacks | Prevents split-brain; lets GPU laptops sleep/wake without halting queued work. |
| **Single-Leader Guard** | Tailscale ACL tag `tag:control-plane` queried via `tailscale status --json` | Local lockfiles or manual discipline | Network-wide source of truth already enforced by your Tailnet; refuses accidental second lead unless `--force-takeover` is passed. |
| **LLM Routing & Failover** | **LiteLLM + Redis 7** on Envy (`tier-local` → GPU laptop via Tailscale; `tier-cloud` → configurable cloud provider pool) | Hardcoding endpoints per tool | One gateway for Hermes, AFFiNE, OpenCode, and `herdr`. Short timeout + `allowed_fails: 1` + `cooldown_time: 120` handles sleeping laptops transparently. |
| **Configurable Cloud Fallback** | **Pluggable `tier-cloud` pool** supporting both **API keys** (Gemini, Anthropic, OpenAI, DeepSeek, OpenRouter) and **flat-rate \$20/\$100/mo subscriptions** (via OpenAI-compatible CLI/OAuth bridges or native CLI profiles) | Locking into a single API vendor | Lets you burn flat-rate subscription quota first (or swap providers via env/SOPS) and fall back to pay-per-token APIs only when rate-limited. |
| **Hermes Role** | **Standalone specialist agent** on Envy (decoupled from Forgejo) | Hermes as mandatory global dispatcher on every laptop | Keeps Forgejo neutral as the system of record for *all* agents (Hermes, Claude Code, OpenCode, Antigravity). |
| **Internal Git vs. GitHub** | **Forgejo** (primary) → **GitHub** (one-way Push Mirror filtered to `main`) | Two-way active sync | One-way `main`-only mirroring keeps messy agent WIP branches private on Envy while publishing clean history to GitHub. |
| **Internal Wiki / Visuals** | **AFFiNE** (self-hosted, Postgres 16 + `pgvector`, BYOK pointed at LiteLLM) | Raw Markdown only | Provides a visual whiteboard/storyboarding/image interface while reusing the same LiteLLM failover gateway. |
| **Observability** | **Grafana + Prometheus + Blackbox Exporter + `tailscale-exporter`** on Envy | Blindly SSHing into boxes to check health | Gives a single Tailnet inventory view (dashboards `24177`/`24178`) plus a visual Grafana Canvas "weather map" of Envy, sleeping GPU laptop, and cloud failover traffic. |
| **Event Glue & Memory** | Native **Forgejo Webhooks/Actions**; **Beads** deferred to Phase 2 | **StackStorm** (MongoDB + RabbitMQ) | StackStorm is too heavy for Envy. Beads lives inside Git repos (not on Forgejo's server) and is only needed once multiple harnesses share a repo and lose context. |
| **Quality / Verification** | 3 layers: **LiteLLM** (infra health) → **`gate.sh`** (deterministic CI/test escalation) → **Hermes `evaluator`** (`EVAL_CHECKLIST.md`) | Letting a local LLM grade its own output | Separates crashes (infra), broken code (deterministic tests), and domain fit (evals). |
| **Future HA (3–5 Nodes)** | **k3s (embedded etcd)** + **CloudNativePG** | **CockroachDB / Spanner** | AFFiNE requires Postgres 16 + `pgvector`; NewSQL breaks extension-heavy self-hosted apps. Let etcd/CNPG handle Raft consensus later. |
| **Offsite Backups** | **`restic` + `rclone`** (Google Drive default, target-agnostic) | Copying live DB folders | Client-side AES-256 encryption + deduplication; swapping Google Drive for S3/B2/NAS later is a 1-line `rclone` target change. |

---

## 2. Worker Mode Safe-Demotion Policy

When `./bootstrap.sh --role worker` runs on a laptop or server that previously ran local control-plane services, it enforces **safe demotion** by default and only deletes local state when `--purge-control-plane` is explicitly passed:

| Artifact on a `--role worker` Host | Default `--role worker` Action | With `--purge-control-plane` | Why |
| :--- | :--- | :--- | :--- |
| **Hermes Gateway / Dashboard systemd user units** | `systemctl --user disable --now` | Same + delete unit files | Prevents a second local dispatcher from running. |
| **`~/.hermes/kanban.db`** | Move to `~/.hermes/kanban.db.archived-<timestamp>` | Delete archived DBs | Eliminates local state without destructive data loss. |
| **`hermes` CLI binary & remote config** | **Keep installed**; point `HERMES_GATEWAY_URL` at Envy (`https://hermes.<tailnet>.ts.net`) | Keep CLI | Lets the laptop inspect/trigger Envy's Hermes remotely. |
| **Control-plane containers** (`litellm`, `forgejo`, `affine`, `postgres`, `redis`, `grafana`, `prometheus`) | `podman compose --profile control-plane down` | `down -v` (removes volumes) | Frees RAM/ports immediately; preserves volumes until migration is confirmed. |
| **Control-plane `tailscale serve` routes** | Reset/remove `git`, `affine`, `litellm`, `hermes`, `grafana` serve mappings | Same | Prevents duplicate Tailscale routes on the wrong host. |
| **Worker tools** (Nix/Home-Manager, `herdr`, `llama.cpp`/`Strata`, `tailscale`, read-only metrics) | **Untouched / enabled** | **Untouched** | Core worker capabilities stay active. |

---

## 3. Concrete Implementation Specs

### 3.1 `bootstrap.sh` Role, Single-Leader Guard & Worker Cleanup

```bash
NODE_ROLE="${NODE_ROLE:-worker}"
FORCE_TAKEOVER="${FORCE_TAKEOVER:-false}"
PURGE_CONTROL_PLANE="${PURGE_CONTROL_PLANE:-false}"

parse_role_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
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
      *) shift ;;
    esac
  done

  if [[ "$NODE_ROLE" != "control-plane" && "$NODE_ROLE" != "worker" ]]; then
    echo "ERROR: Invalid --role '$NODE_ROLE'. Use 'control-plane' or 'worker'." >&2
    exit 1
  fi
}

assert_single_control_plane() {
  local my_host existing_lead
  my_host="$(hostname -s)"

  if ! command -v tailscale >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
    echo "ERROR: tailscale and jq are required to verify control-plane leadership." >&2
    exit 1
  fi

  existing_lead="$(tailscale status --json | jq -r '
    [.Peer[]? | select(.Tags[]? == "tag:control-plane") | .HostName] | first // empty
  ')"

  if [[ -n "$existing_lead" && "$existing_lead" != "$my_host" && "$FORCE_TAKEOVER" != "true" ]]; then
    echo "ERROR: Control plane is already assigned to '$existing_lead' on this Tailnet." >&2
    echo "  -> To configure this host as a worker:   ./bootstrap.sh --role worker" >&2
    echo "  -> To intentionally migrate leadership:  ./bootstrap.sh --role control-plane --force-takeover" >&2
    exit 1
  fi
}

cleanup_control_plane_on_worker() {
  echo "==> Enforcing worker role: disabling local control-plane services..."

  for unit in hermes-gateway.service hermes-dashboard.service; do
    if systemctl --user list-unit-files "$unit" >/dev/null 2>&1; then
      systemctl --user disable --now "$unit" || true
      if [[ "$PURGE_CONTROL_PLANE" == "true" ]]; then
        rm -f "${HOME}/.config/systemd/user/${unit}"
      fi
    fi
  done
  systemctl --user daemon-reload || true

  if [[ -f "${HOME}/.hermes/kanban.db" ]]; then
    local ts
    ts="$(date +%Y%m%d-%H%M%S)"
    if [[ "$PURGE_CONTROL_PLANE" == "true" ]]; then
      rm -f "${HOME}/.hermes/kanban.db"*
    else
      mv "${HOME}/.hermes/kanban.db" "${HOME}/.hermes/kanban.db.archived-${ts}"
      echo "    Archived local kanban.db -> kanban.db.archived-${ts}"
    fi
  fi

  if [[ -f "${REPO_ROOT}/local-services/docker-compose.yml" ]]; then
    if [[ "$PURGE_CONTROL_PLANE" == "true" ]]; then
      (cd "${REPO_ROOT}/local-services" && podman compose --profile control-plane down -v || true)
    else
      (cd "${REPO_ROOT}/local-services" && podman compose --profile control-plane down || true)
    fi
  fi

  mkdir -p "${HOME}/.config/setup-linux"
  echo "NODE_ROLE=worker" > "${HOME}/.config/setup-linux/node-role.env"
}

provision_control_plane() {
  assert_single_control_plane
  echo "==> Provisioning control-plane role on $(hostname -s)..."

  mkdir -p "${HOME}/.config/setup-linux"
  echo "NODE_ROLE=control-plane" > "${HOME}/.config/setup-linux/node-role.env"

  (cd "${REPO_ROOT}/local-services" && just control-plane-up)
  systemctl --user enable --now hermes-gateway.service || true
}
```

> **Optional Tailscale Client Metrics (All Linux Hosts):** Expose read-only per-node metrics strictly on the Tailscale interface so Envy's Prometheus can scrape traffic/DERP stats:
>
> ```bash
> tailscale web --readonly --listen "$(tailscale ip -4):5253"
> ```

### 3.2 Control-Plane & Observability Services (`local-services/docker-compose.yml`)

> **Critical 2026 Gotchas:**
>
> 1. Pin **`redis:7-alpine`** (AFFiNE breaks on Redis 8 / `redis:latest`).
> 2. Mount `affine/config/config.json` to **both** `/root/.affine/config/config.json` and `/app/config.json`.
> 3. Use `pgvector/pgvector:pg16` for AFFiNE (and optionally share it with Forgejo via a second `forgejo` DB for unified `pg_dump` backups).

```yaml
services:
  # --- Shared Data Plane ---
  redis:
    image: redis:7-alpine
    profiles: ["control-plane"]
    restart: unless-stopped
    volumes:
      - ./data/redis:/data

  postgres:
    image: pgvector/pgvector:pg16
    profiles: ["control-plane"]
    restart: unless-stopped
    environment:
      POSTGRES_USER: ${PG_USER:-controlplane}
      POSTGRES_PASSWORD: ${PG_PASSWORD:?set in sops/.env}
      POSTGRES_DB: affine
    volumes:
      - ./data/postgres:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ${PG_USER:-controlplane} -d affine"]
      interval: 10s
      timeout: 5s
      retries: 5

  # --- LLM Gateway (Local GPU Laptop -> Configurable Cloud Fallback) ---
  litellm:
    image: ghcr.io/berriai/litellm:main-stable
    profiles: ["control-plane"]
    restart: unless-stopped
    depends_on: [redis]
    environment:
      LITELLM_MASTER_KEY: ${LITELLM_MASTER_KEY:?required}
      GPU_LAPTOP_BASE_URL: ${GPU_LAPTOP_BASE_URL:-http://gpu-laptop:8080/v1}
      # Configurable Cloud Providers (API keys and/or subscription bridge URLs)
      CLOUD_PRIMARY_MODEL: ${CLOUD_PRIMARY_MODEL:-gemini/gemini-2.5-pro}
      CLOUD_PRIMARY_API_KEY: ${CLOUD_PRIMARY_API_KEY:-}
      CLOUD_PRIMARY_API_BASE: ${CLOUD_PRIMARY_API_BASE:-}
      CLOUD_SECONDARY_MODEL: ${CLOUD_SECONDARY_MODEL:-anthropic/claude-sonnet-4-5}
      CLOUD_SECONDARY_API_KEY: ${CLOUD_SECONDARY_API_KEY:-}
      CLOUD_SUBSCRIPTION_BASE_URL: ${CLOUD_SUBSCRIPTION_BASE_URL:-}
      CLOUD_SUBSCRIPTION_API_KEY: ${CLOUD_SUBSCRIPTION_API_KEY:-sub-local}
    volumes:
      - ./litellm/config.yaml:/app/config.yaml:ro
    command: ["--config", "/app/config.yaml", "--port", "4000"]
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.litellm.rule=Host(`litellm.localhost`)"
      - "traefik.http.services.litellm.loadbalancer.server.port=4000"

  # --- Internal Git (Forgejo Rootless) ---
  forgejo:
    image: codeberg.org/forgejo/forgejo:15-rootless
    profiles: ["control-plane"]
    restart: unless-stopped
    environment:
      - FORGEJO__database__DB_TYPE=sqlite3
      - FORGEJO__server__ROOT_URL=https://git.${TAILNET_DOMAIN}/
      - FORGEJO__server__SSH_PORT=2222
    ports:
      - "2222:2222"
    volumes:
      - ./data/forgejo/data:/var/lib/gitea
      - ./data/forgejo/config:/etc/gitea
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.forgejo.rule=Host(`git.localhost`)"
      - "traefik.http.services.forgejo.loadbalancer.server.port=3000"

  # --- Internal Notion / Whiteboard (AFFiNE) ---
  affine_migration:
    image: ghcr.io/toeverything/affine:stable
    profiles: ["control-plane"]
    depends_on:
      postgres: { condition: service_healthy }
      redis: { condition: service_started }
    command: ["sh", "-c", "node ./scripts/self-host-predeploy.js"]
    environment:
      DATABASE_URL: postgres://${PG_USER:-controlplane}:${PG_PASSWORD}@postgres:5432/affine
      REDIS_SERVER_HOST: redis
    volumes:
      - ./affine/config:/root/.affine/config
      - ./affine/config/config.json:/app/config.json:ro
      - ./data/affine/storage:/root/.affine/storage

  affine:
    image: ghcr.io/toeverything/affine:stable
    profiles: ["control-plane"]
    restart: unless-stopped
    depends_on:
      affine_migration: { condition: service_completed_successfully }
    environment:
      DATABASE_URL: postgres://${PG_USER:-controlplane}:${PG_PASSWORD}@postgres:5432/affine
      REDIS_SERVER_HOST: redis
    volumes:
      - ./affine/config:/root/.affine/config
      - ./affine/config/config.json:/app/config.json:ro
      - ./data/affine/storage:/root/.affine/storage
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.affine.rule=Host(`affine.localhost`)"
      - "traefik.http.services.affine.loadbalancer.server.port=3010"

  # --- Observability (Tailnet Inventory, Service Probes & Visual Topology) ---
  prometheus:
    image: prom/prometheus:latest
    profiles: ["control-plane"]
    restart: unless-stopped
    volumes:
      - ./monitoring/prometheus.yml:/etc/prometheus/prometheus.yml:ro
      - ./data/prometheus:/prometheus
    command:
      - "--config.file=/etc/prometheus/prometheus.yml"
      - "--storage.tsdb.retention.time=30d"

  blackbox:
    image: prom/blackbox-exporter:latest
    profiles: ["control-plane"]
    restart: unless-stopped
    volumes:
      - ./monitoring/blackbox.yml:/etc/blackbox_exporter/config.yml:ro

  tailscale-exporter:
    image: ghcr.io/adinhodovic/tailscale-exporter:latest
    profiles: ["control-plane"]
    restart: unless-stopped
    environment:
      TAILSCALE_TAILNET: ${TAILSCALE_TAILNET:?e.g. yourname.github}
      TAILSCALE_OAUTH_CLIENT_ID: ${TS_OAUTH_CLIENT_ID:?required}
      TAILSCALE_OAUTH_CLIENT_SECRET: ${TS_OAUTH_CLIENT_SECRET:?required}

  grafana:
    image: grafana/grafana-oss:latest
    profiles: ["control-plane"]
    restart: unless-stopped
    depends_on: [prometheus]
    environment:
      GF_SERVER_ROOT_URL: https://grafana.${TAILNET_DOMAIN}/
      GF_SECURITY_ADMIN_USER: ${GRAFANA_ADMIN_USER:-admin}
      GF_SECURITY_ADMIN_PASSWORD: ${GRAFANA_ADMIN_PASSWORD:?set in sops/.env}
    volumes:
      - ./data/grafana:/var/lib/grafana
      - ./monitoring/grafana/provisioning:/etc/grafana/provisioning:ro
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.grafana.rule=Host(`grafana.localhost`)"
      - "traefik.http.services.grafana.loadbalancer.server.port=3000"
```

### 3.3 Configurable 3-Tier LiteLLM Failover Config (`local-services/litellm/config.yaml`)

LiteLLM (`https://litellm.komodo-sole.ts.net/v1`) implements a **3-tier automatic failover chain** shared by OpenCode, AFFiNE BYOK, Hermes, and any OpenAI-compatible client:

1. **Tier 1 — `tier-local` (Local GPU Worker):** Routes to `https://asus-gpu.komodo-sole.ts.net/v1` (`local-llama-cpp` / `local-strata` over Tailscale; `cp-litellm` uses `extra_hosts: ["asus-gpu.komodo-sole.ts.net:100.71.1.26"]` because rootless Podman uses `1.1.1.1` rather than Tailscale MagicDNS).
2. **Tier 2 — `tier-cloud-sub` (Flat-Rate Monthly Subscriptions via `cli-sub-bridge.service`):** Runs `scripts/cli-sub-bridge.py` (stdlib-only Python) as a user systemd unit on `envy` bound to `100.126.45.31:8787` (installed via `jl init-sub-bridge`, bearer-authenticated via `CLOUD_SUBSCRIPTION_API_KEY` from SOPS). Wraps your logged-in Nix CLIs in read-only/no-tools mode in priority order `SUB_BRIDGE_ORDER=sub-agy,sub-codex,sub-claude` with a 5-minute negative cooldown cache for unauthenticated or rate-limited CLIs. Individual aliases (`tier-sub-agy`, `tier-sub-codex`, `tier-sub-claude`) are also exposed.
3. **Tier 3 — Pay-Per-Token Cloud APIs:** Falls back to `tier-cloud-backup` (OpenAI) → `tier-cloud` (Anthropic) if both ASUS GPU and monthly subscriptions are unavailable or rate-limited.

```yaml
model_list:
  # 1. Tier 1: Local GPU Worker (Intermittent 8GB VRAM laptop over Tailscale)
  - model_name: tier-local
    litellm_params:
      model: openai/qwen4-35b-a3b
      api_base: os.environ/GPU_LAPTOP_BASE_URL
      api_key: os.environ/GPU_LAPTOP_API_KEY
      timeout: 60

  # 2. Tier 2: Flat-Rate Monthly Subscriptions (cli-sub-bridge.service on envy :8787)
  - model_name: tier-cloud-sub
    litellm_params:
      model: os.environ/CLOUD_SUBSCRIPTION_MODEL     # openai/subscription-default
      api_base: os.environ/CLOUD_SUBSCRIPTION_BASE_URL
      api_key: os.environ/CLOUD_SUBSCRIPTION_API_KEY
      timeout: 180
  # Plus explicit per-CLI aliases: tier-sub-agy, tier-sub-codex, tier-sub-claude

  # 3. Tier 3: Configurable Cloud APIs (Anthropic / OpenAI / Gemini / OpenRouter via SOPS)
  - model_name: tier-cloud
    litellm_params:
      model: os.environ/CLOUD_PRIMARY_MODEL
      api_key: os.environ/CLOUD_PRIMARY_API_KEY
      api_base: os.environ/CLOUD_PRIMARY_API_BASE
      timeout: 120

  - model_name: tier-cloud-backup
    litellm_params:
      model: os.environ/CLOUD_SECONDARY_MODEL
      api_key: os.environ/CLOUD_SECONDARY_API_KEY
      api_base: os.environ/CLOUD_SECONDARY_API_BASE
      timeout: 120

router_settings:
  allowed_fails: 1        # Fail fast if GPU laptop is asleep or subscription hits quota
  cooldown_time: 120      # Skip sleeping laptop / rate-limited tier for 2 mins
  redis_host: redis
  redis_port: 6379
  redis_db: 1             # Isolated from AFFiNE on DB 0

  # Failover chain: Local GPU -> Monthly Subscriptions -> OpenAI -> Anthropic
  fallbacks:
    - tier-local: ["tier-cloud-sub", "tier-cloud-backup", "tier-cloud"]
    - tier-cloud-sub: ["tier-cloud-backup", "tier-cloud"]
    - tier-cloud: ["tier-cloud-backup"]

  context_window_fallbacks:
    - tier-local: ["tier-cloud-sub", "tier-cloud-backup", "tier-cloud"]

litellm_settings:
  callbacks: ["prometheus"]   # Exposes /metrics for Grafana failover tracking
  require_auth_for_metrics_endpoint: false
  drop_params: true
```

**Client Wiring (OpenCode & Shell):**
- `home/shell.nix` automatically exports `LITELLM_API_KEY` in-memory from `secrets/control-plane.enc.yaml` (`LITELLM_MASTER_KEY`) on interactive shell startup (zero plaintext keys on disk).
- `dotfiles/opencode/opencode.json` registers the `litellm` provider (`tier-local`, `tier-cloud-sub`, `tier-cloud`, `tier-cloud-backup`) using `{env:LITELLM_API_KEY}`. After updating shell env vars, run `exec bash && opencode service restart` so the persistent `opencode serve --service` background daemon picks up the key.
- To activate additional Tier 2 subscriptions later on `envy`, run `codex login` or `claude` (`/login`) and optionally `systemctl --user restart cli-sub-bridge.service`.

### 3.4 AFFiNE BYOK Config (`local-services/affine/config/config.json`)

```json
{
  "deployment": { "type": "selfhosted" },
  "copilot": {
    "enabled": true,
    "byok": {
      "enabled": true,
      "allowCustomEndpoint": true,
      "allowPrivateEndpoint": true
    }
  }
}
```

### 3.5 Prometheus & Blackbox Configs (`local-services/monitoring/`)

#### `local-services/monitoring/blackbox.yml`

```yaml
modules:
  http_2xx:
    prober: http
    timeout: 5s
    http:
      valid_status_codes: [200, 301, 302, 401]
  tcp_connect:
    prober: tcp
    timeout: 3s
```

#### `local-services/monitoring/prometheus.yml`

```yaml
global:
  scrape_interval: 15s

scrape_configs:
  - job_name: "tailscale-api"
    static_configs:
      - targets: ["tailscale-exporter:8080"]

  - job_name: "tailscale-clients"
    static_configs:
      - targets:
          - "envy:5253"
          - "gpu-laptop:5253"

  - job_name: "blackbox-services"
    metrics_path: /probe
    params:
      module: [http_2xx]
    static_configs:
      - targets:
          - http://litellm:4000/health/liveliness
          - http://forgejo:3000/api/healthz
          - http://affine:3010/
          - http://host.containers.internal:8642/
          - http://gpu-laptop:8080/health
    relabel_configs:
      - source_labels: [__address__]
        target_label: __param_target
      - source_labels: [__param_target]
        target_label: instance
      - target_label: __address__
        replacement: blackbox:9115

  - job_name: "litellm"
    static_configs:
      - targets: ["litellm:4000"]
```

> **Grafana Dashboards to Import:**
>
> * **`24177`** (*Tailscale / Overview*) — full Tailnet inventory, tags, OS versions, key expirations.
> * **`24178`** (*Tailscale / Machine*) — per-node traffic, DERP vs. direct path, dropped packets.
> * **Custom Canvas Panel ("Weather Map"):** Draw `GPU Laptop (Qwen4)` → `Envy (LiteLLM / Forgejo / AFFiNE / Hermes)` → `Cloud Fallback` bound to `probe_success` and LiteLLM Prometheus counters.

### 3.6 Role-Aware Recipes (`local-services/justfile`)

```just
_require-control-plane:
    @grep -q '^NODE_ROLE=control-plane$' ~/.config/setup-linux/node-role.env \
      || (echo "ERROR: This host is not designated as control-plane. Run bootstrap.sh --role control-plane." && exit 1)

control-plane-up: _require-control-plane
    podman compose --profile control-plane up -d
    podman compose --profile control-plane ps

control-plane-down: _require-control-plane
    podman compose --profile control-plane down

control-plane-status:
    @echo "=== Node Role ===" && cat ~/.config/setup-linux/node-role.env 2>/dev/null || echo "unset"
    @echo "=== Containers ===" && podman compose --profile control-plane ps
    @echo "=== Hermes Unit ===" && systemctl --user is-active hermes-gateway.service || true
    @echo "=== Tailscale Lead ===" && tailscale status --json | jq -r '.Peer[]?, .Self | select(.Tags[]? == "tag:control-plane") | "\(.HostName) (\(.Online))"'

worker-cleanup:
    bash ../bootstrap.sh --role worker

gate card_id *test_cmd:
    bash ../scripts/gate.sh "{{card_id}}" {{test_cmd}}

backup-now remote="gdrive:homelab-control-plane": _require-control-plane
    BACKUP_REMOTE="{{remote}}" bash ../scripts/backup-control-plane.sh

backup-check remote="gdrive:homelab-control-plane": _require-control-plane
    restic -r "rclone:{{remote}}" check --read-data-subset=5%

restore-test remote="gdrive:homelab-control-plane":
    BACKUP_REMOTE="{{remote}}" bash ../scripts/restore-control-plane-test.sh
```

---

## 4. Phased Roadmap

### Phase 1 — Always-On Control Plane, Configurable Cloud Fallback & Worker Demotion (Current Sprint)

* \[ \] Add `--role control-plane | worker`, `--force-takeover`, `--purge-control-plane`, and the Tailscale `tag:control-plane` single-leader guard to `bootstrap.sh`.
* \[ \] Add `profiles: ["control-plane"]` services to `local-services/docker-compose.yml`: `redis:7-alpine`, `pgvector/pgvector:pg16`, `litellm`, `forgejo:15-rootless`, `affine_migration`, and `affine`.
* \[ \] Configure `local-services/litellm/config.yaml` with `tier-local` → configurable `tier-cloud` (API keys + optional \$20/\$100 subscription bridge) → `tier-cloud-backup`.
* \[ \] Add `local-services/affine/config/config.json` and Traefik v3 + Tailscale Serve configs for `litellm`, `git`, `affine`, `hermes`, and `grafana`.
* \[ \] Run `./bootstrap.sh --role control-plane` on **Envy** and `./bootstrap.sh --role worker` on worker laptops; verify clean worker demotion and zero-disruption GPU laptop sleep/wake failover.
* \[ \] Benchmark `llama.cpp` (`--spec-type draft-mtp --spec-draft-n-max 3`) vs. `Strata` (tail-skip off) on Qwen4-35B-A3B via `scripts/bench-llm.py`.

### Phase 1.5 — Tailnet Observability & Visual Weather Map

* \[ \] Bring up `prometheus`, `blackbox`, `tailscale-exporter`, and `grafana` in the `control-plane` profile.
* \[ \] Enable `tailscale web --readonly --listen <ts-ip>:5253` on Envy and worker hosts.
* \[ \] Import Grafana dashboards `24177` (Tailscale Overview) & `24178` (Tailscale Machine), and create the Grafana Canvas "weather map" showing Envy, GPU laptop sleep state, and LiteLLM cloud failover counters.

### Phase 2 — Agent Ergonomics, GitHub Mirroring & Quality Gates

* \[ \] Configure **Forgejo Push Mirrors** (branch filter: `main`) for public repos (`setup-linux-scripts`, `hermes-kanban-kit`, indie games); evaluate `forgesync` if mirroring >10 repos.
* \[ \] Add `scripts/gate.sh` (deterministic test-gate + 2-strike escalation to `tier-cloud`) and wire it into `hermes-kanban-kit`'s `engineer` profile alongside `evaluator` + `EVAL_CHECKLIST.md`.
* \[ \] Add a lightweight Forgejo webhook receiver (or Forgejo Action) that pushes `agent:hermes`-labeled issues into Envy's standalone Hermes instance.
* \[ \] *(Optional)* Introduce **Beads** inside shared Git repos only if cross-harness memory loss appears between Hermes, OpenCode, and Claude Code.

### Phase 3 — Automated Offsite Backup & Restore

* \[ \] Implement `scripts/backup-control-plane.sh` staging:
  1. `pg_dump -Fc` for `affine` (and `forgejo` if on Postgres)
  2. `forgejo dump` + `sqlite3 .backup` for `~/.hermes/kanban.db`
  3. Static blobs (`./data/affine/storage`, `./affine/config/private.key`, Forgejo repos, `litellm/config.yaml`, `secrets/*.enc.yaml`)
* \[ \] Push encrypted, deduplicated snapshots via **`restic` + `rclone`** to a configurable `BACKUP_REMOTE` (Google Drive first; redirectable to B2/R2/S3/NAS without script changes), mounting `~/.config/rclone` read-write for OAuth token refresh.
* \[ \] Schedule daily backups + weekly `restic check --read-data-subset=5%` via systemd user timer on Envy, plus a quarterly `just restore-test` into a scratch directory.

### Phase 4 — Multi-Node HA (3–5 Servers)

* \[ \] When adding dedicated hardware (3 or 5 nodes), migrate the control-plane stack to **k3s with embedded etcd** (Raft consensus) and **CloudNativePG** (HA Postgres 16 + `pgvector`), retiring the single-leader Tailscale tag lock.