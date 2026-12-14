# clove-nix

A Nix flake for [clove](https://github.com/pierre-borckmans/clove) ([clove.fast](https://clove.fast)), which makes copy-on-write git worktrees with dependencies already installed in about a second. It packages the upstream prebuilt release and adds a Home Manager module and a NixOS module.

| System | Release asset |
| --- | --- |
| `aarch64-darwin` | `clove-v<version>-aarch64-apple-darwin.tar.gz` (signed, notarized, unchanged) |
| `aarch64-linux` | `clove-v<version>-aarch64-unknown-linux-gnu.tar.gz` (ELF interpreter patched) |
| `x86_64-linux` | `clove-v<version>-x86_64-unknown-linux-gnu.tar.gz` (ELF interpreter patched) |

nixpkgs 26.11 dropped Intel Macs, so the flake does not expose `x86_64-darwin`. The overlay still builds the Intel release on older nixpkgs.

Hashes come from the release's `checksums.txt`. A daily workflow opens a pull request when clove has a new release.

This is not an official clove project. The desktop app is not packaged.

## Try it

```sh
nix run github:akshatagarwl/clove-nix -- --version
```

## Use as a flake input

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    clove = {
      url = "github:akshatagarwl/clove-nix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager"; # only used by the flake's checks
    };
  };
}
```

The package alone: `inputs.clove.packages.${pkgs.stdenv.hostPlatform.system}.default`, or `pkgs.clove` through `inputs.clove.overlays.default`.

## Home Manager module

```nix
{
  imports = [ inputs.clove.homeModules.default ];

  programs.clove = {
    enable = true;

    # ~/.config/clove/config.toml
    settings = {
      copy = [ ];               # copy no ignored local files (.env, ...) into clones
      agents.auto_update = false;
    };

    service.enable = true;      # remount clones at login, keep golden images fresh

    agents = {
      claude.enable = true;     # skills; hooks too when programs.claude-code is enabled
      pi.enable = true;         # extension + skills in programs.pi-coding-agent.configDir or ~/.pi/agent
      opencode.enable = true;   # plugin + skills in ~/.config/opencode
    };
  };
}
```

| Option | Default | What it does |
| --- | --- | --- |
| `settings` | `{ }` | Writes `~/.config/clove/config.toml` ([reference](https://github.com/pierre-borckmans/clove/blob/main/docs/reference/configuration.md)). The file is then read-only, so `clove config set --layer all` fails; repo layers still work. |
| `enable{Bash,Zsh,Fish}Integration` | `home.shell.enableShellIntegration` | `clove shell-init`: cd into new clones, load each clone's environment, completions. It runs at shell start because the script holds a per-user token. |
| `checkForUpdates` | `false` | Off sets `CLOVE_NO_UPDATE_CHECK=1`, so clove does not check GitHub daily for a version Nix pins anyway. |
| `service.enable` | `false` | Runs `clove service install --every <service.every>` on activation, with `service.path` as the units' PATH. clove owns those launchd/systemd units and rewrites them when repos change. Turning it off later does not remove them; run `clove service uninstall`. |
| `agents.claude.enable` | `false` | Links the `clove` and `clove-tune` skills into `~/.claude/skills`. With `agents.claude.hooks` (on when `programs.claude-code.enable`), merges clove's WorktreeCreate, WorktreeRemove and PR attention hooks into `programs.claude-code.settings`. |
| `agents.pi.enable` | `false` | Links the Pi extension (`clove_new`, `clove_list`, `clove_remove` tools, PR attention) and the skills. |
| `agents.opencode.enable` | `false` | Links the OpenCode plugin (a `clove` worktree strategy and tools) and the skills. |
| `agents.instructionsFile` | read-only | The block `clove agents install` adds to AGENTS.md, to include in your own instructions. |

The agent files are generated at build time by running the packaged clove's own `clove agents install` and `clove hook` in a throwaway HOME, so they always match the installed version (`packages.<system>.agent-files`). Don't also run `clove agents install` for agents managed here: it would edit the same files.

## NixOS module

On Linux, clove keeps each repo's clones in a loop-mounted btrfs image, so the host disk can be any filesystem.

```nix
{
  imports = [ inputs.clove.nixosModules.default ];

  programs.clove = {
    enable = true;              # clove, btrfs-progs, btrfs support
    # The /etc/fstab line `clove init` offers to add, declared instead:
    userMounts."/home/alice/src/web.clove".image = "/home/alice/.clove/repos/web-1a2b3c/pool.btrfs";
  };
}
```

`clove init` and `clove doctor` print each repo's image path and mount point. Without a `userMounts` entry, clove falls back to udisks2 (desktop sessions only) or `sudo -n`.

## Update

```sh
nix run .#update            # latest release
nix run .#update -- v0.1.49 # a specific one
```

## License

MIT for this flake. clove itself is [MIT licensed](https://github.com/pierre-borckmans/clove/blob/main/LICENSE) by Pierre Borckmans.
