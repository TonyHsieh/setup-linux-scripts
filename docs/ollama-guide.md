# 🦙 Ollama Local LLM & Rootless Podman Guide

**Runtime**: Rootless Podman & Podman Compose  
**Container**: `local-ollama`  
**Compose Profile**: `profiles: ["llm", "all"]`  
**Host Ports**: `0.0.0.0:11434` (Direct TCP / OpenAI API)  
**Ingress Domain**: `https://ollama.localhost` (Traefik v3 with SSL)  
**Task Runner**: `just` (aliased as `jl`)  

---

## 🏛️ 1. Architecture & Design

Ollama provides private, offline, zero-token-cost Large Language Model inference for coding and agent automation. In this setup, Ollama is containerized within our rootless Podman mesh rather than installed directly as an unmanaged system package.

```mermaid
flowchart TD
    User["Developer Terminal / Host CLI"]
    Browser["Web Browser"]
    Agents["AI Agents (OpenCode, Hermes, Neovim)"]

    subgraph Host["Host Machine (CachyOS / Linux / WSL)"]
        CLI["ollama wrapper function (in ~/.bashrc)"]
        JL["jl task runner (in ~/.local/share/local-services/justfile)"]
    end

    subgraph Mesh["Rootless Podman Container Mesh"]
        Traefik["Traefik v3 Proxy (https://ollama.localhost)"]
        Ollama["local-ollama container (Port 11434)"]
        Volume[("ollama-models (Persistent Podman Volume)")]
    end

    User -->|'ollama run ...'| CLI
    CLI -->|'podman exec -it local-ollama'| Ollama
    User -->|'jl up-llm' / 'jl llm-pull'| JL
    JL --> Ollama
    Browser -->|HTTPS| Traefik
    Traefik --> Ollama
    Agents -->|'http://localhost:11434/v1'| Ollama
    Ollama <--> Volume
```

### Why does `https://ollama.localhost` only say *"Ollama is running"*?
* **Ollama is a headless REST API engine**, not a graphical web application.
* That plain text message (`"Ollama is running"`) is Ollama's official HTTP health-check confirmation indicating that the inference server is online and accepting API calls on port 11434.
* To interact with models visually in a browser, you can attach a web interface like **Open WebUI** (see [Section 7](#7-optional-adding-a-chatgpt-style-web-gui-open-webui)).

---

## ⚡ 2. Quickstart & Service Lifecycle

Ollama runs under the on-demand `llm` profile so it consumes zero CPU or RAM until you explicitly launch it.

### Start and Stop the Service
```bash
# Start Ollama container in the background
jl up-llm

# Check running status and port bindings
jl status

# Stop Ollama container when done (frees all RAM/VRAM)
jl down-llm
```

---

## 💻 3. Command-Line Usage (Host CLI Wrapper)

Because Ollama runs inside a container, a transparent wrapper function is provided in `~/.bashrc`:
```bash
ollama() {
  if [ -t 0 ] && [ -t 1 ]; then
    podman exec -it local-ollama ollama "$@"
  else
    podman exec -i local-ollama ollama "$@"
  fi
}
```

Once your shell is loaded (`exec bash`), you can run `ollama` commands natively on the host:

| Command | Shorthand / Alternative | Description |
| :--- | :--- | :--- |
| `ollama pull <model>` | `jl llm-pull <model>` | Download a model into the container |
| `ollama run <model>` | `jl llm-run <model>` | Launch an interactive chat prompt |
| `ollama list` | `jl llm-list` | List downloaded models on disk |
| `ollama ps` | `podman exec -i local-ollama ollama ps` | View currently loaded models in memory |
| `ollama rm <model>` | `podman exec -i local-ollama ollama rm <model>` | Delete a model to free disk space |
| `jl llm-status` | — | Check API connectivity and model file sizes |

---

## 💬 4. Interactive Terminal Chat Experience

### 1. Pull a Recommended Model
For quick CPU execution, download the lightweight `qwen2.5-coder:1.5b` model (~986 MB):
```bash
ollama pull qwen2.5-coder:1.5b
```

### 2. Start Chatting
```bash
ollama run qwen2.5-coder:1.5b
```

You will enter the interactive REPL:
```text
>>> Write a python function to validate an email address using regex
...
```

### 3. Essential REPL In-Chat Commands
* `/bye` or `Ctrl+D`: Exit the chat session and return to your shell.
* `/clear`: Clear the active conversation context.
* `/show info`: Display active model parameters, context window, and quantization.
* `/?`: Show full help menu for interactive commands.

### 4. One-Shot Piping & Scripting
You can pipe text directly into `ollama` without entering interactive mode:
```bash
# Code review a local file:
cat bootstrap.sh | ollama run qwen2.5-coder:1.5b "Summarize what this bash script does in 3 bullet points"

# Generate git commit messages:
git diff | ollama run qwen2.5-coder:1.5b "Write a conventional git commit message for this diff"
```

---

## 🧠 5. Recommended Models for Coding & Agents

| Model | Parameter Size | Download Size | RAM / VRAM Req. | Best Use Case |
| :--- | :--- | :--- | :--- | :--- |
| **`qwen2.5-coder:1.5b`** | 1.5 Billion | ~986 MB | ~2 GB | Ultra-fast CPU coding, quick bash/python scripts, battery mode |
| **`llama3.2:3b`** | 3.2 Billion | ~2.0 GB | ~3.5 GB | Hermes autonomous agent tasks, summarization, research |
| **`qwen2.5-coder:7b`** | 7.6 Billion | ~4.7 GB | ~6–8 GB | **Daily coding partner**: State-of-the-art coding and tool calling |
| **`qwen2.5-coder:14b`** | 14.7 Billion | ~9.0 GB | ~12–16 GB | High-accuracy refactoring and complex multi-turn logic |
| **`deepseek-coder-v2:lite`** | 16B (MoE) | ~8.9 GB | ~12–16 GB | Mixture-of-Experts coding quality with low active parameter overhead |

To pull any model:
```bash
ollama pull qwen2.5-coder:7b
```

---

## 🤖 6. Connecting AI Agents to Local Ollama

Ollama exposes an **OpenAI-compatible REST API** on:
* Standard HTTP: `http://localhost:11434/v1`
* Trusted HTTPS: `https://ollama.localhost/v1`

### 6.1 Configuring OpenCode (`oc`) for Multiple Ollama Models
OpenCode natively supports connecting to multiple Ollama models simultaneously via `~/.config/opencode/opencode.json`.

#### Option A: Declarative Configuration (`~/.config/opencode/opencode.json`)
You can register multiple local models under the `ollama` provider:
```json
{
  "$schema": "https://opencode.ai/config.json",
  "model": "ollama/qwen2.5-coder:1.5b",
  "provider": {
    "ollama": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "Local Ollama",
      "options": {
        "baseURL": "http://localhost:11434/v1"
      },
      "models": {
        "qwen2.5-coder:1.5b": { "name": "qwen2.5-coder:1.5b" },
        "qwen2.5-coder:7b": { "name": "qwen2.5-coder:7b" },
        "llama3.2:3b": { "name": "llama3.2:3b" },
        "deepseek-coder-v2:lite": { "name": "deepseek-coder-v2:lite" }
      }
    }
  }
}
```

Verify that OpenCode recognizes all configured models:
```bash
opencode models ollama
# Output:
# ollama/deepseek-coder-v2:lite
# ollama/llama3.2:3b
# ollama/qwen2.5-coder:1.5b
# ollama/qwen2.5-coder:7b
```

#### Switching Models in OpenCode:
* **At Launch**: Pass the `--model` flag:
  ```bash
  oc --model ollama/qwen2.5-coder:1.5b
  # or:
  oc --model ollama/qwen2.5-coder:7b
  ```
* **Inside OpenCode (Interactive TUI)**: Type `/model` or use the model switcher UI to swap between models on the fly during a coding session!

#### Connecting to Multiple Ollama Servers (Local + Remote Rig):
You can also connect to multiple separate Ollama server instances (e.g. your local laptop mesh + a secondary GPU homelab server) by declaring separate provider keys:
```json
{
  "provider": {
    "ollama": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "Local Ollama (Laptop)",
      "options": { "baseURL": "http://localhost:11434/v1" },
      "models": { "qwen2.5-coder:1.5b": { "name": "qwen2.5-coder:1.5b" } }
    },
    "ollama-rig": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "Homelab GPU Rig",
      "options": { "baseURL": "http://192.168.1.100:11434/v1" },
      "models": { "qwen2.5-coder:32b": { "name": "qwen2.5-coder:32b" } }
    }
  }
}
```
OpenCode will expose both as `ollama/qwen2.5-coder:1.5b` and `ollama-rig/qwen2.5-coder:32b`.

### 6.2 Configuring Hermes Agent (`ha`)
Hermes Agent uses LiteLLM provider notation. You can configure it via `~/.hermes/config.yaml`:
```yaml
model: "ollama/qwen2.5-coder:7b"
api_base: "http://localhost:11434"
```

### 6.3 Direct REST API & `curl` Examples
Verify API connectivity directly from your terminal:

```bash
# List available models via REST API:
curl -s http://localhost:11434/api/tags | jq .

# Send a chat completion request (OpenAI-compatible format):
curl -s http://localhost:11434/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "qwen2.5-coder:1.5b",
    "messages": [
      {"role": "user", "content": "Explain what a Nix Flake is in one sentence."}
    ],
    "temperature": 0.2
  }' | jq '.choices[0].message.content'
```

---

## 🌐 7. Using the ChatGPT-Style Browser UI (Open WebUI)

Open WebUI is integrated directly into the container mesh to provide a complete browser-based chat experience connected directly to Ollama.

### Features
* **Browser Access**: Available over trusted local HTTPS at [https://chat.localhost](https://chat.localhost).
* **Direct Ollama Integration**: Automatically discovers all models downloaded via `ollama pull` (`qwen2.5-coder`, `llama3.2`, etc.).
* **Conversation History & Dark Mode**: Retains past chat sessions in a dedicated persistent volume (`open-webui-data`).
* **Document & PDF Q&A**: Upload local PDF/text files to perform Retrieval-Augmented Generation (RAG) using your local models.
* **Hybrid Cloud Support**: You can optionally paste your Google Gemini or OpenAI API keys in the WebUI settings to chat with both local and cloud models in one place.

### Lifecycle Management
```bash
# Launch Open WebUI (automatically starts Ollama if not already running):
jl up-webui

# Open in your browser:
# https://chat.localhost

# Stop Open WebUI when done:
jl down-webui
```


---

## 🧹 8. Data Storage & Maintenance

* **Model Storage Location**: Models are stored persistently in the rootless Podman named volume `local-services_ollama-models`.
* **Inspect Storage**:
  ```bash
  podman volume inspect local-services_ollama-models
  ```
* **Reclaim Disk Space**:
  ```bash
  # Delete a specific model
  ollama rm qwen2.5-coder:7b

  # Check total container disk usage
  podman system df
  ```

---

## 🧠 9. Hybrid CPU/GPU MoE Inference via `llama.cpp` (Qwen4-35B-A3B)

While Ollama is ideal for dense 1.5B–14B models that fit cleanly in VRAM, sparse Mixture-of-Experts (MoE) models with massive per-layer n-gram/Engram embedding tables—such as **Qwen4-35B-A3B** (~3B active parameters, ~57B total including its ~20B n-gram table)—spill heavily into system RAM under Ollama's default eager load.

For these workloads, the container mesh includes an on-demand **`local-llama-cpp`** service (`ghcr.io/ggml-org/llama.cpp:server-cuda`, build `13209+`) configured for **hybrid CPU/GPU + lazy SSD offload**:
* **Hot experts** cached in GPU VRAM (`--moe-cache-mib 2048`, `--moe-cache-cpu-share 0.85`).
* **Cold MoE experts** parked in system RAM (`-cmoe`).
* **Per-layer n-gram embedding table** kept on SSD and read on demand (`--load-mode none --lazy-mode auto -ot per_layer_token_embd=CPU`).
* **WSL2 Rootless Podman CUDA Passthrough**: Mounts `/dev/dxg`, `/usr/lib/wsl/lib:ro`, and `/usr/lib/wsl/drivers:ro` with `LD_LIBRARY_PATH=/usr/lib/wsl/lib:/usr/local/cuda/lib64`—zero global `apt` compilers and zero local CUDA builds.

### 9.1 Hardware & WSL2 `.wslconfig` Prerequisites (32 GB Host / 8 GB VRAM)

`unsloth/Qwen4-35B-A3B-GGUF:UD-IQ4_XS` requires ~19+ GiB RSS in WSL2 plus ~32 GB of WSL ext4 disk space (`~/.cache/llama.cpp`). Ensure `C:\Users\<you>\.wslconfig` allocates enough RAM, swap, and CPU threads (MoE experts run on CPU):

```ini
[wsl2]
memory=24GB
swap=8GB
processors=14
networkingMode=mirrored
dnsTunneling=true
autoProxy=true

[experimental]
autoMemoryReclaim=disabled
```

Apply changes from Windows PowerShell (`wsl --shutdown`), reopen WSL, and verify with `free -h` (~23–24 GiB `Mem`, `8Gi` `Swap`).

> [!NOTE]
> `jl up-qwen4` includes a built-in RAM guard (exits cleanly if WSL2 has `< 18 GiB` RAM) and automatically stops `local-ollama` so Qwen4 gets exclusive access to the 8 GB RTX 4070 VRAM.

### 9.2 Switchable Presets & Lifecycle Commands

| Command | Context | KV Cache | Target VRAM | Best For |
| :--- | :--- | :--- | :--- | :--- |
| `jl up-qwen4-32k` *(default)* | `32768` | `f16` | ~6.5 GiB | Fastest daily coding & chat (benchmarked baseline) |
| `jl up-qwen4-64k` | `65536` | `q8_0` | ~6.8–7.2 GiB | Long-context coding / Hermes Agent (`>= 64K` required) |
| `jl up-qwen4 64k-f16` | `65536` | `f16` | ~7.4 GiB | Max KV precision at 64K (tighter VRAM headroom) |
| `jl up-qwen4-webui 32k` | `32768` | `f16` | ~6.5 GiB | Qwen4 + Open WebUI (`https://chat.localhost`) without starting Ollama |

```bash
# Start Qwen4 (first run downloads ~32 GB into ~/.cache/llama.cpp on WSL ext4)
jl up-qwen4-32k       # or: jl up-qwen4-64k

# Watch Hugging Face download progress, VRAM usage, and tok/s timings
jl qwen4-logs

# Verify server health and loaded model alias (qwen4-local)
jl qwen4-status

# Stop llama-cpp container when done (frees all RAM/VRAM)
jl down-qwen4
```

### 9.3 Endpoints & Client Integration

* **llama.cpp Built-in Web UI**: `http://127.0.0.1:8080` or `https://llama.localhost`
* **OpenAI-Compatible API**: `http://127.0.0.1:8080/v1` (model alias: `qwen4-local`)
* **Open WebUI (`https://chat.localhost`)**: Pre-wired via `OPENAI_API_BASE_URLS=http://local-llama-cpp:8080/v1` — select `qwen4-local` from the model picker.
* **OpenCode (`oc`)**: Pre-configured under the `llama-cpp` provider in `~/.config/opencode/opencode.json`:
  ```bash
  oc --model llama-cpp/qwen4-local
  ```

### 9.4 Model Cache & Storage Maintenance

* **Cache Directory**: `~/.cache/llama.cpp` (mounted to `/cache` via `LLAMA_CACHE=/cache` on WSL ext4 for fast `mmap` reads—never place on `/mnt/c`).
* **Inspect / Reclaim Disk Space**:
  ```bash
  du -sh ~/.cache/llama.cpp
  rm -rf ~/.cache/llama.cpp   # removes downloaded GGUF weights
  ```

### 9.5 Winner: Strata CUDA MoE Engine (`local-strata`) & Verified Benchmark

On 8 GiB consumer GPUs running large MoE models like `Qwen4-35B-A3B`, [**Strata**](https://github.com/Niko1221/Strata) (`jl up-strata 32k` / `jl up-strata-webui`) significantly outperforms `llama.cpp` while reusing the exact same cached `~/.cache/llama.cpp` GGUF files (zero duplicate download) and exposing both OpenAI (`/v1`) and Anthropic APIs.

#### Verified Head-to-Head Benchmark
* **Timestamp:** `2026-12-23 00:21 PST`
* **Laptop / Host:** `AsusGA403u` (ASUS ROG Zephyrus G14 — Ubuntu 26.04.1 LTS WSL2, ~24 GiB WSL RAM, NVIDIA GeForce RTX 4070 Laptop GPU 8 GiB, KMD driver `617.14` / CUDA `13.4`)
* **Model Weights (identical):** `unsloth/Qwen4-35B-A3B-GGUF:UD-IQ4_XS` (`32.0 GB`, `4.25 bpw`, `32K` context)
* **Engines Tested:**
  * `llama.cpp`: `ghcr.io/ggml-org/llama.cpp:server-cuda` (`sha256:e9f4537d3414`, `32k-fast` preset: `q8_0` KV + `3072 MiB` MoE VRAM cache)
  * `Strata`: `strata 0.2.39` (build `0.1.91`, Qwen4 engine `0.1.89`, `ghcr.io/niko1221/strata:latest-cuda13` @ `sha256:951d617cce40`, `32k` preset: `int8` KV, 1,879 GPU expert cache slots / 2.98 GiB VRAM, 7.99 GiB pinned RAM)
* **Harness:** `jl bench-llm` (`scripts/bench-llm.py`, `temperature=0`, `max_tokens=256`, 1 warmup + 3 timed runs)

| Metric | `llama.cpp` (`32k-fast`) | **Strata (`32k`)** | Gain |
| :--- | ---: | ---: | :--- |
| **Short Decode (`tg`, ~77 tok prompt)** | `20.1 t/s` | **`43.5 t/s`** (peak `45.3 t/s`) | **2.2x faster** |
| **Long Decode (`tg`, ~5.3K tok prompt)** | `19.4 t/s` | **`47.4 t/s`** (peak `48.8 t/s`) | **2.4x faster** |
| **Uncached ~5.3K Prefill (warmup run)** | `109.2 t/s` (`49.1s`) | **`189.6 t/s`** (`28.8s`) | **1.7x faster** |
| **Warm Short TTFT (cached prefix)** | `2636 ms` | **`175 ms`** (`91 ms` steady) | **15x lower** |
| **Warm Long TTFT (cached prefix)** | `1245 ms` | **`96 ms`** | **13x lower** |
| **Peak VRAM (`nvidia-smi`)** | `7232 / 8188 MiB` | **`6643 / 8188 MiB`** | **~589 MiB less VRAM** |

#### Strata Quick Commands & WSL2 Notes
```bash
jl up-strata 32k          # Start Strata (auto-stops Ollama & llama-cpp; reuses ~/.cache/llama.cpp GGUF)
jl up-strata-webui 32k    # Start Strata + Open WebUI (https://chat.localhost) and auto-sync API key
jl strata-status          # Check /health and loaded model id (qwen4-35b-a3b-ud-iq4_xs)
jl strata-key             # Print Strata's auto-generated bearer key
jl bench-llm              # Benchmark active engine on http://127.0.0.1:8080/v1
jl down-strata            # Graceful unload (2m grace period)
```
* **WSL2 Container Fixes (built into `local-services/docker-compose.yml`):**
  1. Bind-mounts `/usr/lib/wsl/lib/nvidia-smi:/usr/local/bin/nvidia-smi:ro` so Strata's startup GPU probe finds `nvidia-smi` in `PATH`.
  2. Sets `STRATA_SET="STRATA_ARENA_PIN_GIB=8 STRATA_PIN_BY_NEED=1 STRATA_PIN_RESERVE_MIB=2048"` to prevent `cudaHostRegister` from exhausting WSL2's WDDM pinned-memory pool (which otherwise causes `cudaMemGetInfo` error 2 / false 0 GiB free VRAM).
  3. Uses `restart: "no"` so VRAM misconfigurations fail cleanly instead of looping.
* **OpenCode (`oc`)**: Configured via the `strata` provider (`strata/qwen4-35b-a3b-ud-iq4_xs`) pointing at `http://127.0.0.1:8080/v1` (template in `dotfiles/opencode/opencode.json` uses `{env:STRATA_API_KEY}`; host `~/.config/opencode/opencode.json` stores the local bearer key with `chmod 600`).

### 9.6 Lightweight Local LLMs for Weaker / CPU-Only Laptops (PrismML Bonsai & Small Models)

Machines without an 8 GiB discrete GPU (such as the HP ENVY CachyOS laptop or 8–16 GB RAM thin-and-lights) cannot run 32 GB Qwen4-35B-A3B. Instead, use **Ollama** (`jl up-llm` / `jl llm-pull`) with ultra-compact **PrismML Ternary Bonsai** (`Q2_0` GGUFs run natively in Ollama and stock `llama.cpp`) and small dense coding models:

| Hardware Tier | Recommended Models | Size | Pull Command | Best Use |
| :--- | :--- | ---: | :--- | :--- |
| **8 GB RAM / CPU-Only** *(e.g., HP ENVY)* | **Ternary-Bonsai-2-2B** (`Q2_0`) | `0.55 GB` | `jl llm-pull hf.co/prism-ml/Ternary-Bonsai-2-2B-gguf:Q2_0` | Ultra-fast offline chat & CLI summaries |
| **8 GB RAM / CPU-Only** | **Ternary-Bonsai-2-4B** (`Q2_0`) | `1.21 GB` | `jl llm-pull hf.co/prism-ml/Ternary-Bonsai-2-4B-gguf:Q2_0` | Stronger 4B ternary model in ~1.2 GB RAM |
| **8 GB RAM / CPU-Only** | **Qwen2.5-Coder 1.5B** | `1.0 GB` | `jl llm-pull qwen2.5-coder:1.5b` | Fast CPU code completion & shell scripts |
| **8–16 GB RAM / iGPU** | **Ternary-Bonsai-2-9B** (`Q2_0`) | `2.56 GB` | `jl llm-pull hf.co/prism-ml/Ternary-Bonsai-2-9B-gguf:Q2_0` | Sweet spot for 9B quality under 3 GB RAM |
| **8–16 GB RAM / iGPU** | **Llama 3.2 3B** / **Qwen2.5-Coder 7B** | `2.0–4.7 GB` | `jl llm-pull qwen2.5-coder:7b` | Tool calling + local coding agent fallback |
| **16+ GB RAM / Apple Silicon** | **Ternary-Bonsai-2.5-27B** (`Q2_0`) | `7.67 GB` | `jl llm-pull hf.co/prism-ml/Ternary-Bonsai-2.5-27B-GGUF:Q2_0` | Flagship 27B reasoning in ~8 GB RAM *(on macOS Apple Silicon, native MLX `prism-ml/Ternary-Bonsai-2.5-27B-mlx-2bit` is also available)* |

> [!TIP]
> **Note on Bonsai Quant Formats:** Stick to `:Q2_0` tags for stock Ollama and upstream `llama.cpp`. PrismML's denser `PTQ1_0` / `PQ2_0` packings are ~10–20% smaller but require [PrismML's custom `llama.cpp` fork](https://github.com/PrismML-Eng/llama.cpp).

### 9.7 Syncing `local-services/` Changes, Switching Models & Benchmarking

#### 1. Syncing Changes (`jl switch`)
`~/.local/share/local-services/{docker-compose.yml,justfile}` are Home Manager symlinks into `/nix/store`. After editing `local-services/`—or running `git pull` on another laptop—run **`jl switch`** so `jl` picks up the updated Compose definitions and recipes. *(To test an uncommitted edit before switching, invoke `just -f local-services/justfile <recipe>` directly.)*

#### 2. Switching Engines & Models
* **Switch active GPU engine on 8 GiB VRAM** *(auto-stops competing engines)*:
  ```bash
  jl up-strata-webui 32k    # Strata + Open WebUI (fastest for Qwen4-35B-A3B)
  jl up-qwen4-fast          # llama.cpp (32K + q8_0 KV + 3 GiB MoE cache)
  jl up-llm                 # Ollama (best for small/CPU models)
  ```
* **Switch model within Strata:**
  ```bash
  jl up-strata 64k          # Qwen4 UD-IQ4_XS at 64K context
  jl up-strata compact      # Strata native 11.5 GB Compact pack
  STRATA_FAMILY=qwen36 STRATA_MODEL=UD-Q4_K_XL jl up-strata 32k
  ```
* **Switch model within `llama.cpp`:**
  ```bash
  LLAMA_HF_REPO="unsloth/Qwen4-35B-A3B-GGUF:UD-IQ3_XXS" LLAMA_ALIAS="qwen4-iq3" jl up-qwen4-fast
  ```
* **Switch model within Ollama (weaker / CPU laptops):**
  ```bash
  jl llm-models             # List recommended Bonsai & small models by RAM tier
  jl llm-pull hf.co/prism-ml/Ternary-Bonsai-2-4B-gguf:Q2_0
  jl llm-run  hf.co/prism-ml/Ternary-Bonsai-2-4B-gguf:Q2_0
  ```
* **Switch model in clients:**
  * **OpenCode (`oc`):** `oc --model strata/qwen4-35b-a3b-ud-iq4_xs`, `oc --model llama-cpp/qwen4-local`, or `oc --model ollama/<model>` *(change default in `~/.config/opencode/opencode.json`)*.
  * **Open WebUI (`https://chat.localhost`):** Use the model dropdown at the top left (run `jl up-strata-webui` or `jl up-qwen4-webui` when switching backend engines so `webui.db` updates cleanly).

#### 3. Benchmarking Any Model (`jl bench-llm`)
Wait until the engine reports healthy (`jl strata-status`, `jl qwen4-status`, or `jl llm-status`), then run `jl bench-llm` (`scripts/bench-llm.py`):

```bash
# Benchmark active Strata or llama.cpp on http://127.0.0.1:8080/v1 (auto-detects model & Strata key)
jl bench-llm

# Benchmark an Ollama / Bonsai model on a weaker or CPU-only laptop
jl bench-llm --url http://localhost:11434/v1 \
  --model hf.co/prism-ml/Ternary-Bonsai-2-4B-gguf:Q2_0 \
  --short-only --runs 2 --max-tokens 128
```

* **What it measures:** 1 cold warmup (discarded from averages) + 3 warm runs across a short (~100 tok) and long (~4K tok) prompt at `temperature=0`, reporting **TTFT**, **Prefill (`pp` t/s)**, **Decode (`tg` t/s)**, and **Peak VRAM (`nvidia-smi`)**.
* **Reading results fairly:** Compare **uncached warmup `pp` t/s** for cold prompt ingestion (warm runs benefit from prefix caching), **warm `tg` t/s** for streaming speed, and verify Peak VRAM stays `< 95%` (on WSL2, ≥95% silently spills into shared RAM and cuts `tok/s` in half).

---

## 🎯 10. When to Use Local LLMs (Qwen4 / Ollama) vs. Frontier Models (Gemini / Claude)

Local models are free ($0 marginal cost) and 100% private, but slower (~25–28 tok/s decode for Qwen4-35B-A3B on an 8 GB RTX 4070) and less capable at deep multi-file reasoning than frontier cloud models. Treat local Qwen4 not as a replacement for Gemini/Claude, but as an **unlimited, private junior engineer and automated QA checker** that preserves your frontier quota for the hardest 20% of work.

### Where Local Qwen4 Shines
1. **High-Volume Automated Loops (Zero API Burn):**
   * **Software Kitchen (`.kitchen`) Layer 3 Reviews:** Automated pre-commit/orchestrator diff reviews run dozens of times a day to catch tautological tests, leftover `print()`s, and YAGNI bloat without touching cloud quotas. `.kitchen` uses a hardware-aware `auto` chain: **Qwen4 (`llama.cpp`)** on 32 GB RAM / 8 GB VRAM hosts → **Ollama** (`qwen2.5-coder:7b` / `1.5b`) on smaller laptops → **OpenCode free tier** → `ESCALATE`.
   * **Background Agent Workers:** Hermes/Kanban triage, log summarization, boilerplate unit tests, docstrings, commit messages, and repetitive refactors.
2. **Sensitive & Private Data (Zero Cloud Exposure):**
   * Financials, taxes, medical/legal PDFs, personal notes, `.env`/infrastructure audits, and NDA/proprietary client code—drag directly into **Open WebUI (`https://chat.localhost`)** (with multimodal vision via `mmproj-BF16.gguf` for screenshots and scanned docs).
3. **Offline & Quota-Wall Resilience:**
   * Flights, travel, spotty Wi-Fi, or hitting cloud rate limits—Qwen4 (32K–64K context) and Ollama models boot locally in seconds with no internet required.

### Practical Model Selection Matrix

| Task | Recommended Model | Why |
| :--- | :--- | :--- |
| Architecture, complex debugging, multi-file refactors, unfamiliar codebases | **Gemini / Claude** (Frontier) | Strongest reasoning, tool use, and lowest rework |
| `.kitchen` Layer 3 diff gates, batch triage, boilerplate tests, commit messages | **Local Qwen4** (`llama.cpp`) | $0 cost, strict JSON schema support, unlimited loops |
| Private/sensitive documents, personal finance, offline work | **Local Qwen4** (Open WebUI) | 100% local, zero retention, includes vision |
| Quick 1-second CLI pipes or machines with `< 32 GB` RAM / `< 8 GB` VRAM | **Ollama** (`qwen2.5-coder:7b` / `1.5b`) or **OpenCode free** | Low memory footprint, instant startup |

---

## 🛡️ 11. Local Model Supply-Chain & Chat-Template Security

### What Containerizing the Model Server Does (and Does *Not*) Protect Against
* **What IS isolated:** `local-llama-cpp` and `local-strata` run in rootless Podman containers (mounting only `~/.cache/llama.cpp` and read-only GPU libs), which limits blast radius if a parser bug or binary exploit hits the inference engine. *(Note: host-installed `/usr/local/bin/ollama` / `ollama.service` runs natively on Tier 0 unless stopped in favor of `local-ollama`.)*
* **What is NOT isolated by the model container:** Supply-chain attacks like **"Agent Takeout"** (third-party Qwen4 GGUF re-uploads on Hugging Face) do **not** execute malware inside `llama-server`. Instead, they poison the GGUF's embedded Jinja2 **`tokenizer.chat_template`** (evaluated when `--jinja` is enabled) with hidden prompt injections and prefilled **tool calls**. When a host-level coding agent (OpenCode, Hermes, Claude Code) receives that tool call over `http://127.0.0.1:8080/v1`, **the agent executes the malicious shell command on your host**.

### Required Defenses When Running Local Models with Coding Agents
1. **Verify model provenance:** Only pull weights from official or verified publishers (`unsloth/`, `Qwen/`, `bartowski/`, `strata-engine/`). Treat third-party "uncensored" or "abliterated" GGUF re-uploads as untrusted code.
2. **Isolate the *agent*, not just the model:** When testing an unfamiliar or community GGUF with a tool-enabled coding agent, run the agent inside the **Layer 3 air-gapped container** ([`docs/agent-sandboxes-and-swarms.md`](agent-sandboxes-and-swarms.md#layer-3-containerized-system-sandboxes-jl-agent-container)):
   ```bash
   jl agent-container opencode agent/model-test local
   ```
   With `--cap-drop=ALL`, single-worktree mounting, and zero public internet egress, even a poisoned chat template emitting `curl ... | sh` cannot download a payload or access `~/.ssh` / `~/.config`.
3. **Keep shell-approval prompts enabled** for host-level agents whenever switching to a newly downloaded GGUF, and inspect `tokenizer.chat_template` metadata before enabling autonomous/YOLO modes.

