# Language runtimes and their tooling, on every Linux host: the Claude MCP servers
# need npx even where ./dev.nix isn't loaded. Projects that need other
# versions should use a flake dev shell with direnv.
{ pkgs, ... }:
{
  home.packages = with pkgs; [
    # Go
    go_1_27
    go-tools # staticcheck
    gofumpt
    golangci-lint
    gopls
    gotestfmt
    gotestsum
    gotools # goimports
    kind
    shfmt

    # Node
    nodejs_26
    neovim-node-client
    pi-coding-agent
    yarn

    # Python (pip can't install into this one: use uv or a venv).
    # Default version, as ipython's jedi doesn't support 3.15 yet.
    (python3.withPackages (
      ps: with ps; [
        ipdb
        ipython
        pynvim
        pytest
      ]
    ))
    ruff
    uv

    # Rust
    cargo
    cargo-binstall
    clippy
    rust-analyzer
    rustc
    rustfmt
  ];
}
