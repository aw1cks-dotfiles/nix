{ ... }:
{
  # Makes a NixOS host usable as an Estus target: its collectors run with the
  # target's python3, which NixOS doesn't ship at /usr/bin/python3. Estus
  # points at /run/current-system/sw/bin/python3 (see home/dev/estus.nix).
  aw1cks.modules.nixos.estus-target =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.python3 ];
    };
}
