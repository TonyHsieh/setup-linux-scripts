# nix/docker/agent-sandbox.nix
# Declarative OCI Image for Geoffrey Huntley 3-Layer Agent Sandbox

{ pkgs ? import <nixpkgs> { }
, llmPkgs ? { }
, extraPackages ? [ ]
}:

let
  agentGitOverlay = import ../overlays/agent-git.nix;
  hardenedPkgs = pkgs.extend agentGitOverlay;

  agentPackages =
    hardenedPkgs.lib.optionals (llmPkgs ? opencode) [ llmPkgs.opencode ]
    ++ hardenedPkgs.lib.optionals (llmPkgs ? claude-code) [ llmPkgs.claude-code ]
    ++ hardenedPkgs.lib.optionals (llmPkgs ? hermes-agent) [ llmPkgs.hermes-agent ];

  agentEntrypoint = hardenedPkgs.writeShellScriptBin "agent-entrypoint" ''
    mkdir -p "''${HOME:-/tmp/agent-home}"

    case "''${AGENT_KIND:-bash}" in
      ""|bash|sh|shell)
        exec ${hardenedPkgs.bashInteractive}/bin/bash "$@"
        ;;
      claude|claude-code)
        if command -v claude >/dev/null 2>&1; then
          exec claude "$@"
        else
          echo "⚠️  agent-sandbox: 'claude' binary not found in image; falling back to bash." >&2
          exec ${hardenedPkgs.bashInteractive}/bin/bash "$@"
        fi
        ;;
      opencode|oc)
        if command -v opencode >/dev/null 2>&1; then
          exec opencode "$@"
        else
          echo "⚠️  agent-sandbox: 'opencode' binary not found in image; falling back to bash." >&2
          exec ${hardenedPkgs.bashInteractive}/bin/bash "$@"
        fi
        ;;
      hermes|hermes-agent)
        if command -v hermes >/dev/null 2>&1; then
          exec hermes "$@"
        else
          echo "⚠️  agent-sandbox: 'hermes' binary not found in image; falling back to bash." >&2
          exec ${hardenedPkgs.bashInteractive}/bin/bash "$@"
        fi
        ;;
      *)
        if command -v "''${AGENT_KIND}" >/dev/null 2>&1; then
          exec "''${AGENT_KIND}" "$@"
        else
          echo "⚠️  agent-sandbox: unknown AGENT_KIND=''${AGENT_KIND} (available: claude, opencode, hermes, bash); falling back to bash." >&2
          exec ${hardenedPkgs.bashInteractive}/bin/bash "$@"
        fi
        ;;
    esac
  '';

  sandboxPath =
    "${hardenedPkgs.safeGit}/bin:"
    + hardenedPkgs.lib.makeBinPath (
      [
        hardenedPkgs.bashInteractive
        hardenedPkgs.coreutils
        hardenedPkgs.ripgrep
        hardenedPkgs.jq
        hardenedPkgs.fd
        hardenedPkgs.curl
        agentEntrypoint
      ]
      ++ agentPackages
    )
    + ":/bin";
in
hardenedPkgs.dockerTools.buildLayeredImage {
  name = "agent-sandbox";
  tag = "latest";

  contents =
    (with hardenedPkgs; [
      # Layer 1 Guardrails (Huntley Safe-Git)
      safeGit
      bashInteractive
      coreutils
      ripgrep
      fd
      jq
      curl
      cacert
      iana-etc
      tzdata
    ])
    ++ [ agentEntrypoint ]
    ++ agentPackages
    ++ extraPackages;

  config = {
    Cmd = [ "${agentEntrypoint}/bin/agent-entrypoint" ];
    WorkingDir = "/workspace";
    Env = [
      "PATH=${sandboxPath}"
      "SSL_CERT_FILE=${hardenedPkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
      "SSH_AUTH_SOCK="
      "SOPS_AGE_KEY_FILE=/dev/null"
      "AWS_SECRET_ACCESS_KEY="
      "HOME=/tmp/agent-home"
      "TERM=xterm-256color"
    ];
    Volumes = {
      "/workspace" = { };
      "/shared-kanban" = { };
    };
  };
}
