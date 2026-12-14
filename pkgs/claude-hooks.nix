# The `hooks` block `clove agents install` adds to ~/.claude/settings.json, as a
# Nix value so the module can merge it without import-from-derivation. The
# `claude-hooks` check fails when a clove release changes it.
let
  command = c: [
    {
      hooks = [
        {
          type = "command";
          command = "clove hook ${c}";
        }
      ];
    }
  ];
in
{
  WorktreeCreate = command "worktree-create";
  WorktreeRemove = command "worktree-remove";
  UserPromptSubmit = command "attention";
  PostToolUse = command "attention";
}
