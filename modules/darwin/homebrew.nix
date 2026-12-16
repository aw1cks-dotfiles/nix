{ ... }:
{
  aw1cks.modules.darwin.homebrew = {
    security.pam.services.sudo_local.touchIdAuth = true;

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
