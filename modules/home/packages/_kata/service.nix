{
  config,
  lib,
  pkgs,
  options,
  ...
}:
let
  cfg = config.services.kata;
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;
  connectionFor =
    stateDirectory:
    import ./connection.nix {
      inherit stateDirectory isLinux;
    };
  # sun_path holds 108 bytes on Linux and 104 on Darwin, including the NUL.
  # Darwin's native socket name adds a 12-hex storage hash below the runtime dir.
  socketPathFits =
    path:
    let
      connection = connectionFor path;
      longest =
        if isLinux then
          connection.socketPath
        else
          "${connection.runtimeDirectory}/kata/000000000000/daemon.sock";
    in
    builtins.stringLength longest < (if isLinux then 108 else 104);
  mutablePath =
    path:
    lib.hasPrefix "/" path
    && path != "/"
    && path != builtins.storeDir
    && !(lib.hasPrefix "${builtins.storeDir}/" path)
    && !(builtins.elem ".." (lib.splitString "/" path))
    && socketPathFits path;
  connection = connectionFor cfg.stateDirectory;
  webAddress = if cfg.listenAddress == "::1" then "[::1]" else cfg.listenAddress;
  webListen = "${webAddress}:${toString cfg.port}";
  clientEnvironment = connection.environment;
  client = pkgs.writeShellScriptBin "kata" ''
    ${lib.toShellVars clientEnvironment}
    export ${lib.concatStringsSep " " (builtins.attrNames clientEnvironment)}
    exec ${lib.escapeShellArg (lib.getExe cfg.package)} "$@"
  '';
  serviceEnvironment =
    clientEnvironment
    // {
      HOME = config.home.homeDirectory;
      KATA_SERVER = "";
      KATA_WEB_LISTEN = webListen;
      KATA_AUTOSTART_IDLE_TIMEOUT = "0";
      KATA_MCP_ENABLED = "false";
    }
    // lib.optionalAttrs isDarwin {
      # Keeps the native socket out of the shared TMPDIR fallback.
      XDG_RUNTIME_DIR = connection.runtimeDirectory;
    };
  # Lifecycle ownership lives in Kata's own config.toml: Linux adopts the systemd
  # socket, Darwin clients wait for launchd instead of starting a replacement.
  prepareState = lib.escapeShellArgs (
    [
      (lib.getExe pkgs.python3)
      "${./prepare-state.py}"
      "--state"
      cfg.stateDirectory
    ]
    ++ (
      if isLinux then
        [
          "--config"
          ''socket_activation="systemd"''
        ]
      else
        [
          "--config"
          "autostart=false"
          "--log"
        ]
    )
  );
  runner = pkgs.writeShellApplication {
    name = "kata-daemon-managed";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      umask 077
      ${lib.concatStringsSep "\n" (
        lib.mapAttrsToList (key: value: "export ${key}=${lib.escapeShellArg value}") serviceEnvironment
      )}
      # API listener overrides conflict with socket activation or move the
      # native Unix socket to TCP.
      unset KATA_LISTEN PORT
      export PATH=${
        lib.escapeShellArg (
          lib.makeBinPath [
            config.home.profileDirectory
            pkgs.coreutils
          ]
        )
      }:"$PATH"
      ${prepareState}
      ${lib.optionalString isDarwin ''
        exec >>${lib.escapeShellArg "${cfg.stateDirectory}/daemon.log"} 2>&1
      ''}
      # exec keeps the PID that systemd's LISTEN_PID names.
      exec ${
        lib.escapeShellArgs [
          (lib.getExe cfg.package)
          "daemon"
          "start"
          "--foreground"
        ]
      }
    '';
  };
  # Keep the unit stable across rebuilds: upgrading a database-owning daemon
  # requires an explicit stop, backup, and restart rather than an implicit switch.
  runnerPath = "${config.home.profileDirectory}/bin/kata-daemon-managed";
in
{
  options.services.kata = {
    enable = lib.mkEnableOption "the independent managed local Kata daemon";
    package = lib.mkOption {
      type = lib.types.package;
      default = import ./package.nix { inherit pkgs; };
      defaultText = lib.literalExpression "import ./package.nix { inherit pkgs; }";
      description = "Native Kata package used by the daemon and shared clients.";
    };
    stateDirectory = lib.mkOption {
      type = lib.types.addCheck lib.types.str mutablePath;
      default = "${config.xdg.stateHome}/kata";
      defaultText = lib.literalExpression ''config.xdg.stateHome + "/kata"'';
      description = "Absolute mutable private state directory outside the Nix store, without parent components, short enough for its API socket path. Preserved when disabled.";
    };
    listenAddress = lib.mkOption {
      type = lib.types.enum [
        "127.0.0.1"
        "::1"
      ];
      default = "127.0.0.1";
      description = "Loopback-only address of the browser (web UI) listener. The API uses a Unix socket.";
    };
    port = lib.mkOption {
      type = lib.types.addCheck lib.types.port (port: port > 0);
      default = 7777;
      description = "Fixed TCP port of the browser (web UI) listener (not zero).";
    };
    autostart = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "At user login, listen on the activation socket (Linux) or start the daemon (Darwin); when false, retain the units for explicit starts.";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable (
      {
        assertions = [
          {
            assertion = isDarwin || isLinux;
            message = "services.kata supports only Darwin launchd and Linux systemd user services.";
          }
          {
            assertion = !isDarwin || config.launchd.enable;
            message = "services.kata requires launchd.enable on Darwin.";
          }
        ];
        home.packages = [
          client
          runner
        ];
        home.sessionVariables = clientEnvironment;
        # Apply lifecycle ownership before any new client can start or replace
        # a daemon, even while the service itself is stopped.
        home.activation.prepareKataState =
          lib.hm.dag.entryBetween [ "setupLaunchAgents" "reloadSystemd" ] [ "writeBoundary" ]
            ''
              run ${prepareState}
            '';
      }
      // lib.optionalAttrs (lib.hasAttrByPath [ "modules" "tern" "environment" ] options) {
        # Do not require Tern, enable it, or supervise its kata plugin worker.
        modules.tern.environment = clientEnvironment;
      }
    ))
    (lib.mkIf (cfg.enable && isDarwin) {
      # Kata adopts systemd sockets only; launchd keeps the native socket daemon up.
      launchd.agents.kata-managed = {
        enable = true;
        config = {
          ProgramArguments = [ runnerPath ];
          RunAtLoad = cfg.autostart;
          KeepAlive = {
            AfterInitialDemand = true;
            SuccessfulExit = false;
          };
          ThrottleInterval = 5;
          Umask = 63;
          ExitTimeOut = 45;
        };
      };
    })
    (lib.mkIf (cfg.enable && isLinux) {
      systemd.user.sockets.kata-managed = {
        Unit.Description = "Kata managed API socket";
        Socket = {
          ListenStream = connection.socketPath;
          SocketMode = "0600";
          DirectoryMode = "0700";
          Accept = false;
        };
        Install.WantedBy = lib.optional cfg.autostart "sockets.target";
      };
      systemd.user.services.kata-managed = {
        Unit = {
          Description = "Kata managed local daemon";
          Requires = [ "kata-managed.socket" ];
          After = [ "kata-managed.socket" ];
          X-SwitchMethod = "keep-old";
        };
        Service = {
          Type = "simple";
          ExecStart = lib.escapeShellArg runnerPath;
          Restart = "on-failure";
          RestartSec = 5;
          TimeoutStopSec = 45;
          UMask = "0077";
          StandardOutput = "journal";
          StandardError = "journal";
        };
      };
    })
  ];
}
