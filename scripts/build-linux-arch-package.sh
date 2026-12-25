#!/usr/bin/env bash
# Builds and validates the native Arch Linux package from the Linux desktop
# archive. Docker runs the official Arch base-devel image so makepkg produces
# a package with Arch metadata and install hooks, without modifying the host.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
version="$(awk '/^version:/ { value=$2; sub(/[+].*/, "", value); print value; exit }' "$root/app/pubspec.yaml")"
[ -n "$version" ] || { echo "no version in app/pubspec.yaml" >&2; exit 1; }
case "$(uname -m)" in
  x86_64 | amd64) ;;
  *) echo "Arch package build requires x86_64, got $(uname -m)" >&2; exit 1 ;;
esac

archive="$root/dist/MozillaVPN-$version-Linux-amd64.tar.gz"
[ -f "$archive" ] || { echo "$archive is missing: run scripts/build-linux.sh first" >&2; exit 1; }
command -v docker >/dev/null 2>&1 || { echo "Docker is required to build the Arch package" >&2; exit 1; }

work="$(mktemp -d)"
chmod 0755 "$work"
trap 'rm -rf "$work"' EXIT
build="$work/build"
mkdir -p "$build"
cp "$archive" "$build/"
checksum="$(sha256sum "$archive" | awk '{print $1}')"

cat >"$build/mozillavpn.install" <<'EOF'
refresh_desktop() {
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database -q /usr/share/applications || true
  fi
  if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
  fi
}

post_install() {
  refresh_desktop
}

post_upgrade() {
  refresh_desktop
}

pre_remove() {
  local tun="/opt/arman-vpn-tun/arman-vpn-tun"
  if [ -x "$tun" ]; then
    "$tun" uninstall >/dev/null 2>&1 || true
  fi
}
EOF

cat >"$build/PKGBUILD" <<'EOF'
pkgname=mozillavpn
pkgver=@VERSION@
pkgrel=1
pkgdesc='MozillaVPN desktop client for Linux'
arch=('x86_64')
url='https://github.com/armanlife/arman-vpn-client'
license=('GPL-3.0-only')
depends=('gtk3')
optdepends=('libayatana-appindicator: System tray icon support')
install=mozillavpn.install
source=("MozillaVPN-${pkgver}-Linux-amd64.tar.gz" "mozillavpn.install")
sha256sums=('@SHA256@' 'SKIP')

package() {
  install -d "$pkgdir/opt"
  tar -xzf "$srcdir/MozillaVPN-${pkgver}-Linux-amd64.tar.gz" -C "$pkgdir/opt"
  rm -f "$pkgdir/opt/arman-vpn/firefox-vpn" "$pkgdir/opt/arman-vpn/core/firefox-vpn-core"
  printf '%s\n' 'archlinux' > "$pkgdir/opt/arman-vpn/package"

  install -d "$pkgdir/usr/bin"
  ln -s /opt/arman-vpn/arman-vpn "$pkgdir/usr/bin/arman-vpn"

  install -d "$pkgdir/usr/share/applications"
  cat >"$pkgdir/usr/share/applications/kenzo.app.mozillavpn.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=MozillaVPN
Comment=Free VPN through Mozilla's servers
Exec=/usr/bin/arman-vpn
Icon=arman-vpn
Terminal=false
Categories=Network;
StartupWMClass=kenzo.app.mozillavpn
DESKTOP
  chmod 0644 "$pkgdir/usr/share/applications/kenzo.app.mozillavpn.desktop"

  install -Dm644 "$pkgdir/opt/arman-vpn/data/app_icon.png" "$pkgdir/usr/share/icons/hicolor/256x256/apps/arman-vpn.png"
  install -Dm644 "$pkgdir/opt/arman-vpn/LICENSE" "$pkgdir/usr/share/licenses/$pkgname/LICENSE"
}
EOF
sed -i "s/@VERSION@/$version/; s/@SHA256@/$checksum/" "$build/PKGBUILD"

docker run --rm \
  -v "$work:/build" \
  -w /build \
  archlinux:base-devel \
  bash -euo pipefail -c '
    host_uid="$(stat -c %u /build)"
    host_gid="$(stat -c %g /build)"
    trap "chown -R $host_uid:$host_gid /build/build 2>/dev/null || true" EXIT
    pacman -Syu --noconfirm --needed gtk3
    useradd --create-home builder
    chown -R builder:builder /build/build
    runuser -u builder -- bash -lc "cd /build/build && makepkg --nodeps --noconfirm --cleanbuild --clean"
    package="$(find /build/build -maxdepth 1 -type f -name "mozillavpn-*.pkg.tar.zst" -print -quit)"
    test -n "$package"
    pacman -Qip "$package"
    contents="$(bsdtar -tf "$package")"
    for path in opt/arman-vpn/package opt/arman-vpn/arman-vpn opt/arman-vpn/core/arman-vpn-core usr/bin/arman-vpn usr/share/applications/kenzo.app.mozillavpn.desktop usr/share/icons/hicolor/256x256/apps/arman-vpn.png usr/share/licenses/mozillavpn/LICENSE; do
      if ! grep -Fxq "$path" <<< "$contents" && ! grep -Fxq "./$path" <<< "$contents"; then
        echo "missing package path: $path"
        exit 1
      fi
    done
    marker="$(bsdtar -xOf "$package" opt/arman-vpn/package)"
    [ "$marker" = "archlinux" ] || { echo "unexpected package marker: $marker"; exit 1; }
    cp "$package" /build/MozillaVPN-Linux-x86_64.pkg.tar.zst
    chmod 0644 /build/MozillaVPN-Linux-x86_64.pkg.tar.zst
    chown -R "$host_uid:$host_gid" /build/build
  '

mkdir -p "$root/dist"
cp "$work/MozillaVPN-Linux-x86_64.pkg.tar.zst" "$root/dist/"
echo "Built $root/dist/MozillaVPN-Linux-x86_64.pkg.tar.zst ($(du -h "$root/dist/MozillaVPN-Linux-x86_64.pkg.tar.zst" | cut -f1))"
