{ ... }:
{
  aw1cks.hostFacts = {
    mbp = {
      system = "aarch64-darwin";
      kind = "darwin";
      roles = [
        "desktop"
        "dev-gui"
        "developer"
        "interactive"
        "multimedia"
      ];
      identity = "personal";
      hostName = "mbp";
      tailnetHost = "mbp.gentoo-boa.ts.net";
    };

    desktop = {
      system = "x86_64-linux";
      kind = "nixos";
      roles = [
        "desktop"
        "dev-gui"
        "developer"
        "interactive"
        "multimedia"
      ];
      identity = "personal";
      hostName = "desktop";
      tags = [ "nvidia" ];
    };

    dziewanna = {
      system = "x86_64-linux";
      kind = "nixos";
      roles = [
        "server"
      ];
      identity = "personal";
      hostName = "dziewanna";
    };
  };
}
