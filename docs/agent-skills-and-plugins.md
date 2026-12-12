# 🧩 Agent Skills & Lifecycle Plugins Guide

**Managed Agents**: OpenCode (`oc`), Google Antigravity (`agy`), Claude Code (`claude`), Hermes Agent (`ha`)  
**Distribution Model**: Declarative Nix Flake Inputs (Pattern 1) + Native Agent Lifecycle Plugins (Pattern 2)  
**Source of Truth**: [`flake.nix`](../flake.nix) & [`home/ai-agents.nix`](../home/ai-agents.nix)

---

## 🏛️ 1. Two-Tier Skills Architecture (Pattern 1 vs. Pattern 2)

External AI agent extensions generally fall into two categories: **portable markdown skills (`SKILL.md`)** and **agent-native plugins with executable lifecycle hooks**. This repository separates them cleanly so skills stay reproducible across WSL2, CachyOS, and macOS without breaking writable agent state (Prime Directive #3):

| Pattern | Best For | Mechanism | Synced Across Machines? |
| :--- | :--- | :--- | :--- |
| **Pattern 1: Declarative Skill Fan-Out** | Pure `SKILL.md` workflows (e.g., `cursor/plugins/pstack`, `ponytail` for Hermes) | Non-flake GitHub inputs (`flake = false`) in `flake.nix` + individual subdir symlinks in `home/ai-agents.nix` | ✅ Automatic via `./bootstrap.sh` |
| **Pattern 2: Native Lifecycle Plugins** | Plugins with automatic turn/event hooks & custom slash commands (e.g., `ponytail` in `agy`, `claude`, `opencode`) | Agent-native plugin installer or config (`opencode.json`) | OpenCode via `dotfiles/opencode/opencode.json`; `agy` / `claude` per host |

> [!IMPORTANT]
> **Avoid Double-Injection:** Do not enable both a native Pattern 2 plugin and a Pattern 1 `SKILL.md` symlink for the same tool in the same agent. In this repo, **Ponytail** is wired natively for `agy`, `claude`, and `opencode` (Pattern 2), and symlinked as a skill **only for Hermes** (Pattern 1).

---

## ❄️ 2. Pattern 1: Declarative Portable Skills (`pstack` + Hermes `ponytail`)

### How It Works
1. **[`flake.nix`](../flake.nix)** pins external skill repositories as `flake = false` inputs (`cursor-plugins` and `ponytail`) in `flake.lock`.
2. **[`home/ai-agents.nix`](../home/ai-agents.nix)** defines a curated `pstackSkills` list and fans out **individual skill subdirectories** (never the parent `~/.claude/` or `~/.hermes/` state directories) into every agent's skill path:
   * **OpenCode**: `~/.config/opencode/skills/<skill>`
   * **Antigravity (`agy`)**: `~/.gemini/config/skills/<skill>`
   * **Claude Code**: `~/.claude/skills/<skill>`
   * **Hermes Agent**: `~/.hermes/skills/<skill>` (plus `~/.hermes/skills/ponytail`)

### Active Curated `pstack` Skills ([`cursor/plugins/pstack`](https://github.com/cursor/plugins/tree/main/pstack))

| Skill | Purpose | When to Use |
| :--- | :--- | :--- |
| **`correct`** | Turns recurring agent mistakes into structural fixes (architecture, types, and tests first; docs last) | After catching a repeated bug or agent anti-pattern |
| **`blast-radius`** | Traces and proves side effects beyond the immediate diff by running real code/tests | Before shipping refactors or shared-module changes |
| **`tdd`** | Enforces a red-green-refactor test-driven development loop | Implementing new features or bug-fix regression tests |
| **`how`** | Grounded subsystem walkthroughs (*"how does X work?"*, *"where should this live?"*) | Onboarding into unfamiliar code or planning placement |
| **`unslop`** | Strips AI filler, buzzwords, and vague phrasing from docs, comments, and explanations | Cleaning up specs, READMEs, and technical write-ups |
| **`benchmark-checklist`** | Vets performance measurements and repeatability before claiming speedups | Profiling frame times, FPS regressions, or build latency |

### Managing & Updating Declarative Skills
* **Add or remove a `pstack` skill**: Edit the `pstackSkills` list in [`home/ai-agents.nix`](../home/ai-agents.nix) and run `./bootstrap.sh`.
* **Update pinned skill repos without touching base `nixpkgs`**:
  ```bash
  cd ~/setup-linux-scripts   # or ~/_Projects/setup-linux-scripts
  nix flake update ponytail cursor-plugins
  ./bootstrap.sh
  ```

---

## 🔌 3. Pattern 2: Native Lifecycle Plugins ([`DietrichGebert/ponytail`](https://github.com/DietrichGebert/ponytail))

**Ponytail** ("lazy senior dev mode") enforces a strict simplicity hierarchy (YAGNI → Reuse → Standard Library → Native Platform → Minimum Viable) and provides review/audit commands (`/ponytail`, `/ponytail-review`, `/ponytail-audit`, `/ponytail-debt`, `/ponytail-gain`).

### Setup Per Agent

| Agent | Setup Method | Where It Lives |
| :--- | :--- | :--- |
| **OpenCode (`oc`)** | Pre-configured via `"plugin": ["@dietrichgebert/ponytail"]` | [`dotfiles/opencode/opencode.json`](../dotfiles/opencode/opencode.json) & `~/.config/opencode/opencode.json` |
| **Antigravity (`agy`)** | Run once per machine: `agy plugin install https://github.com/DietrichGebert/ponytail` | `~/.gemini/config/plugins/ponytail/` |
| **Claude Code (`claude`)** | Inside a `claude` session:<br>`/plugin marketplace add DietrichGebert/ponytail`<br>`/plugin install ponytail@ponytail` | `~/.claude/plugins/` |
| **Hermes Agent (`ha`)** | Automatic via Pattern 1 (`home/ai-agents.nix`) | `~/.hermes/skills/ponytail` |

### Common Ponytail Commands
* **`/ponytail`** — Toggle or set intensity level (`lite`, `full`, `ultra`).
* **`/ponytail-review`** — Review a diff/PR for logic bugs, safety, missing tests, and unnecessary bloat.
* **`/ponytail-audit`** — One-shot whole-repo audit identifying bugs, security risks, and code to delete or simplify.
* **`/ponytail-debt`** — List deferred `shortcut:` comments as a debt ledger.

---

## 🛡️ 4. Best Practices & Guardrails

1. **Curate, Don't Dump**: Avoid importing dozens of skills from an external repo at once. Every active skill adds metadata to agent system prompts and can dilute or conflict with project [`AGENTS.md`](../AGENTS.md) rules.
2. **Preserve Writable State (Directive #3)**: Only symlink individual skill folders (`~/.claude/skills/<name>`, `~/.hermes/skills/<name>`), never the top-level `~/.claude/` or `~/.hermes/` directories.
3. **One Delivery Channel Per Tool Per Agent**: Use Pattern 1 for pure skills and Pattern 2 for lifecycle-hook plugins — never both for the same tool in the same agent.
4. **Cross-Machine Parity**: After updating `flake.nix` / `home/ai-agents.nix`, commit and push `flake.lock` so WSL2, CachyOS, and macOS pull the exact same skill revisions on `./bootstrap.sh`.
