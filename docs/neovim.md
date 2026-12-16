# Neovim: upstream module, local policy

The shared [Neovim module](../modules/home/editors/neovim/default.nix) imports `inputs.lazyvim-nix.homeManagerModules.default`. Keep the maintained upstream module authoritative: use the locked upstream input and its supported `lib.lazyConfig` API, not a local module fork or patched upstream sources.

Downstream consumers must update their `lazyvim-nix` lock alongside `dendritic-lib`: shared `follows` wiring can still resolve to a separately locked upstream input, so bumping this repository's pin alone does not establish adoption. Commit the downstream lock update with the library adoption, and use `nix flake check --no-write-lock-file` during review so validation cannot silently refresh unrelated inputs.

## Shared language-server packages

`modules/home/dev/_language-servers.nix` owns the server package selection used by both this module's `programs.lazyvim.extraPackages` and the independent `aw1cks.modules.home.language-servers` atom. The developer profile imports that atom to expose servers through `home.packages`, including on editorless hosts. Neovim keeps its wrapper PATH so standalone and GUI-launched editors retain the same executables; importing Neovim alone does not install the servers globally. The server atom does not provision every project's toolchain or dependencies.

Only the shared Rust analyzer has higher package priority, to beat rustup's per-toolchain `rust-analyzer` proxy. It comes from the Nix stable toolchain (see [Rust toolchains](./architecture.md#rust-toolchains)). Rustup owns the compiler and Cargo proxies, which also replace nixpkgs `cargo` and `rustc` in the wrapper PATH when the rust module is imported; without it the wrapper falls back to the Nix stable toolchain. The wrapper defaults `RUSTUP_HOME` to the Rust module's configured location while preserving an explicit launch-time override, so GUI launches do not depend on inherited shell variables.

OMP uses its native definitions and supported project-local bin directories before PATH; missing executables are skipped rather than installed. Root markers are matched in the working directory only, never in ancestors or the queried file's own directory: start OMP in the repository or crate root, because a monorepo whose marker sits in `python/` or `rust/<crate>/` is invisible from the repository root.

Providing executables alone does not register an OMP server, so `aw1cks.modules.home.ai` writes `agent/lsp.json` from `modules/home/dev/files/agents/omp/_lsp.nix`. It restates the entries OMP's built-in definitions cannot use as shipped (names and flags that differ from nixpkgs, and servers absent from the built-in set). OMP merges each server as `{ ...builtin, ...override }`, so overrides are shallow and arrays replace wholesale. Set `modules.ai.omp.lspServers.<name>` to change one server, or `disabled = true` to suppress it; the generated file preserves that marker so a built-in definition does not reappear.

Docker Compose uses `yamlls` for syntax and compose-schema diagnostics, with root markers including the four Compose basenames so standalone Compose directories work without a Git repository. There is no dedicated OMP Compose server; the package stays installed because Neovim configures `docker_compose_language_service` itself. `fsautocomplete` needs a restored project; `initOptions.AutomaticWorkspaceInit = true` lets it load projects without F#-specific workspace-selection requests from OMP.

`sqls` is not in the shared OMP defaults even though the package is installed: it advertises no `diagnosticProvider` and never pushes diagnostics without a configured database, so OMP's `diagnostics` action would wait indefinitely. Opt in per consumer with `lspServers.sqls` where acceptable.

Write-time LSP hooks (`lsp.formatOnWrite`, `lsp.diagnosticsOnWrite`) do not start a server: the first write in a fresh project gets neither formatting nor diagnostics, so treat the first edit after opening a repository as unchecked. OMP also loads `lsp.json` from the working directory and `~/.omp/agent` without a trust prompt and spawns whatever those files name, so a cloned repository can execute commands as you. Review `lsp.json` before running OMP in an untrusted checkout, and add shared servers through the module rather than editing the Home Manager-owned file.

This shares binaries, not running server processes or Neovim's server settings. Terminal OMP needs the HM profile on PATH; Avante ACP inherits Neovim's wrapper environment; other GUI launchers, services and ACP clients need their own environment. Zed is configured independently.

## clangd

C and C++ use `clangd` from `clang-tools` (the only nixpkgs source of the binary). Both clients use it: `neovim/files/plugins/clangd.lua` sets the server for Neovim, and the OMP entry only widens `rootMarkers` with `.git`.

The language-server atom installs the policy at clangd's native user path: `~/Library/Preferences/clangd/config.yaml` on Darwin (it does not use the XDG copy) and `$XDG_CONFIG_HOME/clangd/config.yaml` on Linux. User config outranks the nearest project `.clangd`, so projects cannot undo the shared removals (selected GCC-only flags and `-Werror=*`; adds `-Wall` and unused-include diagnostics).

Language standards and header languages stay project-owned through compilation databases or `.clangd`: the user policy never adds `-std` (it would override a project's C++23 command), and treating every `.h` as C breaks C++ headers. No client passes `--compile-commands-dir`, since clangd searches parent directories and `build/` itself and pinning would defeat a project's `CompilationDatabase:` redirect. Root markers name `build` as a bare directory because a nested path such as `build/compile_commands.json` resolves the root to `build/` rather than the project. Without a compilation database clangd falls back to a generic command line, so diagnostics appear but include paths are missing.

## Supplemental package specs

`programs.lazyvim.configFiles = ./files` installs our source-tree configuration, but upstream's **plugin discovery** still scans the installed `$HOME/.config/<appName>`, so a fresh or sandboxed evaluation cannot rely on it. [upstream #109](https://github.com/pfassina/lazyvim-nix/issues/109) separately tracks implicit LazyVim default extras and dependency-only plugins missing from generated data. The `plugins.nix-managed` fragment in the module supplies only this profile's gaps (see the module for the list).

Each generated spec uses an explicit store `dir`, `dev = false`, `pin = true` and `optional = true`. These are package-location supplements, not independent plugin enablement: removing a plugin from the Lua profile must not resurrect it. Dependency-only plugins also use `lazy = true` so provisioning does not make them eager. Preserve nixpkgs' native Avante artifacts and Blink Rust matcher rather than replacing them with raw plugin sources or a custom native build.

Diffview uses the maintained [diffview-plus fork](https://github.com/dlyongemallo/diffview-plus.nvim), built locally with `buildVimPlugin` until nixpkgs provides it. The Lua spec sets `main = "diffview"` (the fork keeps that module namespace and `Diffview*` commands) and explicitly disables the original plugin, since upstream discovery can still emit it from the pre-switch installed configuration and loading both mixes their Lua modules.

## Treesitter and runtime files

Keep `pluginSource = "latest"` for the **whole** upstream-selected Treesitter stack (plugin, grammar manifest/parser builds, query files). Do not combine latest parsers with nixpkgs queries, or fix a mismatch by overriding one component. `treesitterParsers` supplies additional languages to that mechanism. Upstream links parser/query data and installs runtime directories from `configFiles` (including `ftplugin/`) itself, and intercepts LazyVim's runtime parser installer so missing parsers produce Nix configuration guidance instead of compiling into a read-only store directory; add parsers through `treesitterParsers` or enabled extras.

The local [`_treesitter-query-check.lua`](../modules/home/editors/neovim/_treesitter-query-check.lua) is wired through `home.checks` only when the build platform can execute the host platform. It makes a broken managed parser/query pair a local check failure; it does not validate arbitrary user queries or other plugins' runtime queries.

## Upstream decisions to retain

Do not reintroduce import-from-derivation, evaluation-time user-config execution, an upstream-style build-time Treesitter checker, or a custom Blink Rust build: upstream declined these (cross-compilation, per-build Neovim cost, turning one broken filetype into a failed switch). Our native `home.checks` policy is deliberately separate. Future upstream work should prioritize narrow `configFiles` source discovery and the generator path tracked by #109.

## Local policy

`000-lazy-bootstrap.lua` carries a narrow runtime ownership lookup patch. The `owner--repo` dev paths (and direct Nix package paths) do not match `plugin.name`, so lazy.nvim's basename lookup can miss require-triggered runtimepath registration and configuration (including Trouble loaded by lualine). During spec discovery the patch overrides the **loaded** `lazy.core.plugin.find` to match the directory before `/lua/` against configured `plugin.dir` values. It is not a module fork or version override. Remove it when upstream lookup supports configured directories, after exercising require-triggered loading and the Trouble/lualine statusline path under a fresh HOME. `checks.<system>.neovim-plugin-loading` covers this:

```sh
nix build .#checks.aarch64-darwin.neovim-plugin-loading --no-link
```

The rocks-disable `init` callback in the same file is late: it is **not** a setup-time rocks fix or an offline guarantee, and Nix-managed plugin locations alone do not prove startup or integrations cannot access the network. [Avante/OMP](./avante-omp.md) is a separate application integration, not bootstrap or packaging policy.

For updates, evaluate the real host profile and build its native home checks, then use a fresh HOME/XDG runtime smoke to inspect plugin store paths, absence of unexpected clones or phantom identities, lazy completion and dependency loading, Blink's Rust matcher, and diff/Kotlin/Lua queries. Exercise ordinary startup and Avante/OMP separately: parser validation does not prove plugin initialization or ACP behavior.

## Git mergetool

`git mt` aliases `git mergetool` and launches Diffview with Git's `$MERGED` working-tree path. Do not use `$MERGE`: Git does not set it, and the empty filename opens the current directory, letting the directory explorer take focus from the merge view.

## File explorer

`programs.lazyvim.extras.editor."neo-tree".enable` explicitly selects Neo-tree; without it a fresh LazyVim installation defaults to Snacks Explorer, which has a different layout and mappings. Keep the supported extra authoritative, with no local imitation of its bindings. File and folder glyphs use the MiniIcons integration and need a Nerd Font.

## Ansible and project-local configuration

The supported Ansible extra supplies `nvim-ansible` filetype detection and `ansiblels`. Nix installs Ansible Core, `ansible-lint` and the language server as Home Manager PATH fallbacks, not fixed per-workspace paths. The server uses offline linting, disables automatic lint fixes, and enables no execution-environment containers or paid completion services.

For a root with an ancestor `.envrc`, the server starts through `direnv exec <root> ansible-language-server --stdio`, loading project tool and collection paths after Neovim's wrapper; each tool keeps its own interpreter. Without `.envrc` it uses the PATH fallbacks. A blocked or broken environment is not silently replaced with global tools: review it and run `direnv allow .` before starting the client, and restart the client after environment changes. This does not install Galaxy requirements or manage containers.

Keep tool versions in a project devShell and `.envrc` (`use flake`), inventory and search paths in `ansible.cfg`, collection/role pins in `requirements.yml`, and lint policy in `.ansible-lint`. Opening a buffer must not install requirements.

`exrc` enables Neovim's native trusted `.nvim.lua`; review a local file and use `:trust` before it executes. Scope overrides to that repo: do not classify every YAML file or mutate LSP defaults for unrelated workspaces. For example, a project's `.nvim.lua` can activate an unconventional playbook name:

```lua
local root = vim.fs.dirname(debug.getinfo(1, "S").source:sub(2))
vim.filetype.add({
  filename = {
    [root .. "/site.yml"] = "yaml.ansible",
  },
})
```

The supplied detector recognizes conventional playbook and role paths but is filename/path based; `site.yml` is ordinary YAML without an explicit association. Jinja expressions in playbooks support variables; standalone `.j2` templates and Jinja blocks are not covered.

## YAML and Kubernetes schemas

Neovim and Zed import the shared `aw1cks.modules.home.yaml-schemas` module. SchemaStore keeps broad YAML coverage (GitLab CI, GitHub Actions, Compose); the strict Kubernetes bundle is associated with configured manifest globs. Neovim additionally uses `detected.json` as a fallback for other YAML filenames, so resource-specific fields appear once a document has a recognized `apiVersion` and `kind`, even outside a Git repo; unrelated, partial and unknown documents get no Kubernetes constraints. See the [Home Manager examples](./downstream-template.md#shared-yaml-kubernetes-and-crd-schemas) and [schema policy](./zed-parity.md#yaml-kubernetes-and-helm-schemas).

Neovim supplies the packaged SchemaStore.nvim catalog through YAML LS's `json/schemaAssociations` notification, below explicit schema settings in precedence, with the built-in remote catalog fetch disabled. The detection fallback excludes SchemaStore filename patterns so it never combines Kubernetes constraints with catalog schemas. In both editors explicit custom schemas override catalog associations and the Neovim fallback.

The bundle dispatches each document by exact `apiVersion` and `kind`, including known List items. Unknown GVKs deliberately get no resource-specific validation rather than a closest-match schema; this is incomplete coverage, not proof of validity, and strict kubeconform separately reports a missing schema with no remote fallback. Do not reinstate `k8s-whisper` (it selected incorrect schemas and produced kubeconfig prompts). The integration does not inspect kubeconfig, contact a cluster or guess remote CRD URLs; SchemaStore and explicit remote schema URLs can still fetch at runtime.

## Helm

The supported Helm extra detects charts by `Chart.yaml`, including standalone charts outside a `charts/` directory. Templates and `_helpers.tpl` use `helm`; `values.yaml` and `values-*.yaml` use `yaml.helm-values`. Only `helm_ls` owns values buffers (attaching `yamlls` as well adds unrelated Kubernetes completions); `Chart.yaml`, the JSON schema and unrelated YAML keep their ordinary servers.

`modules/home/editors/_helm-yamlls.nix` supplies the embedded YAML-server settings for both Neovim and Zed (absolute executable, the pinned Kubernetes/CRD bundle for templates, explicit custom schemas, SchemaStore, disabled CRD discovery), replacing Helm LS's default remote `kubernetes` alias. Neovim keeps Helm LS's default lint diagnostics; Zed keeps its explicit lint/render tasks.

**Known upstream limitation:** Helm LS fails to generate values schemas when a valid `values.schema.json` contains Boolean schema fields such as `"additionalProperties": false`, so nested values-file completion is not a verified working feature for those charts. Do not weaken schema constraints to hide the error; Helm CLI validation and template `.Values` completion, hover and navigation still work.
