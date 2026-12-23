# nix/overlays/agent-git.nix
# Single source of truth lives in templates/agent-sandbox/overlay.nix so the
# flake template stays self-contained with zero duplicated safeGit logic.
import ../../templates/agent-sandbox/overlay.nix
