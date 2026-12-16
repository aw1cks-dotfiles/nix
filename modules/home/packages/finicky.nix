# Finicky URL routing on macOS: OpenVPN Access Server web sign-in pages
# (WEB_AUTH, as opened by Tunnelblick) go to Zen's `corp` profile; every other
# link goes to `default`. Install the app with `homebrew.casks = [ "finicky" ]`
# in the host's nix-darwin module.
{ ... }:
{
  aw1cks.modules.home.finicky =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      options.modules.finicky.enable = lib.mkEnableOption "Finicky routing of Tunnelblick sign-in pages to Zen's `corp` profile";

      config = lib.mkIf config.modules.finicky.enable {
        assertions = [
          {
            assertion = pkgs.stdenv.hostPlatform.isDarwin;
            message = "modules.finicky is macOS-only.";
          }
          {
            assertion = config.modules.zen-browser.corpProfile.enable or false;
            message = "modules.finicky routes to Zen's `corp` profile; enable modules.zen-browser.corpProfile.";
          }
        ];

        # Finicky 4.2.2 resolves `profile` only for Chromium browsers, so Zen
        # profiles are chosen with explicit arguments: `open -n` starts a new
        # Zen process, which hands the URL to the running instance of that
        # profile or becomes it. Without a profile, links could land in
        # whichever Zen instance macOS picks. Don't also set `profile`: once
        # Finicky supports Firefox profiles it would add a second `-P`.
        # The opener is often empty (Finicky launched by LaunchServices), so
        # the sign-in URL shape is matched too.
        xdg.configFile."finicky.js".text = ''
          const zen = (profile) => (url) => ({
            name: "app.zen-browser.zen",
            appType: "bundleId",
            openInBackground: false,
            args: ["-n", "--args", "-P", profile, url.href],
          });

          export default {
            defaultBrowser: zen("default"),
            options: { checkForUpdates: false, hideIcon: true },
            handlers: [
              {
                match: (url, { opener }) =>
                  opener?.bundleId === "net.tunnelblick.tunnelblick" ||
                  (url.pathname === "/saml/redirect/" &&
                    (url.searchParams.get("RelayState") ?? "").startsWith("vpnauth~~")),
                browser: zen("corp"),
              },
            ],
          };
        '';
      };
    };
}
