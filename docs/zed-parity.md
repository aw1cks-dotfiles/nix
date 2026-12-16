# Zed / Neovim parity

The shared Zed module (`modules/home/editors/zed/default.nix`) mirrors frequently used bindings from the Nix-rendered LazyVim configuration. Space is the leader. This is native Zed configuration, not an attempt to run Neovim plugins inside Zed. Most Neovim keymaps are inherited from LazyVim's plugin specs rather than declared in this repository, and `lazy-lock.json` alone is not an active-plugin inventory. Recheck Zed action names and contexts before using this module with a different Zed package.

## Bindings

These leader bindings apply in full editors in Vim normal mode, not in text fields or insert mode. `S` below means Shift-s, and similarly for other uppercase letters. Native Zed shortcuts remain available unless explicitly replaced.

| Keys | Zed behavior | Neovim source / qualification |
| --- | --- | --- |
| `Space e`, `Space f e` | Open/focus project tree; press again in tree to close | Snacks explorer |
| `Space Space`, `Space f f` | Find files | Snacks file picker |
| `Space ,`, `Space f b` | Switch tabs across panes | Approximation of Snacks buffer picker |
| `Space f p` | Recent projects | Snacks projects |
| `Space f n` | New file | LazyVim |
| `Space /`, `Space s g` | Project search | Snacks grep |
| `Space s b` | Search current buffer | Approximation of Snacks line picker |
| `Space s r` | Project search with replace enabled (normal/visual) | Grug Far equivalent, not its editable results buffer |
| `Space s s` | Current-file symbol picker | Snacks document symbols |
| `Space s S` | Workspace symbol picker | Snacks workspace symbols |
| `Space :`, `Space s C` | Command palette | Commands/history approximation |
| `Space s k` | Open Zed keymap editor | Approximation of Snacks keymap picker |
| `Space s R` | Reopen last picker | Snacks resume |
| `H`, `L` | Previous/next tab | Bufferline; replaces native Vim screen-top/bottom motions |
| `Space b b`, Space + backtick | Alternate file | LazyVim alternate buffer |
| `Space b d` | Close current tab | Snacks buffer delete approximation |
| `Space b o` | Close other tabs in current pane | Narrower than deleting other Neovim buffers |
| `Space -`, `Space \|` | Split below/right | LazyVim windows |
| `Ctrl-h/j/k/l` | Focus adjacent pane | Normal mode only |
| `Space w d` | Close current tab | Zed closes the pane when its last item closes; not exact window deletion |
| `Space w m` | Toggle zoom | LazyVim window maximization approximation |
| `Ctrl-s` | Save | Normal/visual/insert; replaces Zed's insert-mode signature-help shortcut |
| `Alt-j/k` | Move lines down/up | Normal/visual/insert |
| `Space c f` | Format file / visual selection | Conform; external formatters do not support Zed selection formatting |
| `Space c a` | Code actions (normal/visual) | LazyVim LSP |
| `Space c l` | Task picker (`task::Spawn`) | Manual lint/validation tasks; terminal output, not a diagnostics adapter |
| `Space c r`, `Space c o` | Rename symbol / organize imports | Requires language-server support |
| `Space c s` | Focus outline panel / return to editor | Outline equivalent; also bound inside outline panel |
| `Space x x`, `Space s d` | Project diagnostics | Trouble/Snacks equivalents |
| `g r` | Find references | LazyVim's shorter binding instead of Zed's `g r r` |
| `g K`, insert `Ctrl-k` | Signature help | LazyVim LSP; insert `Ctrl-k` replaces Vim digraph entry |
| `[[`, `]]` | Previous/next symbol reference | Snacks words; replaces Zed section motions |
| `[h`, `]h` | Previous/next Git hunk | Gitsigns |
| `Space g g`, `Space g s` | Focus Git panel | Native UI, not Lazygit |
| `Space g d` | Project diff | Approximation of Snacks diff picker |
| `Space g h p` | Toggle selected inline diff hunks (normal/visual) | Gitsigns inline preview equivalent |
| `Space g h b`, `Space g h B` | Blame hover / file blame | Gitsigns equivalents |
| `Space g B`, `Space g Y` | Open/copy line permalink (normal/visual) | Snacks remote browse; requires supported Git remote |
| `Space a a`, `Space a f` | Focus agent | Avante ask/focus approximation |
| `Space a n` | New agent thread | Avante new-chat equivalent |
| Visual `Space a e` | Inline assist | Avante edit-selection equivalent; uses Zed's inline-assist configuration |
| `Space f t`, `Ctrl-/`, `Ctrl-_` | Toggle terminal panel | Reuses terminal instead of creating one each time |
| `Space t t` | New terminal | Existing Zed-only shortcut retained |
| `g s a`, `g s d`, `g s r` | Add/delete/replace surround | Native surround actions with mini.surround-style prefixes; add also works in visual mode |

Zed already supplies native bindings such as `gd`, `gD`, `gI`, `gy`, `K`, `[d`/`]d`, `[b`/`]b`, `gc` and `Ctrl-w` window commands; they are not redeclared. Language-server operations remain capability-dependent.

### Inside the file tree

`Space e` and `Space f e` work in the project panel as well as the editor (`q` also closes it); they invoke `project_panel::Toggle`, so if the panel is visible but not focused the first press focuses it. Tree keys: `a` new file, `r` rename, `d` trash **with confirmation**, `y`/`p` copy/paste entries (not Snacks' path-register behavior), Backspace select parent (does not change the workspace root), `Ctrl-s`/`Ctrl-v` open horizontal/vertical split, `[g`/`]g` previous/next Git-changed entry. Native `h/j/k/l` and Enter are unchanged, and `a` does not emulate Snacks' combined file/directory prompt (native `Cmd-Alt-n` creates a directory on macOS).

These overrides require `ProjectPanel && not_editing`, so typing a filename cannot invoke delete, rename or a leader shortcut. In pickers `Ctrl-j/k` navigate results. Terminal toggling has a separate terminal context; Space sequences are never intercepted from the shell.

## Settings and remaining differences

- Formatting stays manual. Oxocarbon, Nerd Fonts and relative line numbers are retained.
- `vim.use_system_clipboard = "never"` matches Neovim's empty `clipboard` option: ordinary Vim yanks/deletes use internal registers, so use explicit `"+y` / `"+p` for the system clipboard.
- Root/cwd variants (`Space E`, `fE`, `fF`, `sG`, `fT`) are not mapped to identical actions: Zed worktrees and terminal working directories are a different model.
- Surround actions use Zed's vim-surround semantics (`gsaiw)` adds parentheses to a word); mini.surround's search ranges, find/highlight operations and all delimiter semantics are not reproduced. Native `ys`/`ds`/`cs` remain.
- Flash jumps, Trouble-specific lists, Gitsigns stage/reset/undo-stage behavior, Diffview merge conflict choices, Octo/GH review flows, database UI and Avante apply/accept workflows are not reproduced.
- The agent panel is not Avante, and focusing it does not promise that a visual selection is attached as context. Existing agent providers and model choices are unchanged.
- Language tooling comes from Zed's Nix `extraPackages` and explicit server/formatter paths, including for GUI launches. Spellchecking parity and automatic Markdown TOC generation are not provided.

## Language tooling

The per-language server and formatter selection is defined in the module. Notes that aren't obvious from it:

- Tombi is the TOML language-server/formatter, not a Taplo compatibility shim. Native Zed-extension Roslyn (C#) and Kotlin integration is kept rather than replaced with Neovim-specific servers.
- Rust uses the shared rust-analyzer from the Nix stable toolchain, with rustup's proxies supplying rustc, Cargo, rustfmt and Clippy per the project's toolchain file.
- SQL: choose the dialect/templater in the project's `.sqlfluff`; there is no global ANSI assumption.
- Keep LuaLS Neovim globals (such as `vim`) project-local, e.g. in `.luarc.json`; the shared module does not mark them valid in every Lua project.
- Formatting stays explicit (`format_on_save = "off"`); import actions run on format, not automatically on save. CLI-only linters report in task terminals: there is no fake diagnostics integration, and native language-server diagnostics remain available.

## Manual tasks

`Space c l` opens the task picker in normal mode. All tasks use `save = "none"`: **save files yourself first**, since checks read disk, not unsaved buffers. Tasks reveal the terminal, leave output visible, and disallow concurrent runs of the same task; the list (Hadolint, markdownlint, SQLFluff, golangci-lint, Statix, ShellCheck, Terraform validate/TFLint, kubeconform, Helm lint/render, Kustomize build) is defined in the module. Default cwd is `$ZED_WORKTREE_ROOT`; "current directory" means `$ZED_DIRNAME`, not an automatically discovered module/chart root.

Zed treats task arguments as shell fragments, so the tasks use Nix-built, ShellCheck-checked wrappers that read quoted file paths from environment variables instead of interpolating filenames (Markdown's literal-path prefix also stops filenames being read as globs). Terraform tasks do not run init, apply or dependency updates. Helm tasks require `Chart.yaml` in the current directory, set `KUBECONFIG=/dev/null` and render locally with no apply, dependency update or cluster access; Kustomize requires a kustomization file. Remote chart schema references and remote Kustomize bases may still use the network, and rendered Helm/Kustomize output may contain secrets, so treat terminal output accordingly.

Plain Helm is deliberately **not** on Zed's wrapper PATH, preserving the plugin-wrapped `helm` from `modules/home/dev/kubernetes.nix` in the terminal (diff, secrets, unittest).

## YAML, Kubernetes, and Helm schemas

Both editors import `aw1cks.modules.home.yaml-schemas` (see [architecture](./architecture.md#shared-yaml-schemas)); the shared builder sources and pins live under `modules/home/editors/_yaml-schemas/`. YAML validation, hover, completion and formatting stay enabled, with `!reference` sequence and `!unsafe` scalar tags. SchemaStore stays enabled for broad coverage and may download schemas at runtime; the pinned Kubernetes bundle is opt-in by manifest glob, not a replacement schema for all YAML. `kubernetesCRDStore.enable = false` disables CRD autodiscovery because public schema URLs can disclose private API groups/kinds. No kubeconfig or cluster is consulted and no remote CRD URL is guessed.

One local Kubernetes bundle serves both editors, Helm's embedded YAML server and kubeconform, replacing the YAML server's `kubernetes` alias and kubeconform's remote defaults. Kubernetes definitions and the curated CRD selection are pinned in `_yaml-schemas/pins.json`, and Datree's CRDs-catalog is the shared **`crds-catalog` non-flake input** pinned in `flake.lock`. Update only the catalog with `nix flake update crds-catalog`, then rebuild the schema package and validate representative manifests. The input fetches the whole source snapshot, but only the selected schemas enter the bundle: new catalog entries are not automatically enabled, and missing selected paths fail the build. The curated selection covers the common operator CRDs (Prometheus Operator, Strimzi, CNPG, External Secrets, cert-manager, Gateway API, Envoy Gateway, ExternalDNS, selected Argo CD kinds), not exact installed operator releases; downstream CRDs override matching public GVK schemas.

The read-only `aw1cks.yaml.kubernetes.schemaPackage`, `kubernetesVersion` and `schemaAssociations` outputs are described in the [downstream example](./downstream-template.md#shared-yaml-kubernetes-and-crd-schemas). Schema URIs use `file://` store paths with attribute-name context stripped, and generic `xdg.dataFile` links under `yaml-schemas` retain the bundle and local schema dependencies in the Home Manager closure. `aw1cks.yaml.kubernetes.manifestGlobs` associates the bundle with manifest-only YAML (not CI or values files); downstream assignments append and `lib.mkForce` replaces.

Each document dispatches on its exact `apiVersion` and `kind`, including known List items. Unknown GVKs intentionally get no resource-specific editor validation rather than a closest-match schema; required identity fields are still checked, but this is not complete Kubernetes/CRD coverage. `extraSchemas`, `extraCRDs`, precedence rules and the world-readable-store warning are documented in the downstream example. Strict unknown-field checks honor `x-kubernetes-preserve-unknown-fields`; the builder converts supported inline RE2 case folding and fails on unsupported forms rather than dropping constraints. Structural schema checks do not validate CEL, admission, defaulting or conversion behavior.

Helm file associations are limited to `**/charts/*/templates/**/*.{yaml,yml,tpl}` and `**/charts/*/values*.{yaml,yml}`; adapt language file associations in project `.zed/settings.json` for other chart layouts. `modules/home/editors/_helm-yamlls.nix` associates the local bundle with `templates/**`, retains custom schemas/SchemaStore and disables CRD discovery. Automatic Helm lint stays disabled in Zed. Both extension settings shapes are supplied (older Helm extension: `lsp.helm_ls.settings."helm-ls"`; newer: `lsp.helm.settings`). See [Helm and Ansible editor smoke](./validation.md#helm-and-ansible-editor-smoke) and the upstream Boolean-schema limitation on values-file completion in [Neovim](./neovim.md#helm).

The kubeconform task uses `-strict` and only the local `kubeconform/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json` tree with the pinned Kubernetes version. Unknown GVKs have **no remote fallback**: unlike the editor's intentionally unvalidated unknown resources, strict kubeconform reports missing-schema failures, without `-ignore-missing-schemas`. Neither editor nor task detects the cluster version.

## Applying and validation

The source of truth is the Nix module: `nix run .#rebuild` applies settings, tasks, extension requests and the expanded GUI wrapper PATH through Home Manager, and editing only `~/.config/zed/*.json` is not durable. Restart Zed after adding extension requests: it checks `auto_install_extensions` at startup, not on every settings-file change, and installation needs network access. Validation procedures and their limits are in [shared YAML acceptance](./validation.md#shared-yaml-schema-acceptance); project dependency restores, actual schema targets/CRDs and cluster authorization remain separate concerns, and no validation task accesses a cluster automatically.
