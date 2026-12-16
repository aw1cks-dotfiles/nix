{ config, inputs, ... }:
{
  aw1cks.modules.home.fonts-theme =
    {
      osConfig ? null,
      lib,
      pkgs,
      ...
    }:
    let
      isStandaloneHome = osConfig == null;
      lucidglyphBase = "${inputs.lucidglyph}/src/modules/fontconfig";
      lucidglyphConfigFiles = builtins.listToAttrs (
        map (file: {
          name = "lucidglyph-${file}";
          value = {
            enable = true;
            priority = builtins.fromJSON (builtins.substring 0 2 file);
            source = "${lucidglyphBase}/${file}";
          };
        }) config.aw1cks.fonts.lucidglyph.fontconfigFiles
      );

      appleEmoji = pkgs.stdenvNoCC.mkDerivation {
        pname = "apple-color-emoji-linux";
        version = config.aw1cks.fonts.appleEmoji.version;
        src = pkgs.fetchurl {
          inherit (config.aw1cks.fonts.appleEmoji) url hash;
        };
        dontUnpack = true;
        installPhase = ''
          install -Dm644 "$src" "$out/share/fonts/truetype/AppleColorEmoji-Linux.ttf"
        '';
      };
    in
    {
      # On macOS only the font packages matter: Home Manager copies them into
      # ~/Library/Fonts. The rest tunes the Linux rendering stack.
      config = lib.mkMerge [
        {
          home.packages = [
            inputs.apple-fonts.packages.${pkgs.stdenv.hostPlatform.system}.sf-pro-nerd
          ];
        }
        (lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
          home.packages = lib.optionals isStandaloneHome [ appleEmoji ];

          # Lucidglyph's conf.d files set hinting and antialiasing through
          # fontconfig, but two of its tweaks are affixed at the FreeType and Qt
          # level and can only arrive through the environment. The NixOS desktop
          # module applies the same option through `environment.variables`; a
          # standalone Home Manager session needs it in the session variables so
          # every launched client inherits them.
          home.sessionVariables = config.aw1cks.fonts.lucidglyph.environment;

          # GTK can override fontconfig AA/hinting through desktop interface settings,
          # so pin these to the Lucidglyph-friendly values as well.
          dconf.settings."org/gnome/desktop/interface" = {
            font-antialiasing = "grayscale";
            font-hinting = "slight";
          };

          gtk = {
            enable = true;
            gtk3.extraConfig = {
              gtk-xft-antialias = 1;
              gtk-xft-hinting = 1;
              gtk-xft-hintstyle = "hintslight";
              gtk-xft-rgba = "none";
            };
            gtk4.extraConfig = {
              gtk-xft-antialias = 1;
              gtk-xft-hinting = 1;
              gtk-xft-hintstyle = "hintslight";
              gtk-xft-rgba = "none";
            };
          };

          fonts.fontconfig = {
            enable = true;
            configFile = lucidglyphConfigFiles;
            defaultFonts.emoji = [ config.aw1cks.fonts.appleEmoji.family ];
            defaultFonts.serif = config.aw1cks.fonts.defaults.serif;
            defaultFonts.sansSerif = config.aw1cks.fonts.defaults.sansSerif;
            defaultFonts.monospace = config.aw1cks.fonts.defaults.monospace;
          };
        })
      ];
    };
}
