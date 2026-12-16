# Secret Management

> Agenix-based secret management for this repository's NixOS, nix-darwin, and standalone Home Manager hosts.

Agenix is wired into all three constructor paths (`modules/constructors/{nixos,darwin,home-manager}.nix`). Facts stay safe shared metadata only: see [`docs/architecture.md`](./architecture.md) for facts boundaries and [`docs/adding-a-host.md`](./adding-a-host.md) for the host flow. Repository tooling for secrets should be exposed through flake `apps` or `packages`, not ad hoc scripts.

This repo does not ship a canonical tracked recipient inventory (`keys.nix`, `secrets/secrets.nix`); if one is added, keep it separate from facts and host composition roots.

## Design Goals

- **No shared private key material**: each private key is exclusive to its holder.
- **Unattended NixOS operation**: NixOS hosts can reboot and activate secrets without an operator.
- **Manual bootstrap is acceptable for darwin and standalone Home Manager** if it improves clarity and least privilege.
- **Break-glass access**: an admin can recover any secret if primary admin hardware is unavailable.
- **Operational simplicity**: routine rebuilds stay straightforward once a host is enrolled.

## Repository Boundaries

- `hosts/facts.nix` contains only safe shared metadata (`system`, `kind`, `roles`, `user`, `homeDirectory`, `hostName`, ...)
- `hosts/<name>/configuration.nix` contains repo-local host composition
- agenix wiring is enabled by the shared constructors, not by facts
- `age.secrets.*` declarations belong in the relevant host or reusable module layer
- never put secret values, private keys, agenix payloads, `age.secrets.*` content or bootstrap-only secret material in `hosts/facts.nix`; keep encrypted material and recipient inventory outside it too

## Secret Taxonomy

Classify secrets by **consumer** (human-only, machine, mixed-use) and **scope** (per-host, shared machine, global admin).

| Category | Example | Default authority | Preferred recipient scope |
|----------|---------|-------------------|---------------------------|
| Human-only | site login, cloud console password | Bitwarden | No machine recipient |
| Mixed-use workstation | local CLI LLM key | Bitwarden / `gopass` | Admins plus one host only if persistent local access is worth it |
| Per-host machine | host-specific API token | `agenix` | Admins plus that host |
| Shared machine | Wi-Fi PSK, shared service token | `agenix` | Admins plus only required hosts |
| Global admin | break-glass recovery key metadata | offline storage plus admin process | Admin-only |

Prefer per-host credentials whenever the provider supports them (compromise isolation, per-host revocation, attribution, safer retirement); shared credentials are the exception.

## Bitwarden, Gopass, And Agenix

- **Bitwarden**: human-managed credentials and account-level secure notes, plus non-secret operational metadata (recipient fingerprints, key serials, secret owners, rotation dates, links between provider credentials and `.age` files). Break-glass recovery must not depend solely on it.
- **`gopass`** (age backend): interactive local workstation CLI secrets, injected only when needed and kept out of git. Treat them as disposable unless documented otherwise. Version-specific command details are unvalidated here; keep examples conservative.
- **`agenix`**: machine-delivery of repo-managed secrets that must exist on Nix-managed hosts at activation or runtime.

If a secret exists in more than one system, name one source of truth; rotate the authoritative system first, then replicas.

Classify API tokens by execution context: occasional manual use is Bitwarden only, repeated interactive use on one workstation is `gopass`, unattended agents/services/jobs are `agenix`. CLI-delivered keys leak through shell history, environment propagation, subprocess inheritance, debug logs and config dumps, so do not export developer API keys globally from shell startup; use wrappers that fetch from `gopass` for the one command that needs them.

For local `gopass` stores, host-only or host-plus-YubiKey recipients are both reasonable for disposable secrets; prefer host-plus-YubiKey for anything you may want to migrate, inspect or recover off the host.

## Threat Model

Identities: admin identities that decrypt all secrets; machine identities that decrypt only secrets assigned to that machine; a break-glass identity that decrypts all secrets if admin hardware is unavailable.

Properties: secrets stay out of the Nix store, facts stay free of secret material, recipient scope can be narrowed per secret, and admin re-keying removes future recipient access.

Limits:

- a host that can decrypt a secret at runtime must be treated as trusted for that secret, and compromise of a host implies compromise of every secret it has already decrypted
- removing a compromised host from recipient lists does not revoke plaintext it already read; `agenix -r` changes who can decrypt future ciphertext but does not rotate the secret value
- SSH host keys as recipients improve unattended operation but make those keys part of the trust boundary
- no architecture provides both unattended machine-local use and strong protection against the running host itself. Keep recipient scope narrow, file permissions tight, avoid unnecessary persistence or broad environment exports, and rotate quickly after suspected compromise
- encryption at rest on a powered-off host is a full-disk-encryption concern (FileVault, LUKS), complementing agenix

## Key Inventory

| Key | Type | Purpose | Decrypts |
|-----|------|---------|----------|
| Yubikey Primary | `age` via PIV | Day-to-day admin, re-keying | All secrets |
| Yubikey Spare | `age` via PIV | Offline admin backup | All secrets |
| Break-glass | `age` static key | Disaster recovery | All secrets |
| Host SSH Key | `ssh-ed25519` | Machine-local decryption where justified | Assigned host secrets only |

- **Yubikeys** (generated with `age-plugin-yubikey`): require touch; keep the spare physically separate, offline and tested occasionally; use admin identities for anything that edits encrypted material or recipient sets.
- **Break-glass static key**: store the encrypted private key in at least two physically separate locations behind a strong passphrase that does not live only in a password manager depending on this same infrastructure. Treat any use as a security event and review whether to replace it.
- **Host SSH keys** are convenience recipients, not high-assurance admin identities; use them only when the host needs unattended decryption. NixOS: justified (first boot, unattended rebuilds and reboots). nix-darwin: acceptable if the machine should rebuild without an admin key present. Standalone Home Manager: least-privilege default is no machine recipient (admins decrypt during intentional maintenance); add one only if unattended decryption is worth the trust. This repo has no standalone host of its own, so that guidance applies to downstream repos.

## Recipient Strategy

Encrypt every secret to all admin recipients (both Yubikeys plus break-glass) and only the host recipients that genuinely need it. A secret should exist on the fewest hosts, for the shortest time, with the narrowest permissions; do not add every host to every secret.

```nix
# Illustrative recipient inventory, not a repo path.
let
  admin = [ "age1..." "age1..." "age1..." ]; # yubikey1, yubikey2, breakglass
  hosts.mbp = "ssh-ed25519 AAAA...";
in
{
  "example-token.age".publicKeys = admin ++ [ hosts.mbp ];
}
```

### Re-keying

Re-key when adding or removing a recipient, rotating a Yubikey or replacing the break-glass key. It changes ciphertext recipients, **not** the secret value:

```bash
agenix -r
```

Review the encrypted changes, then commit if appropriate.

### Machine-Only Recipient Exceptions

Host-only recipients are an exception, only for secrets that are disposable or easy to reissue, truly host-local, and not needed for admin recovery, migration or incident response. If such a secret is lost with the machine, it must be recreated, not re-keyed.

## Host Onboarding Flow

1. **Add the host normally** (facts entry and composition root; see [`docs/adding-a-host.md`](./adding-a-host.md)).
2. **Decide whether it needs a machine recipient** (NixOS usually, nix-darwin maybe, standalone Home Manager often not), and whether each secret is per-host, shared across a few machines, or admin-only.
3. **Generate or capture the host public key.**
   - NixOS, for first-boot unattended decryption: pre-generate the keypair locally before installation.

     ```bash
     mkdir -p hosts/<hostname>
     ssh-keygen -t ed25519 -f hosts/<hostname>/ssh_host_ed25519_key -N "" -C "<hostname>"
     ```

     An SSH CA signature (`ssh-keygen -s ~/.ssh/ca_key -I <hostname> -h hosts/<hostname>/ssh_host_ed25519_key.pub`) is for SSH trust only; agenix uses the raw public key.
   - nix-darwin and standalone Home Manager: generate a dedicated key on the machine rather than relying on opportunistic key discovery, then record the public key.

     ```bash
     sudo ssh-keygen -t ed25519 -f /etc/ssh/ssh_host_ed25519_key -N "" -C "<hostname>"
     ```
4. **Add the public key to the recipient inventory** (outside `hosts/facts.nix`), only on the secrets that host needs.
5. **Re-key** with `agenix -r` and a Yubikey present.
6. **Wire `age.secrets.*`** in a reusable module when the secret contract is shared, or a host module when host-specific; never in facts.
7. **Deploy.**
   - NixOS: install with the pre-generated host key injected as sensitive bootstrap material:

     ```bash
     nix run .#install-host -- <hostname> root@<target-ip>
     # equivalent expanded form:
     nix run .#nixos-anywhere -- --flake ".#<hostname>" --extra-files hosts/<hostname> root@<target-ip>
     ```

     If `hosts/<hostname>/bootstrap-pre-kexec.sh` exists, the wrapper runs it over SSH on the preinstall OS before `nixos-anywhere` (source-OS preparation such as temporary zram on low-memory VPSes); keep it free of durable secrets. Preflight a host's install closure and disko layout with `nix run .#install-host-vm-test -- <hostname>`; if the pinned `disko` VM test is blocked, check the host's `system.build.diskoScript` and `system.build.toplevel` evaluation instead. For the direct-boot installer flow, import `nixosModules.installer-bootstrap-ssh` in the live installer and set `aw1cks.provisioning.bootstrapAuthorizedKeys` explicitly rather than assuming the final host identity keys should grant bootstrap root access.

     Treat `hosts/<hostname>/ssh_host_ed25519_key` as a private key throughout: do not commit it, do not leave copies after installation, and assume compromise if bootstrap artifacts reach places you do not control.
   - nix-darwin and standalone Home Manager: once the public key is in the recipient set and secrets are re-keyed, rebuild normally with `nix run .#rebuild`.

## Operational Procedures

- `nix build` and CI evaluation do not decrypt agenix payloads; `agenix -r` requires an admin identity; routine rebuilds depend on whether the target has a machine recipient for the required secrets.
- Agenix keeps encrypted payloads out of the Nix store, but once a host decrypts a secret the plaintext is exposed to normal host-compromise risk, service-level leakage and file-permission mistakes. Do not assume Linux runtime paths apply unchanged to darwin or standalone Home Manager.

### Break-glass Procedure

If both Yubikeys are unavailable:

```bash
# Decrypt the break-glass private key
age --decrypt -i break-glass.age.enc break-glass.key

# Use it to decrypt a secret
agenix -i break-glass.key -d path/to/secret.age
```

Afterward: securely remove temporary plaintext key material, record that break-glass access was used, and decide whether the key must be replaced and all secrets re-keyed.

## Incident Response

| Event | Re-key recipients? | Rotate secret values? | Notes |
|------|---------------------|-----------------------|-------|
| Planned host retirement | Yes | Usually no | Remove the host recipient from secrets it no longer needs |
| Yubikey replacement | Yes | No | Replace the old admin recipient and re-key |
| Suspected host compromise | Yes | Yes | Assume the host may have read every secret assigned to it |
| Suspected leaked bootstrap private key | Yes | Yes | Treat as host compromise if it protected decryptable secrets |
| Break-glass key exposure | Yes | Usually yes | Replace the recovery identity and review broad secret rotation |

**Re-keying** changes recipients for future ciphertext; **rotating** changes the secret itself after a likely disclosure.

## Decryption Lifecycle

| Event | Key Used | Yubikey Needed? |
|-------|----------|-----------------|
| `nix build` / CI | None | No |
| `agenix -r` | Admin identity | Yes |
| NixOS first boot or unattended reboot with pre-generated host key | Host SSH key | No |
| Darwin rebuild with host recipient configured | Host SSH key | No |
| Home Manager rebuild with no host recipient | Admin identity | Yes |
| Break-glass recovery | Static key + passphrase | No |
