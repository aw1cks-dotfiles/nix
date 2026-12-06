# Shared transitive inputs for downstream consumers of dendritic-lib.
#
# Plain Nix data file (not a flake-parts module) so siblings can import it for
# attribute-name introspection (e.g. auto-generated follows for the
# dendritic-lib input itself). See ./default.nix and
# ../downstream-dendritic-input.nix.
{ lib }:
{
  agenix = {
    url = lib.mkDefault "github:ryantm/agenix";
    inputs.nixpkgs.follows = lib.mkDefault "nixpkgs";
  };

  asd-ste100-skill = {
    url = lib.mkDefault "github:danyuchn/asd-ste100-skill";
    flake = false;
  };

  crds-catalog = {
    url = lib.mkDefault "github:datreeio/CRDs-catalog";
    flake = false;
  };

  disko = {
    url = lib.mkDefault "github:nix-community/disko";
    inputs.nixpkgs.follows = lib.mkDefault "nixpkgs";
  };

  # Estus MCP server, Home Manager module and agent skills. No nixpkgs or
  # rust-overlay follows: upstream's own pins keep its package outputs
  # matching the aw1cks-estus.cachix.org cache (see modules/shared/_cache-list.nix).
  estus = {
    url = lib.mkDefault "github:aw1cks/estus";
  };

  home-manager = {
    url = lib.mkDefault "github:nix-community/home-manager/release-26.05";
    inputs.nixpkgs.follows = lib.mkDefault "nixpkgs";
  };

  intel-performance-skills = {
    url = lib.mkDefault "github:intel/intel-performance-skills";
    flake = false;
  };

  lazyvim-nix = {
    url = lib.mkDefault "github:pfassina/lazyvim-nix";
    inputs.nixpkgs.follows = lib.mkDefault "nixpkgs";
  };

  niri = {
    url = lib.mkDefault "github:epireyn/niri-flake";
    inputs.nixpkgs.follows = lib.mkDefault "nixpkgs-unstable";
  };

  mermaid-rs-renderer = {
    url = lib.mkDefault "github:1jehuang/mermaid-rs-renderer/v0.3.1";
    inputs.nixpkgs.follows = lib.mkDefault "nixpkgs-unstable";
  };

  nix-index-database = {
    url = lib.mkDefault "github:nix-community/nix-index-database";
    inputs.nixpkgs.follows = lib.mkDefault "nixpkgs";
  };

  nix-darwin = {
    url = lib.mkDefault "github:nix-darwin/nix-darwin/nix-darwin-26.05";
    inputs.nixpkgs.follows = lib.mkDefault "nixpkgs";
  };

  nixos-hardware = {
    url = lib.mkDefault "github:NixOS/nixos-hardware";
  };

  nixpkgs-unstable = {
    url = lib.mkDefault "github:NixOS/nixpkgs/nixos-unstable";
  };

  stylix = {
    url = lib.mkDefault "github:nix-community/stylix/release-26.05";
    inputs.nixpkgs.follows = lib.mkDefault "nixpkgs";
  };

  # No nixpkgs follow: keeping llm-agents' own pin makes its flake package
  # outputs match the numtide CI cache (cache.numtide.com). The
  # shared-nixpkgs overlay is unaffected — it builds against the consumer's
  # pkgs either way.
  llm-agents = {
    url = lib.mkDefault "github:numtide/llm-agents.nix";
  };

  low-level-dev-skills = {
    url = lib.mkDefault "github:mohitmishra786/low-level-dev-skills";
    flake = false;
  };

  rewrite-rs-skills = {
    url = lib.mkDefault "github:rewrite-rs/skills";
    flake = false;
  };

  trailofbits-skills = {
    url = lib.mkDefault "github:trailofbits/skills";
    flake = false;
  };

  # CLI that fetches YouTube transcripts and Twitter/X and Bluesky post text,
  # installed by the shared AI module alongside the bundled tgrab skill. Its
  # cachix cache is not trusted (see modules/shared/_cache-list.nix), so it
  # builds locally; follow our pins to avoid a second nixpkgs and flake-parts
  # in the lock, including repo-hooks' (a dev-only input).
  tgrab = {
    url = lib.mkDefault "github:ryoppippi/tgrab";
    inputs = {
      flake-parts.follows = lib.mkDefault "flake-parts";
      nixpkgs.follows = lib.mkDefault "nixpkgs-unstable";
      repo-hooks.inputs.nixpkgs.follows = lib.mkDefault "nixpkgs-unstable";
      treefmt-nix.follows = lib.mkDefault "treefmt-nix";
    };
  };

  # Consume OMP's package and Home Manager module without overriding its
  # nixpkgs pin, so it builds against upstream's tested dependency set.
  oh-my-pi = {
    url = lib.mkDefault "github:can1357/oh-my-pi";
  };

  # Nix-built rustup-shaped toolchains (see modules/home/dev/rust.nix). Only
  # `lib.mkRustBin` is used, applied to the consumer's pkgs, so its nixpkgs
  # input exists solely to avoid fetching a second nixpkgs.
  rust-overlay = {
    url = lib.mkDefault "github:oxalica/rust-overlay";
    inputs.nixpkgs.follows = lib.mkDefault "nixpkgs";
  };
  apple-fonts = {
    url = lib.mkDefault "github:Lyndeno/apple-fonts.nix";
    inputs.nixpkgs.follows = lib.mkDefault "nixpkgs-unstable";
  };

  nix-cachyos-kernel = {
    # Prebuilt CachyOS kernels (Clang+ThinLTO+BORE+CachyOS sauce) for NixOS.
    # Successor to the now-archived chaotic-nyx (archived 2025-12-08).
    # The "release" branch is bumped only after the maintainer's NixOS
    # build matrix passes, including nvidia-open and ZFS configs.
    #
    # IMPORTANT: do NOT override the upstream nixpkgs follow. The repo
    # ships its own pinned nixpkgs to keep patch sets matched to the
    # kernel version; mismatched nixpkgs => build failures.
    #
    # Binary cache: https://cache.lantian.pub/lantian (xddxdd's Hydra CI).
    # Key added to modules/shared/nix-settings.nix. The `pinned` overlay was
    # previously needed for cache hits but since 2026-03-01 the flake pins its
    # own kernel source independent of nixpkgs, so the `default` overlay is
    # equally safe. We continue using legacyPackages directly (equivalent to
    # `default` overlay) in the cachyos-kernel module.
    url = lib.mkDefault "github:xddxdd/nix-cachyos-kernel/release";
    flake = true;
  };

  lucidglyph = {
    url = lib.mkDefault "github:maximilionus/lucidglyph";
    flake = false;
  };

  zen-browser = {
    url = lib.mkDefault "github:0xc000022070/zen-browser-flake";
    inputs = {
      home-manager.follows = lib.mkDefault "home-manager";
      nixpkgs.follows = lib.mkDefault "nixpkgs-unstable";
    };
  };

  treefmt-nix = {
    url = lib.mkDefault "github:numtide/treefmt-nix";
    inputs.nixpkgs.follows = lib.mkDefault "nixpkgs";
  };
}
