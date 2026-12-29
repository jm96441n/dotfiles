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
  }
  # Codex discovers symlinked skill directories in ~/.agents/skills.
  // lib.mapAttrs' (name: _: lib.nameValuePair ".agents/skills/${name}" (link "skills/${name}")) (
    lib.filterAttrs (_: type: type == "directory") (builtins.readDir ../../.config/codex/skills)
  )
  // lib.mapAttrs' (name: _: lib.nameValuePair ".codex/agents/${name}" (link "agents/${name}")) (
    lib.filterAttrs (name: type: type == "regular" && lib.hasSuffix ".toml" name) (
      builtins.readDir ../../.config/codex/agents
    )
  );
}
