{ config, ... }:
{
  aw1cks.modules.home.home-manager = {
    imports = [
      config.aw1cks.modules.home.nix-index-database
      config.aw1cks.modules.home.command-not-found
    ];

    programs = {
      home-manager.enable = true;
      nh.enable = true;
      nix-index = {
        enable = true;
        # Replaced by config.aw1cks.modules.home.command-not-found (custom output format).
        enableBashIntegration = false;
        enableZshIntegration = false;
      };
      nix-init.enable = true;
    };
    services.home-manager.autoExpire = {
      enable = true;
      frequency = "weekly";
      store = {
        cleanup = true;
        options = "--delete-older-than 7d";
      };
    };
    news.display = "silent";
    manual = {
      html.enable = true;
      manpages.enable = true;
    };
  };
}
