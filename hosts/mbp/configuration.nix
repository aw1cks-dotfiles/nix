{ config, ... }:
{
  configurations.darwin.mbp = {
    module = {
      imports = [
        config.aw1cks.modules.darwin.tailscale-app
        config.aw1cks.modules.darwin.linux-builder
      ];
      services.tailscale-app.enable = true;
      # Pairs with the Home Manager `modules.finicky.enable` below.
      homebrew.casks = [ "finicky" ];
      nix.linux-builder.config = { lib, ... }: {
        # Merge with upstream's forced list without replacing the daemon key.
        services.openssh.authorizedKeysFiles = lib.mkForce [
          "/etc/ssh/authorized_keys.d/%u"
        ];
        users.users.builder.openssh.authorizedKeys.keys = config.aw1cks.identity.selected.authorizedKeys;
      };
      system.stateVersion = 6;
    };
    home = {
      imports = [
        config.aw1cks.modules.home.tailscale-serve
        config.aw1cks.modules.home.finicky
        config.aw1cks.modules.home.kata
        config.aw1cks.modules.home.colima
        config.aw1cks.modules.home.colimabar
        config.aw1cks.modules.home.abkit
        config.aw1cks.modules.home.ovnfs
      ];
      home.stateVersion = "25.11";
      modules.mpv.upscaling.enable = true;
      modules.finicky.enable = true;
      modules.zen-browser.corpProfile.enable = true;
      # Entries the network model doesn't describe.
      modules.ssh.manualConfig = ''
        Host desktop
          ForwardAgent yes

        Host nas
          HostName 192.168.74.186
          Port 22
          User alex
          IdentityFile ~/.ssh/id_ed25519
          IdentitiesOnly yes

        Host *
          StrictHostKeyChecking accept-new
          VisualHostKey yes
      '';
      # Also canonicalize names with up to three dots.
      programs.ssh.extraOptionOverrides.CanonicalizeMaxDots = "3";
      # Targets the other personal NixOS hosts; see modules/home/dev/estus.nix.
      programs.estus.enable = true;
      modules.ai.omp = {
        storage = "xdg";
        settings = {
          composer = {
            shape = "borderless";
            tokenRate = false;
          };
          display = {
            cacheMissMarker = true;
            showTurnTime = true;
            showTokenUsage = true;
            pinnedAgents = "full";
            shimmer = "kitt";
            subagentLivePreview = true;
          };
          statusLine = {
            preset = "nerd";
            contextLine = "embedded";
            separator = "none";
            transparent = true;
          };
          symbolPreset = "nerd";
          task.showResolvedModelBadge = true;
          tui = {
            imeSafeCursor = true;
            resizeScrollback = "rebuild";
            titleSpinner = "pulse";
          };
          modelRoles.judge = "openrouter/perplexity/pplx-decider-v1.3:free";
          retry.fallbackChains.judge = [
            "openrouter/liquid/d1.3-ultra"
            "openrouter/baseten/elephant-1"
          ];
        };
      };
      modules.colima = {
        enable = true;
        mounts = [
          {
            location = "~/Documents/git";
            writable = true;
          }
        ];
      };
      modules.colimabar.enable = true;
      modules.learnharness.enable = true;
      modules.abkit.enable = true;
      modules.ovnfs.enable = true;
      modules.tern = {
        enable = true;
        settings = {
          agents.keep_tui = [
            "claude"
            "codex"
            "copilot"
          ];
          composer_text = "Markdown";
          cursor = {
            pulse = "ripple";
            smooth_blink = true;
            trail = "warp";
          };
          expand_thoughts = true;
          material = "Glass";
          surface_diffs = "Split";
          surface_fold = false;
          surface_tab_width = 4;
          theme_light = "oxocarbon-dark";
          widget_look = "outline";
        };
        plugins = {
          tern-projects.enable = true;
          tern-kata.enable = true;
          tern-kube.enable = true;
          tern-grafana.enable = true;
        };
      };
      services.kata.enable = true;
      services.tern.remote = {
        enable = true;
        listenAddress = "0.0.0.0";
      };
      services.tailscale-serve = {
        enable = true;
      };
    };
  };
}
