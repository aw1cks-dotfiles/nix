rec {
  hostFactsFor =
    {
      facts,
      target,
      name,
    }:
    if builtins.hasAttr name facts then
      facts.${name}
    else
      throw "configurations.${target}.${name}: missing entry in hosts/facts.nix.";

  roleModulesFor =
    { mappings, hostFacts }:
    mappings.base
    ++ builtins.concatLists (map (role: mappings.roles.${role} or [ ]) (hostFacts.roles or [ ]));

  validateRolesFor =
    {
      allMappings,
      hostFacts,
      target,
      name,
    }:
    let
      knownRoles = builtins.attrNames (
        builtins.foldl' (acc: mapping: acc // mapping.roles) { } (builtins.attrValues allMappings)
      );
      unknownRoles = builtins.filter (role: !(builtins.elem role knownRoles)) (hostFacts.roles or [ ]);
    in
    [
      {
        assertion = unknownRoles == [ ];
        message = "configurations.${target}.${name}: unknown role name(s) in hosts/facts.nix: ${builtins.concatStringsSep ", " unknownRoles}.";
      }
    ];

  targetAssertions =
    {
      name,
      target,
      system,
      hostFacts,
      extra ? [ ],
    }:
    [
      {
        assertion = hostFacts.system == system;
        message = "configurations.${target}.${name}: facts system ${hostFacts.system} does not match declared system ${system}.";
      }
      {
        assertion = hostFacts.kind == target;
        message = "configurations.${target}.${name}: facts kind must be ${target}, got ${hostFacts.kind}.";
      }
    ]
    ++ extra;

  mkAssertionModule = assertions: { inherit assertions; };

  constructorArgsFor =
    {
      hostFacts,
      identity,
      target,
    }:
    if target == "home-manager" then
      {
        extraSpecialArgs = { inherit hostFacts identity; };
      }
    else
      {
        specialArgs = { inherit hostFacts identity; };
      };

  # The machine name a facts entry stands for: `hostName`, else the
  # configuration name without any `user@` prefix or domain.
  hostNameFor =
    name: hostFacts:
    hostFacts.hostName or (builtins.elemAt (builtins.match "^([^@]+@)?([^.]+).*$" name) 1);

  # Facts derived from the selected identity. Explicit facts always win.
  # Identity-derived machine behaviour only applies when the facts name the
  # identity: a host that merely falls back to the default identity keeps the
  # library's neutral defaults.
  derivedFactsFor =
    {
      hostFacts,
      identity,
      hostName,
    }:
    let
      tailnetDomain = if hostFacts ? identity then identity.network.tailnetDomain else null;
    in
    hostFacts
    // (if hostName == null then { } else { inherit hostName; })
    // (
      if hostFacts ? tailnetHost || tailnetDomain == null || hostName == null then
        { }
      else
        { tailnetHost = "${hostName}.${tailnetDomain}"; }
    )
    // (
      if hostFacts ? sshPort then
        { }
      # macOS Remote Login always listens on 22.
      else if hostFacts.kind == "darwin" then
        { sshPort = 22; }
      else if hostFacts ? identity then
        { sshPort = identity.network.ssh.port; }
      else
        { }
    );

  configuredPkgsFor =
    {
      inputs,
      system,
      enableLix ? true,
    }:
    import inputs.nixpkgs {
      inherit system;
      config = {
        allowUnfree = true;
        allowUnfreePredicate = _: true;
        nvidia.acceptLicense = true;
      };
      overlays =
        (
          if enableLix then
            [
              (
                _final: prev:
                let
                  latestLix = prev.lixPackageSets.latest;
                in
                {
                  inherit (latestLix)
                    colmena
                    nix-eval-jobs
                    nix-fast-build
                    nixpkgs-review
                    ;
                  lix = latestLix.lix;
                  nix = latestLix.lix;
                }
              )
            ]
          else
            [ ]
        )
        ++ [
          (_final: _prev: {
            unstable = import inputs.nixpkgs-unstable {
              inherit system;
              config.allowUnfree = true;
            };
            # containerd 2.2.3+ and nerdctl 2.2.2+ are required by the shared
            # nerdctl module for EROFS snapshotter support. nixpkgs stable lags
            # significantly behind unstable for both; promote from unstable.
            containerd = _final.unstable.containerd;
            nerdctl = _final.unstable.nerdctl;
            # buildkit 0.25+ is required for nerdctl build with containerd worker.
            buildkit = _final.unstable.buildkit;
          })
          inputs.llm-agents.overlays.shared-nixpkgs
        ];
    };

  baseModulesFor =
    {
      inputs,
      config,
      target,
    }:
    {
      nixos = [
        inputs.disko.nixosModules.disko
        inputs.agenix.nixosModules.default
        config.aw1cks.modules.shared.nixpkgs
      ];
      nixosEmbedded = [ inputs.stylix.homeModules.stylix ];
      darwin = [
        inputs.agenix.darwinModules.default
        inputs.home-manager.darwinModules.home-manager
        config.aw1cks.modules.shared.nixpkgs
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
        }
      ];
      home = [
        inputs.agenix.homeManagerModules.default
        inputs.stylix.homeModules.stylix
        # Defines `programs.omp` for the shared AI module; inert unless enabled.
        inputs.oh-my-pi.homeManagerModules.default
      ];
      homeEmbedded = [
        inputs.stylix.homeModules.stylix
        inputs.oh-my-pi.homeManagerModules.default
      ];
    }
    .${target};

  mkHomeUserModule =
    {
      resolvedUser,
      resolvedHomeDirectory,
      imports ? [ ],
    }:
    {
      imports = imports;
      home.username = resolvedUser;
      home.homeDirectory = resolvedHomeDirectory;
    };

  defaultHomeDirectoryFor =
    {
      system ? null,
      target ? null,
      username,
    }:
    if target == "darwin" || (system != null && builtins.match ".*-darwin" system != null) then
      "/Users/${username}"
    else
      "/home/${username}";

  selectedIdentityFor =
    {
      config,
      hostFacts,
    }:
    let
      identityName = hostFacts.identity or config.aw1cks.identity.default;
    in
    if builtins.hasAttr identityName config.aw1cks.identities then
      config.aw1cks.identities.${identityName}
    else
      throw "aw1cks identity '${identityName}' is not defined in aw1cks.identities.";

  resolvedHomeDirectoryFor =
    {
      hostFacts,
      identity,
      system ? null,
      target ? null,
    }:
    if hostFacts ? homeDirectory then
      hostFacts.homeDirectory
    else if identity.homeDirectory != null then
      identity.homeDirectory
    else
      defaultHomeDirectoryFor {
        inherit system target;
        username = identity.username;
      };
}
