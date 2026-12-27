# Claude Code MCP servers. User-scoped servers live in ~/.claude.json, which also
# holds Claude's own state, so it can't be a symlink: merge the tracked servers in.
# The repo wins for servers it names; others are kept. A server dropped from
# mcp.json must also be removed with `claude mcp remove -s user <name>`.
{ lib, pkgs, ... }:
let
  mergeMcpServers = pkgs.writeShellScript "claude-merge-mcp-servers" ''
    set -euo pipefail
    PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.jq
      ]
    }
    target="$HOME/.claude.json"
    tmp="$(mktemp "$target.XXXXXX")"
    trap 'rm -f "$tmp"' EXIT

    if [ -s "$target" ]; then cat "$target"; else echo '{}'; fi |
      jq --slurpfile repo ${../../.config/claude/mcp.json} \
        '.mcpServers = (.mcpServers // {}) + $repo[0].mcpServers' > "$tmp"

    # Skip the write when nothing changed, since a running Claude also writes here.
    if [ -s "$target" ] && [ "$(jq -S . "$target")" = "$(jq -S . "$tmp")" ]; then
      exit 0
    fi
    mv "$tmp" "$target"
  '';
in
{
  home.activation.claudeMcpServers = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${mergeMcpServers} || warnEcho "Could not merge MCP servers into ~/.claude.json"
  '';
}
