{ config, lib, ... }:
let
  dotfiles = "${config.home.homeDirectory}/.dotfiles/.config/codex";
  link = path: {
    source = config.lib.file.mkOutOfStoreSymlink "${dotfiles}/${path}";
  };
in
{
  home.file = {
    ".codex/config.toml" = link "config.toml";
    # Link the directory, not each file: Codex refuses to read role files that are symlinks.
    ".codex/agents" = link "agents";
  }
  # Codex discovers symlinked skill directories in ~/.agents/skills.
  // lib.mapAttrs' (name: _: lib.nameValuePair ".agents/skills/${name}" (link "skills/${name}")) (
    lib.filterAttrs (_: type: type == "directory") (builtins.readDir ../../.config/codex/skills)
  );
}
