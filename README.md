# homelab

Ansible for setting up and personalising my machines.

Right now that means one host — **zase-prace**, the Debian 13 work VM — but
the layout is inventory-based so the other Debian boxes can be added without
restructuring anything.

## The hardware underneath

zase-prace is a QEMU guest on a single Proxmox VE host (`ssh doma-proxmox`).
That host is not managed by this repo; this section is inventory only.

| | |
|---|---|
| Chassis | HP ProLiant DL380p Gen8 (2U rack server) |
| CPU | 2 × Intel Xeon E5-2680 v2 (Ivy Bridge-EP), 10 cores / 20 threads each — 40 threads, 2 NUMA nodes |
| Memory | 384 GB DDR3 ECC — 24 × 16 GB dual-rank DIMMs, all slots populated, running at 1333 MT/s |
| Storage controller | HP Smart Array (Gen8), `hpsa` driver, disks passed through to ZFS |
| Boot / system | 2 × 300 GB Intel enterprise SATA SSD, ZFS mirror (`rpool`) |
| VM storage | 4 × 1.2 TB 10k SAS HDD, ZFS striped mirrors (`data`, ~2.2 TB usable) |
| Spare | 2 × 300 GB 10k SAS HDD, currently unused |
| Network | 2 × 10 GbE SFP+ (Intel X710), 4 × 1 GbE (Intel I350), 8 × 1 GbE (Broadcom BCM5719); a single 1 GbE port is cabled, bridged as `vmbr0` |
| Software | Proxmox VE 9 on Debian 13, standalone node (no cluster) |

Things worth knowing:

- **No AVX2.** Ivy Bridge has AVX but not AVX2, and the guests inherit that.
  This is why `hunk` is compiled from source — see
  [hunk](#hunk--why-it-is-compiled-not-downloaded).
- **Legacy BIOS boot via the internal SD card.** The Gen8 cannot boot from
  disks behind the Smart Array in pass-through mode, so GRUB lives on the
  internal SD card as well as on both SSDs, kept in sync by
  `proxmox-boot-tool`. Remember this when replacing the card or the SSDs.
- The memory is rated for 1600 MT/s but runs at 1333 — expected with every
  channel fully populated (3 DIMMs per channel) on this platform.

## Layout

```
ansible.cfg                       points at the inventory, sane defaults
inventory/
  hosts.yml                       zase-prace (managed locally)
  group_vars/workstations.yml     package lists, dotfiles settings
playbooks/workstation.yml         base + shell
playbooks/server.yml              service VMs (group `servers`): moje
roles/
  base/                           apt packages every box should have
  shell/                          zsh, starship, plugins, dotfiles via stow
  kubernetes/                     kubectl + kubie, kubeconfig layout
  krew/                           Krew + pinned CloudNativePG kubectl plugin
  talos/                          talosctl + omnictl
  asdf/                           asdf plugins and pinned versions (pre-commit)
  cli_tools/                      gh, glab, cue, age, flux, Helm, Kustomize,
                                  k9s, kubecolor and Sofka
  codex/                          OpenAI Codex CLI
  krr/                            Robusta KRR (PyInstaller bundle)
  hunk/                           hunk, compiled from source (CPU has no AVX2)
  herdr/                          herdr binary (does NOT restart the server)
  worktrunk/                      Worktrunk (`wt` and `git wt`)
  atuin/                          Atuin client (synced shell history)
  agent_browser/                  Agent Browser + pinned Chrome for Testing
  onepassword/                    1Password CLI from the vendor's signed apt repo
  vault/                          HashiCorp Vault CLI from its release archive
  vault_agent/                    AppRole auto-auth and a loopback Vault API proxy
  awscli/                         AWS CLI v2, PGP-signature verified
  packer/                         HashiCorp Packer CLI from its release archive
  groovy/                         Apache Groovy, PGP-signature verified
  node_exporter/                  Prometheus node_exporter, bound to Tailscale
  swap/                           zram swap first, the LVM swap volume behind it
  alloy/                          Grafana Alloy, ships node_exporter to Grafana Cloud
  tailscale/                      (servers) Tailscale from its signed apt repo
  postgresql/                     (servers) local PostgreSQL, peer-auth databases
  atuin_server/                   (servers) Atuin sync server as a systemd service
packer/
  debian13/                       Debian 13 VM template for the Proxmox host
terraform/
  grafana-cloud/                  write-only access policy + per-host Alloy tokens
Makefile                          check / apply wrappers
```

## Usage

```sh
make deps      # one-off: install ansible-core
make lint      # syntax check
make check     # dry run with a diff of what would change
make apply     # do it
make shell     # only the shell role
```

Target a single host or role when iterating:

```sh
make apply LIMIT=zase-prace TAGS=shell
```

The service VMs have their own playbook:

```sh
make check PLAYBOOK=playbooks/server.yml
make apply PLAYBOOK=playbooks/server.yml TAGS=atuin
```

## What the shell role does

1. Installs zsh, starship, stow and the CLI tooling the shell config expects
   (fzf, ripgrep, fd-find, zoxide, eza, bat, git-delta, tig, direnv, plus the
   zsh autosuggestions / syntax-highlighting plugins).
2. Clones [dotfiles](https://github.com/stibi/dotfiles) if it is missing —
   it never pulls, so local edits are safe.
3. Moves any pre-existing real `~/.zshenv`, `~/.zshrc`, `~/.zshrc.d` or
   `~/.config/starship.toml` aside with a `.pre-stow.<timestamp>` suffix.
4. Stows the packages in `shell_stow_packages` into `$HOME` —
   `zsh-linux-zase-prace-vm` (machine-specific) and `nvim` (shared with the
   macOS workstation, nothing platform-dependent in it).
5. Sets the login shell to `/usr/bin/zsh`.
6. Starts an interactive zsh as a smoke test, so a broken config fails the
   run instead of ambushing you at next login.

The shell configuration itself lives in the dotfiles repo, not here — this
repo only installs and wires it up.

## Kubeconfig layout

One file per cluster, never one big `~/.kube/config`:

```
~/.kube/
  kubie.yaml      symlink from the dotfiles package
  config          scratch file — absorbs stray `kubectl config` writes
  configs/        0700, one file per cluster, NOT in git
    prod.yaml
    staging.yaml
```

Adding a cluster is just dropping its kubeconfig into `~/.kube/configs/`.
Nothing needs to be merged or re-run.

**kubie** is the primary interface. `kubie ctx` opens a subshell with its own
isolated `KUBECONFIG`, so two terminals can sit on two different clusters at
once — which plain `kubectl config use-context` cannot do, since it mutates
state shared by every shell. kubie never writes to your cluster files.

```sh
kubie ctx              # pick a context, spawns a subshell
kubie ns               # pick a namespace within it
kubie exec prod app -- kubectl get pods    # one-off, no subshell
exit                   # leave the context
```

As a fallback, `.zshrc.d/55-kubernetes.zsh` also builds a merged `KUBECONFIG`
from the same directory, so a bare `kubectl` outside a kubie shell still sees
every cluster. `~/.kube/config` is first in that list on purpose, so anything
that does write goes there rather than into a real cluster file.

Cluster files stay out of version control — they hold credentials. The role
only creates the directory (`0700`) and the empty scratch config (`0600`).

## Upgrading kubectl

kubectl is installed as a pinned, checksum-verified binary from `dl.k8s.io`.
Neither package source can supply the current release: Debian 13 ships 1.32.3,
and the official Kubernetes apt repo for v1.36 only carries 1.36.0-1.1.

To bump it, read the new version and its checksum, then update both values in
`inventory/group_vars/workstations.yml`:

```sh
V=$(curl -sL https://dl.k8s.io/release/stable.txt) && echo "$V"
curl -sL "https://dl.k8s.io/release/$V/bin/linux/amd64/kubectl.sha256"
```

They are pinned rather than fetched at run time on purpose — fetching the
checksum from the same place as the binary would verify nothing. Pinning them
in git is what makes the download meaningful and the build reproducible.

## Krew and the CloudNativePG kubectl plugin

[Krew](https://krew.sigs.k8s.io/) is installed as the `kubectl-krew` plugin in
`~/.local/bin`, so it is available as `kubectl krew`. Krew-managed plugins live
under `~/.krew/bin`, which the shell adds to PATH, making CloudNativePG
available as `kubectl cnpg`.

Provisioning deliberately does not install `cnpg` from Krew's mutable default
index. Ansible writes a local Krew manifest containing the pinned version,
release URL and upstream-published checksum. This preserves Krew's normal
receipt/store layout while keeping installs reproducible. Interactive use of
`kubectl krew install`, `search` and `upgrade` remains available, but manually
upgrading `cnpg` will be reconciled back to the inventory pin on the next apply.

To upgrade either component, print the current releases and upstream checksums,
then update the corresponding pins in `inventory/group_vars/workstations.yml`:

```sh
make krew-latest
```

## Upgrading the CLI tools

All are pinned release tarballs in the `cli_tools` list in
`inventory/group_vars/workstations.yml`.

```sh
make cli-latest
```

That prints upgrade data for `gh`, `glab`, `cue`, `age`, `flux`, `helm`,
`kustomize`, `kubecolor`, `sofka`, `uv`, `delta` and `starship`. Paste it
in, along with the version inside `url` and `archive_path` where applicable.

Things that bite when bumping these:

- **Each tool lays its tarball out differently**, which is what `archive_path`
  records: `gh` nests under a versioned directory, `glab` under `bin/`, Helm
  under an architecture directory, `cue` and `flux` put the binary at the
  archive root, `age` ships `age-keygen` beside its primary binary, and `uv`
  ships `uvx` under a target-triple directory. `gh`'s
  path contains the version, so it must be bumped in two places.
- **`cue` publishes no checksums file** — its sha256 has to be computed by
  hand (`make cli-latest` prints the command). It is also the only one whose
  tarball name carries a `v` prefix.
- **`cue` has no `--version` flag**; it is `cue version`. That is why
  `version_args` is per-tool.
- **`delta` publishes no checksums file either**, nor a `v` in its tags. Its
  pins are GitHub's release-asset digests, as for `sofka`. The version is in
  `url` and `archive_path` too, so bump all three.
- `gh`, `glab`, `flux`, `age`, `helm`, `kustomize`, `k9s`, `kubecolor`,
  `sofka`, `uv`, `delta` and `starship` are pinned for amd64 and arm64; `cue` is amd64 only.

Helm follows the current stable Helm 4 line. Check its
[version-skew table](https://helm.sh/docs/topics/version_skew/) before bumping:
Helm 4.3 supports Kubernetes 1.34 through 1.37.

The standalone `kustomize` binary is intentionally installed alongside
`kubectl`. It can be invoked directly and follows upstream Kustomize releases,
instead of being tied to the older version embedded behind `kubectl kustomize`.

`kubecolor` supplies the colour layer for `kubectl`. The shell aliases
`kubectl` to it and sets Catppuccin Latte or Mocha colours from the same
terminal appearance detection used by bat, tig and the prompt. Upstream
does not auto-detect light and dark backgrounds itself.

Both `gh` and `glab` exist in Debian 13, but lag badly — 2.46.0 vs 2.97.0 and
1.53.0 vs 1.113.0 — which is why they come from upstream releases instead.

## Agent Browser

[Agent Browser](https://github.com/vercel-labs/agent-browser) is installed from
its checksum-verified npm archive under `~/.local/share/agent-browser/`, with
its native binary linked into `~/.local/bin`. The archive supplies the bundled
runtime skills as well as the binary; Debian runtime libraries, fonts and a
pinned Chrome-for-Testing build are installed alongside it. The native binary
does not depend on the asdf-managed Node installation at runtime.

The native entry point is intentional. The npm package's JavaScript wrapper
runs a postinstall hook, while Ansible can verify and unpack the package using
npm's published SHA-512 integrity digest and call its included native binary
directly. The upstream `agent-browser install` command also installs whichever
Chrome Stable happens to be current, so this role downloads Chrome's immutable
versioned URL and pins a locally computed SHA-256. Chrome is stored in the same
`~/.agent-browser/browsers/chrome-<version>/` layout Agent Browser expects.

To upgrade, update both pairs in `inventory/group_vars/workstations.yml`:

```sh
make agent-browser-latest
```

The target prints the npm package SHA-512 and the current Chrome Stable version
and URL. Chrome does not publish a checksum, so the command downloads the
archive once to calculate the value that should be reviewed and pinned.

Headless browsing works with the installed requirements. Recording needs
optional `ffmpeg`, and headed operation on a machine without a display needs
an X server such as Xvfb; neither is installed for the default headless use.

## 1Password CLI

Installed from 1Password's own signed apt repository, which is a deliberate
departure from how other CLI tools here are handled. `op` hands out
credentials, so authenticating the binary matters more than consistency:

| route | verification |
|---|---|
| asdf plugin (`NeoHsu/asdf-1password-cli`) | none — downloads a zip and unzips it |
| pinned `get_url` | trust-on-first-use; the checksum would be ours, not upstream's |
| **vendor apt repo** | **GPG-signed, verified by apt on every package and upgrade** |

`deb822_repository` takes the key URL directly and dearmors it itself, so there
is no separate key step and no use of the deprecated `apt_key` module.

The version is not pinned, matching every other apt package here — a security
tool tracking the vendor's stable channel beats reproducing an old build.

**On a headless host `op` cannot use desktop-app or biometric unlock.** Use a
service account token (`OP_SERVICE_ACCOUNT_TOKEN`) for non-interactive access,
or `op signin` for an interactive session.

## AWS CLI

Installed from AWS's own installer with its detached PGP signature verified,
rather than from apt. Debian 13 does package awscli v2, but carries 2.23.6
against 2.36.36 upstream — roughly a year of AWS service coverage, which
matters on a box driving EKS daily.

Verification follows the same reasoning as the 1Password CLI: this tool holds
production AWS credentials, so the download needs a real chain of trust rather
than a checksum computed here. The signing key is committed in
`roles/awscli/files/aws-cli.asc` and its fingerprint is asserted after import,
so a tampered key file cannot quietly validate a tampered installer.

The role also creates `~/.aws/` (0700) with empty `config` and `credentials`
files (0600), so they exist with tight permissions from the start rather than
being written later under whatever umask applies. Content is never managed:
`copy` runs with `force: false`, so a re-run cannot wipe real credentials. A
separate `file` task enforces the mode, because `copy` with `force: false`
skips an existing file entirely and leaves its permissions alone — a 0644
credentials file would otherwise silently stay 0644.

Bump `awscli_version` to upgrade; the role passes `--update` to the bundled
installer when an install already exists.

```sh
curl -sSL 'https://api.github.com/repos/aws/aws-cli/tags?per_page=20' \
  | jq -r '.[].name' | grep -E '^2\.' | head -1
```

## Groovy

Apache's binary distribution, unpacked to
`~/.local/share/groovy/groovy-<version>/` with its commands linked into
`~/.local/bin`. It runs on the JDK from the base role, which it finds through
`javac` on PATH, so neither `JAVA_HOME` nor `GROOVY_HOME` needs setting.
`groovyConsole` is not linked: it is a Swing GUI and the JDK is headless.

Debian 13's `groovy` package is 2.4.21 from 2020. It is too old for JDK 25,
and it would pull in a second Java (`default-jre-headless`, 21).

The archive is checked twice: against Apache's published sha256, and against
its detached PGP signature. The role asserts that the signer's primary-key
fingerprint is one of `groovy_key_fingerprints`, rather than only that some
key in the file signed it. Groovy has several release managers. If a new
release is signed by someone other than Paul King, the role fails until their
key is appended to `roles/groovy/files/groovy-release.asc` and their
fingerprint added. Take it from <https://downloads.apache.org/groovy/KEYS> and
cross-check it at `https://people.apache.org/keys/committer/<id>.asc`.

To upgrade, bump `groovy_version` and `groovy_sha256`:

```sh
V=<version>
curl -sL https://downloads.apache.org/groovy/$V/distribution/apache-groovy-binary-$V.zip.sha256
```

Each version unpacks beside the previous one, and the links move to the new
one. Remove an old `groovy-<version>` directory by hand.

## Vault CLI

Vault is installed as a pinned release archive in `~/.local/bin`, verified
against the SHA256SUMS published by HashiCorp. The archive route is deliberate:
the vendor apt package also creates a `vault` system user, server configuration
and a systemd unit, none of which is needed on a CLI-only workstation.

To upgrade, find the current version and update `vault_version` plus both
entries in `vault_sha256`:

```sh
V=$(curl -sL https://developer.hashicorp.com/vault/install \
  | sed -n 's/.*Vault Version: \([0-9.]*\).*/\1/p' | head -1)
echo "$V"
curl -sL "https://releases.hashicorp.com/vault/$V/vault_${V}_SHA256SUMS" \
  | grep -E "vault_${V}_linux_(amd64|arm64)\\.zip$"
```

## Vault Agent
## Packer and the Debian 13 template

The `packer` role installs the Packer CLI the same way as Vault: a pinned
release archive checked against HashiCorp's signed SHA256SUMS. Plugins are not
part of the role; `packer init` fetches the proxmox plugin the template pins.

To upgrade, update `packer_version` plus both entries in `packer_sha256`:

```sh
V=$(curl -sL https://checkpoint-api.hashicorp.com/v1/check/packer | jq -r .current_version)
echo "$V"
curl -sL "https://releases.hashicorp.com/packer/$V/packer_${V}_SHA256SUMS" \
  | grep -E "packer_${V}_linux_(amd64|arm64)\\.zip$"
```

`packer/debian13/` builds a Debian 13 cloud-init template on `sklepjet`. It is
adapted from the work iac repo's `packer/onprem/debian13`; the header of
`debian13.pkr.hcl` lists what differs and why. In short:

- The build VM takes a DHCP lease and Packer finds it through the guest agent.
- The preseed is served by Packer itself from zase-prace (port 8800-8809 on
  `eth0`), so Packer must run on a machine on the home LAN, not via Tailscale.
- One ext4 root partition and no swap, so a clone's root grows on its own when
  its disk is enlarged in Proxmox.
- `scripts/template-cleanup.sh` hands networking to cloud-init, resets the
  machine-id and locks the build-only `packer` account.

Proxmox side, already in place: user `packer@pve` with the `Packer` role on
`/`, and API token `packer@pve!packer` (privilege separation off, so it has the
role's rights). Its secret is shown only once, at creation. If it is lost,
make a new one on the node and use that:

```sh
pveum user token add packer@pve packer2 --privsep 0
```

Build:

```sh
cd packer/debian13
export PROXMOX_TOKEN=...      # secret of packer@pve!packer
make validate                 # no API access needed
make build                    # creates template 9001 on the node
```

`make build` finishes by setting `ipconfig0=ip=dhcp` on the template
(`make set-dhcp` on its own does just that). Clones need it: networking is left
to cloud-init, and with no IP config Proxmox gives a clone no interface at all.
Set a user and SSH key on each clone's Cloud-Init tab too; the template has no
login of its own, since root and `packer` are both locked.

`make build` does not pass `-force`, so it fails if VM 9001 exists. To
rebuild, delete the old template in Proxmox first. VM 9000, `pckr-deb13` from
July 2026, predates this directory; it was built with the work preseed (LVM,
an unlocked `packer`/`packer` sudo account) and can go once 9001 works.


The `vault_agent` role runs AppRole auto-auth and a Vault API proxy on
`127.0.0.1:8200`. It installs `/usr/bin/vault` from HashiCorp's signed apt
repository and disables the packaged Vault server service.

Provision these files manually before applying the role:

| Path | Contents | Owner / mode |
|---|---|---|
| `/etc/vault-agent/environment` | `VAULT_ADDR=https://<vault-server>` | `root:root`, `0600` |
| `/etc/vault-agent/credentials/role_id` | AppRole Role ID | `root:root`, `0600` |
| `/etc/vault-agent/credentials/secret_id` | AppRole Secret ID | `root:root`, `0600` |

Use raw Role ID and Secret ID values. Ansible validates file metadata and
permissions without reading or replacing their contents. Systemd passes the
credentials to the non-root service through `LoadCredential`.

After installing the files, apply the role with:

```sh
ansible-playbook playbooks/workstation.yml --limit zase-prace --tags vault_agent --diff
```

Point clients at the local proxy:

```sh
export VAULT_ADDR=http://127.0.0.1:8200
```

The proxy always uses its auto-auth token and is reachable by every local
process. The real renewable token stays inside the Agent process: it is not
written to disk or exposed to the workstation user. The role instead writes a
non-secret placeholder to `~/.vault-token` with mode `0600`. Vault-aware tools
therefore find a valid private token-helper file, while the proxy's
`use_auto_auth_token = "force"` setting discards that placeholder and forwards
the request with its AppRole token. This is required for clients such as the
Terraform Vault provider, which reject group-readable token files.

Restart `vault-agent.service` after manually changing any of the three input
files.

## herdr

Bump `herdr_version` and its `herdr_sha256` entry in
`inventory/group_vars/workstations.yml`. Upstream publishes no checksum file,
so compute it:

```sh
curl -sL https://github.com/herdrdev/herdr/releases/download/v<VER>/herdr-linux-x86_64 | sha256sum
```

**The role only replaces the binary on disk.** It does not stop, restart or
hand off a running server, because that kills every pane process in the
session — including any agent running in one. If that server is still on the
previous version after applying, `herdr status` reports a client/server version
skew until you restart it yourself:

| Action | Layout | Pane processes / agents |
|---|---|---|
| `herdr update --handoff` | kept | **kept** (experimental live handoff; not under the systemd unit, see below) |
| `herdr server stop`, then relaunch | restored from `session.json` | **lost** |
| Machine reboot | restored from `session.json` | **lost** |
| Detach (`prefix q`) | kept | kept — server keeps running |

Config-only changes need no restart at all: `herdr server reload-config`
re-reads `config.toml` in place.

### Servers as systemd user services

Each session in `herdr_sessions` runs as `herdr@<session>.service` (instance
`default` is the unnamed session), enabled with lingering so it starts at boot
without a login. herdr itself documents no service setup; this exists because
of a shutdown race. Started by a client, a server lives in the SSH login
scope, and at shutdown systemd signals everything in it at once. On
2026-10-20 the `me` server saw all its pane shells exit before it handled its
own SIGTERM, so it saved an empty session over the real one and came back as a
single fresh workspace. `KillMode=mixed` signals the server alone and lets it
stop its panes itself.

The role also installs `polkitd`. herdr asks logind for a shutdown delay to
save before the host goes down, and without polkit logind refuses that to an
unprivileged user. That is the upstream mechanism; the unit is the backstop.

The role enables the units but never starts them, since a server already
running outside its unit owns the socket. A live session moves into its unit
at the next boot, or now, at the cost of its pane processes:

```sh
herdr session stop <session> && systemctl --user start herdr@<session>
```

Under the unit, restart with `systemctl --user restart herdr@<session>`, not
`herdr update --handoff`: the new server is spawned inside the unit, the old
one exits, and systemd should then take the remaining processes down with
it (reasoned from how systemd treats a unit whose main process exits, not
tested). A
`herdr session stop` or `herdr server stop` stops the unit too, and the next
client to attach starts a server outside it again.

Remote attach starts the Herdr bridge directly through SSH, so the server does
not source `~/.zshenv`. The role therefore installs `/usr/local/bin/node` as a
small launcher for the asdf-managed Node runtime; server-side plugins such as
`herdr-hunk-diff` can then find `node` on sshd's minimal PATH without moving
Node version management out of asdf.

herdr also ships its own updater (`herdr update`, `herdr channel`). That and
this role are two sources of truth for the same file — a self-update installs
whatever the channel offers, and the next Ansible run pins it back. Use one or
the other. Managing it here is the choice consistent with the rest of this
repo; if you prefer the built-in updater, delete this role rather than letting
them fight.

## Upgrading Worktrunk

Worktrunk is installed from its static musl release archive into a versioned
directory, with both `wt` and `git-wt` linked into `~/.local/bin`. The checksum
is published upstream in the release's `sha256.sum`. Worktrunk requires Git
2.43 or newer; Debian 13's Git satisfies that requirement.

The zsh integration is declared in the dotfiles repo instead of running
`wt config shell install`, because that command edits `.zshrc` itself. The
integration is required for commands such as `wt switch` to change the parent
shell's working directory.

To upgrade, update `worktrunk_version` and both checksum entries in
`inventory/group_vars/workstations.yml`:

```sh
V=$(curl -sL https://api.github.com/repos/max-sixty/worktrunk/releases/latest \
  | jq -r '.tag_name')
echo "$V"
curl -sL "https://github.com/max-sixty/worktrunk/releases/download/$V/sha256.sum" \
  | grep -E 'worktrunk-(x86_64|aarch64)-unknown-linux-musl\.tar\.xz$'
```

## hunk — why it is compiled, not downloaded

Bump `hunk_version` in `inventory/group_vars/workstations.yml` and re-run. The
role checks out that git tag, builds, and installs. There is no checksum to
pin because the artifact is produced locally.

**Do not "simplify" this into a `get_url` of the release tarball.** This host
is a Xeon E5-2680 v2 (Ivy Bridge): it has AVX but **no AVX2**, and upstream's
prebuilt `hunkdiff-linux-x64` binary dies immediately with `SIGILL` (exit 132).
That is the physical silicon, so no Proxmox CPU-model change fixes it.

Building locally works because of one specific link in the chain: the `bun` npm
package's postinstall reads `/proc/cpuinfo`, sees no `avx2`, and fetches the
**`bun-linux-x64-baseline`** runtime, which `bun build --compile` then embeds.
The result reports `Bun v1.3.14 (Linux x64 baseline)` and runs.

Two non-obvious details the role depends on:

- Dependencies install with `--ignore-scripts`, because the root package's
  `prepare` hook runs `simple-git-hooks`, which fails outside a normal dev
  checkout and aborts the whole install. That also skips bun's own postinstall,
  so the role runs `node node_modules/bun/install.js` explicitly — that is the
  step that selects the baseline runtime, and skipping it produces a binary
  that SIGILLs exactly like the prebuilt one.
- The binary is installed to `~/.local/share/hunk/<version>/` with its skills
  beside it and symlinked to `~/.local/bin/hunk`. `hunk skill path` resolves
  skills relative to the *resolved* binary, so they must sit next to the real
  file, not next to the symlink.

The build tree (~460M of node_modules plus a 161M binary) is removed after a
successful install; set `hunk_keep_build_dir: true` to keep it.

Requires `bun` and `node`, both of which come from the hand-managed asdf
install on this host.

## Upgrading krr

```sh
V=$(curl -sL https://api.github.com/repos/robusta-dev/krr/releases/latest \
    | sed -n 's/.*"tag_name": "v\([^"]*\)".*/\1/p') && echo "$V"
curl -sL "https://github.com/robusta-dev/krr/releases/download/v$V/krr-ubuntu-latest-v$V.zip" | sha256sum
```

krr publishes no checksum file, so its sha256 has to be computed by hand.

Like codex, it is not a lone binary: the zip holds a PyInstaller *onedir*
bundle (`krr/krr` beside a `krr/_internal/` tree with a bundled CPython), so it
unpacks whole into `~/.local/share/krr/<version>/` and is symlinked onto PATH.
The bundle runs correctly through that symlink — PyInstaller resolves the
executable's real path — and the `ubuntu-latest` build runs fine on Debian 13.

Two gotchas: the asset is named after the GitHub runner (`ubuntu-latest`) not
an architecture, and there is **no arm64 linux build** — the role asserts on
non-x86_64. Its version subcommand is `krr version`, not `--version`.

## node_exporter

Installed from the Debian package rather than an upstream binary. Debian 13
carries 1.9.0 against 1.12.1 upstream, but the package brings a dedicated
`prometheus` user, a hardened systemd unit and an `EnvironmentFile` for
arguments — worth more here than the version delta.

**It binds the host's Tailscale address, not `0.0.0.0`.** This host has no
active firewall (`INPUT` policy is `ACCEPT`; only Tailscale's and Docker's own
chains exist), so listening on all interfaces would serve machine metrics to
the home LAN too. The point of running it is to be scraped over Tailscale, so
it listens there and nowhere else. A systemd drop-in orders it after
`tailscaled` so the address exists before it tries to bind.

To listen everywhere instead, set in `group_vars`:

```yaml
node_exporter_bind_tailscale: false
node_exporter_listen_address: "0.0.0.0"
```

The role prints the resulting scrape target at the end of a run, and probes
`/metrics` to confirm the service actually came up.

## Grafana Alloy

The `alloy` role scrapes the local node_exporter and pushes the samples to
Grafana Cloud with `prometheus.remote_write`. Nothing listens for Grafana
Cloud; the host only makes outbound HTTPS requests. Alloy comes from Grafana's
signed apt repository, unpinned like the other apt packages. Its own UI stays
on `127.0.0.1:12345`, and usage reporting is off.

The scrape job is `integrations/node_exporter` with `instance` set to the
inventory hostname. That is what the Linux Server integration in Grafana Cloud
expects, so installing it (Connections → Linux Server → Install dashboards)
gives working dashboards without changes. Scraping runs every 60s, which keeps
well inside the free tier.

### One-off setup

1. **Bootstrap token.** In the Grafana Cloud portal, under Access Policies,
   create a policy with the `stacks:read`, `accesspolicies:read`,
   `accesspolicies:write` and `accesspolicies:delete` scopes, then create a
   token for it. Keep it in 1Password. Only Terraform uses it.
2. **Terraform.** It reads the stack and creates a `metrics:write` access
   policy scoped to that one stack, plus one token per host:

   ```sh
   cd terraform/grafana-cloud
   export GRAFANA_CLOUD_ACCESS_POLICY_TOKEN=$(op read 'op://<vault>/<item>/credential')
   export TF_VAR_stack_slug=<slug>      # the <slug> in <slug>.grafana.net
   terraform init
   terraform plan
   terraform apply
   ```

   State is local (`terraform.tfstate`, gitignored) and **holds the tokens in
   plaintext**. Keep it out of git and backups you would not trust with the
   token.
3. **Endpoint.** Copy the two outputs into `inventory/group_vars/workstations.yml`:

   ```sh
   terraform output -raw alloy_remote_write_url       # → alloy_remote_write_url
   terraform output -raw alloy_remote_write_username  # → alloy_remote_write_username
   ```

4. **Token.** Install it where systemd `LoadCredential` picks it up. Ansible
   checks the file's metadata but never reads it:

   ```sh
   sudo install -d -m 0700 /etc/alloy/credentials
   terraform output -json alloy_tokens | jq -r '.["zase-prace"]' \
     | sudo install -m 0600 /dev/stdin /etc/alloy/credentials/grafana_cloud_token
   ```

5. `make check TAGS=alloy`, then `make apply TAGS=alloy`. The tag also runs
   `node_exporter`, which works out the address Alloy scrapes.

On a first `make check`, everything after the repository prerequisites is
skipped, since the package is only simulated. Once Alloy is installed, check
runs show real config diffs.

### Is it shipping?

```sh
curl -s 127.0.0.1:12345/metrics | grep -E '^prometheus_remote_storage_(samples_total|samples_failed_total)'
journalctl -u alloy -n 50
```

`samples_total` should climb while `samples_failed_total` stays at zero. A 401
in the journal means the token is wrong or revoked. In Grafana Cloud, run
`up{job="integrations/node_exporter"}` in Explore.

To rotate a token, run `terraform apply -replace='grafana_cloud_access_policy_token.alloy["zase-prace"]'`,
reinstall the file, then `sudo systemctl restart alloy`. Add a host to
`alloy_hosts` in `terraform/grafana-cloud/variables.tf` to give it its own
token.

## Upgrading codex

Set `codex_version` and the matching `codex_sha256` entry in
`inventory/group_vars/workstations.yml`:

```sh
V=$(curl -sL https://api.github.com/repos/openai/codex/releases/latest \
    | sed -n 's/.*"tag_name": "rust-v\([^"]*\)".*/\1/p') && echo "$V"
curl -sL "https://github.com/openai/codex/releases/download/rust-v$V/codex-package_SHA256SUMS" \
  | grep -E '  codex-package-(x86_64|aarch64)-unknown-linux-musl'
```

Note the upstream tag is `rust-vX.Y.Z` while the version is `X.Y.Z`, and that
artifacts are named with Rust target triples rather than amd64/arm64.

The two leading spaces in that grep are load-bearing. Since 0.152.1 the sums
file also lists `codex-app-server-package-*` for the same target triples, and
a looser pattern matches those too — anchoring on the separator that precedes
the filename is what keeps `codex-package-` distinct from a suffix match.

codex installs differently from the other CLI tools. It is unpacked whole into
`~/.local/share/codex/<version>/` and symlinked to `~/.local/bin/codex`,
because the release is not a lone binary — it bundles a ripgrep, a `bwrap`
sandbox and zsh resources that codex expects beside itself. It is also large:
~119M compressed, ~300M unpacked. Only the `-package-` artifacts have
published checksums, which is the other reason that variant is used.

Old versions are left in `~/.local/share/codex/` on a bump; remove them by hand.

## asdf-managed tools

asdf is hand-installed and already manages nodejs and bun. The `asdf` role
does **not** install or touch asdf itself — it only adds plugins and pins
versions listed in `asdf_tools`, so the existing entries are left alone.

The managed tools include **pre-commit** and the development toolchains listed
in `asdf_tools`. The pre-commit plugin installs its official `.pyz` zipapp from
the GitHub release, so no pip or system Python packaging is involved; the
zipapp runs under `python3` directly.

Rust is installed with the `code-lever/asdf-rust` plugin, which uses the
official Rust distribution. Its default profile supplies `rustc`, `cargo`,
`rustfmt` and `clippy`; `build-essential`, `pkg-config` and `libssl-dev` come
from apt for crates that compile or link native dependencies.

`~/.tool-versions` is edited with `lineinfile` rather than `asdf set --home`.
The file carries hand-written entries — including `nodejs lts`, an alias
rather than a concrete version — and rewriting it through asdf risks
normalising those. This way only the managed line is touched.

Note that asdf plugins fetch without checksum verification, unlike the pinned
binaries in the `kubernetes` and `talos` roles. That is inherent to asdf.

**`python3-venv` is a hard requirement**, and is in `base_packages` for this
reason: Debian splits venv out of the stdlib, so `python3 -m venv` fails
without it. pre-commit builds a virtualenv for every `language: python` hook,
so without it pre-commit installs cleanly and then breaks on first real use.

## Upgrading talosctl / omnictl

Both live in the `talos_binaries` list in
`inventory/group_vars/workstations.yml`, pinned per architecture. Unlike
kubie, Sidero publish a `sha256sum.txt` with every release, so these are
upstream's own checksums.

```sh
make talos-latest
```

That prints the current tag and the linux checksums for both projects; paste
them into the list. Bear in mind **omnictl should track the Omni instance you
connect to** — taking the newest release is not automatically right if your
Omni backend is older.

## Swap and growing the disk

The `swap` role sets up two tiers. A zram device (compressed RAM, zstd, half
of RAM capped at 16 GiB, priority 100) takes swapped pages first; the
installer's LVM volume `debian-vg/swap_1`, grown to 8 GiB, catches the rest.
With dozens of mostly idle agent sessions, their cold pages compress well in
zram, and the disk tier turns a memory spike into slowness instead of an OOM
kill.

The role only grows `swap_1`, and asserts that the volume group has room. The
VG fills the whole disk, so after enlarging the virtual disk in Proxmox
(`qm resize 101 scsi0 +<N>G` on the host), grow the partitions and the PV in
the guest first:

```sh
sudo growpart /dev/sda 2      # the extended partition first...
sudo growpart /dev/sda 5      # ...then the LVM partition inside it
sudo pvresize /dev/sda5
sudo lvextend -r -L +<N>G debian-vg/home   # optional; -r grows the filesystem
```

All of that works online, without a reboot. `growpart` is in
`cloud-guest-utils`.

## moje: Tailscale, PostgreSQL, the Atuin server and Neolink

`moje` (VM 105, `ssh doma-moje`) is a clone of the `packer/debian13` template,
in the `servers` group and provisioned by `playbooks/server.yml`. Its pins live
in `inventory/group_vars/servers.yml`.

### Tailscale

From Tailscale's apt repository, with the signing key committed in the role
rather than downloaded each run. The node is `doma-moje` on the same tailnet as
zase-prace. The first login is the one manual step: either export
`TAILSCALE_AUTHKEY` before `make apply`, or run
`sudo tailscale up --hostname=doma-moje` on the host and open the URL.

### Atuin server

`atuin-server` from the upstream release archive, checked against the `.sha256`
published beside it, run by upstream's hardened systemd unit as user `atuin`.
It uses PostgreSQL on the same host over the Unix socket, with peer
authentication, so there is no database password anywhere. It listens on all
interfaces, port 8888, because its clients arrive two ways:

- VMs on the Proxmox host (zase-prace) sync over the home LAN, at
  `http://moje.localdomain:8888`. The UniFi router registers DHCP hostnames
  under `.localdomain`, and 192.168.1.168 is a reservation. They are on other
  tailnets, so they cannot use moje's Tailscale name.
- The MacBook syncs over Tailscale, at `http://doma-moje.tail2f667.ts.net:8888`.
  `doma-moje` is shared from the personal tailnet to the work account, so this
  works while the Mac is on the work tailnet, at home or away. The full
  MagicDNS name resolves from the work tailnet too; the short `doma-moje`
  would depend on which tailnet the Mac is on.

Plain HTTP on the LAN is acceptable because the Atuin client encrypts history
before upload; the server only stores ciphertext.

Registration is closed. Make accounts on the server instead:

```sh
ssh doma-moje
sudo -u atuin ATUIN_CONFIG_DIR=/etc/atuin atuin-server admin user create --email <email> <username>
```

Clients then point `sync_address` in `~/.config/atuin/config.toml` at one of
the two addresses above and run `atuin login -u <username>`.

To upgrade, set `atuin_server_version` and both checksums:

```sh
V=$(curl -sL https://api.github.com/repos/atuinsh/atuin/releases/latest | jq -r .tag_name)
echo "$V"
for t in x86_64 aarch64; do
  curl -sL "https://github.com/atuinsh/atuin/releases/download/$V/atuin-server-$t-unknown-linux-gnu.tar.gz.sha256"
done
```

The server has no web UI and needs no day-to-day care: it stores encrypted
blobs it cannot read. The thing worth backing up is the client's encryption
key (`atuin key`), not the database. Without the key the synced history is
unreadable; with it, any client can rebuild the server from its local copy.

### Atuin client

The `atuin` role installs the client on zase-prace into
`~/.local/lib/atuin/<version>` and links it into `~/.local/bin`. Configuration
is the `atuin` stow package in the dotfiles repo; the zsh hook is in
`zsh-linux-zase-prace-vm/.zshrc.d/70-tools.zsh`, which also points this VM at
moje's LAN address. Keep `atuin_version` in step with `atuin_server_version`.
Upgrade with the server recipe above, using the `atuin-$t-unknown-linux-gnu`
asset names.

### Neolink

The plain Reolink E1 has no RTSP or ONVIF; it only speaks Reolink's own
protocol. Neolink (QuantumEntangledAndy/neolink) logs into the camera with
that protocol and serves it as RTSP, which unifi-cam-proxy or a player can
consume:

```
rtsp://moje.localdomain:8554/<camera>/main   # full resolution
rtsp://moje.localdomain:8554/<camera>/sub    # low resolution
```

The `neolink` role installs a neolink binary into `/opt/neolink/<name>`, its
GStreamer libraries from apt, and runs it as user `neolink` under a hardened
unit. The binary is a local, patched build (below); `neolink_source: release`
switches back to upstream's bookworm zip, which runs on trixie too. Cameras are listed in
`inventory/host_vars/moje/vars.yml` by UID, which neolink finds by local
discovery, so a camera's IP may change. There is no RTSP login: anyone on the
LAN or the tailnet can watch.

**Camera passwords** live in `inventory/host_vars/moje/vault.yml`, encrypted
with Ansible Vault. The vault password is `.vault_pass` in the repo root;
`make` passes it when the file exists. Both are gitignored, so keep a copy of
`.vault_pass` in 1Password: without it the vault file is unreadable. To add a
camera, add it to `neolink_cameras` and its password with:

```sh
ansible-vault edit --vault-password-file .vault_pass inventory/host_vars/moje/vault.yml
```

**Why a patched build.** Upstream's `v0.6.3.rc.2` answers every new RTSP
client's first DESCRIBE or SETUP with `503 Service Unavailable` after 20–30 s;
the client's next request works. ffplay, VLC and Protect do not retry, so the
stream looks stuck. The cause is the media suspend mode: `Reset` tears the
prepared pipeline down between DESCRIBE and PLAY, and the second preroll
times out. Upstream PR #438 changes it to `Pause` (one line), but is unmerged
and in no release. Not the splash screen (`use_splash = false` changes
nothing) and not fixable with a keep-alive client (each client gets its own
pipeline).

**Building it.** `builds/neolink/` holds a Dockerfile and `patches/`, the PR
saved verbatim. It clones the tag (checked against its commit), applies the
patches, and builds with upstream's `Cargo.lock` on trixie, with Rust 1.80.1
(stable when the tag was built). Base image, toolchain and rustup installer
are pinned; the trixie `-dev` packages are not. A `--no-cache` rebuild on
2026-12-21 gave the same bytes; once those packages get updates, a rebuild is
the same program but may not be the same binary.

```sh
make neolink-build     # → builds/neolink/out/neolink-<name> and a .buildinfo
```

It prints the binary's sha256. Put that in `neolink_build_sha256`
(`inventory/group_vars/servers.yml`); the role refuses a binary that does not
match, and copies it from this checkout to the host. The output is
gitignored: on a fresh checkout, build before `make apply`. Startup logs
`Neolink 0.6.3.rc.2+pr438 release`, so the running build is easy to tell.

**Upgrading.** Check for a newer upstream tag, and whether it contains the
fix (then drop the patch and go back to `neolink_source: release`):

```sh
curl -sL "https://api.github.com/repos/QuantumEntangledAndy/neolink/releases?per_page=3" | jq -r '.[].tag_name'
curl -sL https://api.github.com/repos/QuantumEntangledAndy/neolink/pulls/438 | jq -r '.state, .merged'
```

For a new tag with the patch still needed: set `NEOLINK_TAG` and
`NEOLINK_COMMIT` (`git ls-remote --tags <repo> <tag>`) and `BUILD_NAME` in the
Dockerfile, rebuild, and set `neolink_version`, `neolink_build_name` and
`neolink_build_sha256` to match. A patch that no longer applies fails the
build at `git apply`. For the release zip, there are no upstream checksums;
pin trust-on-first-use:

```sh
V=0.6.3.rc.2
curl -sL "https://github.com/QuantumEntangledAndy/neolink/releases/download/v$V/neolink_linux_x86_64_bookworm.zip" | sha256sum
```

**Is video flowing?** The role only checks that the port is open; the camera
login happens after. `journalctl -u neolink` should show `Connected and
logged in` and `Available at /<camera>/main`. To watch, play the URL with
`ffplay -rtsp_transport tcp`.

## Adding another host

Add it under `workstations` in `inventory/hosts.yml`; it will be reached over
SSH. Note that the first entry of `shell_stow_packages` is host-specific — a
new machine wants its own stow package in the dotfiles repo rather than reusing
zase-prace's. Portable packages such as `nvim` can be shared as-is.

## Notes

- `neovim` is intentionally left out of the apt package list on zase-prace:
  a newer upstream build already lives in `/opt/nvim-linux-x86_64`, and the
  apt package would shadow it in `/usr/bin`.
- `zsh-completions` is not packaged in Debian 13. zsh 5.9 ships a large
  completion set in `/usr/share/zsh/vendor-completions` already.
