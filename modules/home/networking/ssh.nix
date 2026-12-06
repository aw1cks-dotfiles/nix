# Opinionated SSH client config for the selected identity's network: bare
# host names resolve through the network's domains, and every host on them
# uses the network's SSH port unless facts or the host registry say otherwise.
# Inert for identities without a tailnet or domains.
{ config, ... }:
let
  flakeConfig = config;
  xlib = import ../../constructors/_lib.nix;
in
{
  aw1cks.modules.home.ssh =
    {
      config,
      lib,
      pkgs,
      identity,
      hostFacts,
      ...
    }:
    let
      inherit (identity) network;

      # Tailnet first: MagicDNS answers only for tailnet members, so a member
      # keeps one name and a direct path wherever this machine is, and other
      # hosts fall through to the network's own domains.
      domains = lib.optional (network.tailnetDomain != null) network.tailnetDomain ++ network.domains;

      # This flake's NixOS and nix-darwin hosts naming the same identity, with
      # ports derived exactly as their own constructors derive them. Home
      # Manager entries don't run sshd, so they never decide a port.
      flakePorts =
        lib.mapAttrs'
          (
            name: facts:
            let
              hostName = xlib.hostNameFor name facts;
            in
            lib.nameValuePair hostName
              (xlib.derivedFactsFor {
                hostFacts = facts;
                inherit identity hostName;
              }).sshPort
          )
          (
            lib.filterAttrs (
              _: facts: facts.kind != "home-manager" && (facts.identity or null) == hostFacts.identity
            ) flakeConfig.aw1cks.hostFacts
          );

      registryPorts = lib.mapAttrs (
        _: host: if host.port == null then network.ssh.port else host.port
      ) network.ssh.hosts;

      exceptions = lib.filterAttrs (_: port: port != network.ssh.port) (flakePorts // registryPorts);

      # A bare name and its canonical forms, since `Host` lines match whichever
      # name ssh is evaluating.
      namesOf = name: [ name ] ++ map (domain: "${name}.${domain}") domains;
      manualConfig = config.modules.ssh.manualConfig;
    in
    {
      options.modules.ssh.manualConfig = lib.mkOption {
        type = lib.types.lines;
        default = "";
        example = ''
          Host nas
            HostName 192.0.2.10
            Port 22
        '';
        description = ''
          Raw ssh_config for anything the network model doesn't describe:
          hosts outside the network domains, per-host options, or a different
          port. It is included before the generated blocks, so its values win
          (ssh keeps the first value it reads). Unmanaged per-machine
          entries can go in {file}`~/.ssh/config.local`, which is read first.
        '';
      };

      # Only hosts whose facts name their identity take on its network.
      config = lib.mkIf (hostFacts ? identity && domains != [ ]) {
        programs.ssh = {
          enable = true;
          enableDefaultConfig = false;

          # Defaults, so a host can override any of them.
          extraOptionOverrides = lib.mapAttrs (_: lib.mkDefault) {
            CanonicalizeHostname = "yes";
            CanonicalDomains = lib.concatStringsSep " " domains;
            # Only bare names; anything with a dot is already a full name.
            CanonicalizeMaxDots = "0";
            CanonicalizeFallbackLocal = "yes";
          };

          # Read before the generated blocks, so their values win: unmanaged
          # local entries first, then `modules.ssh.manualConfig`.
          includes = [
            "config.local"
          ]
          ++ lib.optional (manualConfig != "") "${pkgs.writeText "ssh-config-manual" manualConfig}";
          settings =
            lib.mapAttrs' (
              name: port:
              lib.nameValuePair "port-${name}" (
                lib.hm.dag.entryBefore [ "network" ] {
                  header = "Host ${lib.concatStringsSep " " (namesOf name)}";
                  Port = port;
                }
              )
            ) exceptions
            // {
              network = {
                header = "Host ${lib.concatMapStringsSep " " (domain: "*.${domain}") domains}";
                Port = network.ssh.port;
                ServerAliveInterval = 60;
                ServerAliveCountMax = 5;
                StrictHostKeyChecking = "accept-new";
                # Bounds a stall on a tarpit or a dropped port.
                ConnectTimeout = 10;
              };
            };
        };
      };
    };
}
