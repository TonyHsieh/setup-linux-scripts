{ pkgs, lib, ... }:

{
  home.packages = with pkgs; [
    # Core CLI & Navigation
    git
    curl
    wget
    ripgrep
    jq
    yq-go
    btop
    fzf
    bat
    eza
    fd

    # Cloud, Kubernetes & Secret Tooling
    kubectl
    kubernetes-helm
    fluxcd
    k9s
    kind
    sops
    age

    # Task Runners & Local Infrastructure
    just
    mkcert
    devenv
    postgresql
    prometheus-node-exporter

    # Bash Line Editor
    blesh
  ] ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
    # Linux Clipboard Utilities (X11/XWayland + Wayland)
    xclip
    wl-clipboard
  ];
}
