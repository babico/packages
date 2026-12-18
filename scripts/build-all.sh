#!/usr/bin/env bash
# build-all.sh — Single orchestrator for all package builds.
# Walks .github/build/*/ to detect versions, download, and build.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$SCRIPT_DIR/../.github/build"
TRACK_DIR="$SCRIPT_DIR/../tracked"
POOL_DIR="$SCRIPT_DIR/../docs/pool/main"
SCOOP_DIR="$SCRIPT_DIR/../bucket"
BREW_DIR="$SCRIPT_DIR/../Formula"
NOW=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
GH_TOKEN="${GH_TOKEN:-}"
GH_API_ARGS=(-H "Accept: application/vnd.github+json")
[ -n "$GH_TOKEN" ] && GH_API_ARGS+=(-H "Authorization: Bearer $GH_TOKEN")
FORCE="${1:-}"
PY="$SCRIPT_DIR/yaml-get.py"

yget() { python3 "$PY" "$@"; }

# Download a URL and print its SHA-256. Returns non-zero on HTTP/transport
# errors or an empty body — callers must never bake an empty hash into a
# manifest (sha256sum of an empty stream is the well-known e3b0c442... string).
sha256_url() {
  local url="$1" out hash
  [ -n "$url" ] || return 1
  out=$(set -o pipefail; curl -fsSL --max-time 180 "$url" | sha256sum) || return 1
  hash=$(printf '%s' "$out" | awk '{print $1}')
  [ -n "$hash" ] || return 1
  [ "$hash" = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" ] && return 1
  printf '%s' "$hash"
}

# Turn a pool_name / inner_pattern into a find(1) glob for a version.
deb_glob() {
  local pattern="$1" ver="$2"
  [ -n "$pattern" ] || return 1
  printf '%s' "$pattern" | sed "s|\${VERSION}|$ver|g"
}

resolve_url() {
  local url="$1" ver="$2" suffix="$3"
  echo "$url" | sed "s|\${VERSION}|$ver|g; s|\${SUFFIX}|$suffix|g"
}

get_tracked() {
  local f="$TRACK_DIR/$1.json"
  [ -f "$f" ] && jq -r '.[].version' "$f" 2>/dev/null || true
}

upsert_version() {
  local product="$1" name="$2" ver="$3" rel_date="${4:-$NOW}"
  local f="$TRACK_DIR/${name}.json"
  mkdir -p "$TRACK_DIR"
  [ -f "$f" ] || echo "[]" > "$f"
  local archs_json assets_json
  archs_json=$(detect_archs_in_pool "$product" "$ver")
  assets_json=$(assets_for_version "$product" "$ver")
  local entry
  entry=$(jq -n --arg v "$ver" --arg a "$NOW" --arg r "$rel_date" --argjson archs "$archs_json" --argjson assets "$assets_json" \
    '{"version":$v,"released_at":$r,"added_at":$a,"archs":$archs,"assets":$assets}')
  local tmp
  tmp=$(mktemp)
  jq --argjson e "$entry" '
    def vk: (.version // "" | gsub("-"; ".") | split(".") | map(tonumber? // 0));
    map(select(.version != $e.version)) + [$e] | sort_by([vk, (.version // "")]) | reverse
  ' "$f" > "$tmp"
  mv "$tmp" "$f"
  echo "    [track] $ver archs=$(echo "$archs_json" | jq -r 'join(",")')"
}

# Asset links for non-GitHub sources (Apidog "latest" URLs) so the landing
# page can show every platform/CPU even though no binary is hosted locally.
assets_for_version() {
  local product="$1"
  local config="$BUILD_DIR/$product/config.yml"
  local source
  source=$(yget "$config" source)
  [ "$source" = "zip_download" ] || { printf '[]'; return 0; }

  local sf dl suffix arch os label out="[]" f
  sf="$BUILD_DIR/$product/scoop.yml"
  dl=$(yget "$sf" download_url)
  for pair in "suffix_64:windows:amd64" "suffix_32:windows:i386"; do
    local key rest cpu
    key="${pair%%:*}"
    rest="${pair#*:}"
    os="${rest%%:*}"
    cpu="${rest#*:}"
    suffix=$(yget "$sf" "$key")
    [ -z "$suffix" ] && continue
    out=$(jq -c --arg os "$os" --arg cpu "$cpu" --arg url "$(printf '%s' "$dl" | sed "s|\${SUFFIX}|$suffix|g")" \
      '. + [{os:$os, cpu:$cpu, url:$url, name:($url|split("/")|last)}]' <<<"$out")
  done

  for f in "$BUILD_DIR/$product"/dmg-*.yml "$BUILD_DIR/$product"/deb-*.yml; do
    [ -f "$f" ] || continue
    case "$(basename "$f")" in dmg-*) os=macos ;; *) os=linux ;; esac
    arch=$(yget "$f" arch)
    suffix=$(yget "$f" suffix)
    dl=$(yget "$f" download_url)
    [ -z "$dl" ] && continue
    out=$(jq -c --arg os "$os" --arg cpu "$arch" --arg url "$(printf '%s' "$dl" | sed "s|\${SUFFIX}|$suffix|g")" \
      '. + [{os:$os, cpu:$cpu, url:$url, name:($url|split("/")|last)}]' <<<"$out")
  done
  printf '%s' "$out"
}

detect_archs_in_pool() {
  local product="$1" ver="$2"
  local config="$BUILD_DIR/$product/config.yml"
  local pool_letter
  pool_letter=$(yget "$config" pool_letter)
  local a_json="[]"
  local pool_path="$POOL_DIR/$pool_letter/$product"
  for bf in "$BUILD_DIR/$product"/deb-*.yml; do
    [ -f "$bf" ] || continue
    local arch pattern
    arch=$(yget "$bf" arch)
    pattern=$(deb_glob "$(yget "$bf" pool_name)" "$ver" 2>/dev/null || true)
    [ -z "$pattern" ] && pattern=$(deb_glob "$(yget "$bf" inner_pattern)" "$ver" 2>/dev/null || true)
    [ -z "$pattern" ] && pattern="*$(yget "$bf" suffix)"
    if compgen -G "$pool_path/$pattern" >/dev/null 2>&1; then
      a_json=$(echo "$a_json" | jq --arg a "$arch" '. + [$a]')
    fi
  done
  echo "$a_json"
}

get_release_date() {
  local product="$1" ver="$2"
  local config="$BUILD_DIR/$product/config.yml"
  local source repo prefix
  source=$(yget "$config" source)
  repo=$(yget "$config" repo)
  prefix=$(yget "$config" version_prefix)
  local rel=""
  if [ "$source" = "github" ] && [ -n "$repo" ]; then
    rel=$(curl -sSf "https://api.github.com/repos/${repo}/releases/tags/${prefix}${ver}" \
      2>/dev/null | jq -r '.published_at // empty' || true)
  fi
  if [ -z "$rel" ]; then
    local dl_url first_suffix
    first_suffix=""
    for bf in "$BUILD_DIR/$product"/deb-*.yml "$BUILD_DIR/$product"/dmg-*.yml "$BUILD_DIR/$product"/rpm*.yml; do
      [ -f "$bf" ] || continue
      first_suffix=$(yget "$bf" suffix)
      break
    done
    [ -z "$first_suffix" ] && { echo "$NOW"; return; }
    dl_url=$(for fb in "$BUILD_DIR/$product"/deb-*.yml "$BUILD_DIR/$product"/dmg-*.yml "$BUILD_DIR/$product"/rpm*.yml; do
    [ -f "$fb" ] && { yget "$fb" download_url; break; }
  done)
    [ -z "$dl_url" ] && { echo "$NOW"; return; }
    dl_url=$(resolve_url "$dl_url" "$ver" "$first_suffix")
    rel=$(curl -sSI "$dl_url" 2>/dev/null | grep -i '^Last-Modified:' | head -1 | sed -E 's/^[^:]+:[[:space:]]*//; s/\r$//' || true)
    if [ -n "$rel" ]; then
      rel=$(date -u -d "$rel" +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || echo "$NOW")
    fi
  fi
  echo "${rel:-$NOW}"
}

# ── Version detection ─────────────────────────────────────────────────

detect_version() {
  local product="$1"
  local config="$BUILD_DIR/$product/config.yml"
  local source name repo lurl vre prefix extract_re
  source=$(yget "$config" source)
  name=$(yget "$config" name)

  case "$source" in
    github)
      repo=$(yget "$config" repo)
      prefix=$(yget "$config" version_prefix)
      local tag
      tag=$(curl -sSf "${GH_API_ARGS[@]}" \
        "https://api.github.com/repos/${repo}/releases/latest" | jq -r '.tag_name')
      echo "${tag#$prefix}"
      ;;
    http_listing)
      lurl=$(yget "$config" listing_url)
      local vre
      vre=$(yget "$config" version_match)
      # grep for matching lines, extract version with sed capture group
      local matches
      matches=$(curl -sSf "$lurl" | grep -oP "$vre" || true)
      # Extract the version from each match using the capture group
      echo "$matches" | sed -E 's/.*([0-9]+\.[0-9]+(\.[0-9]+)?).*/\1/' | sort -V -u | tail -1
      ;;
    zip_download)
      local suf bf dl_url_tpl suffix_val durl zip_tmp ver extract_re
      bf=$(ls "$BUILD_DIR/$product"/deb-*.yml 2>/dev/null | head -1)
      [ -z "$bf" ] && { echo ""; return; }
      dl_url_tpl=$(yget "$bf" download_url)
      suffix_val=$(yget "$bf" suffix)
      durl=$(echo "$dl_url_tpl" | sed "s|\${SUFFIX}|$suffix_val|g")
      zip_tmp=$(mktemp --suffix=.zip)
      curl -sSf "$durl" -o "$zip_tmp" || true
      ver=$(unzip -l "$zip_tmp" 2>/dev/null | grep -oP '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)
      rm -f "$zip_tmp"
      echo "$ver"
      ;;
    npm_update)
      local vurl
      vurl=$(yget "$config" version_url)
      [ -z "$vurl" ] && { echo ""; return; }
      curl -sSf "$vurl" | jq -r '.version // empty'
      ;;
    deb_latest)
      local vurl
      vurl=$(yget "$config" version_url)
      [ -z "$vurl" ] && { echo ""; return; }
      python3 "$SCRIPT_DIR/deb-control-field.py" "$vurl" Version
      ;;
    pypi)
      local pkg
      pkg=$(yget "$config" pypi_package)
      [ -z "$pkg" ] && { echo ""; return; }
      curl -sSf "https://pypi.org/pypi/${pkg}/json" | jq -r '.info.version // empty'
      ;;
    *)
      echo ""
      ;;
  esac
}

# ── Download ──────────────────────────────────────────────────────────

# Build a Debian package from an upstream archive (e.g. the OpenCode CLI npm
# tarball or the Codex CLI release package). The archive is fetched into a temp
# dir, its binary is installed under /usr/bin — or the whole tree under
# package_dir with bin_links symlinked into /usr/bin — and DEBIAN/control is
# rendered from <product>/control.tmpl.
build_archive_deb() {
  local product="$1" bf="$2" version="$3" pool_path="$4" dl_url="$5"
  local config="$BUILD_DIR/$product/config.yml"
  local name arch pool_name binary_path legacy_shim package_dir bin_links tmp dest
  name=$(yget "$config" name)
  arch=$(yget "$bf" arch)
  pool_name=$(echo "$(yget "$bf" pool_name)" | sed "s|\${VERSION}|$version|g")
  dest="$pool_path/$pool_name"

  if [ -f "$dest" ]; then
    echo "    [skip]  $pool_name"
    return 0
  fi

  binary_path=$(yget "$bf" binary_path)
  [ -z "$binary_path" ] && binary_path="package/bin/opencode"
  legacy_shim=$(yget "$bf" legacy_shim)
  package_dir=$(yget "$bf" package_dir)
  package_dir="${package_dir#/}"
  bin_links=$(yget "$bf" bin_links)

  tmp=$(mktemp -d)
  mkdir -p "$tmp/src"
  echo "    [fetch] $name $version ($arch) via archive"
  local http
  http=$(curl -sSL --max-time 600 -w "%{http_code}" -o "$tmp/package.tgz" "$dl_url" || true)
  if [ "$http" != "200" ]; then
    echo "    [miss]  $name $version — HTTP $http"
    rm -rf "$tmp"
    return 1
  fi

  if ! tar -xzf "$tmp/package.tgz" -C "$tmp/src"; then
    echo "    [error] cannot extract package archive"
    rm -rf "$tmp"
    return 1
  fi

  local root="$tmp/debroot" bin_name
  mkdir -p "$root/usr/bin" "$root/DEBIAN"
  if [ -n "$package_dir" ]; then
    if [ ! -d "$tmp/src" ]; then
      echo "    [error] package archive has no files"
      rm -rf "$tmp"
      return 1
    fi
    mkdir -p "$root/$package_dir"
    cp -a "$tmp/src/." "$root/$package_dir/"
    local link
    for link in $bin_links; do
      if [ -e "$root/$package_dir/bin/$link" ]; then
        ln -s "/$package_dir/bin/$link" "$root/usr/bin/$link"
      fi
    done
  else
    if [ ! -f "$tmp/src/$binary_path" ]; then
      echo "    [error] package archive missing $binary_path"
      rm -rf "$tmp"
      return 1
    fi
    bin_name=$(basename "$binary_path")
    install -m 0755 "$tmp/src/$binary_path" "$root/usr/bin/$bin_name"
    [ -n "$legacy_shim" ] && ln -s "$bin_name" "$root/usr/bin/$legacy_shim"
  fi

  local tmpl="$BUILD_DIR/$product/control.tmpl" control
  if [ -f "$tmpl" ]; then
    local maintainer homepage desc
    maintainer=$(yget "$config" maintainer)
    [ -z "$maintainer" ] && maintainer="Personal Packages <hello@babico.name.tr>"
    homepage=$(yget "$config" homepage)
    desc=$(yget "$config" description)
    control=$(sed -e "s|\${PACKAGE}|$name|g" \
                  -e "s|\${VERSION}|$version|g" \
                  -e "s|\${ARCH}|$arch|g" \
                  -e "s|\${MAINTAINER}|$maintainer|g" \
                  -e "s|\${HOMEPAGE}|$homepage|g" \
                  -e "s|\${DESCRIPTION}|$desc|g" "$tmpl")
  else
    control=$(printf 'Package: %s\nVersion: %s\nArchitecture: %s\nMaintainer: %s\nSection: utils\nPriority: optional\nHomepage: %s\nDescription: %s\n' \
      "$name" "$version" "$arch" "$(yget "$config" maintainer)" "$(yget "$config" homepage)" "$(yget "$config" description)")
  fi
  printf '%s\n' "$control" > "$root/DEBIAN/control"

  if dpkg-deb --build --root-owner-group "$root" "${dest}.tmp" >/dev/null; then
    mv "${dest}.tmp" "$dest"
    echo "    [ok]    $pool_name ($(du -sh "$dest" | cut -f1))"
    rm -rf "$tmp"
    return 0
  fi
  rm -f "${dest}.tmp"
  echo "    [error] dpkg-deb failed for $pool_name"
  rm -rf "$tmp"
  return 1
}

# Backwards-compatible name for the original npm-tarball-only builder.
build_npm_deb() { build_archive_deb "$@"; }

# Build a Debian package around a PyPI CLI package (e.g. huggingface_hub),
# bundling the target-platform Python wheels under /opt/hf-cli/site-packages.
build_pypi_deb() {
  local product="$1" bf="$2" version="$3" pool_path="$4"
  local config="$BUILD_DIR/$product/config.yml"
  local name arch pool_name pkg platform tmp dest uv_bin
  name=$(yget "$config" name)
  arch=$(yget "$bf" arch)
  pkg=$(yget "$config" pypi_package)
  platform=$(yget "$bf" python_platform)
  pool_name=$(echo "$(yget "$bf" pool_name)" | sed "s|\${VERSION}|$version|g")
  dest="$pool_path/$pool_name"

  if [ -f "$dest" ]; then
    echo "    [skip]  $pool_name"
    return 0
  fi
  if [ -z "$pkg" ] || [ -z "$platform" ]; then
    echo "    [error] pypi: missing pypi_package or python_platform"
    return 1
  fi
  uv_bin=$(command -v uv 2>/dev/null || true)
  if [ -z "$uv_bin" ] && [ -x "$HOME/.local/bin/uv" ]; then
    uv_bin="$HOME/.local/bin/uv"
  fi
  if [ -z "$uv_bin" ]; then
    echo "    [error] pypi: uv is required to build $pool_name"
    return 1
  fi

  tmp=$(mktemp -d)
  local root="$tmp/debroot"
  local site="$root/opt/hf-cli/site-packages"
  mkdir -p "$site" "$root/DEBIAN" "$root/usr/bin"
  echo "    [fetch] $name $version ($arch) via PyPI"
  if ! TMPDIR="${TMPDIR:-/tmp}" "$uv_bin" pip install --quiet \
      --target "$site" \
      --python-platform "$platform" \
      --python-version 3.12 \
      --only-binary :all: \
      "${pkg}==${version}"; then
    echo "    [miss]  $pkg==$version ($arch)"
    rm -rf "$tmp"
    return 1
  fi
  # PyYAML's optional C extension is tied to CPython 3.12; keep its pure
  # Python implementation so the package works with the system python3.
  find "$site" -name '*.so' ! -path '*/hf_xet/*' -delete 2>/dev/null || true

  cat > "$root/usr/bin/hf" <<'HFEOF'
#!/usr/bin/python3
import sys
sys.path.insert(0, "/opt/hf-cli/site-packages")
try:
    from huggingface_hub.cli.hf import main
except ImportError:
    try:
        from huggingface_hub.commands.huggingface_cli import main
    except ImportError:
        from huggingface_hub.cli.huggingface_cli import main
if __name__ == "__main__":
    sys.exit(main())
HFEOF
  chmod 0755 "$root/usr/bin/hf"
  ln -s hf "$root/usr/bin/huggingface-cli"

  local tmpl="$BUILD_DIR/$product/control.tmpl" control
  if [ -f "$tmpl" ]; then
    local maintainer homepage desc
    maintainer=$(yget "$config" maintainer)
    [ -z "$maintainer" ] && maintainer="Personal Packages <hello@babico.name.tr>"
    homepage=$(yget "$config" homepage)
    desc=$(yget "$config" description)
    control=$(sed -e "s|\${PACKAGE}|$name|g" \
                  -e "s|\${VERSION}|$version|g" \
                  -e "s|\${ARCH}|$arch|g" \
                  -e "s|\${MAINTAINER}|$maintainer|g" \
                  -e "s|\${HOMEPAGE}|$homepage|g" \
                  -e "s|\${DESCRIPTION}|$desc|g" "$tmpl")
  else
    control=$(printf 'Package: %s\nVersion: %s\nArchitecture: %s\nMaintainer: %s\nSection: utils\nPriority: optional\nHomepage: %s\nDepends: python3\nDescription: %s\n' \
      "$name" "$version" "$arch" "$(yget "$config" maintainer)" "$(yget "$config" homepage)" "$(yget "$config" description)")
  fi
  printf '%s\n' "$control" > "$root/DEBIAN/control"

  if dpkg-deb --build --root-owner-group -Zxz -z1 "$root" "${dest}.tmp" >/dev/null; then
    mv "${dest}.tmp" "$dest"
    echo "    [ok]    $pool_name ($(du -sh "$dest" | cut -f1))"
    rm -rf "$tmp"
    return 0
  fi
  rm -f "${dest}.tmp"
  echo "    [error] dpkg-deb failed for $pool_name"
  rm -rf "$tmp"
  return 1
}

download() {
  local product="$1" version="$2"
  local config="$BUILD_DIR/$product/config.yml"
  local pool_letter publish_archs
  pool_letter=$(yget "$config" pool_letter)
  publish_archs=$(yget "$config" publish_archs)
  local pool_path="$POOL_DIR/$pool_letter/$product"
  mkdir -p "$pool_path"

  local ok=0
  for bf in "$BUILD_DIR/$product"/deb-*.yml "$BUILD_DIR/$product"/rpm*.yml; do
    [ -f "$bf" ] || continue
    local bf_arch
    bf_arch=$(yget "$bf" arch)
    if [ -n "$publish_archs" ] && ! echo " $publish_archs " | grep -q " $bf_arch "; then
      continue
    fi
    local format arch suffix dl_url_tpl
    format=$(yget "$bf" format)
    arch=$(yget "$bf" arch)
    suffix=$(yget "$bf" suffix)
    dl_url_tpl=$(yget "$bf" download_url)

    case "$format" in
      deb)
        local extract build_deb
        extract=$(yget "$bf" extract)
        extract=$(echo "$extract" | tr '[:upper:]' '[:lower:]')
        build_deb=$(yget "$bf" build_deb)
        build_deb=$(echo "$build_deb" | tr '[:upper:]' '[:lower:]')
        local dl_url
        dl_url=$(resolve_url "$dl_url_tpl" "$version" "$suffix")

        if [ "$build_deb" = "true" ]; then
          if build_archive_deb "$product" "$bf" "$version" "$pool_path" "$dl_url"; then
            ((ok++)) || true
          fi
        elif [ "$build_deb" = "pypi" ]; then
          if build_pypi_deb "$product" "$bf" "$version" "$pool_path"; then
            ((ok++)) || true
          fi
        elif [ "$extract" = "true" ]; then
          local inner_pattern expected_name zip_tmp
          inner_pattern=$(yget "$bf" inner_pattern)
          expected_name=$(deb_glob "$inner_pattern" "$version" || true)
          if [ -n "$expected_name" ] && [ -f "$pool_path/$expected_name" ]; then
            echo "    [skip]  $expected_name"
            ((ok++)) || true
            continue
          fi
          zip_tmp="$pool_path/${suffix}.zip.tmp"
          echo "    [fetch] $suffix ($arch) via zip"
          local http
          http=$(curl -sSL -w "%{http_code}" -o "$zip_tmp" "$dl_url")
          if [ "$http" = "200" ]; then
            local extract_dir inner_deb inner_name inner_glob
            extract_dir=$(mktemp -d)
            unzip -q "$zip_tmp" -d "$extract_dir"
            inner_glob=$(deb_glob "$inner_pattern" "$version" || true)
            [ -z "$inner_glob" ] && inner_glob='*.deb'
            inner_deb=$(find "$extract_dir" -name "$inner_glob" | head -1)
            [ -z "$inner_deb" ] && inner_deb=$(find "$extract_dir" -name '*.deb' | head -1)
            if [ -f "$inner_deb" ]; then
              inner_name=$(basename "$inner_deb")
              cp "$inner_deb" "$pool_path/$inner_name"
              echo "    [ok]    $inner_name ($(du -sh "$pool_path/$inner_name" | cut -f1))"
              ((ok++)) || true
            else
              echo "    [error] no .deb in zip (pattern: $inner_glob)"
            fi
            rm -rf "$extract_dir"
          else
            echo "    [miss]  $suffix — HTTP $http"
          fi
          rm -f "$zip_tmp"
        else
          local pool_name
          pool_name=$(echo "$(yget "$bf" pool_name)" | sed "s|\${VERSION}|$version|g")
          local dest="$pool_path/$pool_name"
          if [ -f "$dest" ]; then
            echo "    [skip]  $pool_name"
            ((ok++)) || true
            continue
          fi
          echo "    [fetch] $pool_name"
          local http
          http=$(curl -sSL -w "%{http_code}" -o "${dest}.tmp" "$dl_url")
          if [ "$http" = "200" ]; then
            mv "${dest}.tmp" "$dest"
            echo "    [ok]    $pool_name ($(du -sh "$dest" | cut -f1))"
            ((ok++)) || true
          else
            rm -f "${dest}.tmp"
            echo "    [miss]  $pool_name — HTTP $http"
          fi
        fi
        ;;

      rpm)
        if [ "$product" = "apidog" ]; then
          echo "    [rpm]  Building from tarball..."
          local rurl spec_tmpl
          rurl=$(resolve_url "$dl_url_tpl" "$version" "$suffix")
          spec_tmpl="$BUILD_DIR/$product/rpm.spec.tmpl"
          local rpm_root
          rpm_root=$(mktemp -d)
          mkdir -p "$rpm_root"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
          curl -sSf "$rurl" -o "$rpm_root/SOURCES/apidog-manual.tar.gz"
          local changelog
          changelog="* $(date -u +'%a %b %d %Y') Apidog Build - ${version}-1\n- Automated build from upstream tarball"
          sed -e "s/__VERSION__/$version/g" -e "s|__CHANGELOG__|$changelog|g" \
            "$spec_tmpl" > "$rpm_root/SPECS/apidog.spec"
          (cd "$rpm_root" && rpmbuild -ba --define "_topdir $PWD" SPECS/apidog.spec 2>&1 | tail -3) || true
          local rpm_file
          rpm_file=$(find "$rpm_root/RPMS" -name "*.rpm" 2>/dev/null | head -1)
          if [ -f "$rpm_file" ]; then
            cp "$rpm_file" "$pool_path/$(basename "$rpm_file")"
            echo "    [ok]    $(basename "$rpm_file") ($(du -sh "$rpm_file" | cut -f1))"
            ((ok++)) || true
          else
            echo "    [error] rpmbuild failed"
          fi
          rm -rf "$rpm_root"
        fi
        ;;
    esac
  done
  [ "$ok" -gt 0 ] && return 0 || return 1
}

# ── Scoop manifest builder ────────────────────────────────────────────

build_scoop() {
  local product="$1" version="$2"
  local tmpl="$BUILD_DIR/$product/scoop.json.tmpl"
  [ -f "$tmpl" ] || return 0

  local config="$BUILD_DIR/$product/config.yml"
  local source repo prefix lurl product_name sf asset_ext
  source=$(yget "$config" source)
  repo=$(yget "$config" repo)
  prefix=$(yget "$config" version_prefix)
  lurl=$(yget "$config" listing_url)
  product_name=$(yget "$config" name)
  sf="$BUILD_DIR/$product/scoop.yml"
  asset_ext=$(yget "$sf" asset_ext)

  local url64="" hash64="" url32="" hash32="" url_arm64="" hash_arm64=""

  case "$source" in
    github)
      local assets win_name arm_name
      assets=$(curl -sSf "${GH_API_ARGS[@]}" \
        "https://api.github.com/repos/${repo}/releases/tags/${prefix}${version}")
      if [ -n "$asset_ext" ]; then
        win_name=$(echo "$assets" | jq -r --arg ext "$asset_ext" \
          '[.assets[] | select(.name | test("." + $ext + "$"; "i")) | select(.name | test("blockmap"; "i") | not) | select(.name | test("arm64|armv7|386|i686"; "i") | not) | select(.name | test("win|x86_64"; "i"))] | .[0].name // empty')
        arm_name=$(echo "$assets" | jq -r --arg ext "$asset_ext" \
          '[.assets[] | select(.name | test("." + $ext + "$"; "i")) | select(.name | test("blockmap"; "i") | not) | select(.name | test("aarch64|arm64"; "i")) | select(.name | test("win|x86_64|aarch64"; "i"))] | .[0].name // empty')
      else
        win_name=$(echo "$assets" | jq -r \
          '[.assets[] | select(.name | test("\\.(exe|msi|zip)$"; "i")) | select(.name | test("win|x86|x64|amd64|arm64"; "i")) | select(.name | test("blockmap"; "i") | not)] |
           (map(select(.name | endswith(".msi"))) | .[0].name // empty) //
           (map(select(.name | endswith(".exe"))) | .[0].name // empty) //
           (map(select(.name | endswith(".zip"))) | .[0].name // empty)')
        arm_name=""
      fi
      [ -n "$win_name" ] || { echo "    [error] scoop: no ${asset_ext:-windows} asset for $version"; return 1; }
      url64=$(echo "$assets" | jq -r --arg n "$win_name" '.assets[] | select(.name == $n) | .browser_download_url')
      hash64=$(sha256_url "$url64") || { echo "    [error] scoop: cannot hash $url64"; return 1; }
      if [ -n "$arm_name" ]; then
        url_arm64=$(echo "$assets" | jq -r --arg n "$arm_name" '.assets[] | select(.name == $n) | .browser_download_url')
        hash_arm64=$(sha256_url "$url_arm64") || { echo "    [error] scoop: cannot hash $url_arm64"; return 1; }
      fi
      ;;
    http_listing)
      local dl_tpl
      dl_tpl=$(yget "$sf" download_url 2>/dev/null || echo "")
      [ -z "$dl_tpl" ] && dl_tpl="https://download.tixati.com/tixati-\${VERSION}-1.win64-install.exe"
      url64=$(echo "$dl_tpl" | sed "s|\${VERSION}|$version|g; s|\${SUFFIX}|win64-install.exe|g")
      hash64=$(sha256_url "$url64") || { echo "    [error] scoop: cannot hash $url64"; return 1; }
      ;;
    zip_download)
      local suf64 suf32 dl_tpl
      dl_tpl=$(yget "$sf" download_url)
      suf64=$(yget "$sf" suffix_64)
      suf32=$(yget "$sf" suffix_32)
      url64=$(echo "$dl_tpl" | sed "s|\${SUFFIX}|$suf64|g")
      hash64=$(sha256_url "$url64") || { echo "    [error] scoop: cannot hash $url64"; return 1; }
      if [ -n "$suf32" ]; then
        url32=$(echo "$dl_tpl" | sed "s|\${SUFFIX}|$suf32|g")
        hash32=$(sha256_url "$url32") || { echo "    [error] scoop: cannot hash $url32"; return 1; }
      fi
      ;;
    npm_update|deb_latest)
      local dl_tpl suf64 suf_arm64
      dl_tpl=$(yget "$sf" download_url)
      suf64=$(yget "$sf" suffix_64)
      suf_arm64=$(yget "$sf" suffix_arm64)
      url64=$(echo "$dl_tpl" | sed "s|\${VERSION}|$version|g; s|\${SUFFIX}|$suf64|g")
      hash64=$(sha256_url "$url64") || { echo "    [error] scoop: cannot hash $url64"; return 1; }
      if [ -n "$suf_arm64" ]; then
        url_arm64=$(echo "$dl_tpl" | sed "s|\${VERSION}|$version|g; s|\${SUFFIX}|$suf_arm64|g")
        hash_arm64=$(sha256_url "$url_arm64") || { echo "    [error] scoop: cannot hash $url_arm64"; return 1; }
      fi
      ;;
  esac

  if grep -q '\${SHA256_32}' "$tmpl" && [ -z "$hash32" ]; then
    echo "    [error] scoop: template needs SHA256_32 but no 32-bit source is configured"
    return 1
  fi
  if grep -q '\${SHA256_ARM64}' "$tmpl" && [ -z "$hash_arm64" ]; then
    echo "    [error] scoop: template needs SHA256_ARM64 but no arm64 source is configured"
    return 1
  fi

  mkdir -p "$SCOOP_DIR"
  local out
  out=$(cat "$tmpl")
  out=$(echo "$out" | sed "s|\${VERSION}|$version|g")
  out=$(echo "$out" | sed "s|\${SHA256_64}|$hash64|g")
  out=$(echo "$out" | sed "s|\${SHA256_32}|$hash32|g")
  out=$(echo "$out" | sed "s|\${SHA256_ARM64}|$hash_arm64|g")
  out=$(echo "$out" | sed "s|\${SHA256}|$hash64|g")
  if echo "$out" | grep -q '\${[A-Z_]*}'; then
    echo "    [error] scoop: unresolved placeholder after substitution"
    return 1
  fi
  echo "$out" > "$SCOOP_DIR/${product_name}.json"
  echo "    [scoop] updated"
}

# ── Homebrew formula builder ──────────────────────────────────────────

build_brew() {
  local product="$1" version="$2"
  local tmpl="$BUILD_DIR/$product/brew.rb.tmpl"
  [ -f "$tmpl" ] || return 0

  local config="$BUILD_DIR/$product/config.yml"
  local product_name
  product_name=$(yget "$config" name)
  local mac_arm_url="" mac_arm_hash=""
  local mac_x86_url="" mac_x86_hash=""
  local lin_arm_url="" lin_arm_hash=""
  local lin_amd64_url="" lin_amd64_hash=""
  local lin_rpm_url="" lin_rpm_hash=""

  for bf in "$BUILD_DIR/$product"/*.yml; do
    [ -f "$bf" ] || continue
    [ "$(basename "$bf")" = "config.yml" ] && continue
    local fmt arch dl_tpl suffix brew_dl
    fmt=$(yget "$bf" format)
    arch=$(yget "$bf" arch)
    dl_tpl=$(yget "$bf" download_url)
    brew_dl=$(yget "$bf" brew_download_url)
    [ -n "$brew_dl" ] && dl_tpl="$brew_dl"
    suffix=$(yget "$bf" suffix)

    case "$fmt:$arch" in
      dmg:arm)
        mac_arm_url=$(resolve_url "$dl_tpl" "$version" "$suffix")
        mac_arm_hash=$(sha256_url "$mac_arm_url") || { echo "    [error] brew: cannot hash $mac_arm_url"; return 1; }
        ;;
      dmg:x86)
        mac_x86_url=$(resolve_url "$dl_tpl" "$version" "$suffix")
        mac_x86_hash=$(sha256_url "$mac_x86_url") || { echo "    [error] brew: cannot hash $mac_x86_url"; return 1; }
        ;;
      deb:arm64)
        lin_arm_url=$(resolve_url "$dl_tpl" "$version" "$suffix")
        lin_arm_hash=$(sha256_url "$lin_arm_url") || { echo "    [error] brew: cannot hash $lin_arm_url"; return 1; }
        ;;
      deb:amd64)
        lin_amd64_url=$(resolve_url "$dl_tpl" "$version" "$suffix")
        lin_amd64_hash=$(sha256_url "$lin_amd64_url") || { echo "    [error] brew: cannot hash $lin_amd64_url"; return 1; }
        ;;
      rpm:x86)
        lin_rpm_url=$(resolve_url "$dl_tpl" "$version" "$suffix")
        lin_rpm_hash=$(sha256_url "$lin_rpm_url") || { echo "    [error] brew: cannot hash $lin_rpm_url"; return 1; }
        ;;
    esac
  done

  mkdir -p "$BREW_DIR"
  local out
  out=$(cat "$tmpl")
  out=$(echo "$out" | sed "s|\${VERSION}|$version|g")
  out=$(echo "$out" | sed "s|\${MAC_ARM_URL}|$mac_arm_url|g")
  out=$(echo "$out" | sed "s|\${MAC_ARM_SHA256}|$mac_arm_hash|g")
  out=$(echo "$out" | sed "s|\${MAC_X86_URL}|$mac_x86_url|g")
  out=$(echo "$out" | sed "s|\${MAC_X86_SHA256}|$mac_x86_hash|g")
  out=$(echo "$out" | sed "s|\${LINUX_ARM_URL}|$lin_arm_url|g")
  out=$(echo "$out" | sed "s|\${LINUX_ARM_SHA256}|$lin_arm_hash|g")
  out=$(echo "$out" | sed "s|\${LINUX_AMD64_URL}|$lin_amd64_url|g")
  out=$(echo "$out" | sed "s|\${LINUX_AMD64_SHA256}|$lin_amd64_hash|g")
  out=$(echo "$out" | sed "s|\${LINUX_RPM_URL}|$lin_rpm_url|g")
  out=$(echo "$out" | sed "s|\${LINUX_RPM_SHA256}|$lin_rpm_hash|g")
  if echo "$out" | grep -q '\${[A-Z_]*}'; then
    echo "    [error] brew: unresolved placeholder after substitution"
    return 1
  fi
  echo "$out" > "$BREW_DIR/${product_name}.rb"
  echo "    [brew]  updated"
}

# ── Main ──────────────────────────────────────────────────────────────

main() {
  echo "==> Scanning build targets..."
  local any_update=false

  for dir in "$BUILD_DIR"/*/; do
    local product
    product=$(basename "$dir")
    local config="$dir/config.yml"
    [ -f "$config" ] || continue

    local name
    name=$(yget "$config" name)
    echo ""
    echo "--- $name ---"

    local latest
    latest=$(detect_version "$product")
    [ -z "$latest" ] && { echo "  [skip]  version detection failed"; continue; }
    echo "  upstream: $latest"

    local tracked ephemeral up_to_date=false
    tracked=$(get_tracked "$name")
    ephemeral=$(yget "$config" ephemeral_pool | tr '[:upper:]' '[:lower:]')
    if echo "$tracked" | grep -qx "$latest" && [ "$FORCE" != "force" ]; then
      up_to_date=true
    fi

    if [ "$up_to_date" = "true" ]; then
      if [ "$ephemeral" = "true" ]; then
        # Binaries are not committed for this product — refresh the pool on
        # every run so the APT index and Pages still have something installable.
        echo "  refreshing ephemeral pool: $latest"
        download "$product" "$latest" || echo "  [warn] artifact refresh failed"
      else
        echo "  already at $latest"
      fi
      continue
    fi

    echo "  => queued: $latest"
    any_update=true

    # Track only versions whose artifact actually landed in the pool.
    if ! download "$product" "$latest"; then
      echo "  [skip] no artifact downloaded — not tracking $latest"
      continue
    fi

    # Build Scoop manifest
    build_scoop "$product" "$latest"

    # Build Homebrew formula
    build_brew "$product" "$latest"

    # Track for APT
    local rel_date
    rel_date=$(get_release_date "$product" "$latest")
    upsert_version "$product" "$name" "$latest" "$rel_date"
  done

  if [ "$any_update" = "true" ] || [ "$FORCE" = "rebuild" ]; then
    echo ""
    echo "==> Rebuilding APT index..."
    bash "$SCRIPT_DIR/build-apt.sh" "${GPG_KEY_ID:-}" "${GPG_PASSPHRASE:-}"

    echo "==> Generating landing page..."
    bash "$SCRIPT_DIR/build-index.sh"

    echo "==> Committing..."
    git config user.name "github-actions[bot]"
    git config user.email "github-actions[bot]@users.noreply.github.com"
    git pull --rebase origin main || true
    git add -A tracked/
    git add -A docs/dists/ docs/index.html docs/apt-repo.gpg 2>/dev/null || true
    git add -A bucket/ Formula/ Casks/
    git add -A .github/build/
    git commit -m "chore: update packages" || echo "Nothing to commit"
    git push
  else
    echo ""
    echo "No updates needed."
  fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main
fi