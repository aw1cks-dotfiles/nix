{
  inputs,
  lib,
  pkgs,
  ternModule,
  fixtureModules ? [ ],
}:
let
  mkFixture =
    extraModules:
    inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        ternModule
        {
          home.username = "tern-check";
          home.homeDirectory = "/build/tern-check";
          home.stateVersion = "25.05";
          modules.tern = {
            enable = true;
            package = null;
            executable = "/opt/tern/bin/tern";
          };
          services.tern = {
            daemon.enable = pkgs.stdenv.hostPlatform.isLinux;
            remote.enable = true;
          };
        }
      ]
      ++ extraModules;
    };
  fixture = mkFixture fixtureModules;
  terminfoBucket = if pkgs.stdenv.hostPlatform.isDarwin then "78" else "x";
  terminfo = fixture.config.home.file.".terminfo/${terminfoBucket}/xterm-kitty";
  # Force native HM option/unit/file generation without building a host closure
  # or requiring a proprietary upstream Tern download in CI.
  evaluated = builtins.unsafeDiscardStringContext fixture.activationPackage.drvPath;
  rejected =
    module:
    !(builtins.tryEval
      (fixture.extendModules { modules = [ module ]; }).config.home.activationPackage.drvPath
    ).success;
  migrationGuard = pkgs.writeShellScript "tern-migration-guard" fixture.config.home.activation.checkTernSupervisors.data;
  unsafeNames = [
    ""
    "."
    ".."
    "../escape"
    "/absolute"
    "nested/name"
    "with space"
    "line\nbreak"
  ];
  invalidAssetNames = lib.concatMap (name: [
    { modules.tern.themes.${name}.source = ./checks.nix; }
    { modules.tern.plugins.${name}.enable = false; }
  ]) unsafeNames;
  invalidPluginNames = map (name: { modules.tern.plugins.${name}.enable = false; }) [
    "tern"
    "Uppercase"
    "with_underscore"
    (lib.concatStrings (lib.replicate 33 "a"))
  ];
  reservedThemeNames = map (name: { modules.tern.themes.${name}.source = ./checks.nix; }) [
    "nix-managed-dark"
    "nix-managed-light"
  ];
  invalidPalettes =
    lib.concatMap
      (
        field:
        map
          (count: {
            modules.tern.theme.palette.${field} = lib.replicate count "#123456";
          })
          [
            0
            7
            9
          ]
      )
      [
        "ansi"
        "brights"
      ];
  disabledPluginFixture = fixture.extendModules {
    modules = [
      {
        modules.tern.plugins.disabled-malformed = {
          enable = false;
          # A regular Nix file is deliberately not a plugin source directory.
          source = ./checks.nix;
        };
      }
    ];
  };
  systemdServices = fixture.config.systemd.user.services;
  noAutostartServices =
    (mkFixture (
      fixtureModules
      ++ [
        {
          services.tern.daemon.autostart = false;
        }
      ]
    )).config.systemd.user.services;
in
assert rejected { services.tern.remote.relay.enable = true; };
assert !pkgs.stdenv.hostPlatform.isDarwin || rejected { services.tern.daemon.enable = true; };
assert rejected { modules.tern.socket = "/${lib.concatStrings (lib.replicate 108 "x")}"; };
assert lib.all rejected (
  invalidAssetNames ++ invalidPluginNames ++ reservedThemeNames ++ invalidPalettes
);
assert builtins.isString disabledPluginFixture.config.home.activationPackage.drvPath;
assert
  !(builtins.hasAttr "${lib.removePrefix "${fixture.config.home.homeDirectory}/" fixture.config.modules.tern.configDirectory}/plugins/disabled-malformed.path" disabledPluginFixture.config.home.file);
assert
  !pkgs.stdenv.hostPlatform.isLinux
  || (
    systemdServices.tern-daemon-managed.Unit.After == [ "graphical-session.target" ]
    && systemdServices.tern-daemon-managed.Unit.PartOf == [ "graphical-session.target" ]
    && systemdServices.tern-daemon-managed.Install.WantedBy == [ "graphical-session.target" ]
    && noAutostartServices.tern-daemon-managed.Install.WantedBy == [ ]
    && !(builtins.hasAttr "After" systemdServices.tern-remote-managed.Unit)
    && !(builtins.hasAttr "PartOf" systemdServices.tern-remote-managed.Unit)
    && systemdServices.tern-remote-managed.Install.WantedBy == [ "default.target" ]
  );
pkgs.runCommand "tern-settings-checks"
  {
    nativeBuildInputs = [
      pkgs.ncurses
      pkgs.python3
    ];
    passthru = { inherit fixture mkFixture; };
    evaluatedHome = evaluated;
  }
  ''
    install -Dm644 ${terminfo.source} "$TMPDIR/home/${terminfo.target}"
    colors=$(env -u TERMINFO -u TERMINFO_DIRS HOME="$TMPDIR/home" TERM=xterm-kitty tput colors)
    test "$colors" = 256

    export PYTHONDONTWRITEBYTECODE=1
    python3 -m unittest discover -s ${./.} -p 'test_*.py' -v
    ${lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
      if XDG_RUNTIME_DIR="$TMPDIR/no-user-manager" ${pkgs.bash}/bin/bash ${migrationGuard}; then
        echo "Tern supervisor inspection must fail closed without a user manager" >&2
        exit 1
      fi
    ''}
    printf '%s\n' "$evaluatedHome" > "$out"
  ''
