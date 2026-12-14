{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    types
    ;
  cfg = config.programs.clove;
in
{
  options.programs.clove = {
    enable = mkEnableOption ''
      clove on NixOS: the CLI, btrfs-progs and btrfs support. clove keeps each
      repo's clones in a loop-mounted btrfs image, so the host disk can be any
      filesystem'';

    package = mkOption {
      type = types.package;
      default = pkgs.callPackage ../pkgs/clove.nix { };
      defaultText = lib.literalExpression "the prebuilt clove release from this flake";
      description = "The clove package.";
    };

    userMounts = mkOption {
      default = { };
      example = lib.literalExpression ''
        {
          "/home/alice/src/web.clove".image = "/home/alice/.clove/repos/web-1a2b3c/pool.btrfs";
        }
      '';
      description = ''
        Per-repo image mounts that the owning user may mount without sudo
        (`user,noauto`). This is the /etc/fstab line `clove init` offers to
        add; on NixOS /etc/fstab is generated, so declare it here instead.
        `clove init` and `clove doctor` print the image path and mount point.
        Without an entry clove falls back to udisks2 (desktop sessions only)
        or `sudo -n`.
      '';
      type = types.attrsOf (
        types.submodule {
          options.image = mkOption {
            type = types.str;
            description = "Path of the repo's `pool.btrfs` image.";
          };
        }
      );
    };
  };

  config = mkIf cfg.enable {
    environment.systemPackages = [
      cfg.package
      pkgs.btrfs-progs
    ];
    boot.supportedFilesystems.btrfs = true;

    fileSystems = lib.mapAttrs (_: m: {
      device = m.image;
      fsType = "btrfs";
      options = [
        "loop"
        "user"
        "noauto"
        "exec"
        "user_subvol_rm_allowed"
      ];
      # Lives in a home directory: never needed for boot.
      neededForBoot = false;
    }) cfg.userMounts;
  };
}
