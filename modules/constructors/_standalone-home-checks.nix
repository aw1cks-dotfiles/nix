# Evaluate the exported library the way a downstream flake does, with one
# synthetic standalone Home Manager host using the NVIDIA pin contract. This
# repo has no real standalone host; downstream repos do.
{
  inputs,
  lib,
  pkgs,
  flakeModule,
}:
let
  # The user part must match the default identity's username.
  name = "alex@ci-nvidia";
  pinFile = ./_fixtures/nvidia.json;
  pins = lib.importJSON pinFile;

  evaluated = inputs.flake-parts.lib.evalFlakeModule { inherit inputs; } {
    imports = [
      inputs.flake-file.flakeModules.default
      flakeModule
    ];
    systems = [ "x86_64-linux" ];
    aw1cks.hostFacts.${name} = {
      system = "x86_64-linux";
      kind = "home-manager";
      roles = [ ];
    };
    configurations.home.${name} = {
      nvidia = {
        enable = true;
        inherit pinFile;
      };
      module.home.stateVersion = "25.05";
    };
  };

  home = evaluated.config.flake.homeConfigurations.${name};
  gpu = home.config.targets.genericLinux.gpu.nvidia;
  updater = evaluated.config.aw1cks.homeNvidiaConfigurations;
  require =
    label: condition: if condition then true else throw "standalone-home check failed: ${label}";
  checks = [
    (require "constructor enables genericLinux" home.config.targets.genericLinux.enable)
    (require "pin file drives the NVIDIA driver" (
      gpu.enable && gpu.version == pins.version && gpu.sha256 == pins.sha256
    ))
    (require "updater sees the host under its short name" (
      updater ? ci-nvidia
      && updater.ci-nvidia.attr == name
      && updater.ci-nvidia.arch == "x86_64"
      && updater.ci-nvidia.pinFile == "modules/constructors/_fixtures/nvidia.json"
    ))
  ];
in
assert lib.all (check: check) checks;
# Force the activation derivation without building it: the NVIDIA driver
# fetch is not worth a CI build.
pkgs.writeText "standalone-home-contract.json" (
  builtins.unsafeDiscardStringContext (
    builtins.toJSON {
      activation = home.activationPackage.drvPath;
      inherit updater;
    }
  )
)
