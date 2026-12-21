---
name: local-services-ops
description: >-
  Operational runbook and conventions for the local-services Podman/Traefik mesh
  and Tailscale onboarding (local-services/justfile, docker-compose.yml, Traefik
  *.localhost routes, Open WebUI, llama.cpp / Qwen4, host tailscaled vs. sidecar
  containers, and MagicDNS). Use when adding or modifying `jl up-*` recipes,
  debugging `*.localhost` or `*.ts.net` connection errors, fixing missing models
  in Open WebUI, or troubleshooting containerized llama.cpp downloads and speed.
---

# Local Services Operations & Conventions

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

## 4. Host Tailscale (`jl init-tailscale`) vs. Sidecars (`jl up-remote`)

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
