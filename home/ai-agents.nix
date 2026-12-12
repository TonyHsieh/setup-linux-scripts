{ pkgs, inputs ? {}, ... }:

let
  system = pkgs.stdenv.hostPlatform.system;
  llmPkgs = if inputs ? llm-agents && inputs.llm-agents ? packages && inputs.llm-agents.packages ? ${system}
    then inputs.llm-agents.packages.${system}
    else {};

  # Temporary hotfix (tracked in AGENTS.md): hermes-agent-0.23.0 in numtide/llm-agents.nix
  # injects its Python deps via site.addsitedir() inside .hermes-wrapped, NOT via PYTHONPATH.
  # When Kanban spawns workers via bare `sys.executable -m hermes_cli.kanban_worker_client`,
  # those child Python processes lose all site-packages (websockets, ruamel.yaml, etc.).
  # Extracting the exact site-packages list from .hermes-wrapped into PYTHONPATH fixes every
  # missing module in one shot while preserving 100% of cache.numtide.com binary substitution.
  hermesAgentPatched =
    if llmPkgs ? hermes-agent then
      pkgs.symlinkJoin {
        name = "hermes-agent-kanban-pythonpath";
        paths = [ llmPkgs.hermes-agent ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          HERMES_PYTHONPATH="$(grep -oE '/nix/store/[a-zA-Z0-9._+-]+/lib/python[0-9.]+/site-packages' "${llmPkgs.hermes-agent}/bin/.hermes-wrapped" | paste -sd: -)"
          for bin in "$out"/bin/*; do
            if [ -f "$bin" ] && [ -x "$bin" ]; then
              rm "$bin"
              makeWrapper "${llmPkgs.hermes-agent}/bin/$(basename "$bin")" "$bin" \
                --suffix PYTHONPATH : "$HERMES_PYTHONPATH"
            fi
          done
        '';
      }
    else null;
  # Curated pstack skills from github:cursor/plugins (Pattern 1: Declarative Skill Fan-Out)
  # Add/remove skill directory names here to sync across OpenCode, Antigravity, Claude Code, and Hermes.
  pstackSkills = [
    "correct"
    "blast-radius"
    "tdd"
    "how"
    "unslop"
    "benchmark-checklist"
  ];

  mkPstackLinks = prefix:
    if inputs ? cursor-plugins then
      pkgs.lib.listToAttrs (map (name: {
        name = "${prefix}/${name}";
        value = { source = "${inputs.cursor-plugins}/pstack/skills/${name}"; };
      }) pstackSkills)
    else {};

  # Ponytail skill for Hermes only (agy, claude, opencode use native Pattern 2 plugins with lifecycle hooks)
  hermesPonytailSkill =
    if inputs ? ponytail then {
      ".hermes/skills/ponytail".source = "${inputs.ponytail}/skills/ponytail";
    } else {};
in
{
  home.packages = [
    # Declarative GitHub Copilot CLI from nixpkgs
    pkgs.github-copilot-cli
  ] ++ pkgs.lib.optionals (llmPkgs != {}) ([
    llmPkgs.opencode
    llmPkgs.claude-code
    llmPkgs.herdr
    llmPkgs.antigravity-cli
  ] ++ pkgs.lib.optional (hermesAgentPatched != null) hermesAgentPatched);

  # Declarative OpenCode skills, commands & curated pstack skills
  xdg.configFile = {
    "opencode/skills/agy/SKILL.md".source = ../dotfiles/opencode/skills/agy/SKILL.md;
    "opencode/commands/agy.md".source = ../dotfiles/opencode/commands/agy.md;
  } // mkPstackLinks "opencode/skills";

  # Declarative skill fan-out for Antigravity, Claude Code & Hermes
  # Only individual skill subdirs are linked; agent state directories remain writable on host (Directive #3).
  home.file =
    (mkPstackLinks ".gemini/config/skills")
    // (mkPstackLinks ".claude/skills")
    // (mkPstackLinks ".hermes/skills")
    // hermesPonytailSkill;
}
