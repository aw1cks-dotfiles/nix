{
  lib,
  config,
  inputs,
  ...
}:
let
  xlib = import ./_lib.nix;
  facts = config.aw1cks.hostFacts;
  roleMappings = config.aw1cks.roles.nixos;
  homeRoleMappings = config.aw1cks.roles.home;
in
{
  options.configurations.nixos = lib.mkOption {
    type = lib.types.lazyAttrsOf (
      lib.types.submodule {
        options = {
          module = lib.mkOption {
            type = lib.types.deferredModule;
            description = "The NixOS module for this configuration.";
          };
          system = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "Optional system string, e.g. x86_64-linux or aarch64-linux. Defaults from host facts when omitted.";
          };
          user = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "User name for embedded Home Manager configuration.";
          };
          homeDirectory = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "Home directory for the primary NixOS user and embedded Home Manager config.";
          };
          home = lib.mkOption {
            type = lib.types.nullOr lib.types.deferredModule;
            default = null;
            description = "Optional Home Manager configuration to embed via the HM NixOS module.";
          };
        };
      }
    );
    default = { };
  };

  config.flake.nixosConfigurations = lib.mapAttrs (
    name:
    {
      module,
      system ? null,
      user ? null,
      homeDirectory ? null,
      home ? null,
    }:
    let
      factsEntry = xlib.hostFactsFor {
        inherit facts name;
        target = "nixos";
      };
      identity = xlib.selectedIdentityFor {
        inherit config;
        hostFacts = factsEntry;
      };
      hostFacts = xlib.derivedFactsFor {
        hostFacts = factsEntry;
        inherit identity;
        hostName = factsEntry.hostName or name;
      };
      resolvedSystem = if system != null then system else hostFacts.system;
      resolvedUser = if user != null then user else hostFacts.user or identity.username;
      resolvedHomeDirectory =
        if homeDirectory != null then
          homeDirectory
        else
          xlib.resolvedHomeDirectoryFor {
            inherit hostFacts identity;
            system = resolvedSystem;
            target = "nixos";
          };
    in
    lib.nixosSystem {
      system = null;
      specialArgs =
        (xlib.constructorArgsFor {
          inherit hostFacts identity;
          target = "nixos";
        }).specialArgs
        // {
          inherit
            resolvedUser
            resolvedHomeDirectory
            ;
        };
      modules = [
        (xlib.mkAssertionModule (
          xlib.targetAssertions {
            inherit name hostFacts;
            system = resolvedSystem;
            target = "nixos";
            extra =
              xlib.validateRolesFor {
                allMappings = config.aw1cks.roles;
                inherit hostFacts name;
                target = "nixos";
              }
              ++ [
                {
                  assertion = resolvedUser != null;
                  message = "configurations.nixos.${name}: resolved identity username is required for NixOS hosts.";
                }
                {
                  assertion = resolvedHomeDirectory != null;
                  message = "configurations.nixos.${name}: resolved identity homeDirectory is required for NixOS hosts.";
                }
              ];
          }
        ))
        inputs.nixpkgs.nixosModules.readOnlyPkgs
        {
          nixpkgs.pkgs = xlib.configuredPkgsFor {
            inherit inputs;
            system = resolvedSystem;
          };
        }
      ]
      ++ xlib.roleModulesFor {
        mappings = roleMappings;
        inherit hostFacts;
      }
      ++ xlib.baseModulesFor {
        inherit inputs config;
        target = "nixos";
      }
      ++ [
        config.aw1cks.modules.nixos.user
        module
        {
          networking.hostName = lib.mkDefault (hostFacts.hostName or name);
          # The network's SSH port, so clients need no per-host port config.
          services.openssh.ports = lib.mkIf (hostFacts ? sshPort) (lib.mkDefault [ hostFacts.sshPort ]);
        }
        (lib.mkIf (resolvedUser != null) {
          nix.settings.trusted-users = lib.mkAfter [ resolvedUser ];
        })
      ]
      ++ lib.optionals (home != null && resolvedUser != null && resolvedHomeDirectory != null) [
        config.aw1cks.modules.nixos-home-manager.default
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.extraSpecialArgs = { inherit hostFacts identity; };
          home-manager.users.${resolvedUser} = xlib.mkHomeUserModule {
            inherit resolvedUser resolvedHomeDirectory;
            imports =
              xlib.roleModulesFor {
                mappings = homeRoleMappings;
                inherit hostFacts;
              }
              ++ xlib.baseModulesFor {
                inherit inputs config;
                target = "homeEmbedded";
              }
              ++ [ home ];
          };
        }
      ];
    }
  ) config.configurations.nixos;
}
