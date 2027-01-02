# packages

Multi-platform package repository with GitHub Actions automation.

**Live index:** https://babico.github.io/packages/ — every indexed release with
its Linux / Windows / macOS installers, grouped by CPU architecture.

| App | APT (Linux) | Scoop (Windows) | Homebrew (macOS/Linux) |
|-----|-------------|-----------------|----------------------|
| [RustDesk](https://rustdesk.com) | amd64, arm64, armhf | amd64, arm64 | arm64, x86, amd64 |
| [Mattermost Desktop](https://mattermost.com) | amd64, arm64 | amd64, arm64 | arm64, x86, amd64 |
| [Tixati](https://tixati.com) | amd64, i386 | amd64 | amd64 (Linux only) |
| [GitHub CLI](https://cli.github.com) | amd64, i386, arm64, armhf | amd64, arm64 | arm64, x86, amd64 |
| [Apidog](https://apidog.com) | amd64 | amd64, x86 | arm64, x86, amd64 |
| [OpenCode Desktop](https://opencode.ai) | amd64, arm64 | amd64, arm64 | arm64, x86, amd64 |
| [OpenCode CLI](https://opencode.ai) | amd64, arm64 | amd64, arm64 | arm64, x86, amd64 |
| [Codex CLI](https://github.com/openai/codex) | amd64, arm64 | amd64, arm64 | arm64, x86, amd64 |
| [ChatGPT Desktop (Codex)](https://developers.openai.com/codex/app) | amd64, arm64 | — | universal (cask) |
| [Hugging Face CLI](https://huggingface.co/docs/huggingface_hub/guides/cli) | amd64, arm64 | — | — |
| [Darkline](https://anoma.ly/darkline/) | amd64, arm64 | amd64, arm64 | universal (cask) |
| [Matty](https://karyalabs.dev/matty/) | amd64 | amd64 | universal (macOS), amd64 (Linux) |

---

## APT (Linux)

### Setup

```bash
curl -fsSL https://huggingface.co/datasets/babico/packages/resolve/main/apt-repo.gpg \
  | sudo gpg --dearmor -o /usr/share/keyrings/personal-apt.gpg

echo "deb [signed-by=/usr/share/keyrings/personal-apt.gpg] \
  https://huggingface.co/datasets/babico/packages/resolve/main stable main" \
  | sudo tee /etc/apt/sources.list.d/personal-apt.list

sudo apt update
```

### Install

```bash
sudo apt install rustdesk mattermost-desktop tixati gh apidog opencode opencode-cli codex-cli chatgpt hf-cli darkline matty
```

### Install specific version

```bash
sudo apt install rustdesk=1.4.5
sudo apt install gh=2.95.0
```

### Hold / downgrade

```bash
sudo apt-mark hold rustdesk
sudo apt install rustdesk=1.4.4
sudo apt-mark unhold rustdesk
```

### Unsigned fallback

```bash
echo "deb [trusted=yes] https://huggingface.co/datasets/babico/packages/resolve/main stable main" \
  | sudo tee /etc/apt/sources.list.d/personal-apt.list
```

---

## Scoop (Windows)

```bash
scoop bucket add personal https://github.com/babico/packages
scoop install rustdesk mattermost-desktop tixati gh apidog opencode opencode-cli codex-cli darkline matty
```

---

## Homebrew (macOS / Linux)

```bash
brew tap babico/packages
brew install rustdesk mattermost-desktop gh apidog opencode opencode-cli codex-cli matty    # macOS + Linux
brew install tixati                                   # Linux only
brew install --cask darkline chatgpt                  # macOS apps
```

---

## Repo structure

```
docs/                           # APT repo mirror + landing page
  index.html                    # generated release index (UI)
  dists/stable/                 # APT index (Packages, Release, signed) -> Hugging Face
  pool/main/{letter}/{app}/     # <pkg>_<version>_<arch>.deb -> Hugging Face

.github/build/{product}/        # Build definitions
  config.yml                    # Product metadata
  deb-{arch}.yml                # DEB build targets
  dmg-{arch}.yml                # DMG build targets
  rpm.yml                       # RPM build target
  scoop.yml                     # Scoped asset rules (asset_ext, suffixes)
  scoop.json.tmpl               # Scoop manifest template
  brew.rb.tmpl                  # Homebrew formula template
  rpm.spec.tmpl                 # RPM spec template

scripts/
  build-all.sh                  # Orchestrator (detect → download → index → deploy)
  build-apt.sh                  # APT index generator (--multiversion)
  build-index.sh                # Release index UI (platform/CPU installers)
  yaml-get.py                   # YAML reader
  backfill-history.sh           # Upstream release + asset discovery
  backfill-darkline-history.py  # Reconstruct Darkline history from CI logs
  backfill-chatgpt-history.py   # Discover versioned ChatGPT upstream builds
  hf_rate_limit.py              # Shared 127-commit/hour HF boundary limiter
  hf-backfill-assets.py         # Upload tracked version-pinned debs to HF
  backfill-debs.sh              # Budgeted historical .deb downloader
  verify.sh                     # Offline artifact / script self-check

bucket/                         # Scoop manifests (generated)
Formula/                        # Homebrew formulas (generated)
Casks/                          # Homebrew casks for macOS apps
tracked/                        # Version + installer asset tracking

.github/workflows/update.yml    # Single CI workflow (every 6h, rebuild mode)
```

## How it works

```
.github/build/{product}/
        ↓
   build-all.sh
   ┌───────────────────────────────────────────┐
   │ 1. detect version (github API / scrape)   │
   │ 2. download .deb → docs/pool/             │
   │ 3. build scoop.json from template         │
   │ 4. build brew.rb from template            │
   │ 5. track version + per-OS installer URLs  │
   │ 6. apt index (dpkg-scanpackages           │
   │    --multiversion — keeps all versions)   │
   │ 7. generate release index UI              │
   │ 8. commit → push → deploy to Pages        │
   └───────────────────────────────────────────┘
```

Scheduled runs pass `rebuild`: downloads are skipped for unchanged versions,
but the signed APT index and the index UI are regenerated on every run.

## Index UI

`docs/index.html` is generated by `scripts/build-index.sh`. Each release row
lists installer chips grouped by **Linux / Windows / macOS** and CPU, with
copyable, version-pinned `apt` / `scoop` / `brew` commands. The page has a
global `/` search, platform filter, per-package filters, keyboard navigation,
visible focus states and reduced-motion support.

## Version history / backfill

`tracked/*.json` holds upstream releases with their release date, CPU list and
a per-platform `assets` array (`os`, `cpu`, `url`). Sources: GitHub releases API
(GitHub-hosted apps), directory listing (Tixati), and the `latest` artifact for
Apidog. A version is tracked **only when at least one installable artifact
exists** — a `.deb`, a Windows `.exe`/`.msi`, or a macOS `.dmg`/`.zip`. Releases
with no installer anywhere are skipped, so the index never advertises a version
you cannot install. `backfill-history.sh` deduplicates by version and keeps the
union of assets/architectures across runs.

Apidog only publishes `latest` URLs and its `.deb` is ~157 MB (over GitHub's
100 MiB git limit). It uses `ephemeral_pool: true`: the binary is downloaded
into `docs/pool/` on every CI run (never committed) so it is included in the
Pages artifact and can be served, and `publish_archs: amd64` keeps the site
under the 1 GB limit. Its `assets` are generated from the build configs so the
index can still show every platform.

OpenCode Desktop has the same size constraint: its `.deb` is ~150–160 MB per
architecture and uses `ephemeral_pool: true`. Both `amd64` and `arm64` debs are
rebuilt into the pool and published (with Scoop `64bit` + `arm64` and Homebrew
macOS arm64/x64 + Linux arm64/amd64). Downloads use the versioned
`https://opencode.ai/files/bin/${VERSION}/...` URLs; the non-Linux platform
installers are linked from upstream in the index.

OpenCode CLI has no upstream `.deb`; CI reads its version from
`https://opencode.ai/update/api/latest/cli/npm`, downloads the matching npm
tarball (`@opencode/cli-linux-x64` or `cli-linux-arm64`) and packs it into an
`opencode-cli` Debian package (`build_deb: true` in its `deb-*.yml`, control
file from `control.tmpl`) on every run. Scoop manifests cover Windows
`amd64`/`arm64`, and the Homebrew formula covers macOS arm64/x64 and Linux
arm64/amd64 from the upstream CLI archives. The package installs
`/usr/bin/opencode` and conflicts with the desktop package, which provides the
same command. The tracked history covers all 63 stable npm releases
(`2.0.0`–`2.6.4`) with per-platform asset links; OpenCode Desktop history
covers the 318 stable releases from `1.0.150` to `2.6.4` that have desktop
installers. Apidog keeps its known `2.8.55` and current `2.8.58` entries
(older upstream artifacts are not exposed).

Codex CLI is built the same way from the `openai/codex` release packages
(`codex-package-*.tar.gz`): the full runtime tree is installed under
`/opt/codex` with `/usr/bin/codex` and `/usr/bin/codex-code-mode-host`
symlinks. The package is named `codex-cli` to avoid clashing with the upstream
Homebrew cask `codex`; Scoop and Homebrew use the GitHub release assets. Its
tracked history covers the 198 stable releases from `0.2.0` to `0.179.0` that
have GitHub release assets.

ChatGPT Desktop (the ChatGPT app that embeds Codex) uses the `latest` URLs
for CI version detection and mirrors the current `.deb` as
`chatgpt_<version>_<arch>.deb`. The upstream APT pool also keeps version-pinned
`.deb` files for every historical release (and version-pinned macOS zips), so
`scripts/backfill-chatgpt-history.py` probes public downstream packaging
histories plus the upstream pool to track all 90 available versions
(`26.803.81509`–`26.1215.22330`).

Hugging Face CLI (`huggingface_hub`) is packaged from PyPI wheels into
`hf-cli_<version>_<arch>.deb`, bundling the Python dependencies for the target
architecture under `/opt/hf-cli/site-packages` and exposing `/usr/bin/hf`
(plus the legacy `huggingface-cli` alias). Its tracked history covers all PyPI
stable releases (`0.0.1`–`2.8.0`); CI rebuilds it whenever PyPI gets a new
stable release.

Matty is a native Mattermost desktop client (`karyalabs/matty`) for Linux,
Windows and macOS. CI mirrors the upstream `matty_<version>_amd64.deb` into
the pool, Scoop uses the portable Windows zip, and the Homebrew formula
installs the universal macOS app plus the Linux amd64 `.deb`. Its tracked
history covers the 15 stable releases (`1.0.0`–`1.8.1`) with per-platform
assets.

Darkline is a rolling `dev` build from `anoma.ly/release/darkline/desktop/dev`;
CI reads the version from the remote `.deb` control file and mirrors
`darkline_<version>_<arch>.deb` for amd64/arm64. The channel manifest only
advertises the current build, but older files remain downloadable forever by
sha256. `scripts/backfill-darkline-history.py` reconstructs the version/asset
history from Darkline's public release workflow logs, covering all 51
successful dev builds (`0.0.0~dev.9-1`–`0.0.0~dev.288-1`).

The Hugging Face repo hosts the full APT repository: the `.deb` pool at
`pool/main/<letter>/<package>/<package>_<version>_<arch>.deb`, the signed
`dists/stable/` index and `apt-repo.gpg`. CI uploads all of them with
`scripts/publish-hf.sh` (`HF_TOKEN` secret, `HF_REPO`/`HF_REPO_TYPE`
variables). GitHub Pages serves the lightweight `index.html` and
`apt-repo.gpg`; this avoids the GitHub Pages 1 GB and git 100 MiB file limits
for large debs. Local backfill workers share a flock-protected commit journal
(`scripts/hf_rate_limit.py`) capped at 127 commits per wall-clock hour; when
the hour's budget is full (or HF returns 429) they sleep until the next hour
boundary before continuing.

```bash
bash scripts/backfill-history.sh                 # discover versions + installer assets
python3 scripts/backfill-chatgpt-history.py      # version-pinned ChatGPT releases
python3 scripts/backfill-darkline-history.py     # Darkline release workflow history
python3 scripts/hf-backfill-assets.py chatgpt    # mirror missing tracked debs to HF
python3 scripts/hf-backfill-assets.py darkline
bash scripts/backfill-debs.sh                    # budgeted historical .deb downloader
git add -f docs/pool/                            # pool/*.deb is gitignored — force-add to publish
bash scripts/verify.sh                           # offline self-check
```

`backfill-debs.sh` is budgeted (`BUDGET_MB`, `MAX_GH`, `MAX_RUSTDESK`,
`MAX_TIXATI`) to stay under the GitHub Pages size limit. Mattermost is skipped
(~98 MB per package, newer ones over 100 MiB). CI rebuilds and signs
`docs/dists/` from the complete pool on every run.

## Adding a new app

Create a folder under `.github/build/` with:

```
.github/build/my-app/
  config.yml          # name, display, homepage, source type
  deb-amd64.yml       # download URL, suffix, pool_name
  scoop.yml           # asset_ext (exe|msi|zip) for github sources
  scoop.json.tmpl     # ${VERSION}, ${SHA256} placeholders
  brew.rb.tmpl        # ${VERSION}, ${MAC_ARM_URL}, ${LINUX_AMD64_SHA256}, etc.
```

**config.yml — GitHub-hosted app:**

```yaml
name: my-app
display: My App
description: Description
homepage: https://example.com
source: github
repo: owner/repo
pool_letter: m
version_prefix: v
```

**config.yml — directory listing source (Tixati-style):**

```yaml
name: my-app
source: http_listing
listing_url: https://downloads.example.com/
version_match: "my-app-([0-9.]+)-amd64\\.deb"
```

**config.yml — zip download source (Apidog-style):**

```yaml
name: my-app
source: zip_download
extract_regex: "my-app_([0-9.]+)_"
# Large binaries that must not be committed to git:
ephemeral_pool: true      # download into Pages pool on every CI run
publish_archs: amd64      # keep the published site under 1 GB
```

`scoop.yml` should set `asset_ext` for GitHub-hosted apps so the asset picker
chooses the Windows file the manifest actually expects (`zip`, `msi` or `exe`).

For sources without versioned URLs, installers are inferred from the build
configs and stored as `assets` on each tracked version, which is what the index
UI renders.

**deb-amd64.yml:**

```yaml
format: deb
arch: amd64
suffix: amd64.deb
download_url: "https://example.com/downloads/${VERSION}/my-app_${VERSION}_amd64.deb"
pool_name: "my-app_${VERSION}_amd64.deb"
```

**Template placeholders:**

| Template | Placeholders |
|----------|-------------|
| `scoop.json.tmpl` | `${VERSION}`, `${SHA256}` |
| `brew.rb.tmpl` | `${VERSION}`, `${MAC_ARM_URL}`, `${MAC_ARM_SHA256}`, `${MAC_X86_URL}`, `${MAC_X86_SHA256}`, `${LINUX_ARM_URL}`, `${LINUX_ARM_SHA256}`, `${LINUX_AMD64_URL}`, `${LINUX_AMD64_SHA256}` |
| `rpm.spec.tmpl` | `__VERSION__`, `__CHANGELOG__` |

---

MIT license. Upstream projects retain their own licenses.