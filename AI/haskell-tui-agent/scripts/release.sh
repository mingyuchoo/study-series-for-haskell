#!/usr/bin/env bash
set -euo pipefail

readonly ghc_version="${HASKELL_AGENT_GHC:-9.10.3}"
root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly root_dir
readonly package_name="haskell-agent"
readonly package_id="io.github.mingyuchoo.haskell-agent"
readonly cabal_file="$root_dir/$package_name.cabal"
readonly release_build_dir="$root_dir/dist-newstyle/release"
readonly work_dir="$root_dir/dist-newstyle/package"
readonly dist_dir="$root_dir/dist"
readonly sources=(packages tests bench)

skip_install=false
target="auto"
version=""
os_name=""
arch=""
release_executable=""
artifacts=()

usage() {
  cat <<USAGE
Usage: scripts/release.sh [--skip-install] [--target TARGET] [--version VERSION]

Installs dependencies, formats, lints, builds and tests $package_name, bundles a
release binary and creates installer files in dist/.

Options:
  --skip-install     Do not update the package index or build dependencies.
  --target TARGET    Installer to create (default: auto):
                       auto   macOS: .pkg, Linux: .deb and/or .rpm (whichever
                              tools are available)
                       macos  macOS .pkg (macOS only)
                       deb    Debian package (Linux only, needs dpkg-deb)
                       rpm    RPM package (Linux only, needs rpmbuild)
                       linux  both .deb and .rpm (Linux only)
                       none   only the .tar.gz bundle
  --version VERSION  Release version (default: the version in $package_name.cabal).
  -h, --help         Show this help.

Every run also creates dist/$package_name-VERSION-OS-ARCH.tar.gz and a
SHA256SUMS file covering all artifacts.

Environment:
  HASKELL_AGENT_GHC            GHC version to require (default: 9.10.3).
  HASKELL_AGENT_SIGN_IDENTITY  macOS installer signing identity for pkgbuild
                               (optional, e.g. "Developer ID Installer: ...").

Examples:
  scripts/release.sh
  scripts/release.sh --skip-install --target none
  scripts/release.sh --target linux --version 0.2.0
USAGE
}

step() {
  printf '\n==> %s\n' "$1"
}

warn() {
  printf 'warning: %s\n' "$1" >&2
}

fail() {
  printf 'error: %s\n' "$1" >&2
  exit 1
}

parse_arguments() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --skip-install) skip_install=true ;;
      --target)
        [ "$#" -ge 2 ] || fail "--target needs a value"
        target="$2"
        shift
        ;;
      --target=*) target="${1#--target=}" ;;
      --version)
        [ "$#" -ge 2 ] || fail "--version needs a value"
        version="$2"
        shift
        ;;
      --version=*) version="${1#--version=}" ;;
      -h | --help) usage; exit 0 ;;
      *) usage >&2; fail "unknown option: $1" ;;
    esac
    shift
  done
  case "$target" in
    auto | macos | deb | rpm | linux | none) ;;
    *) fail "unknown target: $target (expected auto, macos, deb, rpm, linux or none)" ;;
  esac
}

has() {
  command -v "$1" >/dev/null 2>&1
}

detect_platform() {
  case "$(uname -s)" in
    Darwin) os_name="macos" ;;
    Linux) os_name="linux" ;;
    *) fail "unsupported operating system: $(uname -s)" ;;
  esac
  arch="$(uname -m)"
  case "$arch" in
    aarch64) arch="arm64" ;;
    amd64) arch="x86_64" ;;
  esac
  case "$target" in
    macos)
      [ "$os_name" = "macos" ] || fail "--target macos can only be built on macOS" ;;
    deb | rpm | linux)
      [ "$os_name" = "linux" ] || fail "--target $target can only be built on Linux" ;;
  esac
}

cabal_field() {
  awk -v field="$1:" '
    $1 == field {
      sub(/^[^:]*:[ \t]*/, "")
      if ($0 == "") { getline; sub(/^[ \t]+/, "") }
      print
      exit
    }' "$cabal_file"
}

read_metadata() {
  [ -f "$cabal_file" ] || fail "missing $cabal_file"
  if [ -z "$version" ]; then
    version="$(cabal_field version)"
  fi
  [ -n "$version" ] || fail "could not read the version from $package_name.cabal; pass --version"
  case "$version" in
    *[!0-9A-Za-z.+~]*) fail "version '$version' may only contain letters, digits, '.', '+' and '~'" ;;
  esac
  synopsis="$(cabal_field synopsis)"
  maintainer="$(cabal_field maintainer)"
  license="$(cabal_field license)"
  readonly synopsis maintainer license
}

require_toolchain() {
  has ghc || fail "ghc is not installed; see https://www.haskell.org/ghcup/"
  has cabal || fail "cabal is not installed; see https://www.haskell.org/ghcup/"
  local found
  found="$(ghc --numeric-version)"
  [ "$found" = "$ghc_version" ] \
    || fail "GHC $ghc_version is required but $found is active; run 'ghcup install ghc $ghc_version && ghcup set ghc $ghc_version' or set HASKELL_AGENT_GHC"
}

install_dependencies() {
  step "Installing dependencies for GHC $ghc_version"
  cabal update
  cabal build all --only-dependencies --enable-tests --enable-benchmarks
}

format_code() {
  step "Formatting"
  has fourmolu || fail "fourmolu is not installed; run 'ghcup install fourmolu' or 'cabal install fourmolu'"
  fourmolu --quiet --mode inplace "${sources[@]}"
  fourmolu --quiet --mode check "${sources[@]}"
}

lint_code() {
  step "Linting"
  has hlint || fail "hlint is not installed; run 'cabal install hlint'"
  hlint "${sources[@]}"
}

build_code() {
  step "Building"
  cabal build all --enable-tests --enable-benchmarks
}

test_code() {
  step "Testing"
  cabal test all
}

build_release() {
  step "Building the release binary"
  cabal build "exe:$package_name" -O2 --disable-tests --disable-benchmarks --builddir "$release_build_dir"
  release_executable="$(cabal list-bin "exe:$package_name" -O2 --disable-tests --disable-benchmarks --builddir "$release_build_dir")"
  [ -x "$release_executable" ] || fail "release binary not found at $release_executable"
}

stage_files() {
  local prefix="$1" staging_root="$2"
  rm -rf "$staging_root"
  mkdir -p "$staging_root$prefix/bin" "$staging_root$prefix/share/doc/$package_name"
  install -m 0755 "$release_executable" "$staging_root$prefix/bin/$package_name"
  strip "$staging_root$prefix/bin/$package_name" 2>/dev/null \
    || warn "could not strip the binary; packaging it unstripped"
  install -m 0644 "$root_dir/LICENSE" "$staging_root$prefix/share/doc/$package_name/LICENSE"
  clear_extended_attributes "$staging_root"
}

clear_extended_attributes() {
  if [ "$os_name" = "macos" ] && has xattr; then
    xattr -cr "$1"
  fi
}

add_artifact() {
  artifacts+=("$1")
  printf '    created %s\n' "${1#"$root_dir"/}"
}

bundle_archive() {
  step "Bundling the release archive"
  local name="$package_name-$version-$os_name-$arch"
  local bundle_dir="$work_dir/archive/$name"
  rm -rf "$work_dir/archive"
  mkdir -p "$bundle_dir"
  install -m 0755 "$release_executable" "$bundle_dir/$package_name"
  strip "$bundle_dir/$package_name" 2>/dev/null || true
  install -m 0644 "$root_dir/LICENSE" "$bundle_dir/LICENSE"
  clear_extended_attributes "$bundle_dir"
  COPYFILE_DISABLE=1 tar -C "$work_dir/archive" -czf "$dist_dir/$name.tar.gz" "$name"
  add_artifact "$dist_dir/$name.tar.gz"
}

package_macos() {
  step "Creating the macOS installer (.pkg)"
  has pkgbuild || fail "pkgbuild is not available; install the Xcode command line tools"
  local staging_root="$work_dir/macos/root"
  local output="$dist_dir/$package_name-$version-macos-$arch.pkg"
  stage_files /usr/local "$staging_root"
  local sign_arguments=()
  if [ -n "${HASKELL_AGENT_SIGN_IDENTITY:-}" ]; then
    sign_arguments=(--sign "$HASKELL_AGENT_SIGN_IDENTITY")
  fi
  pkgbuild \
    --root "$staging_root" \
    --identifier "$package_id" \
    --version "$version" \
    --install-location / \
    ${sign_arguments[@]+"${sign_arguments[@]}"} \
    "$output"
  add_artifact "$output"
}

deb_architecture() {
  if has dpkg; then
    dpkg --print-architecture
    return
  fi
  case "$arch" in
    x86_64) printf 'amd64\n' ;;
    arm64) printf 'arm64\n' ;;
    *) printf '%s\n' "$arch" ;;
  esac
}

package_deb() {
  step "Creating the Debian package (.deb)"
  has dpkg-deb || fail "dpkg-deb is not available; install the dpkg package"
  local deb_arch staging_root output installed_size
  deb_arch="$(deb_architecture)"
  staging_root="$work_dir/deb/root"
  output="$dist_dir/${package_name}_${version}_${deb_arch}.deb"
  stage_files /usr "$staging_root"
  installed_size="$(du -sk "$staging_root/usr" | cut -f1)"
  mkdir -p "$staging_root/DEBIAN"
  cat >"$staging_root/DEBIAN/control" <<CONTROL
Package: $package_name
Version: $version
Section: utils
Priority: optional
Architecture: $deb_arch
Installed-Size: $installed_size
Depends: libc6, libgmp10, libtinfo6
Maintainer: $maintainer
Description: $synopsis
CONTROL
  dpkg-deb --root-owner-group --build "$staging_root" "$output"
  add_artifact "$output"
}

package_rpm() {
  step "Creating the RPM package (.rpm)"
  has rpmbuild || fail "rpmbuild is not available; install the rpm-build package"
  local rpm_root="$work_dir/rpm"
  local staging_root="$rpm_root/root"
  local rpm_version="${version//-/_}"
  rm -rf "$rpm_root"
  mkdir -p "$rpm_root"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
  stage_files /usr "$staging_root"
  cat >"$rpm_root/SPECS/$package_name.spec" <<SPEC
%global debug_package %{nil}
%global _build_id_links none
%global __strip /bin/true

Name:           $package_name
Version:        $rpm_version
Release:        1
Summary:        $synopsis
License:        $license

%description
$synopsis

%install
mkdir -p %{buildroot}
cp -a "$staging_root"/. %{buildroot}/

%files
%attr(0755, root, root) /usr/bin/$package_name
%dir /usr/share/doc/$package_name
%attr(0644, root, root) /usr/share/doc/$package_name/LICENSE
SPEC
  rpmbuild -bb --define "_topdir $rpm_root" "$rpm_root/SPECS/$package_name.spec"
  local built
  while IFS= read -r built; do
    cp "$built" "$dist_dir/"
    add_artifact "$dist_dir/$(basename "$built")"
  done < <(find "$rpm_root/RPMS" -name '*.rpm' -type f)
}

package_linux_auto() {
  local created=false
  if has dpkg-deb; then
    package_deb
    created=true
  else
    warn "dpkg-deb not found; skipping the .deb package"
  fi
  if has rpmbuild; then
    package_rpm
    created=true
  else
    warn "rpmbuild not found; skipping the .rpm package"
  fi
  if [ "$created" = false ]; then
    warn "no Linux installer tools found; only the .tar.gz bundle was created"
  fi
}

create_installers() {
  case "$target" in
    none) ;;
    macos) package_macos ;;
    deb) package_deb ;;
    rpm) package_rpm ;;
    linux) package_deb; package_rpm ;;
    auto)
      if [ "$os_name" = "macos" ]; then
        package_macos
      else
        package_linux_auto
      fi
      ;;
  esac
}

write_checksums() {
  step "Writing checksums"
  local names=() artifact
  for artifact in "${artifacts[@]}"; do
    names+=("$(basename "$artifact")")
  done
  (
    cd "$dist_dir"
    if has sha256sum; then
      sha256sum "${names[@]}"
    else
      shasum -a 256 "${names[@]}"
    fi
  ) >"$dist_dir/SHA256SUMS"
  add_artifact "$dist_dir/SHA256SUMS"
}

main() {
  parse_arguments "$@"
  detect_platform
  require_toolchain
  cd "$root_dir"
  read_metadata
  if [ "$skip_install" = false ]; then
    install_dependencies
  fi
  format_code
  lint_code
  build_code
  test_code
  build_release
  mkdir -p "$dist_dir" "$work_dir"
  bundle_archive
  create_installers
  write_checksums
  step "Release $version is ready in ${dist_dir#"$root_dir"/}/"
}

main "$@"
