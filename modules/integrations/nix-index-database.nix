{ inputs, ... }:
{
  aw1cks.modules = {
    home.nix-index-database = inputs.nix-index-database.homeModules.default;
  };
}
