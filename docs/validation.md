# Validation

This repo exposes a useful `nix flake check`, but it is intentionally narrower than a full rebuild or deployment. The authoritative implementation is `modules/checks.nix`; this page covers what the checks do not prove and the procedures a human runs.

## What `nix flake check` covers

`checks.<system>.host-derivations` evaluates every real host targeting that system down to its final root (`config.system.build.toplevel.drvPath` for NixOS, `system.drvPath` for nix-darwin, `activationPackage.drvPath` for standalone Home Manager), so package selection, assertions and activation derivations are forced. It emits a small JSON manifest with derivation string contexts removed, so building it does **not** build the host closures. Foreign-system derivations are not forced.

CI first runs `nix eval .#checks.<system>.host-derivations.drvPath` to catch full-host evaluation failures before expensive builds. Evaluation can still realize import-from-derivation prerequisites (for example Stylix theme files), which is why CI uses the normal evaluator rather than `nix flake check --no-build` (read-only evaluation fails on a clean store).

```bash
nix build .#checks.aarch64-darwin.host-derivations --no-link
nix eval .#checks.x86_64-linux.host-derivations.drvPath --raw
```

Per-configuration checks evaluate resolved values into tiny derivations rather than building system closures. This repo has no standalone Home Manager host, so `checks.x86_64-linux.standalone-home-contract` evaluates the exported library the way a downstream flake does. Constructor assertions (missing facts, kind/system mismatches, unknown roles, bad standalone names, missing or malformed NVIDIA pins) surface at evaluation time.

`nix flake check` does **not** prove that a host switches on a real machine, that NixOS or Home Manager hosts build their full closure, that darwin activation succeeds, that secrets decrypt at runtime, or that downstream consumers still evaluate.

### Desktop shell

`checks.x86_64-linux.desktop-niri-config` validates the rendered Niri KDL at build time. The Noctalia package build compiles code that evaluation cannot exercise, so build it before a full switch on `desktop`:

```sh
nix build .#nixosConfigurations.desktop.config.home-manager.users.alex.programs.noctalia-shell.package --no-link -L
nix run .#rebuild -- . --no-nom -L
```

`--no-nom` bypasses the build monitor if excessive font warnings leave it unresponsive.

### OMP settings and storage

```sh
nix build .#checks.aarch64-darwin.agent-omp-skills \
  .#checks.aarch64-darwin.agent-omp-lsp
```

Both checks run the actual managed OMP package in isolated temporary homes. Storage migration is an offline operator procedure, not a maintained app or check suite; see [OMP settings and storage](./omp.md). Verify those commands in a disposable home when changing the layout (SQLite sidecars, hidden config/identity, worktree retention, conflicts, backup recovery). A per-host rollout must additionally prove credential availability, resuming existing sessions and blobs, session transitions after a settings edit (a successful restart alone does not cover failed saves), and Tern/editor launches. Shared-contract changes need private downstream validation before rollout.

### macOS Linux guests

Stage new Nix/patch sources before evaluation. Build before switching:

```sh
nix build .#colimabar --no-link
nix build .#darwinConfigurations.mbp.system --no-link
nix run .#rebuild -- . -H mbp
nix flake check
```

#### First builder activation without another Linux machine

The custom guest cannot build itself before a Linux builder exists. Bootstrap with the stock VZ guest, whose Linux closure is available from the binary cache. Do not retry the custom guest with `--always-allow-substitutes`: that cannot supply an uncached customized image.

From this checkout, create a temporary composition that clears only guest customizations, leaving the committed configuration unchanged:

```sh
bootstrap="$(mktemp -d)"
cat > "$bootstrap/flake.nix" <<EOF
{
  inputs.base.url = "path:$PWD";
  outputs = { base, ... }: {
    darwinConfigurations.mbp = base.darwinConfigurations.mbp.extendModules {
      modules = [ ({ lib, ... }: {
        nix.linux-builder.config = lib.mkForce { };
      }) ];
    };
  };
}
EOF
nix build "path:$bootstrap#darwinConfigurations.mbp.system" --no-link
```

Then activate the stock generation and rebuild the normal checkout using its newly running local builder:

```sh
nix run .#rebuild -- "$bootstrap" -H mbp &&
nix run .#rebuild -- . -H mbp
```

Both switches require sudo. The second replaces the same launchd service rather than running a second builder. Remove the temporary flake directory only after successful cutover; never leave a bootstrap output or resource override in the reusable module.

#### Package and runtime acceptance

The ColimaBar package check does not replace GUI acceptance, and its ad-hoc signature must be verified again after store registration. Runtime acceptance uses disposable workloads, never existing profiles or volumes:

- Force non-substituted builds for both advertised Linux architectures. Observe automatic boot, connection-idle shutdown and wake. Separately prove writable-disk reset on launchd service restart (not on ordinary guest wake). Inspect the empty builder scheduler features, disabled nested virtualization and absence of a container daemon. Rosetta must already be installed.
- Rebuild with a stopped verification profile and again with it running: activation must own neither transition. Launch ColimaBar from Finder/Spotlight without a terminal/Homebrew PATH; opening it must not start a guest.
- Create a fresh tray profile with unchanged defaults and compare against the rendered template (VZ/host architecture, VirtioFS, Rosetta, Docker, no Kubernetes, only the host's project allowlist). Existing profiles are not template migrations.
- Run arm64 and amd64 containers, verify the guest's Rosetta binfmt registration, serve a real Compose project on localhost, prove a writable allowed project and an inaccessible outside-allowlist fixture, then Buildx build/load/run each architecture separately.
- Exercise tray Start/Stop/Restart and Open Shell (including Terminal Automation permission). Prove Docker context/config writes preserve unrelated contexts and credentials without printing their values. A named-volume marker must survive manual stop/start; leave Colima running beyond the builder timeout, then stop it manually.
- Confirm there are no Colima launchd/autostart jobs or login registration. Record logout/reboot separately; neither evaluation nor rebuild proves it.

### Zen site styles

Exercise the generated Zen `user.js` and `chrome/userContent.css` as symlinks to their store files in an isolated profile, not as copies; copying conceals macOS content-sandbox read failures. Keep the normal sandbox level and verify light/dark rendering, HN-only scope, and Dark Reader exclusion on HN while it stays active elsewhere. On Darwin, verify the sandbox read allowance names only the rendered CSS file, not the whole store.

### Neovim plugin loading

`checks.<system>.neovim-plugin-loading` covers require-triggered plugin activation; see [Neovim integration decisions](./neovim.md) for scope and retained workarounds.

### Shared YAML schema acceptance

The shared contract is `aw1cks.yaml`, exported by `aw1cks.modules.home.yaml-schemas` and imported by both editors. Evaluate both rendered editor settings and an additive downstream Home Manager composition that preserves existing declarations while adding `kubernetes.extraCRDs`, `kubernetes.manifestGlobs` and `extraSchemas`. Exercise served-only CRD versions, release-specific GVK overrides, duplicate-extra rejection and intentional `lib.mkForce` replacement of manifest globs.

Runtime acceptance uses the real YAML language server with known multi-doc resources and List items, checking diagnostics and resource-specific completions. Unknown GVKs (including unknown List items) must not select an unrelated schema: they intentionally lack resource-specific validation. Run strict kubeconform separately and require missing-schema failures for unknown GVKs, without remote fallback or `-ignore-missing-schemas`. Neither path may read kubeconfig, access a cluster, or guess remote CRD URLs.

Keep SchemaStore coverage for GitLab CI, GitHub Actions and Compose, and check custom schema associations and explicit modeline precedence independently of Kubernetes. Pinned local schemas work offline; SchemaStore and explicit remote URLs may fetch at runtime. Local file schemas need self-contained references or a derivation containing sibling references. Never put secrets in schema/CRD fixtures: they enter the world-readable store.

### Helm and Ansible editor smoke

With a disposable standalone chart and no kubeconfig, check in Neovim that values files select `yaml.helm-values` with only `helm_ls`, templates and helpers select `helm`, and Chart/JSON-schema files and unrelated YAML keep their own servers. Check `.Values` completion, hover, definitions and includes, and that evaluated Zed embedded-server settings match Neovim's. Run `helm lint --strict` and render with the production overlay, validating against only local kubeconform schemas. Known limitation: nested values-file completion can fail on schemas containing Boolean `additionalProperties`; do not remove chart constraints to work around it.

For Ansible, check playbook syntax, offline linting and a localhost-only run, a diagnostic for a nonexistent module, and builtin module/argument/Jinja completion, hover and navigation. Conventional playbook/role paths must activate Ansible while unrelated YAML keeps `yamlls`. Project-aware activation across separate roots in one Neovim process must resolve a collection from a trusted `.envrc` only in that project; a blocked `.envrc` must prevent server startup rather than silently fall back to global tools. Delete smoke projects and isolated trust databases afterwards.

### Tern

`checks.<system>.tern` evaluates an enabled native Home Manager fixture through its final activation derivation with `package = null` and an external executable, so public CI never needs authenticated archives. It also runs the settings-merge, plugin-validator and migration-guard regression tests. No check activates a real user's home or executes plugin code.

```bash
nix build .#checks.aarch64-darwin.tern --no-link
nix eval .#checks.x86_64-linux.tern.drvPath --raw
```

The real `packages.<system>.tern` is intentionally not a flake-check build: import the private archive (see [Tern](./architecture.md#binary-packages-and-manual-import)) before `nix build .#tern` on each target platform. On Darwin, verify the unchanged bundle and signature after registration, then run the CLI version and an isolated GUI/daemon smoke scenario; executing the signed app in its builder prevents output canonicalisation.

The checks do not prove native keyboard-layout/Option dispatch, Linux systemd runtime behaviour or desktop rendering. Those need an installed Tern and isolated runtime scenarios:

- Appearance: build a fixture (`checks.<system>.tern.mkFixture [ ... ]`) with an external executable, temporary home/config/socket, a custom CSS base and two ordered `extraCssFiles`. With `palette = null`, the base foreground must remain while the last file wins for the overridden background. Open a real window against a separate daemon/socket/home, inspect the active dark/light wrapper selections and capture computed colors. Headless Tern does not load user themes, and substituting a built-in theme is not a custom-theme test.
- Plugins: exercise a plugin with both host and window entries and a tool supplied only by `runtimePackages` under an explicit restricted PATH; both halves must record the tool's result in writable plugin data. Verify a consuming module can disable a profile-enabled entry and add its own source.
- Bundled registry: native loading must report all bundled IDs ready with no loader problems. Use a fresh HOME/XDG tree and kubeconfig, turn off Projects update checks and set `TERN_KATA_NO_UPDATE_CHECK=1`; check each plugin's basic view without adding backends or credentials.

### Kata

`checks.<system>.kata` evaluates an enabled standalone Home Manager service without importing Tern and runs the runner/config regression tests (the foreign-owner test runs only as root). The package build runs the upstream browser-session policy regression and a web-assets check. Neither activates a user service.

```sh
nix build .#checks.aarch64-darwin.kata --no-link
nix eval .#checks.x86_64-linux.kata.drvPath --raw
nix build .#kata --no-link
```

Native runtime acceptance uses a temporary home, state directory and free loopback port. Never probe a live user's daemon. Start the generated runner (on Linux under a transient socket unit, e.g. `systemd-socket-activate -l <socket>`), then:

- Verify authenticated health over the Unix socket, create and read a disposable project/issue, require an unauthenticated mutation to return 401, and reject a second foreground owner without stopping the first. On Linux the first client connection must start the daemon and `kata daemon stop` must refuse it.
- Browser listener, with the correct Origin: `POST /api/v1/ui/session/local` must return 404 without a cookie, invalid token login 401, valid token login must return session/CSRF credentials and a cookie, and a subsequent authenticated mutation must succeed. The web UI must ask for a token and show the project after explicit login.
- After stopping the managed daemon (and on Linux the socket), the configured client must fail (Darwin: after waiting for launchd) rather than auto-start a replacement; after restart the same issue and token must persist.
- Run the generated `kata` client with no caller `KATA_*` environment and require health and issue creation to succeed. In an isolated Tern window, clear inherited `KATA_HOME`, `KATA_DB`, `KATA_DSN`, `KATA_SERVER` and credential variables, launch `tern-kata` and confirm the issue renders without manually injecting the connection; this catches login-shell/GUI environment inheritance gaps.

This proves the runner and clients, not live launchd/systemd lifecycle behavior.

### ABKit and ovnfs

`packages.<system>.{abkit,ovnfs}` are not flake checks. Their install checks run in the build, except ABKit's start check on Darwin, which runs after it:

```sh
nix build .#abkit .#ovnfs --no-link
printf '\014\000\000\000{"hello":{}}' | "$(nix build .#abkit --no-link --print-out-paths)/lib/abkit/ABHost" | grep -a welcome
```

### Rust toolchains

`checks.<system>.rust-toolchains` runs offline in isolated homes; it does not activate a real home or build the generic-Linux rustup override.

```sh
nix build .#checks.aarch64-darwin.rust-toolchains --no-link
nix build .#checks.x86_64-linux.rust-toolchains --no-link
```

### Agent skills

`checks.<system>.agent-skills`, `agent-omp-skills`, `agent-omp-mcp` and (Linux only) `agent-skills-patches` cover skill assembly contracts, the managed OMP config and MCP output, and known example defects in upstream skills. They do not cover the safety or correctness of every upstream instruction, and none activates the user's real home.

```bash
nix build .#checks.x86_64-linux.agent-skills \
  .#checks.x86_64-linux.agent-skills-patches
nix build .#checks.aarch64-darwin.agent-omp-skills \
  .#checks.aarch64-darwin.agent-omp-mcp
```

#### Skill input review

CI compares all guarded skill inputs' locked `narHash` values against the target branch's `flake.lock`. The protected target branch is the approved baseline; `.github/skill-inputs.json` inventories the guarded sources, not approved hashes. The reporter guards the default branch's inventory plus any sources the PR head's inventory adds; the default branch's owner/repo wins for names it already lists, so a PR cannot redirect an existing source. A PR that adds a skill source must list it in the inventory. A guarded input absent from one side's lock is an addition or removal and needs the same approval.

- Unchanged contents let ordinary maintenance proceed without review, even if revisions change. If changes are reverted, the reporter removes its previous review comments.
- Changed contents leave the required `skill-input-review` commit status pending, and host builds wait for a [`ci-approval`](#manual-ci-approval) run approval before Nix installation. The trusted default-branch reporter maintains one PR comment with approval guidance, upstream two-SHA diff links, and an Actions artifact with the complete two-tree diff.
- Review the diff, then use GitHub **Approve** on the current PR head with a human account having write, maintain or admin access. Bot reviews, PR-author reviews, read-only collaborators, dismissed/superseded decisions and approvals of an older head cannot authorize changed contents; a new push or rebase needs fresh approval. Comment text, labels and checkboxes are never approval authority.
- Exception: `SELF_APPROVERS` in `.github/skill_input_review.py`. A PR opened by a listed maintainer authorizes its own changes at every head while that account keeps write access, because GitHub forbids approving your own PR. The reporter still posts the diff; merging is the owner's review checkpoint, so read the diff before merging and do not enable auto-merge on such a PR whose diff nobody has read. Renovate and every other author still need an approving review from someone else.
- Review events automatically rerun the read-only CI gate and host matrix. The reporter checks out only default-branch code, never executes upstream code, does not pass its token to Git, and runs from `workflow_run` relays of CI's pull-request and review runs (GitHub blocks `pull_request_target` in public repositories by default). The host flake check still uses `--no-update-lock-file`.

These are repository CI checks; downstream overrides do not inherit this approval policy.

#### Manual CI approval

CI runs for pull requests into any branch. When the gate doesn't authorize a run, its `ci-approval` job waits on the `ci-approval` environment, and the host builds start only after a maintainer approves it under **Review deployments** on the run. That covers two cases:

- **Stacked PRs**, whose base isn't `main`. The skill baseline is `main`'s lock, and a stacked base can carry unreviewed inputs, so the gate never authorizes them by itself. Their `skill-input-review` status stays pending ("Stacked PR") until they target `main` and a new push or review re-evaluates them; retargeting alone doesn't rerun CI.
- **Unreviewed skill input changes** on a PR into `main`, to build before reviewing. Approving the run doesn't approve the inputs: merging still needs the review above.

Each push or review starts a new run that needs its own approval; a push cancels the waiting run. The environment uses `deployment: false`, so approvals add no deployments to the PR timeline. The job checks the run's approval history and fails unless a human with write access approved the `ci-approval` environment: GitHub creates a referenced environment that doesn't exist with no reviewers, which would otherwise let the builds run unapproved.

The gate and the approval check run the default branch's `skill_input_review.py`, as the reporter does, so a PR can't replace them with its own copy; a change to either takes effect only after it merges. A PR can still edit `ci.yml` itself, since pull request runs use the PR's workflow file; the merge boundary is the reporter's `skill-input-review` status and the `main` ruleset, not these jobs.

The environment needs required reviewers, with self-review allowed so a sole maintainer can approve their own runs, and no branch policy, since pull request runs use `refs/pull/<n>/merge`:

```bash
gh api -X PUT repos/aw1cks-dotfiles/nix/environments/ci-approval --input - <<EOF
{"reviewers": [{"type": "User", "id": $(gh api users/aw1cks -q .id)}], "prevent_self_review": false}
EOF
```

#### Required-check rollout

The `main` ruleset must require **all four** contexts: `skill-input-review`, `skill-input-gate`, `host-check (x86_64-linux)` and `host-check (aarch64-darwin)`, with GitHub Actions as their expected source. The pending commit status blocks unreviewed drift; the gate job must also be required so API/evaluation failures cannot be hidden by skipped host jobs, and GitHub treats skipped jobs as successful, so requiring host checks alone is insufficient. Pause Renovate automerge during initial rollout: merge these workflows, refresh an open PR to publish the new contexts, add both new requirements, then resume automerge. The privileged reporter activates only after its workflow and scripts reach the default branch. Do not mark a pending review `neutral` or `skipped`, and do not bypass these requirements for Renovate.

```bash
python3 -m pytest .github/test_skill_input_gate.py .github/test_skill_input_review.py
nix build .#checks.x86_64-linux.agent-skill-input-gate
```

### Mutable upstream downloads

The `apple-fonts/sf-pro` input uses Apple's unversioned `SF-Pro.dmg` URL. If Apple replaces that download, clean CI runners can report a NAR hash mismatch even when a local store holds the older file. Fetch it with `nix store prefetch-file --refresh --json`, verify the disk image and Apple installer signature, and use `nix hash path` on the downloaded store path to obtain the **NAR** hash rather than the flat file hash. Update only the affected lock entry after verification, build the font package, and rerun the locked flake checks; do not disable hash verification or refresh unrelated inputs.

## CI binary cache

CI consumes the public `aw1cks-nix` Cachix cache on Linux and Darwin. The Cachix action is read-only: pull requests and build steps never receive a publishing token. Only successful pushes to `main` publish, using the cache-scoped `CACHIX_AUTH_TOKEN` secret in the final upload step. There is no `pull_request_target` job.

`packages.<system>.ci-cache` is the explicit upload root (the OMP package used by the skill-discovery check plus its native build-only artifacts, which are absent from OMP's runtime closure). No real host closure or arbitrary store scan is uploaded. The small GitHub Actions store cache remains a separate acceleration layer on the Linux runner only.

Initial setup: create the public `aw1cks-nix` cache at Cachix with managed signing, generate a write token restricted to that cache, and store it without putting it in source or chat:

```bash
gh secret set CACHIX_AUTH_TOKEN --repo aw1cks-dotfiles/nix
```

The first trusted `main` run seeds each architecture; a Renovate update can still require a cold build when its derivations change. Existing hosts receive the cache configuration on their next rebuild; for immediate local use, `cachix use aw1cks-nix` configures the same public cache.

```bash
nix build .#ci-cache --no-link --print-out-paths   # inspect the upload root without publishing
nix run .#publish-ci-cache -- aw1cks-nix
```

## Shared language-server smoke checks

Server provisioning needs runtime checks beyond host-derivation evaluation. For the native Darwin developer host, build the user environment and wrapped editor without activation:

```sh
nix build --no-link .#darwinConfigurations.mbp.config.home-manager.users.alex.home.path
nix build --no-link .#darwinConfigurations.mbp.config.home-manager.users.alex.programs.neovim.finalPackage
```

Check that `rust-analyzer` resolves to the shared Nix toolchain's analyzer while `cargo` and `rustc` still resolve to rustup. Run the pinned OMP LSP tool in temporary Nix, Go and Python projects with the generated profile on PATH, requiring a correct definition or hover response, not discovery status alone. Also exercise a supported project-local server launcher and missing-server discovery, and run wrapped Neovim with a minimal external PATH to check server availability and a real LSP request independently of shell setup. Use fresh HOME/config/state directories and do not activate the real home.

These are manual acceptance checks, not a permanent cross-language suite; they do not establish coverage for every language, ACP client, GUI launcher or service. See [server ownership and coverage limits](./neovim.md#shared-language-server-packages). Validate Linux evaluation and the real downstream consumer separately; Darwin execution does not prove Linux runtime behavior.

### Generated OMP LSP configuration

`checks.<system>.agent-omp-lsp` checks the generated `agent/lsp.json` (including the XDG variant) and runs the pinned OMP config loader against default and disabled configurations; it does not start language servers or prove each responds. For an installed end-to-end check, rebuild the current host (`nix run .#rebuild -- . -H mbp`, or the local host), then run the installed clients in temporary project directories with the real `HOME` and require a real response per server.

Root markers are matched in the working directory only, so create a directory per server and start OMP inside it. Expect C# (`symbols`), Kotlin (`symbols`), F# (`symbols` after a restore, using the shared `AutomaticWorkspaceInit` setting), TOML (`symbols`), TypeScript (`diagnostics`, `TS2322`), Bash (`hover`; that server does not implement `symbols`) and Rust (`symbols`). Compose files are covered by `yamlls`: without `.git`, check all four Compose basenames for schema diagnostics and a malformed file for YAML syntax diagnostics. Also disable Rust via `lspServers` and confirm OMP no longer selects its built-in definition. Do not add `sqls` to a probe: it never answers `diagnostics`, which is why it is not a shared default.

When timing server startup, use the real `HOME`: overriding it breaks `RUSTUP_HOME`, so `cargo metadata` fails and rust-analyzer answers nothing though it reports `ready`, which looks like a timeout. Per-call latency can be raised with the lsp tool's `timeout` argument. Exercise the write-time hooks in a project whose servers have never started: no formatting or diagnostics may appear on the first write, and both must appear after a warm request. Re-check the project-`lsp.json` spawn path in a throwaway directory, since OMP runs those commands without a trust prompt.

### clangd

`checks.<system>.clangd-policy` runs clangd against the rendered Home Manager files. After activation, verify the actual client surface:

- Native policy: Darwin must own `~/Library/Preferences/clangd/config.yaml` with no stale managed XDG copy; Linux uses `$XDG_CONFIG_HOME/clangd/config.yaml`. Run with the real `HOME`: setting only `XDG_CONFIG_HOME` does not redirect Darwin's lookup.
- Project flags: C++23 source and C++ headers stay clean using their project commands; a deliberately unused C variable must produce `-Wunused-variable` through the installed policy. Do not require globally injected `-std` flags.
- Root resolution: in a project whose only database is `build/compile_commands.json`, the attached client's `root_dir` must be the project root, not `build/`.
- Neovim: load the installed init file, not a handcrafted LSP setup (`--headless -u ~/.config/nvim/init.lua` with a script via `-c 'luafile ...'`; `-l` alone skips normal startup). `vim.wait` for attachment and published diagnostics.

With no compilation database, diagnostics still appear through clangd's generic fallback but include paths are absent, so `file not found` errors are expected.

## Recommended workflow

Use the narrowest useful validation first.

- shared docs or non-evaluated text changes: static inspection is enough
- constructor, schema, or reusable module changes: `nix flake check`
- host-behavior changes: `nix run .#rebuild` or a narrower host-specific build, because `nix flake check` intentionally avoids full NixOS closures
- reusable downstream contract changes: downstream validation with a local override when practical
- NixOS constructor changes: build the affected host's `config.system.build.toplevel`; standalone Home Manager: the relevant `homeConfigurations.<name>.activationPackage`; nix-darwin evaluation can be checked from Linux, but a full build needs a darwin builder or host
- generated flake output changes: update `modules/flake-file.nix` and regenerate with `nix run .#write-flake` first

`dev-gui-apps` takes VS Code from `pkgs.unstable` because the stable recipe still uses the old macOS ripgrep path ([nixpkgs#543899](https://github.com/NixOS/nixpkgs/pull/543899)); verify with a full `nix run .#rebuild` followed by `code --version`, since evaluation cannot catch unpack or patch-phase failures.

### Provisioning

- `disko`: evaluate a real host's resolved `disko` config and `system.build.diskoScript`, and re-evaluate after each lock update.
- Low-memory VPS targets such as `dziewanna`: also evaluate the resolved `zramSwap` config and any host-local reclaim sysctls the bootstrap or kexec path depends on; if a real install needed manual zram intervention, encode it in the repo.
- `nix run .#nixos-anywhere -- --help` and `nix run .#install-host -- --help` prove the wrapper apps resolve without attempting an install. With `hosts/<name>/bootstrap-pre-kexec.sh`, validate by static inspection; a real SSH-target run is the first meaningful proof.
- `flake.nixosModules.installer-bootstrap-ssh`: extend a real repo host with it and evaluate the resolved root authorized keys and OpenSSH settings.
- `nix build .#installer-iso` builds the shared ISO; only `desktop` needs ISO boot, while VPS-style reinstalls use `nixos-anywhere` plus kexec.
- `nix run .#install-host-vm-test -- <hostname>` exercises the provisioning command shape against `system.build.installTest` (expect a `vm-test-run-disko-*` store path; run `-- desktop` on x86_64 Linux when changes cross that path).
- `nix run .#install-host-kexec-test` is the disposable SSH-target rehearsal (Linux to build and run; evaluating `packages.x86_64-linux.install-host-kexec-test.drvPath` also works on Darwin). A manual alternative is a disposable Linux VM with SSH and a temporary root key, then `nix run .#install-host -- <hostname> root@127.0.0.1 ...` against its forwarded port.
- Keep `nix-vm-test` following `nixpkgs-unstable`, and keep the repo-local `nixos-images` input on its own nixpkgs lock: its boot modules can use options removed from newer nixpkgs (for example `boot.initrd.systemd.enable`).
