# templates/agent-sandbox/overlay.nix
# Self-contained Geoffrey Huntley "Patch the Planet" (ghuntley/nix-demo) Safe Git Guardrail

final: prev: {
  # 1. CRITICAL GUARDRAIL: Keep build-time gitMinimal strictly unpatched
  gitMinimal = prev.gitMinimal;

  # 2. Instant Zero-Recompile Safe Git Wrapper
  # Parses global Git options and subcommand before enforcing destructive-operation guardrails
  safeGit = final.writeShellScriptBin "git" ''
    block() {
      echo "🛑 NIX AGENT GUARDRAIL (Huntley Pattern): Destructive Git operation '$1' blocked by policy." >&2
      exit 1
    }

    # Step 1: Parse global options before the subcommand
    args=("$@")
    i=0
    n=''${#args[@]}
    subcmd=""

    while [[ $i -lt $n ]]; do
      a="''${args[i]}"
      case "$a" in
        -C|-c|--git-dir|--work-tree|--namespace|--super-prefix|--config-env|--exec-path)
          i=$((i + 2))
          ;;
        --)
          i=$((i + 1))
          break
          ;;
        -*)
          i=$((i + 1))
          ;;
        *)
          subcmd="$a"
          i=$((i + 1))
          break
          ;;
      esac
    done

    # Step 2: Apply subcommand-specific policy rules to remaining arguments
    case "$subcmd" in
      push)
        end_opts=0
        skip_next=0
        while [[ $i -lt $n ]]; do
          a="''${args[i]}"
          i=$((i + 1))
          if [[ $skip_next -eq 1 ]]; then
            skip_next=0
            continue
          fi
          if [[ $end_opts -eq 0 ]]; then
            if [[ "$a" == "--" ]]; then
              end_opts=1
              continue
            fi
            case "$a" in
              -o|--push-option|--repo|--receive-pack|--exec)
                skip_next=1
                continue
                ;;
              --force|--force=*|--force-with-lease|--force-with-lease=*|--force-if-includes|--delete|--prune|--mirror)
                block "push $a"
                ;;
            esac
            if [[ "$a" =~ ^-[^-]*[fd] ]]; then
              block "push $a"
            fi
            if [[ "$a" == -* ]]; then
              continue
            fi
          fi
          if [[ "$a" == +* ]]; then
            block "push refspec '$a'"
          fi
          if [[ "$a" == :* ]]; then
            block "push remote delete '$a'"
          fi
        done
        ;;
      branch)
        end_opts=0
        skip_next=0
        while [[ $i -lt $n ]]; do
          a="''${args[i]}"
          i=$((i + 1))
          if [[ $skip_next -eq 1 ]]; then
            skip_next=0
            continue
          fi
          if [[ $end_opts -eq 0 ]]; then
            if [[ "$a" == "--" ]]; then
              end_opts=1
              continue
            fi
            case "$a" in
              -u|--set-upstream-to|--color|--format|--sort|--points-at|--contains|--no-contains|--merged|--no-merged|--abbrev)
                skip_next=1
                continue
                ;;
              --delete|--force)
                block "branch $a"
                ;;
            esac
            if [[ "$a" =~ ^-[^-]*[Df] ]]; then
              block "branch $a"
            fi
          fi
        done
        ;;
      tag)
        end_opts=0
        skip_next=0
        while [[ $i -lt $n ]]; do
          a="''${args[i]}"
          i=$((i + 1))
          if [[ $skip_next -eq 1 ]]; then
            skip_next=0
            continue
          fi
          if [[ $end_opts -eq 0 ]]; then
            if [[ "$a" == "--" ]]; then
              end_opts=1
              continue
            fi
            case "$a" in
              -m|-F|-u|--local-user|--cleanup|--format|--sort|--points-at|--contains|--no-contains|--merged|--no-merged|--color)
                skip_next=1
                continue
                ;;
              --delete|--force)
                block "tag $a"
                ;;
            esac
            if [[ "$a" =~ ^-[^-]*[df] ]]; then
              block "tag $a"
            fi
          fi
        done
        ;;
    esac

    # Step 3: Pass through to real git
    exec ${prev.git}/bin/git "$@"
  '';
}
