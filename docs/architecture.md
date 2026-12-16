# Architecture

This repo is both a reusable public Nix library and a small live-config repo for a few public hosts.

The stable split is:

- reusable schema, constructors, profiles, and integrations live under `modules/`
- repo-local host composition roots live under `hosts/`
- downstream starter material lives under `templates/default/`

## Generated Flake

`flake.nix` is generated.

The source of truth is `modules/flake-file.nix`, which:

- imports `inputs.flake-file.flakeModules.default`
- imports `modules/_internal/flake-file-inputs`
- exports `flakeModules.default`
- exports `flakeModules.downstream-flake-file`
- exposes `templates.default`

The hidden `modules/_internal/flake-file-inputs/default.nix` file is the reusable downstream `flake-file.inputs.*` contract. Runtime consumers of those inputs live in visible modules under `modules/integrations/`.

### Operational entry points

Shared flake apps are the canonical interface: `nix run .#rebuild`,
`nix run .#update -- [inputs...]`, `nix run .#clean -- [days]`, and `nix run .`
for the default rebuild app. Update forwards input names and flags to
`nix flake update` (except checkout-changing `--flake`) and
regenerates the flake at the repository root, then archives all input sources
into the local store. Only update performs best-effort GitHub authentication;
rebuild does not inject credentials into NH. Clean defaults to 7 days and accepts
`--gc-only` or `--optimise-only` for the separate operations. There is no
justfile: the apps are the only operational interface, so nothing duplicates
their logic outside Nix.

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

The reusable Neovim module configures Avante.nvim to use OMP through ACP; see
[Avante.nvim with OMP ACP](./avante-omp.md) for its operational contract.

`aw1cks.modules.home.language-servers` provisions the shared server packages in
Home Manager's user environment; `aw1cks.profiles.home.developer` includes it.
Neovim reuses the same package list in its private wrapper PATH without requiring
the developer profile. Server configuration and discovery remain client-owned.

OMP additionally needs generated `agent/lsp.json` beneath its active config root,
because built-in definitions do not match several nixpkgs server names and omit
others. The AI module owns that file: XDG mode uses `~/.config/omp`, legacy mode
uses `~/.omp`. See [shared language-server packages](./neovim.md#shared-language-server-packages).

The shared AI module loads composed OMP settings through an immutable
`PI_CONFIG_FILES` overlay and keeps the main config writable. Its package is the
single launch contract for shell, Tern, and editor consumers. Storage defaults to
the existing environment; opting into `modules.ai.omp.storage = "xdg"` requires
an offline manual move of existing config and storage. Activation leaves the
writable main config untouched; old generated settings need a one-time manual
review. The launcher creates XDG category directories and refuses a remaining
legacy agent directory, without migration markers or transaction machinery.
A narrow upstream patch preserves project-plugin `.omp` discovery.
See [OMP settings and storage](./omp.md) for commands and backup/recovery limits.

### Shared YAML schemas

`modules/home/editors/yaml-schemas.nix` exports
`aw1cks.modules.home.yaml-schemas`; both Neovim and Zed import it. Builder sources
and pins live under `modules/home/editors/_yaml-schemas/`, not the Zed subtree.
The Home Manager contract is `aw1cks.yaml`: additive `kubernetes.extraCRDs`,
`kubernetes.manifestGlobs`, and `extraSchemas`, with read-only
`kubernetes.schemaPackage`, `kubernetes.kubernetesVersion`, and
`schemaAssociations` outputs. Ordinary list definitions append; `lib.mkForce`
can intentionally replace manifest globs. Generic `xdg.dataFile` links under
`yaml-schemas` retain local schema dependencies for both editors.

SchemaStore keeps broad YAML coverage; the pinned Kubernetes bundle applies only
to selected manifest globs. Exact GVK dispatch leaves unknown resources
unvalidated in the editor; strict kubeconform instead reports missing schemas,
without remote fallback. There is no kubeconfig/cluster discovery. Local schemas
and CRDs enter the world-readable store; remote schema URIs can fetch at runtime.
Downstream release-specific CRDs override matching bundled GVKs, not unrelated
schemas. See [downstream schema composition](./downstream-template.md#shared-yaml-kubernetes-and-crd-schemas)
for examples and reference/security boundaries.

## macOS Linux guests

`mbp` explicitly imports two independent, opt-in guest integrations; Darwin
desktop profiles do not enroll other hosts.

- `aw1cks.modules.darwin.linux-builder` uses
  `pkgs.unstable.darwin.linux-builder-vz`: 2 CPUs/jobs, 2 GiB RAM, a 20 GiB
  sparse writable disk, and a 120-second connection-idle shutdown timeout.
  It advertises `aarch64-linux` and Rosetta-backed `x86_64-linux`, with an
  explicitly empty `supportedFeatures` list: no `kvm`, `benchmark`, or
  `big-parallel`. The upstream minimal guest keeps an isolated Nix store,
  localhost SSH endpoint and low-space GC; it has no container daemon.
  It waits for an IPv4 DHCP lease before accepting build connections; an
  early IPv6 address alone does not provide working outbound connectivity
  and would otherwise let cache requests race IPv4 readiness.
  `ephemeral` resets the writable disk when launchd starts the service,
  **not** after each idle shutdown/wake cycle.
- `aw1cks.modules.home.colima`, enabled by `modules.colima.enable`, installs
  Colima, Docker CLI, Compose and Buildx without a VM service. Its
  `~/.colima/_templates/default.yaml` selects VZ, host architecture,
  VirtioFS, Rosetta, Docker and disabled Kubernetes, initially 2 CPUs,
  2 GiB RAM and a 40 GiB sparse data disk. `modules.colima.mounts` is an
  explicit project allowlist; `mbp` shares only `~/Documents/git` writable.
  Colima's internal mounts remain separate. An empty allowlist renders
  `mounts: null`, because upstream interprets `[]` as writable whole-home sharing.
- `packages.<darwin-system>.colimabar` builds upstream v0.4 at a fixed
  revision/hash for the native architecture and ad-hoc signs the app bundle.
  `aw1cks.modules.home.colimabar` / `modules.colimabar.enable` installs it
  through Home Manager's Applications path. Focused adjacent patches replace
  Homebrew executable discovery/PATH (including Open Shell), drain combined
  subprocess output before waiting for exit to prevent full-pipe deadlock, and
  align New Instance's displayed defaults and numeric fallbacks to 2/2/40.
  Explicit user resource overrides remain supported.

Install Rosetta and accept its license explicitly before using either guest;
activation never installs it. The M2 Pro does not support accelerated nested
KVM/NixOS VM tests; Linux builds and derivation checks remain supported.
Customized builder images may need the cached default builder as a temporary
bootstrap; no separate Linux machine is required. Use the
[temporary bootstrap composition](./validation.md#first-builder-activation-without-another-linux-machine),
then replace it fully; never run two builders on the same port.

`mbp` explicitly grants the selected identity's `authorizedKeys` access to the
guest's `builder` account. This includes every key in that identity, not just the
Mac's key; other hosts do not inherit this grant. The guest accepts these
declarative keys alongside Nix's runtime daemon key. The daemon private key
remains root-only, and the host SSH listener remains bound to localhost.
For an interactive shell after activation, use your matching personal key:

```sh
ssh -F /etc/ssh/ssh_config -i ~/.ssh/id_ed25519 linux-builder
```

Using the system SSH configuration avoids user hostname canonicalization rules.
This is trusted access inside the builder VM; ephemeral guest changes are not a
substitute for declarative configuration.

Colima retains its supported upstream image. Lifecycle is exclusively explicit
`colima start/stop/restart` or tray actions. Rebuilding and opening the app do
not own guest lifecycle. Launch at Login is off by default and optional app
login launch is separate from guest startup; there is no activation-time launch.
Template changes affect new profiles only; Colima owns existing mutable
`colima.yaml`, VM disks and named volumes. No `COLIMA_HOME` or `DOCKER_CONFIG`
override separates terminal and GUI configuration.
The Darwin developer GUI bundle no longer installs Podman Desktop. Removing
that application does not delete existing Podman machines or workload data.

Docker owns mutable `~/.docker/config.json`, contexts and credentials. Only
`~/.docker/cli-plugins/docker-compose` and `docker-buildx` are managed symlinks;
neither Home Manager's Colima service nor its Docker CLI module is enabled.
Explicit Colima actions may select their Docker context without replacing other
contexts or credentials. Reverting the configuration does not delete persistent
Colima workloads. Keep a known-working Darwin generation for recovery; no custom
pruning, snapshots, socket proxy or shared host/guest Nix store is introduced.
See [validation](./validation.md#macos-linux-guests) for runtime acceptance limits.

## Zen Browser site styles

`aw1cks.modules.home.zen-browser` installs losuler's
[Modern Hacker News Userstyle](https://github.com/losuler/hacker-news-userstyle)
in the managed `default` profile's `chrome/userContent.css`. The upstream
1.1.0 light and dark styles are pinned by revision and separate SHA-256 hashes
in `modules/home/packages/zen-browser.nix`; updates require changing the pins.
The styles target `https://news.ycombinator.com`; `prefers-color-scheme`
automatically selects the light/dark appearance. Story titles retain the
upstream 18px size; the local override raises table text and comments to 16px.
Other sites and Zen's UI are unchanged.

The module enables `toolkit.legacyUserProfileCustomizations.stylesheets`.
At build time, `_zen-browser/user-content.py` combines the two styles under
light/dark media queries and marks declarations important: normal user-origin
rules otherwise lose to website styles. The upstream document scopes remain
intact. Stylus is not required for this theme; existing extensions remain installed.

On macOS, the content sandbox cannot follow Home Manager's CSS symlink into
the Nix store by default. The profile's
`security.sandbox.content.mac.testing_read_path1` grants access to the exact
rendered CSS store path. The sandbox stays enabled at its normal level; there
is no directory-wide `/nix/store` allowance or mutable stylesheet copy.
The allowance follows the configured stylesheet derivation when it changes.

Dark Reader's extension policy blocks it only on Hacker News, avoiding
double-theming while retaining it elsewhere. This uses Firefox 153+'s
`runtime_blocked_hosts` policy. Rebuild through `nix run .#rebuild`, then fully
restart Zen to load the profile CSS and policy changes. Existing unmanaged
`userContent.css` files may need backing up before Home Manager can install
its link; activation does not overwrite them automatically.

## Zen corp profile and Finicky

`modules.zen-browser.corpProfile.enable` adds a `corp` Zen profile beside
`default`. Profiles keep separate cookies, site data, history, saved logins
and extension storage. Policies, including force-installed extensions, apply
to both.

On macOS, `aw1cks.modules.home.finicky` writes `~/.config/finicky.js`:
OpenVPN Access Server web sign-in pages (`/saml/redirect/?RelayState=vpnauth~~…`,
or anything Tunnelblick opens) open in the `corp` profile; all other URLs open
in `default`. Finicky 4.2.2 resolves profiles only for Chromium browsers, so
the config passes `open -n --args -P <profile>` itself. Finicky's menu bar
icon is hidden. The Finicky app is a cask in `modules/darwin/homebrew.nix`.
macOS requires a one-time manual step to make Finicky the default browser.

## LearnHarness

`packages.<system>.learnharness` repackages the pinned upstream DMG on
`aarch64-darwin` and AppImage on `x86_64-linux`. The macOS bundle keeps its
upstream signature. The Linux package uses the Nixpkgs AppImage wrapper and
keeps upstream's desktop-launch flags, including `--no-sandbox`.
The Home Manager desktop profile imports `aw1cks.modules.home.learnharness`
without enabling it. `mbp` and the NixOS `desktop` set `modules.learnharness.enable = true`.

Home Manager only installs the app. LearnHarness still owns its profile at
`~/Library/Application Support/LearnHarness` on macOS, or
`${XDG_CONFIG_HOME:-$HOME/.config}/LearnHarness` on Linux, including lessons,
settings, and credentials. No data migration is needed. On macOS, quit the
manual copy before opening the Home Manager copy. Once you confirm the lesson
history is present, you can remove just the old `/Applications/LearnHarness.app`.
For the Nix-managed copy, turn off **Settings → General → Automatic updates**
and update the version and both hashes in
[`learnharness/_sources.nix`](../modules/home/packages/learnharness/_sources.nix)
instead.

## Tern

`aw1cks.modules.home.tern` defines opt-in `modules.tern` settings and independently
opt-in `services.tern.daemon` (Linux only) / `services.tern.remote`. The desktop
profile imports the definitions without enabling them. The public `mbp` host
enables the remote server; Tern.app runs its own session daemon there.

Tern 0.9.41 is packaged by this flake and selected automatically on macOS arm64,
Linux x86-64 and Linux arm64. The unrelated nixpkgs `tern` package is not this
terminal. After importing the authenticated archive below, a home can simply use:

```nix
{
  modules.tern.enable = true;
}
```

### Binary packages and manual import

The closed-beta build service requires an interactive login. Nix never stores
download credentials or tries to fetch a login page: `requireFile` pins the
archive's exact filename and flat SHA-256, and tells you how to supply it when
missing. The reviewed pins live in
[`modules/integrations/_tern-sources.nix`](../modules/integrations/_tern-sources.nix).

| Nix system | Required upstream archive |
| --- | --- |
| `aarch64-darwin` | `Tern-0.9.41-macos-arm64.dmg` |
| `x86_64-linux` | `Tern-0.9.41-linux-x86_64.tar.gz` |
| `aarch64-linux` | `Tern-0.9.41-linux-arm64.tar.gz` |

1. Sign in at <https://build.stencil.so/tern> and download the pinned version for
   the build host. Use the macOS disk image, or the Linux **glibc** tarball,
   not the musl build.
2. Keep the exact filename above (remove any browser-added duplicate suffix).
3. On the machine that will build it, import the archive. For example on amd64:

   ```sh
   archive="$HOME/Downloads/Tern-0.9.41-linux-x86_64.tar.gz"
   nix hash file --type sha256 --sri "$archive"
   nix-store --add-fixed sha256 "$archive"
   nix build .#tern
   nix run .#tern -- --version
   ```

   The printed hash must match the platform's pin. Importing a differently
   named or different-version file does not satisfy `requireFile`.
4. Rebuild Home Manager. Remove a previous `modules.tern.executable` override to
   select the packaged binary. Existing constructors allow unfree packages;
   independent Home Manager package sets must permit this unfree application.

Repeat the import for each independent build machine/store. Downloading all
three archives on a Mac does not seed a Linux machine's store. Transfer the
archive and import there, or copy the returned source store path to a private
builder with `nix copy`. Keep the original download: an unreferenced source may
be garbage-collected and need importing again. Neither downloads nor user state
are moved or deleted by the package.

The macOS package preserves the signed/notarized `Tern.app` under
`$out/Applications`, with an external CLI wrapper; it does not strip, patch or
re-sign the application. The package extracts the disk image without mounting it.
Verify an installed package after store registration:

```sh
package="$(nix build .#tern --no-link --print-out-paths)"
codesign --verify --deep --strict "$package/Applications/Tern.app"
"$package/bin/tern" --version
```

Do not execute the signed bundle inside its Nix builder: macOS can attach
app-management metadata before output canonicalisation. Version/signature checks
on Darwin run after registration. Linux uses `autoPatchelfHook`, declared
graphics/windowing/WebKit/audio libraries, runtime helper wrappers and the real
upstream icons; both Linux architectures share the same native packaging logic.
Non-NixOS Linux still needs the existing Home Manager generic GPU setup to
provide host-compatible drivers at `/run/opengl-driver`.

Enabling `modules.tern` also installs the `xterm-kitty` entry under `~/.terminfo`,
where system curses applications can find it on macOS and on Linux, including
non-NixOS hosts. It compiles just the terminfo entry from Kitty's source; it
does not install Kitty or set `TERMINFO` globally.

Packaged Tern disables its self-updater. Update the version and all source hashes,
import the new archives and rebuild instead; running daemons adopt the new
executable on their next start without an automatic destructive restart.
These authenticated unfree artifacts are not added to public CI builds or the
public cache closure. Do not commit or redistribute archives/binaries without
permission from the licence holder.

Once verified, an old manually installed `~/.local/bin/tern` should be retired so
it cannot shadow the package on shell PATH. Nothing removes it automatically.
For a deliberate external install, set `modules.tern.package = null` and an
absolute `modules.tern.executable`; that remains separate from the packaged default.


Use `tern`, or the **Tern** application that Home Manager installs on Darwin and Linux.
The Home Manager profile gives its managed `tern` launcher higher priority than
the package's raw CLI; there is no separate `tern-managed` command. It sets
`TERN_CONFIG_DIR` and `TERN_DAEMON_SOCKET`, then executes the selected backend by
absolute path, never by looking up `tern` on PATH. This avoids recursion and keeps
CLI/GUI clients on the same daemon, including custom paths. Do not point
`modules.tern.executable` at the managed profile command.
Linux's application/file/URL desktop IDs also route through this launcher.
Launching the raw upstream application directly does not inherit custom managed
environment settings.
On Darwin the package's raw `Tern.app` is not installed into the profile; the
**Tern.app** Home Manager copies to `~/Applications/Home Manager Apps` is the
managed launcher. Opening application bundles at two paths makes each renew the
session daemon onto its own executable.

On Darwin the session daemon belongs to Tern.app: a window registers the
bundle's `so.stencil.tern.daemon` launch agent and starts the daemon under it,
an upgrade hands the daemon over to a new process, and Settings › Sessions ›
Daemon › **Start at login** starts it with no window. Keep Tern allowed under
System Settings › General › Login Items & Extensions › Allow in the Background.
A daemon the launcher's window starts inherits its environment; one started at
login gets Tern's defaults, which match this module's default config directory
and socket. Either way, programs and plugins find tools through the `PATH` Tern
captures from the login shell, which includes plugin `runtimePackages`.
The default config directory is `~/Library/Application Support/Tern` on Darwin
and `$XDG_CONFIG_HOME/tern` on Linux. Setting `TERN_CONFIG_DIR` also places Tern's
application state there; it is not a read-only configuration directory.
`modules.tern.socket` is the one socket option for launchers and services.
Its absolute path must fit the platform's Unix-domain socket limit.

### Settings ownership

Tern's `settings.json` remains writable. Activation reconciles declared leaves
and records their ownership in `.nix-settings-state.json`; it preserves
runtime-owned siblings such as `sqlite.recent`. Removing a formerly declared
leaf removes it from the file rather than retaining an obsolete override.

The mbp host declares its audited appearance, cursor and agent preferences in
`hosts/mbp/configuration.nix`, including `expand_thoughts = true` and
`surface_fold = false`. These are host preferences, not new downstream defaults.

Do not treat a Nix-store symlink as enforcement: a native-window test of Tern
0.9.18 showed that saving a preference atomically replaces that symlink with a
writable regular file. The store target is untouched, but ownership of the
live pathname is lost. Full-file replacement at activation is possible, but
would reset runtime state embedded in the same JSON. Keep explicit preference
ownership unless that reset is intentional; no such lifecycle change is enabled.


### Keyboard, links and appearance

Primary means Command on Darwin and Ctrl+Shift on Linux. Primary + physical
left/right bracket splits right/down; Primary + arrows focuses a pane;
Primary + T creates a tab; Primary + 1–8 selects a tab and Primary + 9 selects
the last tab. Physical keys preserve these positions on non-US layouts.
Darwin also keeps the physical Ctrl+Shift digit aliases from WezTerm.

The prefix is **Shift+Space**, released before the following unmodified key:

| Following key | Action |
| --- | --- |
| Arrow | Resize the split |
| `[` / `]` | Previous / next pane |
| `,` / `.` | Previous / next tab |
| `k` / `j` | Previous / next shell prompt (`k` also preserves contextual reply-start navigation) |
| `b` / `f` | Browser back / forward |
| `p` / `u` | Park pane / show parked panes |
| `s` | Session switcher |
| `t` | New shell block |

Shift+Space is reserved; it no longer inserts a space. Ordinary Space is unchanged.
Configure `keyboard.prefix`, `keyboard.primaryModifier`, or disable the map with
`keyboard.enable = false`. `settings.keybinds` overrides individual generated
bindings; an empty action list unbinds a chord. Other native Tern bindings remain.

New agent blocks open in a new tab, including Command+Shift+A on Darwin and
Ctrl+Shift+A on Linux. Set `settings.agent_placement` to `split` or
`replace_if_alone` to change that native placement policy.

Darwin defaults `keyboard.optionAsAlt = "left"`: Left Option sends native Alt/Meta
for Readline and other terminal programs; Right Option retains accents and layout
characters. This explicitly avoids Tern's layout-dependent Auto setting.
Linux keeps native Alt handling. Tern opens web links internally; Alt/Option with
the link-opening click selects the default external browser. If links require
Command-click, use Option+Command-click. File links remain in Tern.

Terminal/code fonts use `aw1cks.fonts.defaults.monospace` (CaskaydiaMono first);
UI fonts use `aw1cks.fonts.defaults.sansSerif` (SF Pro first), provisioned by the
existing desktop font modules. Weight defaults to Medium (500). Tern uses the
same nominal terminal size as WezTerm, capped at 32px, without an extra DPI
conversion. UI size defaults to two pixels below the terminal size (minimum 8px):
the shared defaults are 18px terminal / 16px UI.
Padding is terminal-content padding in whole pixels, defaulting to 16 horizontal
and 12 vertical, with the native 0–40px range.

The terminal cursor defaults to a blinking underline. Programs may temporarily
select another shape (for example Vim's mode cursor); a reset restores the
underline. Built-in file editors retain their native caret shape.
Override these through `settings.cursor`.

`modules.tern.themes.<name>.source` installs an additional CSS theme without
selecting it. Names contain only letters, digits, underscores and hyphens.
`theme.dark` and `theme.light` independently select CSS or OMP catalog names;
null leaves that appearance's selection unmanaged. Dark defaults to
`oxocarbon-dark`; light is unmanaged by default. With the AI module enabled,
Tern's `omp_dir` defaults to its active OMP agent directory (XDG or legacy), so
CSS imports resolve the same theme catalog without depending on a child OMP
launcher's environment. The AI module owns the Oxocarbon JSON there; without
it, Tern provisions the legacy catalog entry itself. No OMP process is required.

Each selected appearance gets an internal `nix-managed-dark.css` or
`nix-managed-light.css` wrapper. Those names are reserved. Composition order is
the selected base, the optional terminal palette, then `theme.extraCssFiles` in
list order. Later files win subject to normal CSS specificity; nothing adds
`!important`. Use `lib.mkBefore` / `lib.mkAfter` to order contributions from
different modules. There is no inline CSS option.

`theme.palette` follows the selected WezTerm scheme when imported, otherwise
the shared Oxocarbon palette. It requires `background`, `foreground`,
`cursor_bg`, eight `ansi` and eight `brights` colors; other WezTerm scheme
fields are accepted. Set it to null to preserve the selected theme's terminal
colors, especially when using a light theme. A non-null palette applies to both
selected appearances. Do not compensate values for renderer color-space bugs.

```nix
{
  modules.tern = {
    themes.company-dark.source = ./company-dark.css;
    themes.company-light.source = ./company-light.css;
    theme = {
      dark = "company-dark";
      light = "company-light";
      palette = null;
      extraCssFiles = [ ./terminal-adjustments.css ];
    };
    settings.theme = "Light"; # Defaults to Dark; native settings remain overridable.
  };
}
```

Theme assets install even with `theme.enable = false`; that switch controls
wrappers and generated selection settings only. Raw `settings.theme_dark` and
`settings.theme_light` overrides bypass wrapper selection and its CSS layers.
Prefer `theme.dark` / `theme.light` when composing additional CSS.

The shared Tern module prepends `_tern/quiet-grip.css` to `extraCssFiles` with
`lib.mkBefore`, so downstream consumers inherit the quieter pane grip without
host-local wiring. It stays centered but is smaller, transparent and lifted
into the top inset, clear of the first row at the default fonts and padding.
Hover/focus reveal a compact outline; native resting auto-hide, menu and drag
behaviour remain. Other grip types are untouched.

Ordinary `extraCssFiles = [ ./custom.css ];` contributions append after this
default. To opt out, use `modules.tern.theme.extraCssFiles = lib.mkForce [];`,
or force a replacement list containing only your own files. Normal CSS
specificity still applies. Recheck row clearance when changing font sizes or
vertical padding.

Migration: replace `theme.base` with `theme.dark`; `theme.name` is removed because
wrapper names are internal. Home Manager removes obsolete managed theme links.
Fonts, padding and the settings escape hatch remain unchanged.

### Plugins

`modules.tern.plugins` is a mergeable registry keyed by native manifest ID:
1–32 lowercase letters, digits or hyphens, excluding reserved ID `tern`.
Every entry has `enable` (default false), `source` (required only when enabled)
and `runtimePackages` (default empty). No third-party plugins are fetched or
enabled implicitly. Public and downstream modules contribute entries through
the same contract:

The bundled registry in `modules/home/packages/_tern/registry.nix` provides:

| ID | Upstream | Included runtime |
| --- | --- | --- |
| `tern-projects` | [Projects](https://github.com/thegeneralist01/tern-projects) | Rust indexer, built by Nix rather than Cargo at first launch |
| `tern-kata` | [Kata](https://github.com/Dangerboi/tern-kata) | Go CLI and worker |
| `tern-kube` | [Kube](https://github.com/contrafy/tern-kube) | `kubectl` |
| `tern-grafana` | [Grafana](https://github.com/contrafy/tern-grafana) | None required for the basic UI |

All four remain opt-in in the shared module; the public `mbp` host enables them.
Sources are pinned by commit and hash in `_tern/plugin-sources.nix`, not additional
flake inputs. Source defaults can be replaced normally; required runtime tools
merge with downstream `runtimePackages` contributions. To replace that tool set
entirely, use `lib.mkForce`. Disabled entries do not build their sources or tools.
Helm, credential-provider executables, agent harnesses and Grafana command-lens
tools (`promtool`, `amtool`, `logcli`, `curl`) remain optional user dependencies.

After activation, open the command palette and choose Projects, Open kata,
Tern Kube Settings/Explore, or Tern Grafana Query/Settings. Projects' upstream
Command+Option+S binding collides with a native preset on Tern 0.9.13; use the
palette rather than relying on that shortcut. The separate [Kata service](#kata)
below supplies `mbp`'s local backend; other hosts need their own local or remote
Kata daemon. Kube uses your kubeconfig, and Grafana needs backend contexts in
`~/.config/tern-grafana/config.json`. Loading a plugin alone does not configure
these services or credentials. Plugin actions retain upstream permissions and mutation
defaults; enabling Kube is not a read-only cluster policy.

Update the pinned sources and dependency hashes to update managed plugins;
upstream installers cannot replace Home Manager's linked packages. Projects may
still check for upstream releases and notify; its indexer never compiles at
runtime in this package. Do not put credentials in the store-backed sources.

Public and downstream registry modules can also contribute their own entries:

```nix
# A registry module: use a pinned input or a reviewed local source directory.
{ inputs, lib, ... }: {
  modules.tern.plugins.company-tools.source =
    lib.mkDefault (inputs.company-plugins + "/tern/company-tools");
}
```

A profile may set `plugins.company-tools.enable = lib.mkDefault true` under
`modules.tern`. A consuming host can set it to false without `mkForce`, enable
other registry entries, or supply its own:

```nix
{ pkgs, ... }: {
  modules.tern.plugins = {
    company-tools.enable = false;
    local-tools = {
      enable = true;
      source = ./plugins/local-tools;
      runtimePackages = [ pkgs.git ];
    };
  };
}
```

Sources enter the immutable Nix store. Build-time validation checks the upstream
`plugin.toml` schema, matching ID, host/window entry files, stylesheet paths and
source containment without executing plugin code. Home Manager owns individual
`plugins/<id>.path` pointers, never the entire writable plugins directory.
Disabling a managed entry removes its pointer, not mutable plugin data or
manually installed plugins. Before `writeBoundary`, a read-only migration guard
checks existing source directories, symlinked directories and `.path` aliases
by manifest ID. A copy that would shadow an enabled managed plugin aborts
activation with an explicit migration error, even when its filename differs.
Move the old source and any alias pointer outside the active plugins directory
yourself; keep plugin data intact. Nothing is deleted, adopted or executed.
The exact managed `<id>.path` slot remains under Home Manager's normal
ownership/collision handling so generation updates work. Unreadable candidates
fail closed; hidden entries and obvious invalid/nonpackages are ignored.

Enabled runtime packages enter the home profile and are prepended to managed
GUI/CLI and service PATHs after configured environment overrides. The profile's
`bin` directory is also included so plugin subprocesses can invoke the managed
`tern` CLI. Changes apply to newly started processes; activation does not restart
sessions or reload plugins. Run `tern plugin reload` explicitly to update a
running daemon's plugin set. A running GUI may retain its previous environment
until reopened.

Plugins are trusted code with filesystem, process and network APIs. Their host
half runs on the daemon's machine, their window half in the local GUI; configuring
a client does not deploy plugins to a remote server. Window-only `tern.css`
styles do not reach web clients; upstream manifest `styles` do. Plugin-specific
configuration remains the plugin's responsibility; this contract does not
invent a generic settings or secrets format.

### Writable settings ownership

Home Manager links the theme, not `settings.json`. Activation atomically merges
the declared settings into that writable JSON file, preserving unrelated fields
such as SQLite recents and custom keybindings. `modules.tern.settings` overrides
generated defaults; its contents enter the Nix store, so do not put secrets there.
Only declared leaves are owned. Removed declarations remove their formerly owned
leaves/chords rather than leaving obsolete prefix bindings behind.

The private `.nix-settings-state.json` records ownership and interrupted-commit
recovery. Do not edit it. Malformed JSON and output symlinks fail without replacing
settings. An interrupted merge with subsequent external edits fails closed:
preserve both files and resolve the ambiguity before applying again.
Reapplying unchanged settings does not rewrite the file.

Preferences are merged after file linking and before launchd/systemd service
startup, so newly started services cannot read the previous settings generation.

Quit Tern's GUI before rebuilding to avoid racing its preference writes, then
reopen it to load the changed preferences; the daemon need not be restarted.
No application shutdown or reload is forced. GUI changes to managed values last
until the next
activation. Disabling the entire feature preserves mutable settings/state;
disable individual generated settings and activate once first if their owned
values should be removed. User state, keys and histories are never garbage-collected.

### User services and migration

The local session daemon (Linux only) and remote server are different
processes. They use systemd user units on Linux and, for the remote server, a
launchd agent on Darwin; neither runs as root. On Darwin `services.tern.daemon`
is rejected: Tern.app supervises its own daemon and hands it to new processes on
upgrade, which no external launchd job can follow.
Remote serving is opt-in and always uses `remote serve --user`.
Relay use is explicitly disabled with `--relay none`, not merely omitted.

Remote options include `listenAddress`, `port`, `stateDirectory`, `accessFile`,
`authorizedKeysFile`, and `relay.{enable,url,caFile}`. Its listener defaults to
loopback; the Mac host explicitly retains direct access on `0.0.0.0:8376`.
No firewall or Linux lingering policy is changed. Relay-disabled does not mean
network-disabled. Access policy, authorized keys, certificates and credentials
remain mutable files outside the Nix store.

Each service has `autostart`, `environment`, `extraArgs`, `restartPolicy`, and
`restartDelay`. Module-owned flags cannot be replaced through `extraArgs`.
The local daemon defaults to `always` so native idle exit does not leave it
unavailable; choosing `on-failure` permits idle exit and requires manually
restarting the managed service afterwards. Remote defaults to `on-failure`.

Before the first switch, preserve or close active sessions, quit Tern, and
explicitly disable/unload the old native or installer supervisor. Activation
only inspects known old labels/units and fails before changing files if they are
still registered; it never boots them out. On Linux it also fails if systemd
cannot be inspected, including an unreachable user manager. Custom third-party
supervisor names must be retired manually too.

Darwin checks `so.stencil.tern.remote`, which `tern remote install --user`
registers. Activation also fails while `launchctl print-disabled` lists it as
enabled, because launchd loads it again at the next login; `launchctl disable`
the reported label. Linux checks `tern-daemon.service` and
`tern-remote.service`. Managed labels are
`org.nix-community.home.tern-remote-managed` on Darwin and
`tern-{daemon,remote}-managed.service` on Linux.

Stable profile wrapper paths keep ordinary executable/environment/socket changes
out of launchd plists; systemd uses `X-SwitchMethod=keep-old`. Changes take effect
on the next start rather than terminating running panes. Changing/removing
launchd supervisor policy, or disabling services, can still stop processes.
Plan those changes explicitly. Darwin logs live in a private `remote.log` file
under the remote state directory; Linux uses the journal.

On Linux, `tern-daemon-managed.service` binds to `graphical-session.target`
(`After`, `PartOf`, and `WantedBy` when `autostart = true`) so it starts after
the desktop session imports `DISPLAY`, `WAYLAND_DISPLAY`, and `XAUTHORITY` into
`systemd --user`, and stops when the graphical session ends. `tern-remote-managed.service`
stays on `default.target` so headless remote serving remains available without a
graphical session.

Upstream references: [keymaps](https://docs.stencil.so/tern/guides/commands.html),
[themes](https://docs.stencil.so/tern/guides/themes.html),
[settings API](https://docs.stencil.so/tern/reference/api-window.html#settings-cx).


## Kata

`aw1cks.modules.home.kata` is independent of Tern. Import this atom at the host's
composition root, then opt in with `services.kata.enable = true`. The public
`mbp` host does both; importing the Tern plugin does not enable the server.
The service does not manage the `tern-kata` worker, which remains under the
plugin's own opt-in supervision.

`packages.<system>.kata` packages Kata 0.25.0 from its hash-pinned dedicated
release source archive. Unlike the Git tag archive, it contains the production
web UI and vendored Go dependencies. The package identifies itself as
`nixpkgs`, so install-capable `kata update` commands cannot replace it. Use
`nix build .#kata` or `nix run .#kata -- version --json`; updates belong in
`modules/home/packages/_kata/package.nix`. Optional embeddings, remote backends
and additional services are not enabled implicitly.

The package carries `browser-auth.patch` for the pinned release: a configured
static token disables unauthenticated loopback browser-session bootstrap.
Loopback identifies a machine, not an OS user, so other local users must not
obtain an owner session without the private token. The web UI stays available
but requires explicit token login; native CLI and Tern clients are unchanged.
The patch and focused upstream policy regression must be reviewed when updating
Kata and can be removed only after equivalent upstream protection is verified.

### State, authentication and clients

`services.kata` exposes `package`, `stateDirectory`, `listenAddress`, `port` and
`autostart`. State defaults to `$XDG_STATE_HOME/kata` (`~/.local/state/kata`),
including the SQLite `kata.db`, native mutable `config.toml`, runtime records,
`auth-token` and the private `run/` socket directory. Relative paths, the Nix
store, parent components and paths too long for the socket under `run/` (108
bytes on Linux, 104 on Darwin) are rejected. This is not an automatic migration
from an existing `~/.kata` home.

The runner creates private state (0700) and generates one random bearer token
(0600) atomically if absent. It reuses an existing private, owned regular token
file and refuses unsafe files without replacing them. Tokens and database data
never enter the Nix store; disabling the service preserves both.
Native clients authenticate using that file token. Browser login exchanges it
for a cookie plus session/CSRF credentials; anonymous local-session bootstrap
is disabled when the token is configured. No hosted account is required for
ordinary local issue creation. Do not put the token in shell history or Nix
configuration.

The API listens only on a Unix socket below `<stateDirectory>/run` (0700):

| Platform | API socket | Owner | Client selection |
| --- | --- | --- | --- |
| Linux | `run/api.sock` | `kata-managed.socket` (systemd activation) | `KATA_SERVER=unix://<stateDirectory>/run/api.sock` |
| Darwin | `run/kata/<storage hash>/daemon.sock` | Kata, bound by the launchd daemon | Local discovery through the runtime record |

Kata 0.25 adopts only systemd sockets; it refuses `socket_activation` on other
platforms and has no `launch_activate_socket` support, so Darwin runs an always-on
launchd daemon on Kata's native socket instead. The daemon's `XDG_RUNTIME_DIR` is
`<stateDirectory>/run`, which keeps that socket out of the shared `TMPDIR`
fallback. The socket name includes a storage hash known only at runtime, so
Darwin clients find it through Kata's runtime records rather than an explicit
`KATA_SERVER`.

The browser UI, which cannot use a Unix API target, keeps a separate fixed TCP
listener: `listenAddress` (`127.0.0.1` or `::1`) and `port` (default `7777`)
set `KATA_WEB_LISTEN`. Open `http://127.0.0.1:7777` directly; `kata ui` refuses
an explicit Unix target on Linux. The runner unsets `KATA_LISTEN` and `PORT`,
which would conflict with activation or move the Darwin API to TCP, and disables
the embedded MCP server.

Lifecycle ownership lives in Kata's `config.toml`. Both the runner and a Home
Manager activation step add `socket_activation = "systemd"` on Linux and
`autostart = false` on Darwin when absent, prepending them above any table.
Activation applies them, and provisions the token, before a new client can run,
even while the service is stopped. Linux clients read the token file before
their first connection activates the daemon, so the runner alone would be too
late. A conflicting existing value fails activation and the runner without
rewriting the file; resolve it by hand. Other keys and tables are preserved.
With these keys, Kata refuses detached starts, implicit autostart and
stale-version replacement: clients fail (Linux) or wait up to 30 seconds for
launchd (Darwin) instead of spawning an unmanaged daemon.

`_kata/connection.nix` defines one connection environment for the daemon and its
clients: `KATA_HOME`, the explicit SQLite `KATA_DSN`/`KATA_DB`,
`KATA_AUTH_TOKEN_FILE`, and `KATA_SERVER` (the activation socket on Linux,
empty on Darwin to clear an inherited target). An inherited inline
`KATA_AUTH_TOKEN` is cleared so it cannot override the selected file.

The installed home-profile `kata` command binds these settings in its executable
launcher. When the service is enabled alongside Tern, the bundled `tern-kata`
helper does the same and includes the selected Kata package on PATH. Thus a new
client invocation does not depend on login-shell environment inheritance or a
previously started GUI/daemon seeing updated Home Manager session variables.
The module also exports the connection through session variables and Tern's
launcher/service environment for other clients. The generic `packages.kata`
output remains an unconfigured upstream CLI.

On Linux the explicit socket makes Kata describe the connection as `remote`
(`network=unix`) and takes precedence over workspace `.kata.local.toml` server
overrides; use an explicit named `--daemon` selection when intentionally
targeting another backend. On Darwin the selection is Kata's ordinary local
daemon, so workspace overrides and `active_daemon` apply as upstream documents.

After activation, reopen existing Kata panes/client processes to use the new
profile launchers; they cannot repair the environment of an already-running
client. A routing-only client change does not require restarting the database
daemon. Native Tern login shells can use the real user's login environment,
so isolated smoke tests must use the generated client executables rather than
manually supplying the connection variables and masking an inheritance bug.

### Supervision and upgrades

The managed daemon runs `kata daemon start --foreground`, not Kata's detached
launcher; the runner `exec`s it so the PID matches systemd's `LISTEN_PID`.

On Linux, `kata-managed.socket` listens at login by default (`WantedBy=sockets.target`)
and the first connection starts `kata-managed.service`, which adopts the
socket. An activated daemon does not exit when idle. Stopping only the service
leaves the socket active, so the next client starts it again; stop both units
to keep Kata unavailable. Use `systemctl --user restart kata-managed.service`
for restarts: Kata refuses `kata daemon start|stop|restart` and `kata update`
restarts in a socket-activated home.

On Darwin, `org.nix-community.home.kata-managed` starts the daemon at login by
default. On both platforms `autostart = false` leaves the socket or agent
registered for manual starts.
Restart-on-failure and a 45-second stop allowance preserve Kata's graceful
shutdown; Kata 0.25 also exits after three failed self-pings so the supervisor
restarts a hung daemon. A concurrent foreground daemon is rejected by Kata's
ownership checks, not adopted or killed. Retire any manually started daemon in
the selected state directory before enabling management.

Stable profile runner paths and systemd's `X-SwitchMethod=keep-old` avoid an
implicit database-owning process replacement on an ordinary rebuild. Package,
state or listener changes need a deliberate service restart. Changes to launchd
supervisor policy, or disabling the service, can still stop it. Darwin logs are
private `daemon.log` under the state directory; Linux uses the journal.
The browser-auth hardening also needs an explicit restart after rebuilding;
ordinary activation intentionally leaves a running old binary in place.
Restart discards process-local browser sessions, and new tabs require token
login. This auth-policy patch does not change the database schema.

Before upgrading or relocating an existing database: stop the service through
its user manager (on Linux, both units), back up the entire private state
directory, rebuild, then explicitly start it. Native startup may migrate the
SQLite schema; Kata 0.25 moves it to schema 59, which older binaries cannot
open. Do not run detached `kata daemon start` alongside the managed service.
Disabling management does not delete or downgrade its state.
The package follows upstream's anonymous telemetry policy; native mutable Kata
configuration remains available for its documented preferences.

Moving from the earlier TCP API (`127.0.0.1:7777`) needs that same explicit
restart. Until the old daemon stops, Linux clients reach a socket whose service
systemd already considers running, and time out; Darwin clients refuse the
older daemon's version instead of replacing it.

Upstream references: [packaging](https://github.com/kenn-io/kata/blob/v0.25.0/docs/development/packaging.md),
[configuration](https://github.com/kenn-io/kata/blob/v0.25.0/docs/reference/configuration.md),
[daemon selection](https://github.com/kenn-io/kata/blob/v0.25.0/docs/reference/daemon-discovery.md),
[socket activation](https://github.com/kenn-io/kata/blob/v0.25.0/docs/operations/socket-activation.md).

## Rust toolchains

`aw1cks.modules.home.rust` keeps rustup as the toolchain dispatcher, so
`rust-toolchain.toml`, `cargo +<toolchain>` and MSRV toolchains work unchanged.
It links Nix-built rust-overlay toolchains into rustup as custom toolchains
(`aw1cks.rust.toolchains`, by default `nix-stable` and `nix-nightly`) through
`home.file`. The Home Manager generation keeps them alive across garbage
collection. Activation makes `aw1cks.rust.defaultToolchain` the rustup default
only when none is set. rustup refuses channel names (`stable`, `nightly`,
versions) for custom toolchains, so those still download through rustup.
The module also rejects the reserved custom-toolchain name `none`.
Linked toolchains cannot take `rustup component add` or `target add`: declare
extensions and targets in Nix instead.

`home.sessionVariables.RUSTUP_HOME` is the shared location for managed links,
shell sessions and default-selection activation; it defaults to
`${config.home.homeDirectory}/.rustup`. To relocate it, set that variable in
Home Manager to an absolute path inside the home directory, for example
`"${config.xdg.dataHome}/rustup"`. Activation explicitly uses the configured
location rather than an inherited shell override.

On generic Linux, rustup is built without nixpkgs' toolchain-patching patch and
without its `LD_LIBRARY_PATH` wrapper. That patch rewrites each downloaded
toolchain's ELF interpreter, RUNPATH and `gcc-ld/ld.lld` to store paths that
nothing roots, so the toolchains break after a rustup upgrade plus GC
(NixOS/nixpkgs#473661). Upstream binaries run natively there. NixOS keeps the
patched rustup and its fragility; prefer the linked Nix toolchains there.

`modules/home/dev/_rust-toolchains.nix` is shared by the rust, language-server
and editor modules. Editors get one rust-analyzer from the Nix stable toolchain
and, with the rust module, rustup's proxies on their wrapper PATH. Every
compiler, Cargo, Clippy and rustfmt call then follows the project's toolchain
file, as in a shell.
The analyzer preserves an explicit `RUST_SRC_PATH` and sources bundled with the
selected compiler (`RUSTC`, otherwise `rustc` on PATH). When that compiler lacks
sources, its wrapper falls back to nixpkgs' `rustPlatform.rustLibSrc`, retaining
standard-library navigation for standalone consumers and Nix development shells.

## Shared Namespaces

The public reusable namespace in this repo is `aw1cks.*`.

The important parts are:

- `aw1cks.modules.<target>.*`: atomic reusable modules
- `aw1cks.profiles.<target>.*`: reusable bundles built from those modules
- `aw1cks.hostFacts`: normalized host metadata declared in `hosts/facts.nix`
- `aw1cks.identities`: named identity registry
- `aw1cks.identity.default` and `aw1cks.identity.selected`: default identity selection
- `aw1cks.roles`: constructor-owned role mapping

Downstream repos can keep using `aw1cks.*` as the shared upstream contract while adding their own local namespace for private modules and profiles.

Generic Home Manager networking belongs under `modules/home/networking/`.
The `aw1cks.modules.home.tailscale-serve` atom exposes the
`services.tailscale-serve.endpoints` registry without AI dependencies. Hosts
explicitly import and enable this networking owner; endpoint declarations do
not enable it. The registry is authoritative for the node's complete Serve
configuration; manual Serve entries are replaced rather than merged or preserved.
The Mac keeps this owner enabled with an empty registry so the next activation
clears retired endpoints rather than leaving persisted mappings behind.

The opt-in Darwin `aw1cks.modules.darwin.tailscale-app` atom retains the
Standalone app and applies declared client preferences at rebuild/login.
It does not replace the VPN, manage enrollment, or continuously enforce GUI
preferences. Serve remains independently authoritative.

## Identity Model

The current identity model is `aw1cks.identities`, not older `aw1cks.user.*` terminology.

`modules/schema/identity.nix` defines:

- `aw1cks.identities.<name>` entries with `fullName`, `email`, `username`, optional `homeDirectory`, `authorizedKeys`, `passwordlessSudo`, and `network`
- `aw1cks.identity.default` as the default selected identity name
- `aw1cks.identity.selected` as the resolved default identity entry

An identity's `network` describes where that identity's machines live:

- `network.tailnetDomain`: the tailnet's MagicDNS suffix, for example `example.ts.net`
- `network.domains`: the DNS domains its hosts live in, in lookup order, without the tailnet domain
- `network.ssh.port`: the SSH port its hosts listen on (22 unless set; `personal` uses 222)
- `network.ssh.hosts.<name>.port`: SSH hosts this flake doesn't configure that use a different port; hosts that follow `network.ssh.port` need no entry

Constructors pass the selected identity to NixOS, nix-darwin and Home Manager modules (embedded and standalone) as the `identity` module argument.

Hosts can also opt into a specific identity with `hostFacts.identity`.

Machine behaviour derived from an identity applies only to hosts whose facts name it with `identity = "<name>"`.
A host that falls back to `aw1cks.identity.default` still gets the identity's user, home directory and keys, but no derived `tailnetHost` and no passwordless sudo.
This keeps a downstream host that reuses the default identity from silently inheriting another machine's tailnet or sudo policy.

- `passwordlessSudo`: NixOS hosts naming the identity default `security.sudo.wheelNeedsPassword` to `false`; every key in `authorizedKeys` then gets root there. `personal` sets it.

Constructor resolution is:

1. host-local constructor fields when explicitly set
2. matching values from `hostFacts`
3. selected identity values from `aw1cks.identities`
4. a platform-appropriate default home directory when needed

That means shared identity data can provide usernames and home directories without forcing every host root to repeat them.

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
except that the `server-security` module keeps management SSH on 222. That
module runs endlessh on 22 only when sshd doesn't listen there.

Facts are for safe shared metadata only.

Keep these out of facts:

- host-local `module` payloads
- embedded `home` payloads
- local file paths
- NVIDIA pin files
- secrets and `age.secrets.*` wiring

`hosts/default.nix` is the explicit repo-local host loader. It imports `hosts/facts.nix` and each `hosts/<name>/configuration.nix`, while host-local support files such as `hardware-configuration.nix`, `disko.nix`, `network.nix`, session modules, or repo-local provisioning helpers like `bootstrap-pre-kexec.sh` stay private to that host unless the relevant host root or provisioning wrapper consumes them deliberately.

## Constructors

The three host constructors are:

- `modules/constructors/nixos.nix`
- `modules/constructors/darwin.nix`
- `modules/constructors/home-manager.nix`

They all:

- resolve a matching facts entry
- assert the configured target kind and system
- inject `hostFacts` via `specialArgs` or `extraSpecialArgs`
- expand role-derived imports from `modules/roles/defaults.nix`
- add shared baseline imports from `modules/constructors/_lib.nix`

NixOS and darwin constructors also forward the same `hostFacts` through
`home-manager.extraSpecialArgs` into their embedded homes. Home Manager modules
therefore consume the same machine facts regardless of deployment mode.

The shared helper file `modules/constructors/_lib.nix` is intentionally small. It centralizes repeated constructor policy such as facts lookup, role expansion, target assertions, baseline imports, and user/home resolution.

Constructors also own package-set creation. The shared helper now builds a configured `pkgs` instance per target so NixOS, nix-darwin, and standalone Home Manager all see the same baseline behavior for `allowUnfree`, NVIDIA license acceptance, `pkgs.unstable`, and `pkgs.llm-agents`. The old shared `modules/shared/nixpkgs.nix` path no longer injects overlays or `nixpkgs.config`; it remains only as a compatibility marker module for existing imports.

For NixOS specifically, the constructor uses `inputs.nixpkgs.nixosModules.readOnlyPkgs` and provides `nixpkgs.pkgs` directly. That keeps the configured package set authoritative in one place and avoids mixing constructor-owned `pkgs` with module-side `nixpkgs.config`.

The shared primary-user realization for NixOS lives in `modules/nixos/user/default.nix`. The NixOS constructor resolves identity, username, and home directory first, then passes those resolved values into that reusable module.

## Role Expansion

Roles are labels in `hostFacts.roles`.

Constructors do not interpret those labels ad hoc. They consult the central mapping in `modules/roles/defaults.nix`, which maps roles onto reusable profiles per target.

The stable contract is:

- hosts declare roles once in `hosts/facts.nix`
- constructors expand those roles before host-local modules
- host-local modules still override through normal module ordering

The exact current role inventory may change. Treat `modules/roles/defaults.nix` as authoritative for the live mapping.

Unknown role names fail constructor assertions during evaluation.

## Host Configuration Shapes

`configurations.home` is for standalone Home Manager hosts.

- attr names must follow `user@host` or `user@host.domain`
- the `user` segment must match the resolved constructor user
- `nvidia.enable` and `nvidia.pinFile` provide the shared standalone Linux NVIDIA contract
- Linux hosts get `targets.genericLinux.enable` plus `/nix/var/nix/profiles/default/bin` on `home.sessionPath`, because the `nix.sh` that `genericLinux` sources only exports the per-user profile and leaves a daemon-installed Nix or Lix client off `PATH`
- Generic Linux homes default `systemd.user.systemctlPath` to `/usr/bin/systemctl` with `lib.mkDefault`. The distro client can fall back to the user D-Bus connection when the private systemd socket is stale or refuses connections; hosts can override the path normally.

`configurations.nixos` is for NixOS systems.

- hosts can provide an optional embedded `home` payload
- when present, the constructor imports the Home Manager NixOS module through `aw1cks.modules.nixos-home-manager.default`
- the shared primary-user module imports `aw1cks.modules.nixos.user-shell-policy`, and profiles can set `aw1cks.user.shellPolicy` to choose the resolved login shell centrally

Current thin reusable NixOS bundles follow the same split used elsewhere in the repo: profiles stay small and import reusable atoms. For example, `aw1cks.profiles.nixos.server` now imports a shared `aw1cks.modules.nixos.server-security` baseline rather than carrying SSH policy inline.

Because `aw1cks.modules.*` and `aw1cks.profiles.*` are exported as deferred modules, any config that depends on `pkgs` must live inside a real module function such as `{ pkgs, ... }: { ... }` so it is evaluated in the target module system rather than in the outer flake-module context.

The current shared NixOS atom surface now includes reusable entries for boot, kernel selection, EFI/systemd-boot, network baseline, PipeWire audio, Wayland environment defaults, shared user realization, shell policy, and server security. Host roots should compose those atoms through profiles or direct imports rather than reintroducing ad hoc copies.

Host-local compositor and shell choices remain separate from that shared baseline. The current `desktop` host keeps its small `niri` wrapper under `hosts/desktop/niri.nix`, layers `noctalia-shell` through a host-local embedded Home Manager import in `hosts/desktop/noctalia-home.nix`, and intentionally keeps both concerns repo-local instead of promoting a reusable desktop-shell abstraction yet.

Host-local storage ownership stays under `hosts/<name>/disko.nix`, with the shared `disko` input imported centrally by the NixOS constructor path so repo-local hosts can opt into disk layout definitions without widening the reusable module surface.

Provisioning-specific bootstrap access stays repo-local rather than expanding the `aw1cks.*` reusable contract. The current installer bootstrap SSH path is exposed as `flake.nixosModules.installer-bootstrap-ssh`, which is intended for installer or kexec environments and not for final host imports.

`configurations.darwin` is for nix-darwin systems.

- hosts can provide an optional embedded `home` payload
- the constructor derives `system.primaryUser`, `users.users.<name>.home`, and Home Manager username/home-directory defaults from resolved identity data

The Darwin desktop profile imports `aw1cks.modules.darwin.chatgpt-desktop` and
enables the official ChatGPT desktop app through Homebrew's `chatgpt` cask by
default. Downstream consumers can disable it in their nix-darwin host module
without `lib.mkForce`:

```nix
configurations.darwin.work-mac.module = {
  modules.ai.chatgpt.enable = false;
};
```

The atomic module defaults to disabled when imported without the desktop
profile. To opt in independently, import
`config.aw1cks.modules.darwin.chatgpt-desktop` and set
`modules.ai.chatgpt.enable = true;` in the nix-darwin module. This enables
Homebrew management; Homebrew itself must already be installed. This feature
does not install an unofficial Linux client.

The option uses the same `modules.ai` namespace as the Home Manager AI tools,
but belongs to the nix-darwin module system: setting it inside a Home Manager
configuration does not control system-wide Homebrew management. The desktop
profile owns the GUI app default, independently of the developer AI profile
and its OMP model-tier settings.

Disabling removes the cask from the managed Brewfile. The desktop profile's
existing `homebrew.onActivation.cleanup = "zap"` policy can uninstall it and
remove application data on the next activation.

The shared Home Manager `multimedia-apps` module disables mpv's horizontal
swipe/wheel seeking on macOS through `programs.mpv.bindings`. Vertical volume
scrolling and keyboard controls remain enabled; Linux bindings are unchanged.

### Opt-in mpv upscaling

The `multimedia-apps` module (included by the `multimedia` role) already
imports the mpv upscaling module. To make the profiles available, set:

```nix
configurations.darwin.mbp.home.modules.mpv.upscaling.enable = true;
configurations.nixos.desktop.home.modules.mpv.upscaling.enable = true;
```

This adds both shader families by default. Set `artcnn.enable` or
`anime4k.enable` to `false` under `modules.mpv.upscaling` to omit one.
The profiles use `gpu-next` and default to Vulkan/`macvk` on Darwin.
On other platforms, `gpuApi` and `gpuContext` are unset; setting either
to `null` on Darwin also leaves that mpv setting unchanged. Individual
profile settings remain overridable through `programs.mpv.profiles`.

For a Home Manager configuration without `multimedia-apps`, import
`config.aw1cks.modules.home.mpv-upscaling` directly and enable mpv separately.

ArtCNN C4F32 is pinned by commit and hash, and Anime4K comes from `pkgs.anime4k`.

| Profile | Pipeline |
| --- | --- |
| `anime` | ArtCNN C4F32: runs when both output dimensions exceed 1.3 times the source dimensions |
| `anime4k` | Upstream Mode A (Fast): M restoration/upscale, S final upscale |
| `anime4k-l` | Intermediate Mode A: L restoration/upscale, M final upscale |
| `anime4k-hq` | Upstream Mode A (HQ): VL restoration/upscale, M final upscale |
| `anime4k-aa-hq` | Upstream Mode A+A (HQ): VL restoration/upscale, then M restoration and final upscale |

After rebuilding, select one profile:

```sh
mpv --profile=anime4k "/path/to/episode.mkv"
```

In Syncplay, enable **Show more settings** and set **Player Arguments** to
`--profile=<name>` using a profile from the table, then save and restart the
session. Select only one upscaler profile. None is applied to default playback.

A+A HQ is intended only for enlargement of at least 2x; it can oversharpen or
introduce ringing, banding, and aliasing. Larger models cost more GPU time and
are not guaranteed to look better on every source. With mpv statistics open
(`Shift+I`, then `2`), look for `Anime4K` restoration and upscale passes with
the selected model sizes.

Earlier synthetic 720p-to-1440p playback on `mbp` exercised the ArtCNN shader
and the expected Anime4K render passes. The L, HQ, and A+A HQ runs recorded
dropped frames; this verifies shader execution, not sustained playback performance.

## Validation

Validation is intentionally narrower than a full switch or deployment.

See [`docs/validation.md`](./validation.md) for the current `nix flake check` coverage and its limits.
