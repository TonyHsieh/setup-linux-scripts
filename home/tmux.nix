{ pkgs, lib, config, ... }:

let
  tmuxCopyDispatch = pkgs.writeShellScriptBin "tmux-copy-dispatch"
    (builtins.readFile ../scripts/tmux-copy-dispatch.sh);
in
{
  home.packages = [ tmuxCopyDispatch ];

  programs.tmux = {
    enable = true;
    shell = "${pkgs.bashInteractive}/bin/bash";
    terminal = "screen-256color";
    escapeTime = 0;
    mouse = true;
    keyMode = "vi";
    historyLimit = 100000;
    baseIndex = 1;

    plugins = with pkgs.tmuxPlugins; [
      sensible
      {
        plugin = resurrect;
        extraConfig = ''
          set -g @resurrect-capture-pane-contents 'on'
          set -g @resurrect-strategy-nvim 'session'
        '';
      }
      {
        plugin = continuum;
        extraConfig = ''
          # Set status-right BEFORE continuum.tmux runs so continuum's auto-save hook
          # (#(.../continuum_save.sh)) is prepended cleanly and never clobbered by extraConfig
          # (and any stale Nix store path from a prior generation is cleared on reload).
          set -g status-right "#[fg=colour244]%Y-%m-%d %H:%M "
          set -g @continuum-restore 'on'
        '';
      }
    ];

    extraConfig = ''
      # Default window geometry for headless/detached sessions (e.g. continuum auto-restore)
      # Provides ample virtual canvas (350x90) so arbitrarily complex multi-pane tiled
      # layouts (3, 4, 6+ panes) with custom split ratios fit and restore without rejection.
      set -g default-size 350x90

      # Start pane index at 1
      setw -g pane-base-index 1

      # Window renaming
      set -g automatic-rename on
      set -g allow-rename on

      # Vi-style copy mode selection bindings
      unbind [
      bind [ copy-mode -e
      bind -T copy-mode-vi v send -X begin-selection
      bind -T copy-mode-vi V send -X select-line

      # Clipboard: dispatcher decides native vs OSC 52 per attaching client.
      # set-clipboard stays on for app-originated OSC 52 (e.g. Neovim/Herdr);
      # copy-mode yanks go through the dispatcher. Clear any copy-command so
      # tmux's default mouse bindings don't pipe through xclip behind our back.
      set -s set-clipboard on
      set -s copy-command ""
      set -as terminal-features ',xterm-256color:clipboard'

      bind -T copy-mode-vi y send -XF copy-pipe-and-cancel "${tmuxCopyDispatch}/bin/tmux-copy-dispatch '#{client_pid}' '#{client_tty}'"
      bind -T copy-mode-vi Enter send -XF copy-pipe-and-cancel "${tmuxCopyDispatch}/bin/tmux-copy-dispatch '#{client_pid}' '#{client_tty}'"
      bind -T copy-mode-vi MouseDragEnd1Pane send -XF copy-pipe-and-cancel "${tmuxCopyDispatch}/bin/tmux-copy-dispatch '#{client_pid}' '#{client_tty}'"

      # Vim-like pane navigation
      bind h select-pane -L
      bind j select-pane -D
      bind k select-pane -U
      bind l select-pane -R

      # Vim-like pane resizing
      bind -r H resize-pane -L 5
      bind -r J resize-pane -D 5
      bind -r K resize-pane -U 5
      bind -r L resize-pane -R 5

      # Status bar styling (status-right is set before continuum.tmux above so continuum_save.sh is preserved)
      set -g status-position bottom
      set -g status-bg colour235
      set -g status-fg colour136
      set -g status-left "#[fg=colour40] #S "

      # Reload tmux config shortcut (Home Manager XDG path)
      bind r source-file ~/.config/tmux/tmux.conf \; display-message "~/.config/tmux/tmux.conf reloaded"

      # ble.sh cursor style & escape passthrough compatibility (OSC 52 for Herdr/Neovim/agents)
      set -g cursor-style underline
      set -ga terminal-overrides ',*:Ss=\E[%p1%d q:Se=\E[2 q'
      set -g allow-passthrough on
    '';
  };

  # Remove any legacy ~/.tmux.conf (which tmux prefers over ~/.config/tmux/tmux.conf)
  # and live-reload any running tmux server so plugin Nix store paths never go stale.
  home.activation.reloadTmux = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ -L "$HOME/.tmux.conf" ]; then
      noteEcho "Removing legacy symlink ~/.tmux.conf (superseded by ~/.config/tmux/tmux.conf)"
      run rm -f "$HOME/.tmux.conf"
    elif [ -f "$HOME/.tmux.conf" ]; then
      noteEcho "Backing up shadowing legacy ~/.tmux.conf -> ~/.tmux.conf.bak"
      run mv -f "$HOME/.tmux.conf" "$HOME/.tmux.conf.bak"
    fi

    TMUX_CONF="${config.xdg.configHome}/tmux/tmux.conf"
    if [ -f "$TMUX_CONF" ] && ${pkgs.tmux}/bin/tmux list-sessions >/dev/null 2>&1; then
      noteEcho "Reloading running tmux server with $TMUX_CONF"
      run ${pkgs.tmux}/bin/tmux source-file "$TMUX_CONF" || true
    fi
  '';
}
