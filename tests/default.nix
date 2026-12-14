{
  self,
  pkgs,
  lib,
  nixpkgs,
  home-manager,
}:

let
  system = pkgs.stdenv.hostPlatform.system;
  clove = self.packages.${system}.clove;
  homeDirectory = if pkgs.stdenv.hostPlatform.isDarwin then "/Users/alice" else "/home/alice";

  hm = home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    modules = [
      self.homeModules.default
      {
        home = {
          username = "alice";
          inherit homeDirectory;
          stateVersion = "25.11";
        };
        programs.bash.enable = true;
        programs.zsh.enable = true;
        programs.fish.enable = true;
        programs.claude-code = {
          enable = true;
          package = null;
        };
        programs.clove = {
          enable = true;
          settings = {
            copy = [ ];
            agents.auto_update = false;
          };
          service.enable = true;
          agents = {
            claude.enable = true;
            pi.enable = true;
            opencode.enable = true;
          };
        };
      }
    ];
  };
  files = hm.config.home-files;

  nixos = nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    modules = [
      self.nixosModules.default
      {
        system.stateVersion = "25.11";
        programs.clove = {
          enable = true;
          userMounts."/home/alice/src/web.clove".image = "/home/alice/.clove/repos/web-1a2b3c/pool.btrfs";
        };
      }
    ];
  };
in
{
  inherit clove;
  overlay = (pkgs.extend self.overlays.default).clove;
  agent-files = clove.agentFiles;

  # pkgs/claude-hooks.nix must match what this clove release writes.
  claude-hooks =
    pkgs.runCommand "check-claude-hooks"
      {
        nativeBuildInputs = [ pkgs.jq ];
        expected = builtins.toJSON (import ../pkgs/claude-hooks.nix);
        passAsFile = [ "expected" ];
      }
      ''
        diff <(jq -S . $expectedPath) <(jq -S . ${clove.agentFiles}/claude/hooks.json)
        touch $out
      '';

  home-manager =
    pkgs.runCommand "check-home-manager"
      {
        nativeBuildInputs = [ pkgs.jq ];
        activation = "${hm.activationPackage}/activate";
      }
      ''
        set -x
        f=${files}
        grep -Fx 'copy = []' $f/.config/clove/config.toml
        grep -F 'auto_update = false' $f/.config/clove/config.toml
        for p in .claude/skills/clove/SKILL.md .claude/skills/clove-tune/SKILL.md \
                 .pi/agent/extensions/clove.js .pi/agent/skills/clove/SKILL.md \
                 .config/opencode/plugins/clove.js .config/opencode/skills/clove/SKILL.md; do
          test -s $f/$p
        done
        jq -e '.hooks.WorktreeCreate[0].hooks[0].command == "clove hook worktree-create"' \
          $f/.claude/settings.json
        grep -F 'shell-init fish | source' $f/.config/fish/config.fish
        grep -F 'shell-init zsh' $f/.zshrc
        grep -F 'shell-init bash' $f/.bashrc
        grep -F 'CLOVE_NO_UPDATE_CHECK' ${hm.config.home.sessionVariablesPackage}/etc/profile.d/hm-session-vars.sh
        grep -F 'service install --every' $activation
        touch $out
      '';

  nixos =
    let
      fstab = pkgs.writeText "fstab" nixos.config.environment.etc.fstab.text;
      packages = map lib.getName nixos.config.environment.systemPackages;
    in
    assert lib.elem "btrfs-progs" packages;
    assert lib.elem "clove" packages;
    pkgs.runCommand "check-nixos" { } ''
      grep -F '/home/alice/.clove/repos/web-1a2b3c/pool.btrfs /home/alice/src/web.clove btrfs loop,user,noauto,exec,user_subvol_rm_allowed' ${fstab}
      touch $out
    '';

  formatting = pkgs.runCommand "check-formatting" { nativeBuildInputs = [ pkgs.nixfmt ]; } ''
    nixfmt --check ${
      lib.concatStringsSep " " [
        ../flake.nix
        ../pkgs/clove.nix
        ../pkgs/agent-files.nix
        ../pkgs/claude-hooks.nix
        ../modules/home-manager.nix
        ../modules/nixos.nix
        ./default.nix
      ]
    }
    touch $out
  '';
}
