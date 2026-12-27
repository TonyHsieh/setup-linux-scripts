---
name: home-manager-ops
description: >-
  Operational runbook and invariants for Home Manager activation hooks, dotfile
  shadowing, and declarative module conventions in this repo (starting with
  home/tmux.nix, ~/.config/tmux/tmux.conf, tmux-resurrect, tmux-continuum,
  tmux-copy-dispatch / send -XF, home.activation.reloadTmux, and home/packages.nix
  platform guards). Use when editing home/*.nix modules, adding home.activation
  scripts, debugging tmux plugin exit-code 127 ("returned 12") errors, diagnosing
  broken resurrect/continuum saves or tmux clipboard dispatch, or resolving legacy
  dotfile vs. XDG config shadowing.
---

# Home Manager Operations & Module Invariants

## 1. Home Manager Activation Script Conventions (`home/*.nix`)

- Order post-link hooks after `writeBoundary` via `lib.hm.dag.entryAfter [ "writeBoundary" ]`.
- Activation scripts run with `set -euo pipefail` — always guard optional daemon/reload checks so activation succeeds when the target service isn't running.
- Invoke Nix-managed binaries by full store path (e.g., `${pkgs.tmux}/bin/tmux`) instead of relying on `PATH`.
- Wrap side-effecting commands in Home Manager's `run` helper (respects `DRY_RUN`) and use `noteEcho` for status messages.

## 2. Tmux: Always Inspect Live Server State Before Suggesting Reloads

Never assume `Ctrl-b r` reloads Home Manager's `~/.config/tmux/tmux.conf` — an older
running tmux server or a shadowing `~/.tmux.conf` may have `r` bound to `~/.tmux.conf`.

When debugging tmux plugin errors (especially truncated `returned 12` = exit code `127`,
meaning a garbage-collected `/nix/store/...` plugin path), inspect the live server first:

```bash
tmux list-keys -T prefix | grep -E " C-s | C-r | r "
tmux show-options -g | grep -E "resurrect|continuum|status-right|default-shell"
ls -la ~/.tmux.conf ~/.config/tmux/tmux.conf
```

To force-reload a stale running server directly without losing sessions:

```bash
tmux source-file ~/.config/tmux/tmux.conf
```

## 3. Tmux: Config Precedence & Live Reload Invariants (`home/tmux.nix`)

With `home.stateVersion >= "24.05"` (this repo uses `"24.11"`), Home Manager writes
`~/.config/tmux/tmux.conf`. Because tmux checks `~/.tmux.conf` *before*
`~/.config/tmux/tmux.conf`, any leftover `~/.tmux.conf` silently shadows Home Manager
on fresh server startup.

Preserve `home.activation.reloadTmux` in `home/tmux.nix`:
- Removes any legacy `~/.tmux.conf` symlink or backs up a regular file to
  `~/.tmux.conf.bak` (which `bootstrap.sh --cleanup` detects and cleans).
- Checks `${pkgs.tmux}/bin/tmux list-sessions >/dev/null 2>&1` and runs
  `run ${pkgs.tmux}/bin/tmux source-file "${config.xdg.configHome}/tmux/tmux.conf" || true`
  so running tmux servers immediately pick up updated `/nix/store/...` plugin paths on
  every `hms` / `home-manager switch`.

## 4. Tmux: `tmux-continuum` + `status-right` Ordering Invariant (`home/tmux.nix`)

Home Manager emits `programs.tmux.plugins` (each plugin's `extraConfig` immediately
before its `run-shell`) **before** top-level `programs.tmux.extraConfig`.

- **Never** set `set -g status-right ...` in top-level `programs.tmux.extraConfig`:
  it runs *after* `continuum.tmux` and silently clobbers `#(/nix/store/.../continuum_save.sh)`,
  disabling automatic saves.
- **Always** set `set -g status-right ...` inside the `continuum` plugin's
  `extraConfig` block. On every reload this resets `status-right` (clearing any stale
  Nix store `continuum_save.sh` path from an older generation) right before
  `continuum.tmux` prepends the current `continuum_save.sh` hook.

## 5. Verification Checklist After Editing `home/tmux.nix`

After running `home-manager switch` (or `hms`):
1. Confirm `~/.tmux.conf` does not exist and `~/.config/tmux/tmux.conf` symlinks into `/nix/store`.
2. Confirm `tmux list-keys -T prefix` shows `C-s` and `C-r` pointing to existing `/nix/store/...` paths and `r` pointing to `~/.config/tmux/tmux.conf`.
3. Confirm `tmux show-options -g status-right` begins with `#(/nix/store/.../continuum_save.sh)`.
4. Optionally run `<save.sh-path> quiet` and verify `~/.tmux/resurrect/last` updates cleanly.

## 6. Tmux Per-Client Clipboard & Cross-Platform Package Guards

- **Always use `send -XF` when passing tmux formats to `copy-pipe-and-cancel`:**
  `send -X copy-pipe-and-cancel "... '#{client_pid}' '#{client_tty}'"` passes literal
  `#{...}` strings unless `-F` (`send -XF`) is set.
- **Per-client clipboard dispatch (`scripts/tmux-copy-dispatch.sh`):**
  Never rely on config-time `if-shell` checks for `SSH_CONNECTION`, `WAYLAND_DISPLAY`, or
  `DISPLAY` (they freeze at server startup). Read those variables (plus `XDG_RUNTIME_DIR`
  for `wl-copy`) from the attaching client's `/proc/<client_pid>/environ` on every yank.
- **Linux-only packages in `home/packages.nix`:**
  Guard Linux-only tools (`xclip`, `wl-clipboard`) with
  `lib.optionals pkgs.stdenv.hostPlatform.isLinux` (not deprecated `pkgs.stdenv.isLinux`)
  so macOS profiles remain unbroken without Nix evaluation warnings.
