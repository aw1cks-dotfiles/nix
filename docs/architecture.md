# Architecture

This repo is both a reusable public Nix library and a small live-config repo for a few public hosts.

The stable split is:

- reusable schema, constructors, profiles, and integrations live under `modules/`
- repo-local host composition roots live under `hosts/`
- downstream starter material lives under `templates/default/`

## Generated Flake

`flake.nix` is generated. The source of truth is `modules/flake-file.nix`, which imports `inputs.flake-file.flakeModules.default` and `modules/_internal/flake-file-inputs`, exports `flakeModules.default` and `flakeModules.downstream-flake-file`, and exposes `templates.default`.

The hidden `modules/_internal/flake-file-inputs/default.nix` file is the reusable downstream `flake-file.inputs.*` contract. Runtime consumers of those inputs live in visible modules under `modules/integrations/`.

### Operational entry points

Shared flake apps are the canonical interface; see the [README](../README.md#common-commands). There is no justfile, so nothing duplicates their logic outside Nix.

Initial cache bootstrap and break-glass recovery are deliberately source-based:
`python3 -I -S modules/integrations/_cache-bootstrap/bootstrap.py` runs from a
reviewed library source checkout without first evaluating the flake or building
an app. The downstream template does not bundle this Python implementation.
See [cache bootstrap](./cache-bootstrap.md).

## Repo Layout

- `modules/schema/`: option schemas for shared namespaces and constructor contracts
- `modules/constructors/`: host constructors for `configurations.nixos`, `configurations.darwin`, and `configurations.home`
- `modules/constructors/_lib.nix`: small shared constructor helpers
- `modules/integrations/`: pinned apps, packages, and flake-input runtime consumers
- `modules/shared/`: cross-target reusable modules
- `modules/home/`, `modules/darwin/`, `modules/nixos/`: target-specific reusable modules and profiles
- `modules/roles/defaults.nix`: role-to-profile mapping used by constructors
- `hosts/default.nix`: explicit host loader for repo-local host roots
- `hosts/facts.nix`: normalized shared host metadata module
- `hosts/<name>/configuration.nix`: repo-local host composition roots
- `hosts/<name>/*.nix`: host-private support files imported by that host root when needed

## Editors and agents

The reusable Neovim module configures Avante.nvim to use OMP through ACP; see
[Avante.nvim with OMP ACP](./avante-omp.md).

`aw1cks.modules.home.language-servers` provisions the shared server packages in
Home Manager's user environment; `aw1cks.profiles.home.developer` includes it.
Neovim reuses the same package list in its private wrapper PATH without requiring
the developer profile. Server configuration and discovery remain client-owned.
OMP additionally needs the generated `agent/lsp.json`, which the AI module owns;
see [shared language-server packages](./neovim.md#shared-language-server-packages).

The shared AI module loads composed OMP settings through an immutable
`PI_CONFIG_FILES` overlay and keeps the main config writable. Its package is the
single launch contract for shell, Tern, and editor consumers. See
[OMP settings and storage](./omp.md) for storage modes, commands and
backup/recovery limits.

### Shared YAML schemas

`modules/home/editors/yaml-schemas.nix` exports
`aw1cks.modules.home.yaml-schemas`; both Neovim and Zed import it. The Home
Manager contract is `aw1cks.yaml`: additive `kubernetes.extraCRDs`,
`kubernetes.manifestGlobs`, and `extraSchemas`, with read-only
`kubernetes.schemaPackage`, `kubernetes.kubernetesVersion`, and
`schemaAssociations` outputs. Ordinary list definitions append; `lib.mkForce`
can intentionally replace manifest globs.

Exact GVK dispatch leaves unknown resources unvalidated in the editor; strict
kubeconform instead reports missing schemas, without remote fallback. There is
no kubeconfig/cluster discovery. Local schemas and CRDs enter the
world-readable store; remote schema URIs can fetch at runtime. See
[downstream schema composition](./downstream-template.md#shared-yaml-kubernetes-and-crd-schemas)
for examples and reference/security boundaries.

## macOS Linux guests

`mbp` explicitly imports two independent, opt-in guest integrations; Darwin
desktop profiles do not enroll other hosts. Resource sizing and options live in
`modules/darwin/linux-builder.nix` and `modules/home/packages/colima.nix`.

- `aw1cks.modules.darwin.linux-builder` runs the upstream minimal builder guest
  for `aarch64-linux` and Rosetta-backed `x86_64-linux` with an isolated Nix
  store and a localhost-only SSH endpoint. `ephemeral` resets the writable disk
  when launchd starts the service, **not** after each idle shutdown/wake cycle.
- `aw1cks.modules.home.colima` (`modules.colima.enable`) installs Colima, Docker
  CLI, Compose and Buildx without a VM service. `modules.colima.mounts` is an
  explicit project allowlist.
- `aw1cks.modules.home.colimabar` (`modules.colimabar.enable`) installs the
  `packages.<darwin-system>.colimabar` menu bar app.

Install Rosetta and accept its license explicitly before using either guest;
activation never installs it. Accelerated nested KVM/NixOS VM tests are not
supported on Apple silicon; Linux builds and derivation checks are. Customized
builder images may need the cached default builder as a temporary bootstrap; use
the [temporary bootstrap composition](./validation.md#first-builder-activation-without-another-linux-machine),
then replace it fully; never run two builders on the same port.

`mbp` explicitly grants the selected identity's `authorizedKeys` access to the
guest's `builder` account. This includes every key in that identity, not just the
Mac's key; other hosts do not inherit this grant. The daemon private key
remains root-only. For an interactive shell after activation:

```sh
ssh -F /etc/ssh/ssh_config -i ~/.ssh/id_ed25519 linux-builder
```

Using the system SSH configuration avoids user hostname canonicalization rules.
This is trusted access inside the builder VM; ephemeral guest changes are not a
substitute for declarative configuration.

Colima lifecycle is exclusively explicit `colima start/stop/restart` or tray
actions; rebuilding and opening the app do not own guest lifecycle. Template
changes affect new profiles only; Colima owns existing mutable `colima.yaml`, VM
disks and named volumes. Docker owns mutable `~/.docker/config.json`, contexts
and credentials; only the `docker-compose` and `docker-buildx` CLI plugin
symlinks are managed. Reverting the configuration does not delete persistent
Colima workloads. Keep a known-working Darwin generation for recovery.
See [validation](./validation.md#macos-linux-guests) for runtime acceptance limits.

## Zen Browser

`aw1cks.modules.home.zen-browser` installs a pinned Hacker News userstyle into the
managed `default` profile's `chrome/userContent.css`; updating it means changing
the pins in `modules/home/packages/zen-browser.nix`. On macOS the content sandbox
cannot follow Home Manager's CSS symlink into the Nix store, so the profile grants
read access to the exact rendered CSS store path only; the sandbox stays enabled
and there is no directory-wide `/nix/store` allowance. Rebuild, then fully restart
Zen. An existing unmanaged `userContent.css` must be backed up first; activation
does not overwrite it.

`modules.zen-browser.corpProfile.enable` adds a `corp` profile beside `default`.
Profiles keep separate cookies, site data, history, logins and extension storage;
policies apply to both. On macOS, `aw1cks.modules.home.finicky` routes OpenVPN
Access Server web sign-in pages to `corp` and everything else to `default`.
The host installs the `finicky` cask itself; making Finicky the default browser
is a one-time manual step.

## LearnHarness

`packages.<system>.learnharness` repackages the pinned upstream release; the
macOS bundle keeps its upstream signature. The Home Manager desktop profile
imports `aw1cks.modules.home.learnharness` without enabling it
(`modules.learnharness.enable`).

Home Manager only installs the app; LearnHarness owns its profile data. Turn off
**Settings → General → Automatic updates** for the Nix-managed copy and update the
version and hashes in
[`learnharness/_sources.nix`](../modules/home/packages/learnharness/_sources.nix)
instead.

## Tern

`aw1cks.modules.home.tern` defines opt-in `modules.tern` settings and independently
opt-in `services.tern.daemon` (Linux only) / `services.tern.remote`. The desktop
profile imports the definitions without enabling them. Option semantics are in the
`mkOption` descriptions.

Tern is packaged by this flake and selected automatically on macOS arm64,
Linux x86-64 and Linux arm64. The unrelated nixpkgs `tern` package is not this
terminal.

### Binary packages and manual import

The closed-beta build service requires an interactive login. Nix never stores
download credentials or tries to fetch a login page: `requireFile` pins the
archive's exact filename and flat SHA-256, and tells you how to supply it when
missing. The reviewed pins live in
[`modules/integrations/_tern-sources.nix`](../modules/integrations/_tern-sources.nix).

1. Sign in at <https://build.stencil.so/tern> and download the pinned version for
   the build host: the macOS disk image, or the Linux **glibc** tarball (not
   musl). Keep the exact filename from the pin (remove any browser-added
   duplicate suffix).
2. On the machine that will build it, import the archive:

   ```sh
   archive="$HOME/Downloads/<pinned filename>"
   nix hash file --type sha256 --sri "$archive"
   nix-store --add-fixed sha256 "$archive"
   nix build .#tern
   nix run .#tern -- --version
   ```

   The printed hash must match the platform's pin. Importing a differently
   named or different-version file does not satisfy `requireFile`.
3. Rebuild Home Manager. Remove a previous `modules.tern.executable` override to
   select the packaged binary. Existing constructors allow unfree packages;
   independent Home Manager package sets must permit this unfree application.

Repeat the import for each independent build machine/store; archives do not seed
another machine's store. Transfer the archive, or copy the returned source store
path to a private builder with `nix copy`. Keep the original download: an
unreferenced source may be garbage-collected and need importing again.

Verify a macOS package after store registration (never execute the signed bundle
inside its Nix builder; macOS can attach app-management metadata before output
canonicalisation):

```sh
package="$(nix build .#tern --no-link --print-out-paths)"
codesign --verify --deep --strict "$package/Applications/Tern.app"
"$package/bin/tern" --version
```

Non-NixOS Linux still needs the Home Manager generic GPU setup to provide
host-compatible drivers at `/run/opengl-driver`.

Packaged Tern disables its self-updater: update the pin and all source hashes,
import the new archives and rebuild. Running daemons adopt the new executable on
their next start. These authenticated unfree artifacts are not added to public CI
builds or the public cache closure; do not commit or redistribute archives or
binaries without permission from the licence holder.

Retire an old manually installed `~/.local/bin/tern` so it cannot shadow the
package; nothing removes it automatically. For a deliberate external install, set
`modules.tern.package = null` and an absolute `modules.tern.executable`.

### Launcher

Home Manager's managed `tern` launcher has higher priority than the package's raw
CLI. It sets `TERN_CONFIG_DIR` and `TERN_DAEMON_SOCKET`, then executes the selected
backend by absolute path, never via PATH. This avoids recursion and keeps CLI/GUI
clients on the same daemon, so never point `modules.tern.executable` at the managed
profile command. Launching the raw upstream application directly does not inherit
the managed environment. On Darwin the raw `Tern.app` is not installed into the
profile: opening bundles at two paths makes each renew the session daemon onto its
own executable.

On Darwin the session daemon belongs to Tern.app (its own `so.stencil.tern.daemon`
launch agent). Keep Tern allowed under System Settings › General › Login Items &
Extensions › Allow in the Background. A daemon started at login gets Tern's
defaults, which match this module's default config directory and socket.
`modules.tern.socket` is the one socket option for launchers and services; its
absolute path must fit the platform's Unix-domain socket limit.

### Settings, themes and plugins

Tern's `settings.json` stays writable and is not a Nix-store symlink (Tern
replaces a symlink with a regular file on save, losing ownership of the path).
Activation atomically merges the declared settings, preserving runtime-owned
fields such as SQLite recents and custom keybindings. Only declared leaves are
owned; removing a declaration removes its formerly owned leaves/chords. The
private `.nix-settings-state.json` records ownership and interrupted-commit
recovery; do not edit it. Malformed JSON and output symlinks fail without
replacing settings, and an interrupted merge with subsequent external edits fails
closed: preserve both files and resolve the ambiguity before applying again.
`modules.tern.settings` contents enter the Nix store, so never put secrets there.

Quit Tern's GUI before rebuilding to avoid racing its preference writes, then
reopen it; the daemon need not restart. GUI changes to managed values last until
the next activation. Disabling the whole feature preserves mutable
settings/state; disable individual generated settings and activate once first if
their owned values should be removed. Preferences are merged after file linking
and before service startup, so new services never read the previous generation.

Themes: `modules.tern.themes.<name>.source` installs a CSS theme;
`theme.dark`/`theme.light` select CSS or OMP catalog names (null leaves the
selection unmanaged). Each selection gets a reserved `nix-managed-<dark|light>.css`
wrapper composing the base, the optional terminal palette, then
`theme.extraCssFiles` in list order; nothing adds `!important`. Use
`lib.mkBefore`/`lib.mkAfter` to order contributions. Raw `settings.theme_dark` /
`settings.theme_light` overrides bypass the wrappers. The shared module prepends
`_tern/quiet-grip.css` to `extraCssFiles`; opt out with
`modules.tern.theme.extraCssFiles = lib.mkForce [ ]` or a replacement list.
With the AI module enabled, Tern's `omp_dir` follows its active OMP agent
directory so CSS imports resolve the same theme catalog.

```nix
{
  modules.tern = {
    themes.company-dark.source = ./company-dark.css;
    theme = {
      dark = "company-dark";
      palette = null;
      extraCssFiles = [ ./terminal-adjustments.css ];
    };
  };
}
```

Plugins: `modules.tern.plugins` is a mergeable registry keyed by native manifest
ID (1–32 lowercase letters, digits or hyphens; `tern` is reserved). Every entry
has `enable` (default false), `source` (required when enabled) and
`runtimePackages`. No third-party plugin is fetched or enabled implicitly. The
bundled entries are in `modules/home/packages/_tern/registry.nix`, with sources
pinned in `_tern/plugin-sources.nix` rather than as flake inputs. Public and
downstream modules contribute entries through the same contract:

```nix
{ inputs, lib, pkgs, ... }: {
  modules.tern.plugins = {
    # A registry module: use a pinned input or a reviewed local source directory.
    company-tools.source = lib.mkDefault (inputs.company-plugins + "/tern/company-tools");
    local-tools = {
      enable = true;
      source = ./plugins/local-tools;
      runtimePackages = [ pkgs.git ];
    };
  };
}
```

A profile may default an entry on with `lib.mkDefault true`; a host can set it to
false without `mkForce`. Runtime packages merge with downstream contributions;
use `lib.mkForce` to replace them. Disabled entries build nothing.

Sources enter the immutable store, and build-time validation checks the manifest
without executing plugin code. Home Manager owns individual `plugins/<id>.path`
pointers, never the writable plugins directory; disabling an entry removes its
pointer, not plugin data or manually installed plugins. Before `writeBoundary` a
read-only guard aborts activation if an existing source directory, symlinked
directory or `.path` alias would shadow an enabled managed plugin (by manifest
ID, even with a different filename). Move the old source and alias outside the
active plugins directory yourself; nothing is deleted, adopted or executed.

Runtime packages enter the home profile and managed GUI/CLI/service PATHs. Changes
apply to newly started processes; run `tern plugin reload` to update a running
daemon, and reopen a running GUI. Plugins are trusted code with filesystem,
process and network APIs. Their host half runs on the daemon's machine, their
window half in the local GUI; configuring a client does not deploy plugins to a
remote server. Plugin-specific configuration and credentials remain the plugin's
responsibility, and enabling a plugin does not configure its backing services.

### User services

The local session daemon (Linux only) and remote server are different processes.
They use systemd user units on Linux and, for the remote server, a launchd agent
on Darwin; neither runs as root. On Darwin `services.tern.daemon` is rejected:
Tern.app supervises its own daemon. Remote serving is opt-in, always uses
`remote serve --user`, and disables relay explicitly with `--relay none`. The
remote listener defaults to loopback; no firewall or Linux lingering policy is
changed, and access policy, authorized keys, certificates and credentials remain
mutable files outside the Nix store. Module-owned flags cannot be replaced through
`extraArgs`. The local daemon defaults to restart `always` so native idle exit does
not leave it unavailable; `on-failure` permits idle exit and then needs a manual
restart.

Before the first switch, preserve or close active sessions, quit Tern, and
explicitly disable/unload the old native or installer supervisor. Activation only
inspects known old labels/units and fails before changing files if they are still
registered; it never boots them out. Darwin checks `so.stencil.tern.remote` (what
`tern remote install --user` registers) and also fails while
`launchctl print-disabled` lists it as enabled, since launchd loads it again at
the next login: `launchctl disable` the reported label. Linux checks
`tern-daemon.service` and `tern-remote.service`, and fails if systemd cannot be
inspected. Retire custom third-party supervisors manually.

Stable profile wrapper paths keep ordinary executable/environment/socket changes
out of launchd plists, and systemd uses `X-SwitchMethod=keep-old`: changes take
effect on the next start rather than terminating running panes. Changing launchd
supervisor policy or disabling services can still stop processes. Darwin logs go
to `remote.log` under the remote state directory; Linux uses the journal. On
Linux, `tern-daemon-managed.service` is bound to `graphical-session.target` so it
sees the session's display variables; `tern-remote-managed.service` stays on
`default.target` for headless serving.

## Kata

`aw1cks.modules.home.kata` is independent of Tern. Import it at the host's
composition root, then opt in with `services.kata.enable = true`. The service does
not manage the `tern-kata` plugin worker, which stays under the plugin's own
opt-in supervision.

`packages.<system>.kata` packages the upstream dedicated release archive (it
includes the production web UI and vendored dependencies, unlike the Git tag
archive) and identifies itself as `nixpkgs`, so `kata update` cannot replace it.
Updates belong in `modules/home/packages/_kata/package.nix`. It carries
`browser-auth.patch`: with a configured static token, unauthenticated loopback
browser-session bootstrap is disabled, because loopback identifies a machine, not
an OS user. Review the patch on every Kata update and drop it only after
equivalent upstream protection is verified.

### State, authentication and clients

State defaults to `$XDG_STATE_HOME/kata`: the SQLite database, native mutable
`config.toml`, runtime records, `auth-token` and a private `run/` socket
directory. Relative paths, the Nix store, parent components and paths too long
for the socket are rejected. The runner creates private state (0700) and an
atomically generated random bearer token (0600) if absent, reuses an existing
private owned regular token file, and refuses unsafe files without replacing
them. Tokens and database data never enter the Nix store; disabling the service
preserves both. Do not put the token in shell history or Nix configuration.

The API listens only on a Unix socket below `<stateDirectory>/run`:

| Platform | API socket | Owner | Client selection |
| --- | --- | --- | --- |
| Linux | `run/api.sock` | `kata-managed.socket` (systemd activation) | `KATA_SERVER=unix://<stateDirectory>/run/api.sock` |
| Darwin | `run/kata/<storage hash>/daemon.sock` | Kata, bound by the launchd daemon | Local discovery through the runtime record |

Kata adopts only systemd sockets, so Darwin runs an always-on launchd daemon on
Kata's native socket instead; its `XDG_RUNTIME_DIR` is `<stateDirectory>/run` to
keep the socket out of the shared `TMPDIR` fallback. The browser UI, which cannot
use a Unix target, keeps a separate loopback TCP listener (`listenAddress`,
`port`); `kata ui` refuses an explicit Unix target on Linux.

Lifecycle ownership lives in Kata's `config.toml`. Both the runner and a Home
Manager activation step add `socket_activation = "systemd"` (Linux) or
`autostart = false` (Darwin) when absent, before any client can run, even while
the service is stopped. A conflicting existing value fails activation and the
runner without rewriting the file; resolve it by hand. With these keys Kata
refuses detached starts, implicit autostart and stale-version replacement.

`_kata/connection.nix` defines one connection environment for the daemon and its
clients (`KATA_HOME`, `KATA_DSN`/`KATA_DB`, `KATA_AUTH_TOKEN_FILE`, `KATA_SERVER`).
The home-profile `kata` command and the bundled `tern-kata` helper bind it in
their launchers, so a new client invocation does not depend on login-shell
environment inheritance. Reopen existing Kata panes/clients after activation.
On Linux the explicit socket makes Kata treat the connection as `remote` and take
precedence over workspace `.kata.local.toml` server overrides; use an explicit
`--daemon` selection to target another backend. The generic `packages.kata` output
remains an unconfigured upstream CLI.

### Supervision and upgrades

The managed daemon runs `kata daemon start --foreground`, exec'd by the runner so
the PID matches systemd's `LISTEN_PID`. On Linux the first connection to
`kata-managed.socket` starts `kata-managed.service`; stopping only the service
leaves the socket active, so stop both units to keep Kata unavailable, and use
`systemctl --user restart kata-managed.service` (Kata refuses
`kata daemon start|stop|restart` and `kata update` in a socket-activated home). On
Darwin, `org.nix-community.home.kata-managed` starts at login. `autostart = false`
leaves the socket or agent registered for manual starts. A concurrent foreground
daemon is rejected by Kata's ownership checks; retire any manually started daemon
in the state directory before enabling management. Darwin logs go to `daemon.log`
under the state directory; Linux uses the journal.

Ordinary rebuilds never replace the database-owning process (stable runner paths,
`X-SwitchMethod=keep-old`): package, state, listener and browser-auth changes need
a deliberate restart, which discards process-local browser sessions. Before
upgrading or relocating a database: stop the service through its user manager (on
Linux, both units), back up the entire private state directory, rebuild, then
explicitly start it. Native startup may migrate the SQLite schema in a way older
binaries cannot open. Disabling management does not delete or downgrade state.

## ABKit and ovnfs

`aw1cks.modules.home.abkit` and `aw1cks.modules.home.ovnfs` are independent of
Tern: import them at the host's composition root, then opt in with
`modules.abkit.enable` / `modules.ovnfs.enable`. Both pin Stencil's public
release archives, so unlike Tern they need no manual import.

With ABKit enabled, Tern's browser blocks and omp's WebKit browser use the pinned
engine, and omp no longer downloads or updates its own copy in `~/.o2/lib/abkit`.
Browser blocks then run no Safari extensions;
`modules.tern.environment.STENCIL_WEBKIT = "system"` switches them back to
Safari's WebKit.

With ovnfs on PATH, omp points agents at ovnfs checkouts and runs isolated
subagents in them. `ovnfs update` cannot replace the store binary; after a
rebuild that updates it, `ovnfs restart` moves the running daemon onto it. Linux
mounts need `fusermount3`.

Leave Tern's own ABKit and ovnfs installers unused: they manage separate,
self-updating copies.

## Rust toolchains

`aw1cks.modules.home.rust` keeps rustup as the toolchain dispatcher, so
`rust-toolchain.toml`, `cargo +<toolchain>` and MSRV toolchains work unchanged.
It links Nix-built rust-overlay toolchains into rustup as custom toolchains
(`aw1cks.rust.toolchains`) through `home.file`, so the Home Manager generation
keeps them alive across garbage collection. Activation makes
`aw1cks.rust.defaultToolchain` the rustup default only when none is set. rustup
refuses channel names (`stable`, `nightly`, versions) for custom toolchains, so
those still download through rustup, and the module rejects the name `none`.
Linked toolchains cannot take `rustup component add` or `target add`: declare
extensions and targets in Nix instead.

`home.sessionVariables.RUSTUP_HOME` (default `~/.rustup`) is the shared location
for managed links, shell sessions and default-selection activation. To relocate
it, set it in Home Manager to an absolute path inside the home directory;
activation uses the configured location, not an inherited shell override.

`modules/home/dev/_rust-toolchains.nix` is shared by the rust, language-server and
editor modules. Editors get one rust-analyzer from the Nix stable toolchain and,
with the rust module, rustup's proxies on their wrapper PATH, so every compiler,
Cargo, Clippy and rustfmt call follows the project's toolchain file as in a shell.
On NixOS, prefer the linked Nix toolchains: nixpkgs' rustup patching breaks
downloaded toolchains after an upgrade plus GC (see the comment in
`_rust-toolchains.nix`).

## Shared Namespaces

The public reusable namespace in this repo is `aw1cks.*`:

- `aw1cks.modules.<target>.*`: atomic reusable modules
- `aw1cks.profiles.<target>.*`: reusable bundles built from those modules
- `aw1cks.hostFacts`: normalized host metadata declared in `hosts/facts.nix`
- `aw1cks.identities`: named identity registry
- `aw1cks.identity.default` and `aw1cks.identity.selected`: default identity selection
- `aw1cks.roles`: constructor-owned role mapping

Downstream repos can keep using `aw1cks.*` as the shared upstream contract while adding their own local namespace for private modules and profiles.

Generic Home Manager networking belongs under `modules/home/networking/`.
The `aw1cks.modules.home.tailscale-serve` atom exposes the
`services.tailscale-serve.endpoints` registry. Hosts explicitly import and enable
this owner; endpoint declarations do not enable it. The registry is authoritative
for the node's complete Serve configuration: manual Serve entries are replaced
rather than merged. A host keeps the owner enabled with an empty registry so the
next activation clears retired endpoints.

The opt-in Darwin `aw1cks.modules.darwin.tailscale-app` atom retains the
Standalone app and applies declared client preferences at rebuild/login. It does
not replace the VPN, manage enrollment, or continuously enforce GUI preferences.
Serve remains independently authoritative.

## Identity Model

`modules/schema/identity.nix` defines:

- `aw1cks.identities.<name>` entries with `fullName`, `email`, `username`, optional `homeDirectory`, `authorizedKeys`, `passwordlessSudo`, and `network`
- `aw1cks.identity.default` as the default selected identity name
- `aw1cks.identity.selected` as the resolved default identity entry

An identity's `network` describes where that identity's machines live:

- `network.tailnetDomain`: the tailnet's MagicDNS suffix, for example `example.ts.net`
- `network.domains`: the DNS domains its hosts live in, in lookup order, without the tailnet domain
- `network.ssh.port`: the SSH port its hosts listen on (22 unless set)
- `network.ssh.hosts.<name>.port`: SSH hosts this flake doesn't configure that use a different port; hosts that follow `network.ssh.port` need no entry

Constructors pass the selected identity to NixOS, nix-darwin and Home Manager modules (embedded and standalone) as the `identity` module argument. Hosts can opt into a specific identity with `hostFacts.identity`.

Machine behaviour derived from an identity applies only to hosts whose facts name it with `identity = "<name>"`.
A host that falls back to `aw1cks.identity.default` still gets the identity's user, home directory and keys, but no derived `tailnetHost` and no passwordless sudo.
This keeps a downstream host that reuses the default identity from silently inheriting another machine's tailnet or sudo policy.

- `passwordlessSudo`: NixOS hosts naming the identity default `security.sudo.wheelNeedsPassword` to `false`; every key in `authorizedKeys` then gets root there.

Constructor resolution is:

1. host-local constructor fields when explicitly set
2. matching values from `hostFacts`
3. selected identity values from `aw1cks.identities`
4. a platform-appropriate default home directory when needed

## Host Facts

`hosts/facts.nix` declares `aw1cks.hostFacts` directly as a module option value.

Required fields per host:

```nix
{
  system = "...";
  kind = "nixos" | "darwin" | "home-manager";
  roles = [ ... ];
}
```

Optional shared metadata includes fields such as:

```nix
{
  identity = "...";
  user = "...";
  homeDirectory = "...";
  hostName = "...";
  tailnetHost = "my-host.example.ts.net"; # optional; derived when the identity has a tailnet
  sshPort = 2222; # optional; derived from the identity's network
  tags = [ ... ];
}
```

`tailnetHost` is machine metadata used by the opt-in Tailscale Serve and Darwin
Tailscale.app modules to check node identity. When the host's facts name an
identity that sets `network.tailnetDomain`, constructors derive it as
`<hostName>.<tailnetDomain>`, using the configuration name when `hostName` is
unset (the host part for standalone Home Manager). Set it in facts only for a
host whose tailnet name differs.

`sshPort` is derived the same way: the identity's `network.ssh.port` for hosts
whose facts name the identity, or 22 for nix-darwin hosts because macOS Remote
Login always listens there. NixOS constructors default `services.openssh.ports`
to it, and the shared SSH client config connects to it. Set it in facts only
for a host that differs. A host with no derived port keeps sshd's own default,
except that the `server-security` module keeps management SSH on 222 and runs
endlessh on 22 only when sshd doesn't listen there.

Facts are for safe shared metadata only. Keep these out of facts:

- host-local `module` payloads
- embedded `home` payloads
- local file paths
- NVIDIA pin files
- secrets and `age.secrets.*` wiring

`hosts/default.nix` is the explicit repo-local host loader. It imports `hosts/facts.nix` and each `hosts/<name>/configuration.nix`; host-local support files (`hardware-configuration.nix`, `disko.nix`, provisioning helpers) stay private to that host unless its root or provisioning wrapper consumes them deliberately.

## Constructors

The three host constructors are `modules/constructors/nixos.nix`, `darwin.nix` and `home-manager.nix`. They all:

- resolve a matching facts entry
- assert the configured target kind and system
- inject `hostFacts` via `specialArgs` or `extraSpecialArgs`
- expand role-derived imports from `modules/roles/defaults.nix`
- add shared baseline imports from `modules/constructors/_lib.nix`

NixOS and darwin constructors also forward the same `hostFacts` through
`home-manager.extraSpecialArgs` into their embedded homes, so Home Manager modules
consume the same machine facts regardless of deployment mode.

Constructors own package-set creation: `modules/constructors/_lib.nix` builds one configured `pkgs` per target so NixOS, nix-darwin, and standalone Home Manager share `allowUnfree`, NVIDIA license acceptance, `pkgs.unstable`, and `pkgs.llm-agents`. `modules/shared/nixpkgs.nix` is only a marker module. For NixOS the constructor uses `inputs.nixpkgs.nixosModules.readOnlyPkgs` and provides `nixpkgs.pkgs` directly, so module-side `nixpkgs.config` is never mixed in.

The NixOS constructor resolves identity, username, and home directory first, then passes them into the reusable primary-user module `modules/nixos/user/default.nix`.

## Role Expansion

Roles are labels in `hostFacts.roles`, mapped onto reusable profiles per target by `modules/roles/defaults.nix`, which is authoritative for the live mapping. Hosts declare roles once in `hosts/facts.nix`; constructors expand them before host-local modules, so host-local modules still override through normal module ordering. Unknown role names fail constructor assertions during evaluation.

## Host Configuration Shapes

`configurations.home` is for standalone Home Manager hosts.

- attr names must follow `user@host` or `user@host.domain`
- the `user` segment must match the resolved constructor user
- `nvidia.enable` and `nvidia.pinFile` provide the shared standalone Linux NVIDIA contract
- Linux hosts get `targets.genericLinux.enable` plus `/nix/var/nix/profiles/default/bin` on `home.sessionPath`, because the `nix.sh` that `genericLinux` sources only exports the per-user profile and leaves a daemon-installed Nix or Lix client off `PATH`
- Generic Linux homes default `systemd.user.systemctlPath` to `/usr/bin/systemctl` with `lib.mkDefault`, because the distro client can fall back to the user D-Bus connection when the private systemd socket is stale; hosts can override it

`configurations.nixos` is for NixOS systems.

- hosts can provide an optional embedded `home` payload, imported through `aw1cks.modules.nixos-home-manager.default`
- the shared primary-user module imports `aw1cks.modules.nixos.user-shell-policy`, and profiles can set `aw1cks.user.shellPolicy` to choose the resolved login shell centrally

`configurations.darwin` is for nix-darwin systems.

- hosts can provide an optional embedded `home` payload
- the constructor derives `system.primaryUser`, `users.users.<name>.home`, and Home Manager username/home-directory defaults from resolved identity data

Profiles stay small and import reusable atoms; host roots compose them through profiles or direct imports rather than copying ad hoc configuration.

Because `aw1cks.modules.*` and `aw1cks.profiles.*` are exported as deferred modules, any config that depends on `pkgs` must live inside a real module function such as `{ pkgs, ... }: { ... }` so it is evaluated in the target module system rather than in the outer flake-module context.

Host-local storage ownership stays under `hosts/<name>/disko.nix`, with the shared `disko` input imported by the NixOS constructor. Provisioning-specific bootstrap access stays repo-local: `flake.nixosModules.installer-bootstrap-ssh` is for installer or kexec environments, not final host imports.

### Opt-in mpv upscaling

The `multimedia-apps` module (included by the `multimedia` role) imports the mpv
upscaling module. Enable it per host:

```nix
configurations.darwin.mbp.home.modules.mpv.upscaling.enable = true;
```

`artcnn.enable` and `anime4k.enable` under `modules.mpv.upscaling` omit a shader
family; profile names and pipelines are defined in the module. For a Home Manager
configuration without `multimedia-apps`, import
`config.aw1cks.modules.home.mpv-upscaling` directly and enable mpv separately.

After rebuilding, select exactly one profile: `mpv --profile=anime4k <file>`. In
Syncplay, enable **Show more settings** and set **Player Arguments** to
`--profile=<name>`. No profile is applied to default playback. Larger models cost
more GPU time and are not guaranteed to look better on every source; A+A HQ is
intended only for enlargement of at least 2x. With mpv statistics open (`Shift+I`,
then `2`), look for `Anime4K` restoration and upscale passes.

## Validation

Validation is intentionally narrower than a full switch or deployment.
See [`docs/validation.md`](./validation.md) for the current `nix flake check` coverage and its limits.
