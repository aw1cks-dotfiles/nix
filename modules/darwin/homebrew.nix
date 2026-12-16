{ ... }:
{
  aw1cks.modules.darwin.homebrew = {
    homebrew = {
      enable = true;
      onActivation.cleanup = "zap";
      casks = [
        "calibre"
        "crystalfetch"
        "finicky"
        "keepingyouawake"
        "omnissa-horizon-client"
        "tailscale-app"
        "tunnelblick"
        "ytmdesktop-youtube-music"
        "zoom"
      ];
    };
  };
}
