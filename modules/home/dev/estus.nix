# Estus for the identity's network: imports the upstream Home Manager module
# and, when `programs.estus.enable` is set on a host whose facts name an
# identity, targets every other NixOS host naming it plus the network's
# `ssh.hosts` registry. Reads only facts and identities, never other hosts'
# evaluated configurations.
{ config, inputs, ... }:
let
  flakeConfig = config;
  xlib = import ../../constructors/_lib.nix;

  catalogRoot = "${inputs.estus}/catalog";
  catalog = builtins.fromJSON (builtins.readFile "${catalogRoot}/catalog.json");
  authorityOf =
    name:
    (builtins.fromTOML (builtins.readFile "${catalogRoot}/${catalog.tools.${name}.definition}"))
    .tools.${name}.authority or "automation";

  # Every reviewed production tool that needs no site policy. Laboratory-only
  # tools are never selected.
  policyFreeTools = builtins.filter (
    name:
    catalog.tools.${name}.qualification == "site_policy_template"
    && !catalog.tools.${name}.policy_required
  ) (builtins.attrNames catalog.tools);

  # Systemd tools that need an allowlist of units, which the identity's
  # `network.estus.allowedUnits` supplies. `change_systemd_unit_file` is left
  # out: unit files on NixOS live in a read-only /etc/systemd/system.
  systemdTools = [
    "observe_systemd_unit"
    "observe_systemd_unit_dependencies"
    "inspect_systemd_unit_config"
    "preview_systemd_service"
    "change_systemd_unit"
    "change_systemd_runtime_limits"
    "change_systemd_signal"
  ];

  nixosPython = "/run/current-system/sw/bin/python3";
  nixosSudo = "/run/wrappers/bin/sudo";
in
{
  aw1cks.modules.home.estus =
    # `identity` and `hostFacts` come from the constructors' special args; a
    # bare Home Manager evaluation without them leaves this module inert.
    {
      config,
      lib,
      pkgs,
      ...
    }@args:
    let
      cfg = config.programs.estus;
      hostFacts = args.hostFacts or { };
      # Only hosts whose facts name an identity take on its network.
      identity = if hostFacts ? identity then args.identity or null else null;
      ownHostName = hostFacts.hostName or null;

      # Other NixOS hosts naming the same identity, keyed by machine name.
      nixosHosts =
        if identity == null then
          { }
        else
          lib.mapAttrs' (name: facts: lib.nameValuePair (xlib.hostNameFor name facts) name) (
            lib.filterAttrs (
              name: facts:
              facts.kind == "nixos"
              && (facts.identity or null) == hostFacts.identity
              && xlib.hostNameFor name facts != ownHostName
            ) flakeConfig.aw1cks.hostFacts
          );

      registryHosts =
        if identity == null then
          { }
        else
          lib.filterAttrs (_: host: host.estus.enable) identity.network.ssh.hosts;

      # One allowlist for the whole network: Estus applies a tool's
      # constraints to every target of that tool.
      units = if identity == null then [ ] else identity.network.estus.allowedUnits;
      selectedSystemdTools = lib.optionals (units != [ ] && nixosHosts != { }) systemdTools;
      selected = policyFreeTools ++ selectedSystemdTools;

      nixosRoutes = lib.mapAttrs (name: _: {
        destination = name;
        python = nixosPython;
      }) nixosHosts;
      registryRoutes = lib.mapAttrs (
        name: host:
        {
          destination = name;
        }
        // lib.optionalAttrs (host.estus.python != null) { inherit (host.estus) python; }
      ) registryHosts;

      # The catalog authority's replacement OpenSSH config: the shared client
      # config when this identity has one, so names and ports resolve the same.
      sshConfigFile =
        if config.programs.ssh.enable then
          config.home.file.".ssh/config".source
        else
          pkgs.writeText "estus-catalog-ssh-config" "";
    in
    {
      imports = [ inputs.estus.homeModules.default ];

      config = lib.mkIf (cfg.enable && (nixosHosts != { } || registryHosts != { })) {
        assertions = [
          {
            # Estus rejects a longer list when it loads the config.
            assertion = lib.length units <= 32;
            message = "Estus accepts at most 32 allowed units; network.estus.allowedUnits lists ${toString (lib.length units)}.";
          }
        ];

        programs.estus.settings = {
          capabilities = {
            named = lib.mkDefault true;
            # Calls through a named automation authority (the catalog route
            # below). Without a `[targets.<name>.sudo]` route this does not
            # publish `exec_sudo`.
            sudo = lib.mkDefault (nixosHosts != { });
          };
          selection.allow = selected;

          targets =
            lib.mapAttrs (name: _: { ssh_host = name; }) nixosHosts
            // lib.mapAttrs (name: host: { ssh_host = name; } // host.estus.settings) registryHosts;

          automation = {
            targets = nixosRoutes // registryRoutes;
            # Privileged catalog tools run as root through sudo. NixOS keeps
            # sudo in its wrapper directory, so only NixOS hosts get this
            # route; registry hosts get the ordinary tools.
            authorities.catalog = lib.mkIf (nixosHosts != { }) {
              ssh_config_file = sshConfigFile;
              become = {
                method = "sudo";
                user = "root";
                executable = nixosSudo;
              };
              targets = nixosRoutes;
            };
          };

          # Catalog-authority tools run only where that route exists; the
          # systemd tools act only on the network's allowed units.
          tools =
            lib.recursiveUpdate
              (lib.genAttrs (builtins.filter (name: authorityOf name == "automation:catalog") selected) (_: {
                targets = lib.attrNames nixosHosts;
              }))
              (
                lib.genAttrs selectedSystemdTools (_: {
                  constraints.allowed_units = units;
                })
              );
        };
      };
    };
}
