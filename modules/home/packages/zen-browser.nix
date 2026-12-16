# Zen Browser — migrated from nix-old/modules/zen-browser.nix
# Note: This module requires the zen-browser flake input.
# The zen-browser home module is imported via inputs in the deferred module.
{ inputs, ... }:
{
  aw1cks.modules.home.zen-browser =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      cfg = config.modules.zen-browser;
      browserDesktopFile = "zen-twilight.desktop";
      zenDarwinPackage =
        inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.twilight-unwrapped;
      myMimeApps = pkgs.writeText "mimeapps.list" ''
        [Default Applications]
        text/html=${browserDesktopFile}
        application/xhtml+xml=${browserDesktopFile}
        x-scheme-handler/http=${browserDesktopFile}
        x-scheme-handler/https=${browserDesktopFile}
        x-scheme-handler/about=${browserDesktopFile}
        x-scheme-handler/unknown=${browserDesktopFile}

        [Added Associations]
        text/html=${browserDesktopFile};
        application/xhtml+xml=${browserDesktopFile};
        x-scheme-handler/http=${browserDesktopFile};
        x-scheme-handler/https=${browserDesktopFile};
      '';
    in
    {
      imports = [ inputs.zen-browser.homeModules.twilight ];

      options.modules.zen-browser = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Enable Zen Browser.";
        };
        defaultAsSystemBrowser = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Set Zen Browser as the default system browser.";
        };
        plugins = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = {
            "uBlock0@raymondhill.net" = "ublock-origin";
            "{446900e4-71c2-419f-a6a7-df9c091e268b}" = "bitwarden-password-manager";
            "addon@darkreader.org" = "darkreader";
            "sponsorBlocker@ajay.app" = "sponsorblock";
            "{7a7a4a92-a2a0-41d1-9fd7-1e92480d612d}" = "styl-us";
          };
          description = "A set of browser extensions to install in Zen Browser.";
        };
        policies = lib.mkOption {
          type = lib.types.attrs;
          default = { };
          description = "Browser policies to merge with defaults.";
        };
        corpProfile.enable = lib.mkEnableOption ''
          a `corp` Zen profile beside `default`. Each profile keeps its own
          cookies, site data, history and saved logins
        '';
      };

      config = lib.mkIf cfg.enable {
        home.activation = lib.optionalAttrs cfg.defaultAsSystemBrowser {
          applyZenBrowserDefaults = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
            $DRY_RUN_CMD mkdir -p "$HOME/.config"
            if [ -L "$HOME/.config/mimeapps.list" ]; then
              $DRY_RUN_CMD rm -f "$HOME/.config/mimeapps.list"
            fi
            if [ ! -f "$HOME/.config/mimeapps.list" ]; then
              $DRY_RUN_CMD cp "${myMimeApps}" "$HOME/.config/mimeapps.list"
              $DRY_RUN_CMD chmod +w "$HOME/.config/mimeapps.list"
            fi
          '';
        };

        programs.zen-browser = {
          enable = true;
          # Home Manager release-26.05 lacks home-manager#9486, so it passes
          # Firefox wrapper arguments (`cfg`, `pkcs11Modules`) to Zen's Darwin
          # package and evaluation fails. Remove once the pinned release has it.
          # See zen-browser-flake#82 and zen-browser-flake#361.
          package = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
            lib.mkForce (lib.makeOverridable (_: zenDarwinPackage) { })
          );
          profiles.default = {
            id = 0;
            isDefault = true;
            path = "default";
            settings = {
              "toolkit.legacyUserProfileCustomizations.stylesheets" = true;
            }
            // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
              # macOS content processes cannot follow the CSS symlink into the
              # store without an allowance. Grant access to this file, not /nix/store.
              "security.sandbox.content.mac.testing_read_path1" =
                toString config.programs.zen-browser.profiles.default.userContent;
            };
            # losuler's Modern Hacker News, with automatic light/dark selection.
            userContent =
              let
                revision = "7c148ff8e481d91c52503dc7088140bbd1917d98";
              in
              pkgs.runCommand "modern-hacker-news-user-content.css"
                {
                  light = pkgs.fetchurl {
                    name = "modern-hacker-news-light-1.1.0.user.css";
                    url = "https://raw.githubusercontent.com/losuler/hacker-news-userstyle/${revision}/modern-hacker-news-light.user.css";
                    hash = "sha256-pTwS/LNX2xtgn/LR0VlD5ieBSmCC2TRtcEp8PmBYHdI=";
                  };
                  dark = pkgs.fetchurl {
                    name = "modern-hacker-news-dark-1.1.0.user.css";
                    url = "https://raw.githubusercontent.com/losuler/hacker-news-userstyle/${revision}/modern-hacker-news-dark.user.css";
                    hash = "sha256-WQ3ghIQlu62fTW52NO35Sz3F5MvO1+IciD5Wn0AZesk=";
                  };
                  nativeBuildInputs = [ (pkgs.python3.withPackages (ps: [ ps.tinycss2 ])) ];
                }
                ''
                  python ${./_zen-browser/user-content.py} "$light" "$dark" "$out"
                  cat >> "$out" <<'CSS'

                  @-moz-document domain("news.ycombinator.com") {
                    table, .comment-tree .comment { font-size: 16px !important; }
                  }
                  CSS
                '';
          };
          profiles.corp = lib.mkIf cfg.corpProfile.enable {
            id = 1;
            path = "corp";
          };
          policies =
            let
              mkExtensionSettings = builtins.mapAttrs (
                extensionId: pluginId:
                {
                  install_url = "https://addons.mozilla.org/firefox/downloads/latest/${pluginId}/latest.xpi";
                  installation_mode = "force_installed";
                }
                // lib.optionalAttrs (extensionId == "addon@darkreader.org") {
                  # The site already has a native light/dark user style.
                  runtime_blocked_hosts = [ "*://news.ycombinator.com" ];
                }
              );
              defaultPolicies = {
                ExtensionSettings = mkExtensionSettings cfg.plugins;
                AutofillAddressEnabled = false;
                AutofillCreditCardEnabled = false;
                DisableAppUpdate = true;
                DisableFeedbackCommands = true;
                DisableFirefoxStudies = true;
                DisablePocket = true;
                DisableTelemetry = true;
                DontCheckDefaultBrowser = true;
                NoDefaultBookmarks = true;
                OfferToSaveLogins = true;
                EnableTrackingProtection = {
                  Value = true;
                  Locked = true;
                  Cryptomining = true;
                  Fingerprinting = true;
                };
                GenerativeAI = {
                  Enabled = false;
                  Chatbot = false;
                  LinkPreviews = false;
                  TabGroups = false;
                  Locked = false;
                };
              };
            in
            lib.recursiveUpdate defaultPolicies cfg.policies;
        };
      };
    };
}
