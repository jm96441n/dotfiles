# Compilers and cloud, Kubernetes and database tooling, for development machines.
{ pkgs, ... }:
{
  home.packages = with pkgs; [
    actionlint
    awscli2
    autoconf
    ansible
    bison
    cmake
    (callPackage ../pkgs/floci.nix { })
    gomplate
    kubernetes-helm
    k9s
    kubectl
    mariadb
    meson
    mkcert
    packer
    pnpm
    postgresql
    squawk
    teleport
    terraform
    zlib
  ];

  home.file.".config/k9s" = {
    source = ../.config/k9s;
    recursive = true;
  };
}
