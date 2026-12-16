{ lib, ... }:
{
  aw1cks.modules.home.gui-apps =
    {
      pkgs,
      ...
    }:
    {
      home.packages =
        with pkgs;
        [
          cascadia-code
          nerd-fonts.caskaydia-mono
          ibm-plex
          syncplay
        ]
        ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
          gedit
          nautilus
          omnissa-horizon-client
          wl-clipboard
          xclip
          zoom-us
        ];

      programs = {
        obsidian = {
          enable = true;
        };
      };
    };
}
