{
  description = "Nix flake for clove: copy-on-write git worktrees with dependencies already installed";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # Only used by the checks; consumers can `follows` their own or ignore it.
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
    }:
    let
      inherit (nixpkgs) lib;
      # Release assets on systems nixpkgs still supports: nixpkgs 26.11 dropped
      # x86_64-darwin, whose asset stays in sources.json for older nixpkgs.
      systems = lib.intersectLists lib.systems.flakeExposed (
        builtins.attrNames (lib.importJSON ./pkgs/sources.json).assets
      );
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      overlays.default = final: _prev: {
        clove = final.callPackage ./pkgs/clove.nix { };
      };

      homeModules = rec {
        clove = ./modules/home-manager.nix;
        default = clove;
      };
      # The older name, for configurations that still use it.
      homeManagerModules = self.homeModules;

      nixosModules = rec {
        clove = ./modules/nixos.nix;
        default = clove;
      };

      packages = forAllSystems (pkgs: rec {
        clove = pkgs.callPackage ./pkgs/clove.nix { };
        agent-files = clove.agentFiles;
        default = clove;
      });

      apps = forAllSystems (pkgs: {
        default = {
          type = "app";
          program = lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.clove;
        };
        update = {
          type = "app";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "update-clove";
              runtimeInputs = [
                pkgs.curl
                pkgs.jq
                pkgs.gawk
                pkgs.git
                pkgs.nix
              ];
              text = builtins.readFile ./scripts/update.sh;
            }
          );
        };
      });

      checks = forAllSystems (
        pkgs:
        import ./tests {
          inherit
            self
            pkgs
            lib
            home-manager
            nixpkgs
            ;
        }
      );

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
