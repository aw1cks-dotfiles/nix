{ ... }:
{
  # Services this host exists to run; Estus may inspect and restart them.
  # The list is network-wide: see identities.<name>.network.estus.
  aw1cks.identities.personal.network.estus.allowedUnits = [
    "murmur.service"
    "endlessh.service"
  ];

  configurations.nixos.dziewanna = {
    module = {
      imports = [
        ./hardware-configuration.nix
        ./disko.nix
        ./network.nix
        ./acme.nix
        ./murmur.nix
      ];

      system.stateVersion = "25.05";
    };
  };
}
