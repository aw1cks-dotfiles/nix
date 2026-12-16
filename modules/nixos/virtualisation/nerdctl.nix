{ ... }:

{
  aw1cks.modules.nixos.nerdctl =
    {
      lib,
      config,
      pkgs,
      ...
    }:
    let
      nerdctlBin = "${pkgs.nerdctl}/bin/nerdctl";
      containerdSock = "unix:///run/containerd/containerd.sock";

      # nerdctl's rootless detection is purely UID-based and cannot be turned
      # off, so non-root users run it through sudo (NOPASSWD rule below).
      nerdctlWrapper = pkgs.writeShellScriptBin "nerdctl" ''
        if [ "$(id -u)" -eq 0 ]; then
          exec ${nerdctlBin} "$@"
        else
          exec sudo -E ${nerdctlBin} "$@"
        fi
      '';

      dockerWrapper = pkgs.writeShellScriptBin "docker" ''
        exec ${nerdctlWrapper}/bin/nerdctl "$@"
      '';
    in
    {
      boot.kernelModules = [ "erofs" ];

      boot.binfmt = {
        emulatedSystems = [ "aarch64-linux" ];
        # Required for emulators to work inside containers (sets the 'F' flag).
        preferStaticEmulators = true;
      };

      # System containerd with the EROFS snapshotter and differ. nerdctl talks
      # to containerd directly (like `ctr`), so the mount manager is invoked;
      # Docker/moby calls mount.All() and bypasses it. Needs a recent
      # containerd, erofs-utils (--sort=none) and the erofs kernel module.
      virtualisation.containerd = {
        enable = true;
        settings = {
          version = 2;
          plugins = {
            "io.containerd.snapshotter.v1.erofs" = {
              ovl_mount_options = [ ];
            };
            # EROFS differ converts OCI layers directly to EROFS blobs; fall
            # back to the walking differ.
            "io.containerd.service.v1.diff-service".default = [
              "erofs"
              "walking"
            ];
            # Avoid reordering tar data.
            "io.containerd.differ.v1.erofs".mkfs_options = [
              "-T0"
              "--mkfs-time"
              "--sort=none"
            ];
          };
        };
      };

      # The nixpkgs containerd module has a fixed PATH; the EROFS differ skips
      # itself at startup unless mkfs.erofs is on it.
      systemd.services.containerd.path = [ pkgs.erofs-utils ];

      # The nixpkgs containerd module creates the socket as root:root 0660;
      # hand it to wheel so the sudoers rule can reach it. ExecStartPost runs
      # after readiness (Type=notify), so the socket exists.
      systemd.services.containerd.serviceConfig.ExecStartPost =
        "${pkgs.coreutils}/bin/chgrp wheel /run/containerd/containerd.sock";

      # BuildKit with the containerd worker shares containerd's image store, so
      # `nerdctl build` output is immediately available to `nerdctl run`. The
      # namespace must match nerdctl's default.
      systemd.services.buildkitd = {
        description = "BuildKit daemon (containerd worker)";
        wantedBy = [ "multi-user.target" ];
        after = [ "containerd.service" ];
        requires = [ "containerd.service" ];
        serviceConfig = {
          ExecStart = "${pkgs.buildkit}/bin/buildkitd --config=/etc/buildkit/buildkitd.toml";
          Delegate = "yes";
          KillMode = "process";
          Type = "notify";
          Restart = "always";
          RestartSec = "10";
        };
      };

      environment.etc."buildkit/buildkitd.toml".text = ''
        [worker.oci]
          enabled = false

        [worker.containerd]
          enabled = true
          namespace = "default"
          snapshotter = "erofs"
      '';

      # Pre-seed nerdctl's default "bridge" network at the path it manages
      # (/etc/cni/net.d/nerdctl-bridge.conflist). It finds the read-only file
      # and skips generating its own, whose firewall and tuning plugins need
      # iptables and conflict with the host nftables firewall. Masquerading is
      # done by the bridge plugin's ipMasq. nerdctlID = sha256("bridge").
      environment.etc."cni/net.d/nerdctl-bridge.conflist".text = builtins.toJSON {
        cniVersion = "1.0.0";
        name = "bridge";
        nerdctlID = "17f29b073143d8cd97b5bbe492bdeffec1c5fee55cc1fe2112c8b9335f8b6121";
        nerdctlLabels = {
          "nerdctl/default-network" = "true";
        };
        plugins = [
          {
            type = "bridge";
            bridge = "nerdctl0";
            isGateway = true;
            ipMasq = true;
            hairpinMode = true;
            ipam = {
              type = "host-local";
              ranges = [
                [
                  {
                    subnet = "172.20.0.0/16";
                    gateway = "172.20.0.1";
                  }
                ]
              ];
              routes = [ { dst = "0.0.0.0/0"; } ];
            };
          }
          {
            type = "portmap";
            capabilities = {
              portMappings = true;
            };
          }
        ];
      };

      # System-wide nerdctl config for the root process started by the sudo
      # wrapper (NERDCTL_TOML is forwarded by `sudo -E`).
      environment.etc."nerdctl/nerdctl.toml".text = ''
        address     = "${containerdSock}"
        namespace   = "default"
        snapshotter = "erofs"
      '';

      environment.variables.NERDCTL_TOML = "/etc/nerdctl/nerdctl.toml";

      # Passwordless sudo for the wrapper above; SETENV lets `sudo -E` forward
      # NERDCTL_TOML.
      security.sudo.extraRules = [
        {
          groups = [ "wheel" ];
          commands = [
            {
              command = nerdctlBin;
              options = [
                "NOPASSWD"
                "SETENV"
              ];
            }
          ];
        }
      ];

      environment.systemPackages = [
        nerdctlWrapper
        dockerWrapper
        pkgs.crun
        pkgs.erofs-utils
        pkgs.nftables
      ];
    };
}
