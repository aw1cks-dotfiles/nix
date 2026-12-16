{
  aw1cks.modules.home.ovnfs =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.modules.ovnfs;
    in
    {
      options.modules.ovnfs = {
        enable = lib.mkEnableOption "the ovnfs CLI on PATH, where omp and Tern find it";
        package = lib.mkOption {
          type = lib.types.package;
          default = import ./_ovnfs/package.nix { inherit pkgs; };
          defaultText = lib.literalExpression "packages.<system>.ovnfs";
          description = "ovnfs package; the pinned upstream release binary by default.";
        };
      };

      config = lib.mkIf cfg.enable {
        home.packages = [ cfg.package ];
      };
    };

  perSystem =
    { pkgs, ... }:
    {
      packages.ovnfs = import ./_ovnfs/package.nix { inherit pkgs; };
    };
}
