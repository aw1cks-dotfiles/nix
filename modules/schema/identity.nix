{ lib, config, ... }:
let
  identityType = lib.types.submodule (
    { ... }:
    {
      options = {
        fullName = lib.mkOption {
          type = lib.types.singleLineStr;
          description = "Human display name for this identity.";
        };

        email = lib.mkOption {
          type = lib.types.singleLineStr;
          description = "Primary email address for this identity.";
        };

        username = lib.mkOption {
          type = lib.types.singleLineStr;
          description = "POSIX username for this identity.";
        };

        homeDirectory = lib.mkOption {
          type = lib.types.nullOr lib.types.singleLineStr;
          default = null;
          description = "Optional home directory override for this identity.";
        };

        authorizedKeys = lib.mkOption {
          type = lib.types.listOf lib.types.singleLineStr;
          default = [ ];
          description = "Public SSH authorized keys for this identity.";
        };

        passwordlessSudo = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Whether NixOS hosts whose facts name this identity let `wheel` use
            sudo without a password. Every key in `authorizedKeys` then gets
            root on those hosts.
          '';
        };

        network = {
          tailnetDomain = lib.mkOption {
            type = lib.types.nullOr lib.types.singleLineStr;
            default = null;
            example = "example.ts.net";
            description = ''
              Tailscale MagicDNS suffix of this identity's tailnet. For hosts
              whose facts name this identity, constructors derive
              `hostFacts.tailnetHost` as `<hostName>.<tailnetDomain>` unless
              the facts set it. Identities shared across machines on different
              tailnets should leave it null.
            '';
          };

          domains = lib.mkOption {
            type = lib.types.listOf lib.types.singleLineStr;
            default = [ ];
            example = [
              "lan.example.org"
              "example.org"
            ];
            description = ''
              DNS domains this identity's hosts live in, in lookup order. The
              tailnet domain is not repeated here.
            '';
          };

          ssh = {
            port = lib.mkOption {
              type = lib.types.port;
              default = 22;
              description = ''
                SSH port this network's hosts listen on. On hosts whose facts
                name this identity, NixOS sshd listens here and the SSH client
                config connects here, unless a host's facts set `sshPort`.
                nix-darwin hosts use 22, because macOS Remote Login is fixed
                there.
              '';
            };

            hosts = lib.mkOption {
              type = lib.types.attrsOf (
                lib.types.submodule {
                  options.port = lib.mkOption {
                    type = lib.types.nullOr lib.types.port;
                    default = null;
                    description = "SSH port of this host when it differs from `network.ssh.port`.";
                  };

                  options.estus = {
                    enable = lib.mkOption {
                      type = lib.types.bool;
                      default = true;
                      description = "Whether hosts running Estus target this host.";
                    };
                    python = lib.mkOption {
                      type = lib.types.nullOr lib.types.singleLineStr;
                      default = null;
                      description = "Absolute path to the host's Python 3 when it isn't Estus's default `/usr/bin/python3`.";
                    };
                    settings = lib.mkOption {
                      type = lib.types.attrsOf lib.types.anything;
                      default = { };
                      example = {
                        max_tier = "inspect";
                      };
                      description = "Extra keys for this host's `[targets.<name>]` table in the Estus config.";
                    };
                  };
                }
              );
              default = { };
              example = {
                nas.port = 22;
              };
              description = ''
                SSH hosts on this network that this flake does not configure,
                keyed by short name. Hosts that follow `network.ssh.port` need
                no entry.
              '';
            };
          };

          estus.allowedUnits = lib.mkOption {
            type = lib.types.listOf (lib.types.strMatching "[A-Za-z0-9_@.:-]{1,128}");
            default = [ ];
            example = [ "murmur.service" ];
            description = ''
              systemd units Estus's systemd tools may inspect, restart or signal
              on this network's NixOS hosts. Estus applies one allowlist to
              every target of a tool, so a unit listed here is allowed on every
              NixOS target that has it. Hosts can each contribute their own
              units; the lists merge. Estus accepts at most 32.
            '';
          };
        };
      };
    }
  );
in
{
  options.aw1cks = {
    identities = lib.mkOption {
      type = lib.types.lazyAttrsOf identityType;
      default = { };
      description = "Named registry of reusable public identities.";
    };

    identity.default = lib.mkOption {
      type = lib.types.str;
      default = "personal";
      description = "Name of the default selected identity in aw1cks.identities.";
    };

    identity.selected = lib.mkOption {
      type = identityType;
      readOnly = true;
      description = "Resolved default identity entry selected from aw1cks.identities.";
    };
  };

  config.aw1cks = {
    identities.personal = {
      fullName = lib.mkDefault "Alex Wicks";
      email = lib.mkDefault "alex@awicks.io";
      username = lib.mkDefault "alex";
      authorizedKeys = lib.mkDefault [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPwVACwmbdrPk3nYPxBxuhKnUvOy4eWn2CFgTG3iCXEK alex@desktop"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINGYXIhWcC1V+NetYoa+UPGKX/FcsZQLwxsp3KseIj+/ alex@mbp14"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJrYpgDNA0hK9t6DcrbKpshpEV5XFIoSpxG0hMF+Xk1t phone"
      ];
      passwordlessSudo = lib.mkDefault true;
      network = {
        tailnetDomain = lib.mkDefault "gentoo-boa.ts.net";
        domains = lib.mkDefault [
          "lp.awicks.io"
          "lf.awicks.io"
          "pub.awicks.io"
        ];
        ssh.port = lib.mkDefault 222;
      };
    };

    identity.selected =
      if builtins.hasAttr config.aw1cks.identity.default config.aw1cks.identities then
        config.aw1cks.identities.${config.aw1cks.identity.default}
      else
        throw "aw1cks.identity.default must reference an entry in aw1cks.identities.";
  };
}
