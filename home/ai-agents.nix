{ pkgs, inputs ? {}, ... }:

let
  system = pkgs.stdenv.hostPlatform.system;
  llmPkgs = if inputs ? llm-agents && inputs.llm-agents ? packages && inputs.llm-agents.packages ? ${system}
    then inputs.llm-agents.packages.${system}
    else {};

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
  ] ++ pkgs.lib.optionals (llmPkgs != {}) [
    llmPkgs.opencode
    llmPkgs.claude-code
    llmPkgs.codex
    llmPkgs.herdr
    llmPkgs.antigravity-cli
    llmPkgs.hermes-agent
  ];

  # Declarative OpenCode skills, commands, plugins & curated pstack skills
  xdg.configFile = {
    "opencode/skills/agy/SKILL.md".source = ../dotfiles/opencode/skills/agy/SKILL.md;
    "opencode/commands/agy.md".source = ../dotfiles/opencode/commands/agy.md;
    "opencode/plugins/litellm-backend-toast.js".source = ../dotfiles/opencode/plugins/litellm-backend-toast.js;
  } // mkPstackLinks "opencode/skills";

  # Declarative skill fan-out for Antigravity, Claude Code & Hermes
  # Only individual skill subdirs are linked; agent state directories remain writable on host (Directive #3).
  home.file =
    (mkPstackLinks ".gemini/config/skills")
    // (mkPstackLinks ".claude/skills")
    // (mkPstackLinks ".hermes/skills")
    // hermesPonytailSkill;
}
