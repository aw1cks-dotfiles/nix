{
  # Tern (modules.tern) and omp (modules.ai) read these options and point at the
  # engine; this module installs nothing on PATH.
  aw1cks.modules.home.abkit =
    { lib, pkgs, ... }:
    {
      options.modules.abkit = {
        enable = lib.mkEnableOption "the pinned ABKit engine for Tern's browser blocks and omp's WebKit browser, instead of copies they download into ~/.o2/lib/abkit";
        package = lib.mkOption {
          type = lib.types.package;
          default = import ./_abkit/package.nix { inherit pkgs; };
          defaultText = lib.literalExpression "packages.<system>.abkit";
          description = "ABKit package holding its engine directory at lib/abkit.";
        };
      };
    };

  perSystem =
    { pkgs, ... }:
    {
      packages.abkit = import ./_abkit/package.nix { inherit pkgs; };
    };
}
