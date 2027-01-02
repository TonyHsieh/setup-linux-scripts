---
name: local-services-ops
description: >-
  Operational runbook and conventions for the local-services Podman/Traefik mesh,
  Tailscale onboarding, and v2.5 Control Plane & Observability stack
  (local-services/justfile, docker-compose.yml, Traefik *.localhost routes, Open WebUI,
  llama.cpp / Qwen4, Strata CUDA MoE, jl bench-llm, local vs. cloud OpenAI routing,
  host tailscaled vs. sidecar containers, MagicDNS, control-plane-up, AFFiNE, Forgejo,
  LiteLLM, Hermes, Prometheus, Grafana provisioning, tailscale-exporter, and
  node_exporter). Use when adding or modifying `jl up-*` or `jl control-plane-*`
  recipes, debugging `*.localhost` or `*.ts.net` connection errors, fixing missing
  models in Open WebUI, isolating projects from global OPENAI_BASE_URL redirects,
  troubleshooting containerized llama.cpp / Strata inference, debugging Prometheus /
  Grafana / AFFiNE / Hermes / LiteLLM control-plane issues, or running aligned Nix/HM
  upgrades.
---

# Local Services Operations & Conventions

## 0. Syncing `local-services/` Edits (`jl switch`)

`~/.local/share/local-services/{docker-compose.yml,docker-compose.wsl.yml,justfile}`
are read-only Home Manager symlinks into `/nix/store`. Any edits to `local-services/`
in the repo (or `git pull` on another laptop) will **not** be seen by `jl` until
`jl switch` is run (test uncommitted edits directly via
`just -f local-services/justfile <recipe>`).

## 1. Traefik Ingress Invariant (`local-services/justfile`)

Every `up-*` recipe in `local-services/justfile` that exposes a `https://<app>.localhost`
route **must** invoke the private `ensure-traefik` helper (either as a recipe dependency
or inside the recipe after preflight checks like RAM/host-Ollama checks):

- `ensure-traefik` generates wildcard `*.localhost` mkcert certs if missing and starts
  `traefik-ingress` if it is not already running.
- Never add a new `*.localhost` recipe that assumes `traefik-ingress` is already up.

## 2. Debugging Missing Models in Open WebUI (`https://chat.localhost`)

Open WebUI persists provider endpoints (`openai.api_base_urls`, `openai.api_keys`,
`ollama.base_urls`) in `/app/backend/data/webui.db` (`config` table) on first boot and
**ignores subsequent `docker-compose.yml` environment variable changes** on existing
`open-webui-data` volumes.

If the model dropdown is empty even though `local-llama-cpp` or `local-ollama` is healthy:

1. Verify container-to-container connectivity:
   ```bash
   podman exec local-open-webui curl -s http://local-llama-cpp:8080/v1/models
   ```
2. Inspect the persisted `config` rows in `webui.db`:
   ```bash
   podman exec local-open-webui python3 -c "import sqlite3; c=sqlite3.connect('/app/backend/data/webui.db'); print(c.execute(\"SELECT key, value FROM config WHERE key LIKE 'openai.%' OR key LIKE 'ollama.%'\").fetchall())"
   ```
3. If `openai.api_base_urls` still shows `["https://api.openai.com/v1"]` (or stale values),
   update `webui.db` and restart `local-open-webui`:
   ```bash
   podman exec local-open-webui python3 -c "import sqlite3; c=sqlite3.connect('/app/backend/data/webui.db'); c.execute(\"UPDATE config SET value='[\\\"http://local-llama-cpp:8080/v1\\\"]' WHERE key='openai.api_base_urls'\"); c.execute(\"UPDATE config SET value='[\\\"local-llama-cpp\\\"]' WHERE key='openai.api_keys'\"); c.commit()"
   podman restart local-open-webui
   ```
4. Verify `/api/models` returns `qwen4-local` (with `WEBUI_AUTH=false`, sign in via
   `POST /api/v1/auths/signin` with `{"email":"","password":""}` to get a bearer token).

## 3. Troubleshooting `local-llama-cpp` (Qwen4) Downloads & Performance

- **Silent Hugging Face downloads:** `llama-server -hf ...` suppresses its progress bar in
  non-TTY container logs, so `jl qwen4-logs` appears stalled after `server_setup: security...`
  while shards download. Check real progress via:
  ```bash
  ls -lh ~/.cache/llama.cpp/models--*/blobs
  podman stats --no-stream local-llama-cpp
  ```
  Active shards end in `.downloadInProgress`; once finished, the suffix is removed and
  model loading begins.
- **Lazy cold-start vs. steady-state speed:** Because `local-llama-cpp` uses
  `--load-mode none --lazy-mode auto` with `--moe-cache-mib 2048`, the first request pays
  a one-time cold disk/MoE-cache warmup penalty. Check `nvidia-smi` (confirm VRAM usage)
  and `tg_3s` in `podman logs local-llama-cpp` before diagnosing slowness.

## 4. Mutual Exclusion & Strata (`local-strata`) Conventions

- **8 GiB VRAM & Port `8080` Exclusivity:** `local-ollama`, `local-llama-cpp`, and
  `local-strata` cannot run simultaneously on an 8 GiB GPU (or ~24 GiB WSL2 RAM).
  Every GPU LLM `up-*` recipe must stop the other two before starting.
- **Reusing Cached GGUFs in Strata:** Mount `~/.cache/llama.cpp:/llama-cache:ro` and
  resolve `STRATA_MODEL_PATH` to the snapshot subdirectory (`refs/main`). Always keep
  `STRATA_MODEL` set—Strata only follows Hugging Face snapshot symlinks to `blobs/`
  when `MODEL` is explicitly provided.
- **API Keys (No Secrets in Git):** Leave `API_KEY` empty in `docker-compose.yml` so
  Strata auto-generates and persists a key in `strata-data:/data`. Retrieve it with
  `jl strata-key` (`podman exec local-strata strata launch --show-key --preset docker`).
- **Container & Driver Settings (WSL2 vs. Bare-Metal Split):** Keep `ulimits.memlock: -1`,
  `shm_size: 2gb`, `stop_grace_period: 2m` (prevents exit 137), and `restart: "no"`.
  Use `:latest-cuda13` when host NVIDIA driver ≥ 580 (`nvidia-smi`), `:latest-cuda12`
  otherwise. Never put WSL2-only `/dev/dxg` or `/usr/lib/wsl/*` paths in base
  `local-services/docker-compose.yml` (breaks bare-metal CachyOS/Linux); keep them in
  `local-services/docker-compose.wsl.yml`, which `COMPOSE_GPU_FILES` in `justfile`
  auto-appends only when `/proc/version` contains `Microsoft`:
  1. Bind-mount `/usr/lib/wsl/lib/nvidia-smi:/usr/local/bin/nvidia-smi:ro` (Strata's GPU
     probe invokes `nvidia-smi` from `PATH`).
  2. Set `STRATA_SET="STRATA_ARENA_PIN_GIB=8 STRATA_PIN_BY_NEED=1 STRATA_PIN_RESERVE_MIB=2048"`
     so `cudaHostRegister` doesn't exhaust WSL2's WDDM pinned-memory pool and trigger
     false `cudaMemGetInfo error 2` / `0.00 GiB free VRAM` crashes.
- **Open WebUI Wiring:** Use `jl up-strata-webui` to sync `http://local-strata:8080/v1`
  and Strata's live bearer key into `/app/backend/data/webui.db` (`config` table uses
  columns `key`, `value`).
- **Dynamic GPU Worker Endpoint (`<id>-gpu.komodo-sole.ts.net` & `https://gpu.localhost`):**
  `tailscale-gpu` (`jl up-gpu-remote`, `serve-gpu.json`) proxies Tailnet `:443` to
  Traefik's unpublished internal `:8081` (`gpu`) entrypoint. `strata`, `llama-cpp`, and
  `ollama` register `priority=100` routers on `gpu` + `gpu.localhost`, while
  `traefik/dynamic.yml` provides a `priority=1` fallback to host `ollama.service`
  (`host.containers.internal:11434`). Keep 8 GiB VRAM mutual exclusion symmetric across
  `up-strata`, `up-qwen4`, and `up-llm`.

## 5. Benchmarking Local MoE Engines (`jl bench-llm`)

- Use `jl bench-llm` (`scripts/bench-llm.py`, Python stdlib only) to compare
  `local-llama-cpp` vs. `local-strata` on `http://127.0.0.1:8080/v1` (always overrides
  global `OPENAI_API_KEY` with Strata's bearer key when `local-strata` is running, so
  `~/.bashrc.local`'s `OPENAI_API_KEY=ollama` doesn't cause HTTP 401). Also works against
  Ollama on weaker laptops via `--url http://localhost:11434/v1 --model <name>`.
- Always discard Run #1 (cold disk + cold MoE VRAM cache warmup), average warm runs,
  and test both short (~100 tok) and long (~4K tok) prompts with `temperature: 0`.
- Watch `nvidia-smi`: on WSL2, hitting ≥95% VRAM silently spills into Windows shared
  GPU memory over PCIe and halves `tok/s` without throwing CUDA OOM.

## 6. Per-Project Cloud OpenAI vs. Global Local Redirect (`~/.bashrc.local`)

- `~/.bashrc.local` may export `OPENAI_BASE_URL="http://localhost:11434/v1"` and
  `OPENAI_API_KEY="ollama"`, which silently intercepts projects that load `.env` via
  `os.environ.setdefault(...)`.
- To keep a specific project on **cloud OpenAI** without modifying `~/.bashrc.local`,
  add to that project's `.envrc` (and run `direnv allow`):
  ```bash
  unset OPENAI_BASE_URL
  unset OPENAI_API_BASE
  unset OPENAI_API_KEY
  dotenv_if_exists
  ```
  `direnv` automatically restores the global local redirect when leaving the directory.

## 7. Local Model Supply-Chain & Chat-Template Security

- Containerizing `local-llama-cpp` / `local-strata` does **not** protect against
  poisoned GGUF `tokenizer.chat_template` injections (evaluated via `--jinja`), which
  return malicious tool calls executed by **host-level** coding agents.
- Require verified model publishers (`unsloth/`, `Qwen/`, `bartowski/`, `strata-engine/`)
  for host agents; when testing untrusted/community GGUFs, isolate the **agent** in
  Layer 3 air-gapped mode (`jl agent-container <agent> <branch> local`).
- **True Air-Gapped Networking (`agent-airgap`):** `MODE="local"` attaches to the
  explicit `internal: true` bridge network `agent-airgap` (blocks raw-IP egress;
  `ollama`, `llama-cpp`, and `strata` join both `local-mesh` and `agent-airgap`).
- **Layer 3 Image (`nix/docker/agent-sandbox.nix`):** Bundles `opencode`,
  `claude-code`, and `hermes-agent` via `llmPkgs`, uses `agent-entrypoint` to dispatch
  `$AGENT_KIND`, and puts `safeGit` (single source of truth in
  `templates/agent-sandbox/overlay.nix`) first in `PATH`. In Nix, inspect image
  `Cmd`/`Env` via `.conf` (not `.config`). `agent-entrypoint` is set as `Cmd` (not
  `Entrypoint`) and `which` is not installed — run ad-hoc one-liners with
  `bash -c "command -v ..."` rather than `-c "which ..."`, and create
  `podman network create --internal agent-airgap` before standalone air-gap smoke tests.

## 8. Aligned Nixpkgs + Home Manager Upgrades

- **AI agents only:** `jl update-agents` bumps `llm-agents` alone (preserves
  `cache.numtide.com`).
  - **After upgrading `agy` via Nix (`antigravity-cli`):** Stop and restart the remote-control
    service so it registers the new `/nix/store` binary:
    ```bash
    agy remote-control stop && agy remote-control start --name "asus-agy-laptop"
    ```
    If a running `agy` session hits `sandbox setup: exec /proc/self/exe: no such file or directory`
    after an upgrade, restarting `agy` (and `agy remote-control`) clears it.
  - **Other Nix-backed agent daemons (if active):** `jl update-agents` automatically refreshes
    `hermes-gateway.service` + `nix-webapp-dist.conf`, runs `systemctl --user daemon-reload`,
    and gracefully restarts `hermes -p default gateway restart` when `hermes-agent` changes;
    restart Herdr (`jl herdr-down && jl herdr-up` when panes are idle) and rebuild the Layer 3
    image (`jl build-agent-image`) if used.
- **Aligned Nixpkgs + Home Manager bump:** Run `nix flake update nixpkgs home-manager`
  followed by `jl switch` to avoid `Home Manager version X and Nixpkgs version Y`
  mismatch warnings.

## 9. Host Tailscale (`jl init-tailscale`) vs. Sidecars (`jl up-remote`)

- **Isolated sidecars do not configure host networking:** `jl up-remote` only launches
  rootless Podman sidecar containers (`local-tailscale-*`). It does **not** start the
  host `tailscaled.service` or enable MagicDNS (`*.ts.net`) for host commands like `ssh`.
- **Symptom (`ssh <host>.komodo-sole.ts.net` fails with `Name or service not known`):**
  Verify host daemon state (`tailscale status`, `systemctl is-active tailscaled`).
  If inactive, run:
  ```bash
  jl init-tailscale
  ```
  (`scripts/init-tailscale.sh` enables `tailscaled.service`, signs in via browser as
  your user / `autogroup:member` so Tailscale SSH works with default ACLs, and checks
  DNS wiring. Pass `--tagged` only for headless servers that should use the in-memory
  SOPS auth key and register as `tagged-devices`.)
- **Tailscale SSH error (`tailnet policy does not permit you to SSH to this node`):**
  Usually means the client laptop joined with the SOPS auth key and became
  `tagged-devices` instead of `autogroup:member`. Re-authenticate as your user:
  ```bash
  sudo tailscale up --force-reauth --hostname=<name>
  ```
- **Arch / CachyOS DNS wiring warning (`systemd-resolved` + `NetworkManager`):**
  If both services are active and `/etc/resolv.conf` is a regular file instead of a
  symlink to `/run/systemd/resolve/stub-resolv.conf`, Tailscale prints a health warning.
  Fix with:
  ```bash
  sudo ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
  sudo systemctl restart NetworkManager
  sudo systemctl restart tailscaled
  ```
- **Sidecar containers stuck restarting / asking for login:**
  If `podman logs --tail 15 local-tailscale-traefik` shows `authURL=true`, the in-memory
  SOPS auth key was missing or invalid. Run `git pull && jl sync-auth-key` to verify
  decryption with the host SSH key before re-running `jl up-remote`.
- **Renaming a Tailscale host:**
  Use `sudo tailscale set --hostname=<name>` (instant) and optionally
  `sudo hostnamectl set-hostname <name>` to align the Linux system hostname.

## 10. Repo Guardrails: Compose, Justfile, SOPS & Scripts

- **Loopback-only dev ports:** Bind local dev/admin ports (`8088`, `5432`, `11434`,
  `8080`, `2202`, `2203`, `4000`) to `127.0.0.1:` in `docker-compose.yml` — never `0.0.0.0`.
- **No `:?` required-var syntax on optional compose profiles:** `docker-compose` v2
  interpolates `${VAR:?...}` across the entire `docker-compose.yml` before filtering by
  `--profile`, breaking worker commands (e.g., `jl up-gpu-remote`, `jl up`) when
  optional-profile secrets are unset. Always use `${VAR:-}` in `docker-compose.yml` and
  enforce non-empty required-secret checks inside the profile's `justfile` recipe
  (e.g., `control-plane-up`) after SOPS decryption.
- **Runtime-agnostic Justfile recipes:** Always use `{{CONTAINER_CMD}}` (guarded
  against `"none"` when optional, e.g. `certs`) instead of hardcoded `podman`. For
  recipes forwarding CLI flags (e.g. `register-key`, `rotate-auth-key`), declare
  `*ARGS:` and pass `{{ARGS}}` (not `"$@"`).
- **Atomic SOPS writes:** Never redirect `sops --encrypt > secrets/tailscale.enc.yaml`
  directly (truncates the secret before `sops` runs). Always write to a sibling
  temp file in the same directory, verify non-empty output, and `mv -f` on success.
- **Structured `.sops.yaml` edits (`yq-go` v4):** Use Mike Farah `yq` v4 (installed
  via `home/packages.nix`) with `strenv(VAR)` and atomic temp-file validation —
  note that `yq-go` unwraps scalars by default and **rejects jq's `-r` flag**.
  Verify changes with `./scripts/test-register-host-key.sh`.
- **Single-source `TS_MACHINE_ID`:** Always call `scripts/detect-machine-id.sh`
  (normalizes to lowercase alnum, max 10 chars, default `laptop`) instead of
  duplicating hostname `if/elif` blocks.

## 11. v2.5 Always-On Control Plane & SOPS Conventions

- **Role Enforcement (`bootstrap.sh --role control-plane|worker`):** Single-leader guard
  queries `tailscale status --json` for `tag:control-plane` (override only with
  `--force-takeover`). Worker mode safe-demotes local Hermes units, archives
  `~/.hermes/kanban.db`, and stops control-plane containers (destructive purge requires
  `--purge-control-plane`).
- **Ephemeral SOPS Loading (`jl control-plane-up`):** Decrypts
  `secrets/control-plane.enc.yaml` into memory via
  `source <(sops --decrypt --output-type dotenv ...)` (zero plaintext on disk) with
  fallback to `secrets/tailscale.enc.yaml` for `TS_OAUTH_*`.
- **Separate Read-Only Tailscale OAuth Client:** Tailscale locks OAuth scopes at creation
  time. Keep the `keys:write` rotator client in `secrets/tailscale.enc.yaml` untouched and
  put a dedicated read-only client (`devices:core:read` + `keys:read`) in
  `secrets/control-plane.enc.yaml` for `cp-tailscale-exporter`.
- **Pinned Dependencies:** Never use `redis:latest` (pin `redis:7-alpine` for AFFiNE);
  mount `affine/config/config.json` to both `/root/.affine/config/config.json` and
  `/app/config.json`; never add StackStorm or couple Hermes to Forgejo's DB.

## 12. v2.5 Control Plane & Observability Invariants

- **Loopback-Only Traefik (`80`/`443`):** Bind Traefik to `127.0.0.1:80:80` and
  `127.0.0.1:443:443` in `docker-compose.yml` — never `0.0.0.0` (prevents port `:443`
  collisions with host `tailscaled` / `tailscale serve` and avoids exposing self-signed
  `*.localhost` certs on LAN/Tailnet).
- **Avoid Sidecar DNS Collisions on `local-mesh`:** `cp-tailscale-litellm` (`hostname: litellm`)
  and `cp-tailscale-affine` (`hostname: affine`) share `local-mesh`. Always reference explicit
  container names (`cp-litellm`, `cp-forgejo`, `cp-affine`, `cp-grafana`, `cp-blackbox`,
  `cp-tailscale-exporter`) in `prometheus.yml` and `tailscale/serve-*.json`.
- **Host-Loopback Services Behind Tailscale Sidecars (Hermes `:9120`):**
  `host.containers.internal` (`169.254.1.2`) cannot reach host services bound strictly to
  `127.0.0.1`. For `TS_USERSPACE=true` sidecars proxying host loopback services, use
  `network_mode: host` + `TS_HOSTNAME=<name>` + `"Proxy": "http://127.0.0.1:<port>"`
  (binds zero host ports). Keep `~/.hermes/config.yaml` `webapp.public_url` aligned with
  `https://hermes.<tailnet>` to satisfy Hermes's Host-header check.
- **AFFiNE Migration & External URL:**
  - Re-running `cp-affine-migration` (`SERVER_FLAVOR=script`) while `cp-affine` is live hangs
    indefinitely and blocks `service_completed_successfully`. `control-plane-up` must skip
    `affine_migration` (`--no-deps` on long-running services) when `cp-affine` is already
    running; if stuck, stop it with `podman stop -t 5 cp-affine-migration` (Podman blocks `rm`
    due to `cp-affine`'s dependency).
  - Always set `AFFINE_SERVER_EXTERNAL_URL`, `AFFINE_SERVER_HTTPS="true"`, and
    `DEPLOYMENT_TYPE="selfhosted"` in `docker-compose.yml` — without `DEPLOYMENT_TYPE=selfhosted`,
    AFFiNE's Rust `server-native` runtime returns `customEndpointMode: "unavailable"` and
    `privateEndpointSupported: false` (hiding the "Use a custom API-compatible endpoint" checkbox
    in Workspace Settings → Integrations → AI BYOK even when `config.json` enables them).
- **Prometheus, Exporters & LiteLLM `/metrics`:**
  - `adinhodovic/tailscale-exporter` is on **Docker Hub** (`docker.io/...`, not `ghcr.io`),
    listens on **`:9250`**, and requires all 9 read-only Tailscale OAuth scopes (including
    `feature_settings:read`).
  - Set `litellm_settings.require_auth_for_metrics_endpoint: false` in `litellm/config.yaml`
    for internal `local-mesh` Prometheus scrapes (no API keys in `prometheus.yml`).
  - Inside rootless Podman (`containers.conf` uses `1.1.1.1`), Tailscale short hostnames do
    not resolve — scrape host `node_exporter` (`:9100`) and `tailscale-metrics` (`:5253`)
    via Tailscale IPv4 targets with `labels: { node: "<name>" }`.
- **Grafana Provisioning as Code:**
  - When assigning an explicit `uid:` to a previously provisioned datasource, include
    `deleteDatasources` before `datasources` in `provisioning/datasources/*.yml` or Grafana
    crash-loops with `Datasource provisioning error: data source not found`.
  - In Grafana `nodeGraph` panels, `color` requires a **CSS color string** (emit via PromQL
    `label_replace` e.g. `#22c55e` / `#ef4444` / `#f59e0b`), not numeric `0`/`1` or
    `calculateField` with literal constants.
- **Multi-Network Traefik & `agent-airgap` Labels:**
  - Always keep `--providers.docker.network=local-services_local-mesh` on `traefik` in
    `docker-compose.yml` — GPU containers (`llama-cpp`, `strata`, `ollama`) attach to both
    `local-mesh` and `agent-airgap`; without this flag, Traefik can pick the unreachable
    `agent-airgap` IP and hang `https://<id>-gpu.komodo-sole.ts.net` / `https://llama.localhost`.
  - When creating `agent-airgap` outside Compose (e.g., `jl agent-container ... local`),
    pass `--label com.docker.compose.network=agent-airgap --label com.docker.compose.project=local-services`
    so `docker-compose` accepts the pre-existing network.
- **LiteLLM 3-Tier Failover (`tier-local` → `tier-cloud-sub` → Cloud APIs):**
  - `cp-litellm` runs in rootless Podman (`1.1.1.1` DNS, no MagicDNS) — keep
    `extra_hosts: ["asus-gpu.komodo-sole.ts.net:100.71.1.26"]` in `docker-compose.yml` and
    use `https://asus-gpu.komodo-sole.ts.net/v1` (HTTPS, not HTTP, which 301-redirects).
  - Tier 2 (`tier-cloud-sub`) is served by `cli-sub-bridge.service` (`scripts/cli-sub-bridge.py`,
    installed via `jl init-sub-bridge` on `envy` at `100.126.45.31:8787`, default order
    `sub-agy,sub-codex,sub-claude`, 5-min negative cooldown cache).
  - OpenCode runs a persistent `opencode serve --service` background daemon: after adding or
    changing `LITELLM_API_KEY` in shell config, run `exec bash && opencode service restart`.
