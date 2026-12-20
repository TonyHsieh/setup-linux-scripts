{ pkgs, ... }:

{
  programs.git = {
    enable = true;

    # Note: Personal user.name / user.email are intentionally omitted here.
    # Home Manager manages ~/.config/git/config as a read-only /nix/store symlink
    # (so 'git config --global' fails with Permission denied). Git reads both files,
    # so store per-host identity in writable ~/.gitconfig via bootstrap.sh or:
    #   git config --file ~/.gitconfig user.name "Your Name"
    #   git config --file ~/.gitconfig user.email "your-github-email@example.com"
    settings = {
      alias = {
        s = "status";
        l = "log --oneline --decorate --graph";
        d = "diff";
        co = "checkout";
        br = "branch";
        ci = "commit";
      };

      init.defaultBranch = "main";
      pull.rebase = false;
      # Automatically set up remote tracking on first push so 'git push' works without -u / --set-upstream
      push.autoSetupRemote = true;
      core.editor = "nvim";
    };
  };
}
