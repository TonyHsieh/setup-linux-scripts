{ pkgs, lib, isWSL ? false, ... }:

{
  imports = [
    ./packages.nix
    ./neovim.nix
    ./shell.nix
    ./starship.nix
    ./tmux.nix
    ./git.nix
    ./ai-agents.nix
  ] ++ lib.optional isWSL ./wsl.nix;

  # Enable Home Manager and Direnv
  programs.home-manager.enable = true;

  # Allow unfree packages (e.g. antigravity-cli)
  nixpkgs.config.allowUnfree = true;

  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
    enableBashIntegration = false; # Handled explicitly in shell.nix before ble-attach
  };

  # Common Environment Variables
  home.sessionVariables = {
    EDITOR = "nvim";
    VISUAL = "nvim";
    SOPS_AGE_KEY_FILE = "$HOME/.config/sops/age/keys.txt";
    GOPATH = "$HOME/go";
  };

  # Home Manager release state version
  home.stateVersion = "24.11";

  # Configure rootless Podman search registries and DNS fallbacks
  xdg.configFile."containers/registries.conf".text = ''
    unqualified-search-registries = ["docker.io"]
  '';

  xdg.configFile."containers/containers.conf".text = ''
    [containers]
    dns_servers = [
      "1.1.1.1",
      "8.8.8.8"
    ]
  '';

  # Deploy Tier 2 Local Container Mesh to ~/.local/share/local-services
  xdg.dataFile."local-services/docker-compose.yml".source = ../local-services/docker-compose.yml;
  xdg.dataFile."local-services/docker-compose.wsl.yml".source = ../local-services/docker-compose.wsl.yml;
  xdg.dataFile."local-services/justfile".source = ../local-services/justfile;
  xdg.dataFile."local-services/traefik/dynamic.yml".source = ../local-services/traefik/dynamic.yml;
  xdg.dataFile."local-services/tailscale/serve-pdf.json".source = ../local-services/tailscale/serve-pdf.json;
  xdg.dataFile."local-services/tailscale/serve-chat.json".source = ../local-services/tailscale/serve-chat.json;
  xdg.dataFile."local-services/tailscale/serve-traefik.json".source = ../local-services/tailscale/serve-traefik.json;
  xdg.dataFile."local-services/tailscale/serve-ollama.json".source = ../local-services/tailscale/serve-ollama.json;
  xdg.dataFile."local-services/tailscale/serve-books.json".source = ../local-services/tailscale/serve-books.json;
  xdg.dataFile."local-services/tailscale/serve-plex.json".source = ../local-services/tailscale/serve-plex.json;
  xdg.dataFile."local-services/tailscale/serve-desktop.json".source = ../local-services/tailscale/serve-desktop.json;
  xdg.dataFile."local-services/tailscale/serve-gpu.json".source = ../local-services/tailscale/serve-gpu.json;

  # v2.5 Always-On Control Plane & Observability configs
  xdg.dataFile."local-services/litellm/config.yaml".source = ../local-services/litellm/config.yaml;
  xdg.dataFile."local-services/affine/config/config.json".source = ../local-services/affine/config/config.json;
  xdg.dataFile."local-services/postgres/init-databases.sql".source = ../local-services/postgres/init-databases.sql;
  xdg.dataFile."local-services/monitoring/prometheus.yml".source = ../local-services/monitoring/prometheus.yml;
  xdg.dataFile."local-services/monitoring/rules/topology.yml".source = ../local-services/monitoring/rules/topology.yml;
  xdg.dataFile."local-services/monitoring/blackbox.yml".source = ../local-services/monitoring/blackbox.yml;
  xdg.dataFile."local-services/monitoring/grafana/provisioning/datasources/prometheus.yml".source = ../local-services/monitoring/grafana/provisioning/datasources/prometheus.yml;
  xdg.dataFile."local-services/monitoring/grafana/provisioning/dashboards/dashboards.yml".source = ../local-services/monitoring/grafana/provisioning/dashboards/dashboards.yml;
  xdg.dataFile."local-services/monitoring/grafana/provisioning/dashboards/json/control-plane-overview.json".source = ../local-services/monitoring/grafana/provisioning/dashboards/json/control-plane-overview.json;
  xdg.dataFile."local-services/monitoring/grafana/provisioning/dashboards/json/tailscale-overview.json".source = ../local-services/monitoring/grafana/provisioning/dashboards/json/tailscale-overview.json;
  xdg.dataFile."local-services/monitoring/grafana/provisioning/dashboards/json/node-hosts.json".source = ../local-services/monitoring/grafana/provisioning/dashboards/json/node-hosts.json;
  xdg.dataFile."local-services/monitoring/grafana/provisioning/dashboards/json/service-topology.json".source = ../local-services/monitoring/grafana/provisioning/dashboards/json/service-topology.json;
  xdg.dataFile."local-services/monitoring/grafana/provisioning/alerting/rules.yml".source = ../local-services/monitoring/grafana/provisioning/alerting/rules.yml;
  xdg.dataFile."local-services/monitoring/grafana/provisioning/alerting/contact-points.yml".source = ../local-services/monitoring/grafana/provisioning/alerting/contact-points.yml;
  xdg.dataFile."local-services/monitoring/grafana/provisioning/alerting/policies.yml".source = ../local-services/monitoring/grafana/provisioning/alerting/policies.yml;
  xdg.dataFile."local-services/tailscale/serve-litellm.json".source = ../local-services/tailscale/serve-litellm.json;
  xdg.dataFile."local-services/tailscale/serve-git.json".source = ../local-services/tailscale/serve-git.json;
  xdg.dataFile."local-services/tailscale/serve-affine.json".source = ../local-services/tailscale/serve-affine.json;
  xdg.dataFile."local-services/tailscale/serve-hermes.json".source = ../local-services/tailscale/serve-hermes.json;
  xdg.dataFile."local-services/tailscale/serve-grafana.json".source = ../local-services/tailscale/serve-grafana.json;
}

