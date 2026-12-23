# nix/overlays/agent-git.nix
# Geoffrey Huntley "Patch the Planet" (ghuntley/nix-demo) Agent Git Guardrails

final: prev: {
  # 1. CRITICAL GUARDRAIL: Keep build-time gitMinimal strictly unpatched!
  # If gitMinimal is modified, stdenv and low-level build tools trigger a rebuild of the entire world.
  gitMinimal = prev.gitMinimal;

  # 3. Instant Zero-Recompile Safe Git Wrapper
  # Intercepts force push, branch deletion, and +refspec overrides instantly without compilation delay.
  safeGit = final.writeShellScriptBin "git" ''
    for arg in "$@"; do
      if [[ "$arg" =~ ^(-f|--force|--force-with-lease|--delete|-D)$ ]] || [[ "$arg" =~ \+refs/ ]]; then
        echo "🛑 NIX AGENT GUARDRAIL (Huntley Pattern): Destructive Git operation '$arg' blocked by policy." >&2
        exit 1
      fi
    done
    exec ${prev.git}/bin/git "$@"
  '';
}
