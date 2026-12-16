{ ... }:
{
  aw1cks.modules.darwin.homebrew = {
    homebrew = {
      enable = true;
      onActivation.cleanup = "zap";
      casks = [
        "calibre"
        "crystalfetch"
        "keepingyouawake"
        "omnissa-horizon-client"
        "tailscale-app"
        "tunnelblick"
        "zoom"
      ];
    };
  };
}
