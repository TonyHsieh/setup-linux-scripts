{ pkgs, ... }:

{
  programs.bash = {
    enable = true;
    enableCompletion = true;

    historySize = 10000;
    historyFileSize = 10000;
    historyControl = [ "ignoredups" "erasedups" ];
    historyIgnore = [ "ls" "ll" "la" "pwd" "exit" "clear" ];
    shellOptions = [ "extglob" "nocaseglob" "autocd" "globstar" "histappend" ];

    # Global, permanent aliases tracked in Git across all machines.
    # Applied via: ./bootstrap.sh
    # NOTE: For machine-specific, temporary, or private aliases (not in Git),
    # add them to ~/.bashrc.local instead (sourced in Section 6 below).
    shellAliases = {
      ll = "ls -lah";
      la = "ls -A";
      l = "ls -CF";

      # Git shorthands (push.autoSetupRemote = true in home/git.nix allows gp on new branches without -u)
      gs = "git status";
      gl = "git log --oneline --decorate --graph";
      gd = "git diff";
      gc = "git commit";
      gp = "git push";

      k = "kubectl";
      vi = "nvim";
      vim = "nvim";
      up = "cd ..";

      # AI Agent Shorthands
      oc = "opencode";
      ha = "hermes";
      hc = "herdr";

      # Declarative Nix & Home Manager Shorthands
      hm = "home-manager";
      hms = "home-manager switch -b backup";
      hmb = "home-manager build";

      # Quick Tmux launcher
      t = "tmux";
    };

    initExtra = ''
      ##### 0. Smart Local Services Task Runner (jl) #####
      jl() {
        if [ -f "./local-services/justfile" ]; then
          command just -f "./local-services/justfile" "$@"
        elif [ -f "$HOME/_Projects/setup-linux-scripts/local-services/justfile" ]; then
          command just -f "$HOME/_Projects/setup-linux-scripts/local-services/justfile" "$@"
        elif [ -f "$HOME/setup-linux-scripts/local-services/justfile" ]; then
          command just -f "$HOME/setup-linux-scripts/local-services/justfile" "$@"
        elif [ -f "$HOME/.local/share/local-services/justfile" ]; then
          command just -f "$HOME/.local/share/local-services/justfile" "$@"
        else
          echo "⚠️ local-services/justfile not found in working tree or ~/.local/share/local-services." >&2
          return 1
        fi
      }

      ##### 1. ble.sh (Bash Line Editor) Integration #####
      # Only initialize in the top-level interactive shell.
      # Skip in nested subshells (devenv or nix-shell)
      # to prevent PTY proxy recursion loops, terminal lockups, and prompt conflicts.
      if [[ $- == *i* && -z "''${DEVENV_ROOT:-}" && -z "''${IN_NIX_SHELL:-}" ]]; then
        if [[ -r "${pkgs.blesh}/share/blesh/ble.sh" ]]; then
          source "${pkgs.blesh}/share/blesh/ble.sh" --noattach
        elif [[ -r "$HOME/.local/share/blesh/ble.sh" ]]; then
          source "$HOME/.local/share/blesh/ble.sh" --noattach
        elif [[ -r /usr/share/blesh/ble.sh ]]; then
          source /usr/share/blesh/ble.sh --noattach
        fi

        if type ble-face >/dev/null 2>&1; then
          ble-face auto_complete='fg=242,bg=,underline'
        fi

        # Performance optimizations to prevent lag:
        if type bleopt >/dev/null 2>&1; then
          bleopt complete_auto_delay=200
          bleopt highlight_timeout_sync=0
          bleopt char_width_mode=emacs
          # Exclude slow WSL Windows mount paths if running under WSL
          if grep -qsi Microsoft /proc/version 2>/dev/null; then
            ble/path#remove-glob PATH '/mnt/*'
          fi
        fi
      fi

      # Flatline (underline) cursor in terminal
      printf '\e[4 q'

      # Terminal bell off
      set +o notify
      [[ $- == *i* ]] && bind 'set bell-style none'

      # Sync history between simultaneous terminal sessions
      PROMPT_COMMAND='history -a; history -n'

      ##### 2. User Paths & Core Environment #####
      export PATH="/nix/var/nix/profiles/default/bin:$HOME/.nix-profile/bin:$HOME/.local/bin:$HOME/bin:$HOME/.opencode/bin:$PATH"

      # SSH Agent (avoids duplicate processes)
      if [[ -z "$SSH_AUTH_SOCK" ]]; then
        eval "$(ssh-agent -s)" >/dev/null 2>&1 || true
      fi

      ##### 3. Helper Functions #####
      mkcd() {
        mkdir -p "$1" && cd "$1" || return
      }

      # Smart Tmux wrapper: attaches to active primary session (0) if invoked
      # interactively without arguments, preventing redundant ghost single-pane sessions.
      tmux() {
        if [ $# -eq 0 ] && [ -t 0 ] && [ -z "''${TMUX:-}" ]; then
          command tmux attach -t 0 2>/dev/null || command tmux attach 2>/dev/null || command tmux new-session -s 0
        else
          command tmux "$@"
        fi
      }

      # Seamless Ollama CLI passthrough (host binary or containerized local-ollama)
      ollama() {
        if command -v /usr/local/bin/ollama >/dev/null 2>&1; then
          /usr/local/bin/ollama "$@"
        elif command -v /usr/bin/ollama >/dev/null 2>&1; then
          /usr/bin/ollama "$@"
        elif command -v podman >/dev/null 2>&1; then
          if [ -t 0 ] && [ -t 1 ]; then
            podman exec -it local-ollama ollama "$@"
          else
            podman exec -i local-ollama ollama "$@"
          fi
        elif command -v docker >/dev/null 2>&1; then
          if [ -t 0 ] && [ -t 1 ]; then
            docker exec -it local-ollama ollama "$@"
          else
            docker exec -i local-ollama ollama "$@"
          fi
        else
          echo "⚠️ Ollama is not installed on the host and neither podman nor docker was found." >&2
          return 1
        fi
      }

      ##### 4. Deduplicate PATH entries (strip empty entries & trailing colon so '.' is never in PATH) #####
      PATH="$(printf "%s" "$PATH" | awk -v RS=: -v ORS=: 'NF && !seen[$0]++')"
      export PATH="''${PATH%:}"

      ##### 5. Local overrides (~/.bashrc.local) #####
      # Place machine-specific aliases, private API keys, custom tokens, and employer settings here.
      # This file is ignored by Git, preserved across Home Manager updates, and takes effect immediately.
      [[ -f ~/.bashrc.local ]] && source ~/.bashrc.local

      # Load LiteLLM Control Plane router key in-memory from SOPS (zero plaintext secrets on disk)
      if [ -z "''${LITELLM_API_KEY:-}" ] && command -v sops >/dev/null 2>&1; then
        for _cp_sec in "$HOME/_Projects/setup-linux-scripts/secrets/control-plane.enc.yaml" "$HOME/setup-linux-scripts/secrets/control-plane.enc.yaml"; do
          if [ -f "$_cp_sec" ]; then
            _sops_key="''${SOPS_AGE_KEY_FILE:-}"
            if [ -z "$_sops_key" ]; then
              if [ -f "$HOME/.config/sops/age/keys.txt" ]; then
                _sops_key="$HOME/.config/sops/age/keys.txt"
              elif [ -f "$HOME/.ssh/id_ed25519" ]; then
                _sops_key="$HOME/.ssh/id_ed25519"
              fi
            fi
            if [ -n "$_sops_key" ]; then
              _litellm_key="$(SOPS_AGE_KEY_FILE="$_sops_key" sops --decrypt --extract '["LITELLM_MASTER_KEY"]' "$_cp_sec" 2>/dev/null || true)"
              [ -n "$_litellm_key" ] && export LITELLM_API_KEY="$_litellm_key"
            fi
            unset _sops_key _litellm_key
            break
          fi
        done
        unset _cp_sec
      fi

      ##### 6. Direnv & Starship Shell Integration #####
      # Initialized BEFORE ble-attach so ble.sh captures the styled Starship prompt immediately on startup
      if command -v direnv >/dev/null 2>&1; then
        eval "$(direnv hook bash)"
      fi

      if [[ $TERM != "dumb" ]] && command -v starship >/dev/null 2>&1; then
        eval "$(starship init bash --print-full-init)"
        # Pre-render prompt once so $PS1 is populated before ble-attach captures it
        type starship_precmd >/dev/null 2>&1 && starship_precmd
      fi

      ##### 7. Attach ble.sh at the very end of interactive session #####
      if [[ $- == *i* && -z "''${DEVENV_ROOT:-}" && -z "''${IN_NIX_SHELL:-}" ]] && type ble-attach >/dev/null 2>&1; then
        ble-attach
      fi
    '';
  };
}
