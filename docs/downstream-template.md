# Downstream Template

This repo ships `templates.default` as a starter downstream flake that layers private configuration on top of the shared `aw1cks.*` interface. The authoritative template files live under `templates/default/`.

The template is reference material, not a turnkey downstream repo: example host facts and declarations stay commented out until a real consumer fills them in, and it ships no secrets inventory (see [`docs/secret-management.md`](./secret-management.md) for boundary guidance if you add one).

Use it when a downstream repo should consume this repo as a reusable library, keep organization-specific modules and profiles private, and preserve the shared upstream contract instead of copying constructor wiring.

## Flake-File Contract

The template's `modules/flake-file.nix` imports `inputs.flake-file.flakeModules.default` and `inputs.dendritic-lib.flakeModules.downstream-flake-file`, so the library's reusable transitive inputs come from `modules/_internal/flake-file-inputs/default.nix`. Treat that exported module as authoritative unless intentionally overriding part of it.

The shared input declarations automatically generate downstream `follows` entries. The downstream export also projects the skill-source revisions from the library's `flake.lock` into revision-pinned URL defaults, so downstreams do not copy that lockfile. A fork, revision or local source can still be selected through `flake-file.inputs.<name>.url`; ordinary caller definitions override the pinned defaults, and such overrides are intentional departures from the library's reviewed versions.

## Canonical Commands

Downstream consumers inherit the flake apps (see the [README](../README.md#common-commands)). Update operates on the enclosing checkout; for local integration testing use ordinary overrides such as `nix flake check --override-input dendritic-lib path:/path/to/library`.

Initial cache setup and break-glass recovery deliberately bypass apps. The template does **not** bundle `modules/integrations/_cache-bootstrap/bootstrap.py`; use a reviewed library source checkout and run from that checkout, selecting the actual owner (`nixos`, `darwin` or `standalone-hm`) and output name:

```sh
python3 -I -S modules/integrations/_cache-bootstrap/bootstrap.py bootstrap standalone-hm '/path/to/consumer#user@host'
python3 -I -S modules/integrations/_cache-bootstrap/bootstrap.py --recovery bootstrap standalone-hm '/path/to/consumer#user@host'
```

These can repair cache policy when the flake cannot evaluate; activation still requires a working target flake afterward. See [cache bootstrap](./cache-bootstrap.md).

## Layering Model

- `aw1cks.*` stays the shared upstream namespace
- a downstream-local namespace such as `org.*` holds private modules, profiles, and options
- `hosts/facts.nix` provides downstream host metadata, and `hosts/default.nix` is the explicit downstream host loader
- host configuration roots import downstream profiles and local modules as needed

## WezTerm configuration

The shared WezTerm module lets Home Manager generate `wezterm.lua`. Precedence is shared defaults → `programs.wezterm.settings` → `programs.wezterm.extraConfig` → optional `wezterm/user.lua`. Native settings and returned Lua tables use shallow overrides: assigning `keys` replaces the entire shared key list. To append bindings, mutate `config.keys` in `extraConfig` (`wezterm` and `config` are in scope):

```nix
{
  programs.wezterm.extraConfig = ''
    table.insert(config.keys, {
      key = "Enter",
      mods = "SHIFT",
      action = wezterm.action.SendString("\x1b\r"),
    })
  '';
}
```

Ordinary Lua fragments, including `lib.mkBefore`/`lib.mkAfter` contributions, run inside the shared extension callback; a `return { ... }` is optional. `lib.mkForce` on `extraConfig` replaces the complete entrypoint, opting out of shared configuration. The `xdg.configFile."wezterm/user.lua".source` hook stays supported: return a table with `apply(config, settings)`; an absent hook is ignored and errors fail configuration loading. Do not fork the entrypoint to extend it. Tab selection and pane splits use physical key positions so they work on non-US layouts.

## Shared agent skills

The shared Home Manager AI module exposes a read-only `modules.ai.skillsSource`: a flat directory of complete, selected skill directories for compatible agent harnesses. When `programs.omp.enable` is true, the module appends it to `programs.omp.settings.skills.customDirectories`; OMP discovers these alongside native user/project skills, and the module does not own the active config root's `agent/skills`. Caller-provided custom directories remain; `lib.mkForce` on `customDirectories` overrides the composition. Other harnesses can consume `skillsSource` independently, and loading in other harnesses remains the consumer's responsibility.

Skill sources are the bundled skills (`builtin/<name>`) plus curated collections from public non-flake inputs, each exposed under a namespace prefix (`ste100/`, `estus/`, `intel/`, `lowlevel/`, `rewrite/`, `trailofbits/`); prefixes are selectors, not installed directory names. `estus` is a full flake input whose skills are selected by default only when `programs.estus.enable` is true. `modules/home/dev/_skills-policy.nix` is the reviewed inventory for the curated collections: new upstream siblings do not enter automatically, and a missing reviewed path fails evaluation rather than silently reducing coverage.

The AI module also installs the `tgrab` CLI from the `tgrab` flake input and selects the bundled `tgrab` skill. Set `modules.ai.tgrab.enable = false` to skip both; on systems the input does not export neither is installed. Downstreams must declare the `tgrab` input (regenerating with flake-file does this); its cachix cache is not trusted, so it builds locally.

```nix
{
  modules.ai.skills = {
    select = [
      "-lowlevel/cmake"
      "-rewrite/rust-docs"
    ];
    extra."local/team-workflow" = ./skills/team-workflow;
    # To replace a bundled skill entirely:
    # extra."builtin/context7" = ./skills/context7;
  };
}
```

Normal definitions of `select` concatenate with the curated default selection; select `estus/*` explicitly to install those skills without enabling the Estus module, and use `lib.mkForce []` to clear the defaults (explicit `extra` entries remain unless excluded). Each selector is an exact `namespace/name` or contains at most one `*` per component; `*` never crosses `/`. All includes and `extra` IDs are unioned, then all `-` exclusions are subtracted regardless of module order. An unknown include fails evaluation; an exclusion matching nothing only warns, so removed upstream skills do not break downstream exclusions. Exclusions govern this output only.

`extra` is an attribute set of paths keyed by ID. A matching ID replaces the entire bundled directory, including patch and licence metadata (files from different versions are never merged). Conflicting ordinary definitions of the same ID fail through normal option merging; use a per-key `lib.mkForce` for an intentional override. Two selected IDs with the same installed basename fail, and `SKILL.md` frontmatter must be valid YAML with a `name` equal to that basename. Assembly copies references, scripts, executable permissions and upstream licence notices into `.upstream-license` within each skill directory, and never executes upstream scripts.

Adopt reviewed skill updates downstream with `nix run .#update -- dendritic-lib`, which updates the library, regenerates the downstream `flake.nix` with its skill revisions and refreshes the lock. Manually: update `dendritic-lib`, run `nix run .#write-flake`, then `nix flake lock`; updating only downstream skill lock nodes cannot advance revision-pinned URLs.

The library repo's CI gates skill-input changes behind a human approval (see [validation](./validation.md#skill-input-review) and [required-check rollout](./validation.md#required-check-rollout)). That is repository CI policy, not a runtime restriction on consumer forks or local overrides: independent consumers need an equivalent CI gate or manual merge review.

OMP uses the nixpkgs revision from its upstream lockfile, independent of the consumer's `nixpkgs-unstable`. Remove any local `oh-my-pi.inputs.nixpkgs.follows` override, run `nix run .#update -- dendritic-lib` to regenerate the flake, then `nix flake update oh-my-pi` so Nix takes OMP's own lockfile with the follow removed.

OMP declarations live under `modules.ai.omp.settings` (or additive `programs.omp.settings`) and load through an immutable overlay rather than being copied over the writable main config. Consumers must launch `config.programs.omp.package`, not the upstream input package, to inherit it; see [OMP settings and storage](./omp.md) for semantics, including the opt-in `modules.ai.omp.storage = "xdg"` and its offline manual move. Custom upstream OMP packages must support the project-registry patch that preserves project `.omp` discovery.

## Estus

The shared AI module imports `aw1cks.modules.home.estus`, which wraps the upstream [Estus](https://github.com/aw1cks/estus) Home Manager module, so `programs.estus` exists wherever `modules.home.ai` (and so the `developer` profile) is used. It is off by default. Importing `inputs.estus.homeModules.default` yourself as well is harmless.

On a constructor-built host whose facts name an identity, `programs.estus.enable = true` fills in `programs.estus.settings` from that identity's network. It reads only facts and identities, never another host's evaluated configuration:

- **Targets:** every other NixOS host whose facts name the same identity, by bare name (the [SSH client configuration](#ssh-client-configuration) resolves it), plus each `network.ssh.hosts` entry whose `estus.enable` is true (the default). A registry entry's `estus.settings` merges into its `[targets.<name>]` table and `estus.python` sets its interpreter. A host never targets itself.
- **Tools:** every reviewed catalog tool that needs no site policy, and the systemd tools when the identity's `network.estus.allowedUnits` lists any units. Estus applies one allowlist to every target of a tool, so the list is network-wide; host files can each add units and the lists merge (Estus accepts at most 32). Laboratory-only tools, tools whose policy isn't supplied, and `change_systemd_unit_file` (NixOS unit files are read-only) are not selected.
- **Privileged route:** tools on the `automation:catalog` authority run as root through `sudo` at `/run/wrappers/bin/sudo`, using the generated SSH client config. That route exists only for NixOS targets (registry hosts get the ordinary tools) and needs passwordless sudo for `wheel`, which hosts get from their identity's `passwordlessSudo`. NixOS targets use `/run/current-system/sw/bin/python3`, installed by the base NixOS role.

The catalog authority does not inherit the SSH agent: its login must work with a key file ssh can use without an agent, or set `automation.authorities.catalog.ssh_auth_sock`. Check the route with `estus --config ~/.config/estus/estus.toml doctor --target <host>` after switching.

Explicit `programs.estus.settings` still merge on top:

```nix
{
  programs.estus.settings = {
    selection.deny = [ "change_host_reboot" ];
    targets.dziewanna.max_tier = "inspect";
  };
}
```

`programs.estus.settings` is free-form TOML written to `$XDG_CONFIG_HOME/estus/estus.toml` (see the [Estus configuration reference](https://github.com/aw1cks/estus/blob/main/docs/configuration.md)). Home Manager checks it with `estus config check --no-path-checks` at build time and a rejected config fails the switch; `programs.estus.validate = false` turns that off. `programs.estus.package` selects the build.

Enabling it also registers an `estus` stdio server in `programs.mcp.servers` (`programs.estus.mcp.enable = false` turns it off), writes it to OMP's `mcp.json` with a request timeout derived from `programs.estus.mcp.recommendedTimeoutMs` (override with `programs.mcp.servers.estus.timeout`, in milliseconds), and selects the `estus/*` skills. With `programs.estus.omp.enable = true` it also installs upstream's OMP approval-guard extension and switches OMP's entry to `programs.estus.omp.mcpServer` (`--confirm-mode=external`), leaving `programs.mcp.servers.estus` unchanged for other clients.

Estus's own policy (`capabilities`, `max_tier`, `selection`, `require_preview`) is the enforced control; client approval prompts are a convenience on top.

The shared Nix settings trust `https://aw1cks-estus.cachix.org`, so leave `inputs.estus` without a `nixpkgs` follow to keep hitting that cache. That trust is deliberately global: every host and downstream consumer using the shared Nix settings trusts its signing key, whether or not it enables Estus, for any store path. It has the same owner as `aw1cks-nix.cachix.org`, but its push token lives in the Estus repository's CI, so a compromise there can affect every host. A NixOS or nix-darwin downstream that doesn't want it must replace `nix.settings.extra-substituters` and `extra-trusted-public-keys` with `lib.mkForce` lists that omit it (Estus then builds from source). Standalone Home Manager hosts render their daemon fragment from this library's list, so they pick up the cache only after `sync-caches` and can't drop it through Nix options.

## SSH Client Configuration

The `interactive` Home Manager profile imports `aw1cks.modules.home.ssh`. It writes `~/.ssh/config` from the identity's `network` on hosts whose facts name that identity, and does nothing for an identity without a tailnet or domains.

- **Canonical names:** `CanonicalDomains` is the tailnet domain followed by `network.domains`, and only bare names are canonicalized. The tailnet comes first because MagicDNS only answers for tailnet members. A member whose Tailscale is stopped still resolves; reach it by its full name on another domain.
- **Ports:** every host on those domains uses `network.ssh.port`. Generated `Host` blocks override it for this flake's NixOS and nix-darwin hosts whose derived `sshPort` differs and for `network.ssh.hosts` entries with a `port`. Home Manager facts entries never decide a port, and there is no port probing.
- **Connection settings** on those domains: `ServerAliveInterval 60`, `ServerAliveCountMax 5`, `StrictHostKeyChecking accept-new`, `ConnectTimeout 10`.
- **Escape hatches:** everything the network model doesn't describe goes in files included before the generated blocks, so their values win (ssh keeps the first value it reads): `modules.ssh.manualConfig` (raw ssh_config in the host's Nix config) and the unmanaged per-machine `~/.ssh/config.local` (read before `manualConfig`). The global canonicalization settings are `lib.mkDefault`, so a host can override them through `programs.ssh.extraOptionOverrides`. A service with its own SSH port that isn't a host, such as a Git forge, belongs in either file or in `network.ssh.hosts`.
- **Colima:** with `modules.colima` enabled, Colima's generated `~/.colima/ssh_config` is the first path on the `Include` line, because Colima checks only that position before trying to add its own `Include`, which would fail on the read-only managed file.

Home Manager won't replace an existing hand-written `~/.ssh/config`: move the entries into `modules.ssh.manualConfig` or `~/.ssh/config.local`, then delete the file before switching.

## AI Model Routing

The shared Home Manager AI module exposes model tiers under `modules.ai.models` so downstream hosts can replace models without copying the OMP agent map:

```nix
{
  modules.ai.models = {
    frontier = "anthropic/claude-opus-4-6:high";
    small = "ollama/qwen3-coder";
  };
}
```

The tiers are `frontier`, `premium`, `standard` and `small`; each value is an OMP model selector with an optional `:thinking` suffix. Defaults are in `modules/home/dev/ai.nix`. Availability depends on the signed-in account, client and workspace permissions. The tier values feed the shared default model-role assignments; a downstream module can still override an individual assignment through `modules.ai.omp.settings.modelRoles.*`, which takes precedence.

Shared OMP defaults (theme, status line, approval mode, onboarding markers, task isolation/delegation guards, bash-interception safety policy) are declared per key with `lib.mkDefault` under `modules.ai.omp.settings`, so a downstream `settings` attrset merges key by key instead of replacing the shared block; downstream modules declare only deltas (typically model routing and provider policy). Nested defaults are per subkey, so a downstream `task.isolation.*` assignment merges with the shared delegation guard. Compound Bash commands are enabled with `bash.allowCompoundCommands = true` (literal `&&` chains evaluated per command; unmatched commands use the normal approval policy); set it to `false` to opt out.

## Declarative Private Tailscale Serve

The reusable Home Manager export is `config.aw1cks.modules.home.tailscale-serve`; its public interface is `services.tailscale-serve`, independent of the AI module. For example, a flake-parts host composition can expose an HTTP service:

```nix
{ config, ... }:
{
  configurations.home."alex@server".module = {
    imports = [ config.aw1cks.modules.home.tailscale-serve ];
    services.tailscale-serve = {
      enable = true;
      endpoints.notes = {
        httpsPort = 10443;
        targetPort = 3000;
      };
    };
  };
}
```

The machine needs a `tailnetHost` (derived from `hostName` and the identity's `network.tailnetDomain`, or set in facts). Endpoints proxy private HTTPS roots to HTTP on `127.0.0.1`; the backend has its own lifecycle. Endpoint names are Nix composition keys that different modules can contribute to; `enable = false` omits an entry without stopping its backend, and enabled entries must have distinct HTTPS ports. The interface intentionally does not expose public Funnel, raw TCP or path routing.

Import this export explicitly in the host's Home Manager composition; the AI module does not import it. Registering endpoints does not enable publication: `services.tailscale-serve.enable` is a separate opt-in. A host that previously served endpoints keeps the owner enabled with an empty registry: the next activation applies an empty Serve configuration, removing retired endpoints including persisted Funnel mappings (removing declarations alone does not clear live state). Editing this repository changes no live Serve state.

The existing Tailscale.app daemon is retained on macOS; Linux uses the CLI and requires an already-running daemon plus user operator authorization. `services.tailscale-serve.executable` selects the absolute CLI path. On macOS, `org.nix-community.home.tailscale-serve` runs at login and every 60 seconds (log: `~/.tailscale-serve.log`); on Linux `tailscale-serve.timer` invokes a oneshot user service on startup and every 60 seconds after completion. Run `tailscale-serve-managed` to apply immediately.

### What Is Actually Declarative?

Nix renders the **complete raw Serve configuration** from the enabled endpoint registry. The managed job reads live state only to skip an already-matching configuration, then applies the whole JSON through `tailscale serve set-raw`. There is no merge, per-route ownership or protection for manually added mappings.

**Nix is the sole source of truth while this module is enabled.** Undeclared ports, paths, foreground handlers, TCP forwards, Tailscale Services handlers and Funnel configuration are removed, and changed manual values are overwritten. Do not run another Serve manager against the same node. This controls Serve, not Tailscale login, DNS, ACLs or account policy.

Tailscale cannot directly convert an existing HTTP/TCP or foreground listener into background HTTPS on the same port, so for that case the helper first applies the desired configuration without the incompatible ports, then the complete configuration. If a write fails, the next scheduled apply converges from the resulting live state.

### Apply Capability And Lifecycle

`serve set-raw` is an **undocumented CLI capability** that accepts raw `ipn.ServeConfig` JSON on stdin and calls the native whole-configuration API. The helper fails clearly if it is unavailable and never falls back to `serve reset` or per-route changes. Re-verify it when updating Tailscale.

One private lifecycle marker lives at `~/.local/state/tailscale-serve/managed.json` (under the configured XDG state directory). It holds only a version and the expected node hostname, **not routes or a snapshot of Serve state**. It distinguishes never-enabled homes from a managed activation and allows failed disable cleanup to be retried.

An empty enabled registry applies `{}` and clears Serve. Disabling the module and switching stops any loaded controller, applies `{}` if the marker exists, and removes the marker only after successful cleanup. A never-enabled home does not clear an existing manual configuration. If Tailscale is offline or the active node identity differs, cleanup fails visibly and keeps the marker; restore the intended identity/operator access and repeat activation. Dry runs change nothing.

Stopping only the periodic job does **not** clear persisted Serve state. Before removing the networking module/profile entirely or changing node/XDG state identity, disable and switch once while cleanup is still available.

Tailscale login, HTTPS certificate enablement and access rules remain administrative prerequisites; the helper never elevates privileges or changes account policy. Inspect the installed configuration with `/Applications/Tailscale.app/Contents/MacOS/Tailscale serve status`. `packages.tailscale-serve-reconcile` exposes the apply helper with a settings JSON argument, and `checks.<system>.tailscale-serve` covers the state, identity-guard and cleanup logic. Full clear-on-disable is unit-tested, not exercised against live state, and the Linux lifecycle is evaluated, not deployed.

## Declarative Tailscale.app Preferences on Darwin

Keep the Standalone Tailscale.app for its GUI, exit-node client support and macOS VPN integration. The opt-in Darwin atom `config.aw1cks.modules.darwin.tailscale-app` configures that existing app; it does not install a second daemon or migrate node identity:

```nix
{ config, ... }:
{
  configurations.darwin.mbp.module = {
    imports = [ config.aw1cks.modules.darwin.tailscale-app ];
    services.tailscale-app.enable = true;
  };
}
```

The desktop Homebrew configuration installs `tailscale-app`; other consumers must install the Standalone app themselves. The machine needs a matching `hostName` and `tailnetHost` (derived from the identity's tailnet unless facts set it).

Enabling the module also puts a Nix-managed `tailscale` wrapper on the system PATH that runs `/Applications/Tailscale.app/Contents/MacOS/Tailscale` in CLI mode (`TAILSCALE_BE_CLI=1`) and forwards arguments and exit status; if the app executable is missing it reports the expected location and exits 127. That path is the standard installation location, not an upstream guarantee. Preference options (DNS, routes, shields, update and login flags) are documented on `services.tailscale-app`. nix-darwin writes the app defaults for login startup and Sparkle updates, and a user-scoped `tailscale-app-preferences` command applies the rest through `tailscale set`; it refuses to modify an active profile outside the fact-derived tailnet.

The command runs after a rebuild and through the `org.nixos.tailscale-app-preferences` LaunchAgent at GUI login, waiting up to one minute for the backend to become Running. There is no periodic enforcement. Inspect `~/.tailscale-app-preferences.log` for login failures, or run `tailscale-app-preferences` explicitly. A rebuild without a GUI session defers CLI preference application until login. On a fresh machine, launch Tailscale.app, approve its system extension/VPN configuration and sign in first. Authentication and node identity remain app-managed; this module creates no enrollment keys or MDM profiles, and ordinary defaults are not an MDM-enforced lock (see the upstream [macOS preference instructions](https://tailscale.com/docs/integrations/mdm/mac)).

Only the declared client preferences converge; exit-node selection, authentication, advertised routes and account policy stay untouched, and GUI changes to managed settings persist until the next apply. Disabling the module stops reapplication without logging out or deleting app state; disable and switch once before removing the import entirely. The Homebrew app itself is not version-pinned by Nix. This is separate from the whole-Serve owner above, and the native `services.tailscale` daemon must not be enabled alongside this module.

## Shared YAML, Kubernetes And CRD Schemas

`inputs.dendritic-lib.flakeModules.default` provides `config.aw1cks.modules.home.yaml-schemas`. Both `config.aw1cks.modules.home.neovim` and `config.aw1cks.modules.home.zed` import it; import either editor directly or through a profile, or import the schema module for another consumer. Adding the input alone enables neither editor. There is no `flake.modules` output.

Public CRD schemas come from the shared **`crds-catalog` non-flake input**, which the `downstream-flake-file` contract declares and wires with `dendritic-lib.inputs.crds-catalog.follows = "crds-catalog"`. After adopting it, regenerate with `nix run .#write-flake` and lock the new input; update it independently with `nix flake update crds-catalog`. To select a different revision, set this in the downstream flake-parts module that configures `flake-file`:

```nix
{
  flake-file.inputs.crds-catalog.url = "github:datreeio/CRDs-catalog/<revision>";
}
```

A catalog fork or local snapshot works if it preserves the `<group>/<kind>_<version>.json` paths. Consumers managing `flake.nix` directly must declare `inputs.crds-catalog` with `flake = false` and the matching follows themselves. The curated public selection is unchanged by an input override: use `extraCRDs` for additional operators or release-accurate overrides.

Add a downstream **Home Manager module**, not flake settings:

```nix
{ ... }:
{
  aw1cks.yaml = {
    kubernetes = {
      extraCRDs = [ ./crds/platform.yaml ];
      manifestGlobs = [ "**/platform/resources/**/*.yaml" ];
    };
    extraSchemas = [
      {
        schema = ./schemas/team.schema.json;
        fileMatch = [ "**/team/*.yaml" ];
      }
    ];
  };
}
```

`extraCRDs` accepts raw `apiextensions.k8s.io/v1` CRD YAML/JSON, multi-document files and `List` wrappers; only served versions are compiled. All three lists merge additively with shared and other downstream declarations; do not copy or replace existing entries just to add one. The shared manifest globs do not cover CI or Helm values. Use `lib.mkForce` to replace `aw1cks.yaml.kubernetes.manifestGlobs` intentionally; no raw editor settings replacement is needed.

For sibling schema references, package the complete tree in a pinned derivation and use a store file string; a URI string may fetch at editor runtime and is not pinned by this option:

```nix
{ pkgs, ... }:
{
  aw1cks.yaml.extraSchemas = [
    {
      schema = "${pkgs.team-schemas}/schemas/team.schema.json";
      fileMatch = [ "**/team-json/*.yaml" ];
    }
    {
      schema = "https://schemas.example.org/pinned-release/service.schema.json";
      fileMatch = [ "**/service/*.yaml" ];
    }
  ];
}
```

A local file enters the Nix store on its own, so its references must be self-contained or their siblings supplied in a derivation tree as above. Custom schema settings override SchemaStore associations, and explicit YAML schema modelines stay highest priority. Avoid overlapping custom-schema globs unless intersecting constraints are intentional. SchemaStore stays enabled for broad coverage (GitLab CI, GitHub Actions, Compose).

Downstream CRDs for installed operator releases override matching bundled group/version/kind schemas; duplicate GVKs among extras fail. The read-only `aw1cks.yaml.kubernetes.schemaPackage` exposes `bundle.json`, the Neovim `detected.json` fallback, `inventory.json` and `kubeconform/`; `kubernetes.kubernetesVersion` exposes the pinned version for tasks; `schemaAssociations` is the resolved URI-to-glob mapping used by both editors.

CRD references must be self-contained fragments (nonlocal references are rejected). Local schema files and CRDs enter the **world-readable Nix store** and potentially binary caches: include **definitions only**, never secrets, instances or credentials. Unknown GVKs deliberately have no resource-specific editor validation; strict kubeconform reports missing schemas with no remote fallback. Neither consumer reads kubeconfig or discovers a cluster. See [schema policy and validation limits](./zed-parity.md#yaml-kubernetes-and-helm-schemas).

## Identity Use In The Template

The template extends `aw1cks.identities` with a downstream-specific identity in `templates/default/modules/org/meta.nix`, including where to place public SSH authorized keys. Hosts select that identity through `hostFacts.identity`, or the downstream repo changes `aw1cks.identity.default`.

## What The Template Includes

- a downstream `flake-file` source in `templates/default/modules/flake-file.nix`
- an explicit host loader in `templates/default/hosts/default.nix`
- example host facts in `templates/default/hosts/facts.nix` and declarations in `templates/default/hosts/examples.nix`
- an example private namespace in `templates/default/modules/org/`
- a generated top-level `templates/default/flake.nix`

## Typical Workflow

1. Start from `templates.default`.
2. Rename the example downstream namespace if needed.
3. Replace the example identities, domains, and certificate paths.
4. Uncomment and adapt the example host facts and host declarations.
5. Regenerate the generated flake with `nix run .#write-flake` after editing the downstream `modules/flake-file.nix`.
6. For normal operation use the flake apps; for first activation or recovery, follow the source-checkout procedure above instead of requiring an app.
