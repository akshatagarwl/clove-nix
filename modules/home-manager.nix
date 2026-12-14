{
  config,
  options,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib)
    mkEnableOption
    mkIf
    mkMerge
    mkOption
    types
    ;

  cfg = config.programs.clove;
  tomlFormat = pkgs.formats.toml { };
  exe = lib.getExe cfg.package;
  agentFiles = cfg.package.agentFiles;
  home = config.home.homeDirectory;

  # home.file wants paths relative to HOME.
  inHome = dir: lib.removePrefix "${home}/" dir;
  skills = dir: {
    "${dir}/skills/clove/SKILL.md".source = "${agentFiles}/skills/clove/SKILL.md";
    "${dir}/skills/clove-tune/SKILL.md".source = "${agentFiles}/skills/clove-tune/SKILL.md";
  };

  # From `options`, not `config`: the config structure below depends on it.
  hasClaudeCodeModule = options.programs ? claude-code;
in
{
  options.programs.clove = {
    enable = mkEnableOption "clove, copy-on-write git worktrees with dependencies already installed";

    package = mkOption {
      type = types.package;
      default = pkgs.callPackage ../pkgs/clove.nix { };
      defaultText = lib.literalExpression "the prebuilt clove release from this flake";
      description = "The clove package. It must provide `passthru.agentFiles` for the agent options.";
    };

    settings = mkOption {
      inherit (tomlFormat) type;
      default = { };
      example = lib.literalExpression ''
        {
          copy = [ ];            # copy no ignored local files (.env, ...) into clones
          refresh.max_age = "24h";
          trash.keep = "1d";
          agents.auto_update = false;
        }
      '';
      description = ''
        Global clove configuration, written to
        {file}`$XDG_CONFIG_HOME/clove/config.toml`. See
        <https://github.com/pierre-borckmans/clove/blob/main/docs/reference/configuration.md>.
        When set, the file is read-only: `clove config set --layer all` cannot
        change it; per-repo layers (`.clove.toml`, `--layer repo`) still work.
      '';
    };

    checkForUpdates = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Let clove check GitHub once a day for a newer release and print a hint.
        Off by default: Nix pins the version, and `clove upgrade` only
        handles Homebrew. Off sets {env}`CLOVE_NO_UPDATE_CHECK` in the session.
      '';
    };

    enableBashIntegration = lib.hm.shell.mkBashIntegrationOption { inherit config; };
    enableZshIntegration = lib.hm.shell.mkZshIntegrationOption { inherit config; };
    enableFishIntegration = lib.hm.shell.mkFishIntegrationOption { inherit config; };

    service = {
      enable = mkEnableOption ''
        clove's background service (launchd agents on macOS, systemd user
        units on Linux): it remounts clones at login, keeps golden images
        fresh and watches PRs. Activation runs `clove service install`, which
        writes and owns the units; clove rewrites them itself when repos are
        added or removed, so they are not declared in Nix. Turning this off
        later does not uninstall them: run `clove service uninstall`'';

      every = mkOption {
        type = types.str;
        default = "4h";
        example = "1h";
        description = "Fallback freshness check for repos nobody fetches in (`--every`).";
      };

      path = mkOption {
        type = types.listOf types.str;
        default = [
          "${config.home.profileDirectory}/bin"
          "/etc/profiles/per-user/${config.home.username}/bin"
          "/run/current-system/sw/bin"
          "/nix/var/nix/profiles/default/bin"
          "/usr/local/bin"
          "/usr/bin"
          "/bin"
          "/usr/sbin"
          "/sbin"
        ];
        description = ''
          PATH baked into the service units. Setup steps (direnv, nix, pnpm, ...)
          run with it, and launchd/systemd start with a bare PATH otherwise.
        '';
      };
    };

    agents = {
      claude = {
        enable = mkEnableOption "the clove skills for Claude Code";
        hooks = mkOption {
          type = types.bool;
          default = hasClaudeCodeModule && config.programs.claude-code.enable;
          defaultText = lib.literalExpression "config.programs.claude-code.enable";
          description = ''
            Add clove's hooks (WorktreeCreate, WorktreeRemove and PR attention)
            to `programs.claude-code.settings`, so `claude --worktree` and
            subagent worktrees become clones. Needs Home Manager's claude-code
            module; without it, settings.json is not Nix-managed and clove's
            hooks have to be added by hand (`clove hook claude` prints them).
          '';
        };
      };

      pi = {
        enable = mkEnableOption "the clove extension and skills for Pi";
        configDir = mkOption {
          type = types.str;
          default = config.programs.pi-coding-agent.configDir or "${home}/.pi/agent";
          defaultText = lib.literalExpression ''config.programs.pi-coding-agent.configDir or "~/.pi/agent"'';
          description = "Pi's agent directory; must be inside HOME.";
        };
      };

      opencode.enable = mkEnableOption "the clove plugin and skills for OpenCode";

      instructionsFile = mkOption {
        type = types.path;
        readOnly = true;
        default = "${agentFiles}/instructions.md";
        defaultText = lib.literalExpression "\"\${cfg.package.agentFiles}/instructions.md\"";
        description = ''
          The short block `clove agents install` adds to AGENTS.md and CLAUDE.md.
          Include it in your own Nix-managed instructions, e.g.
          `programs.codex.custom-instructions = builtins.readFile config.programs.clove.agents.instructionsFile;`.
        '';
      };
    };
  };

  config = mkIf cfg.enable (mkMerge [
    {
      home.packages = [ cfg.package ];

      xdg.configFile."clove/config.toml" = mkIf (cfg.settings != { }) {
        source = tomlFormat.generate "clove-config.toml" cfg.settings;
      };

      home.sessionVariables = mkIf (!cfg.checkForUpdates) { CLOVE_NO_UPDATE_CHECK = "1"; };

      # The integration embeds a per-user token, so it is generated at shell
      # start rather than at build time.
      programs.bash.initExtra = mkIf cfg.enableBashIntegration ''
        eval "$(${exe} shell-init bash)"
      '';
      programs.zsh.initContent = mkIf cfg.enableZshIntegration ''
        eval "$(${exe} shell-init zsh)"
      '';
      programs.fish.interactiveShellInit = mkIf cfg.enableFishIntegration ''
        ${exe} shell-init fish | source
      '';
    }

    (mkIf cfg.service.enable {
      home.activation.cloveService = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        if ! run env PATH=${lib.escapeShellArg (lib.concatStringsSep ":" cfg.service.path)} \
            ${exe} service install --every ${lib.escapeShellArg cfg.service.every}; then
          warnEcho "clove: 'clove service install' failed; run it by hand to see why"
        fi
      '';
    })

    (mkIf cfg.agents.claude.enable {
      home.file = skills ".claude";
    })

    (lib.optionalAttrs hasClaudeCodeModule {
      programs.claude-code.settings.hooks = mkIf (cfg.agents.claude.enable && cfg.agents.claude.hooks) (
        import ../pkgs/claude-hooks.nix
      );
    })

    (mkIf cfg.agents.pi.enable {
      assertions = [
        {
          assertion = lib.hasPrefix "${home}/" cfg.agents.pi.configDir;
          message = "programs.clove.agents.pi.configDir must be inside ${home}.";
        }
      ];
      home.file = skills (inHome cfg.agents.pi.configDir) // {
        "${inHome cfg.agents.pi.configDir}/extensions/clove.js".source =
          "${agentFiles}/pi/extensions/clove.js";
      };
    })

    (mkIf cfg.agents.opencode.enable {
      xdg.configFile = {
        "opencode/plugins/clove.js".source = "${agentFiles}/opencode/plugins/clove.js";
        "opencode/skills/clove/SKILL.md".source = "${agentFiles}/skills/clove/SKILL.md";
        "opencode/skills/clove-tune/SKILL.md".source = "${agentFiles}/skills/clove-tune/SKILL.md";
      };
    })
  ]);
}
