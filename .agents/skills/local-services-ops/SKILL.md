---
name: local-services-ops
description: >-
  Operational runbook and conventions for the local-services Podman/Traefik mesh
  (local-services/justfile, docker-compose.yml, Traefik *.localhost routes,
  Open WebUI, llama.cpp / Qwen4, Strata CUDA MoE, jl bench-llm, and local vs.
  cloud OpenAI routing). Use when adding or modifying `jl up-*` recipes, debugging
  `*.localhost` connection errors, fixing missing models in Open WebUI, isolating
  projects from global OPENAI_BASE_URL redirects, benchmarking or securing
  containerized llama.cpp / Strata MoE inference, or running aligned Nix/HM upgrades.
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
- **Container & Driver Settings:** Keep `ulimits.memlock: -1`, `shm_size: 2gb`, and
  `stop_grace_period: 2m` (prevents exit 137 during model unload). Use `:latest-cuda13`
  when host NVIDIA driver ≥ 580 (`nvidia-smi`), `:latest-cuda12` otherwise.

## 5. Benchmarking Local MoE Engines (`jl bench-llm`)

- Use `jl bench-llm` (`scripts/bench-llm.py`, Python stdlib only) to compare
  `local-llama-cpp` vs. `local-strata` on `http://127.0.0.1:8080/v1` (auto-fetches
  Strata's bearer key when `local-strata` is active).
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

## 8. Aligned Nixpkgs + Home Manager Upgrades

- **AI agents only:** `jl update-agents` bumps `llm-agents` alone (preserves
  `cache.numtide.com`).
- **Aligned Nixpkgs + Home Manager bump:** Run `nix flake update nixpkgs home-manager`
  followed by `jl switch` to avoid `Home Manager version X and Nixpkgs version Y`
  mismatch warnings.
