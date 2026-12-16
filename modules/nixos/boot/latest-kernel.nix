{ lib, ... }:
{
  # mkDefault so a host or profile (e.g. desktop-perf's CachyOS kernel) can
  # override boot.kernelPackages with a plain assignment.
  aw1cks.modules.nixos.latest-kernel =
    { pkgs, ... }:
    {
      boot.kernelPackages = lib.mkDefault pkgs.linuxPackages_latest;
    };
}
