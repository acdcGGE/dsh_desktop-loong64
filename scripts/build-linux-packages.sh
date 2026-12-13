#!/usr/bin/env bash
# Build Debian and Arch packages for dsh-mygo from the mygo tar.gz payloads.
#
#   scripts/build-linux-packages.sh <payload-dir> <out-dir>
#
# <payload-dir> holds one directory per architecture, each with the mygo
# tar.gz for that architecture:
#
#   <payload-dir>/linux-amd64/dsh-mygo-<version>-linux-amd64.tar.gz
#   <payload-dir>/linux-loong64/dsh-mygo-<version>-linux-loong64.tar.gz
#
# <out-dir> receives the deb and Arch packages, mirroring the layout above.
# The versions are read from the payload file names, so the script stays valid
# across releases.
set -euo pipefail

PAYLOAD_DIR=${1:?usage: build-linux-packages.sh <payload-dir> <out-dir>}
OUT_DIR=${2:?usage: build-linux-packages.sh <payload-dir> <out-dir>}

MAINTAINER=${MAINTAINER:-'dsh-mygo <acdcgge@users.noreply.github.com>'}
# The shell dlopens GTK4, WebKitGTK 6.0 and libsoup3 at runtime; see the
# `strings`/ldd check in docs/subsystem/packaging-updates.md.
DEB_DEPS='libgtk-4-1, libwebkitgtk-6.0-4 | libwebkit2gtk-6.0-4, libsoup-3.0-0'
# .PKGINFO does not accept "a|b" alternatives: pacman reads the whole string
# as one package name. Only real repository names may be listed here.
ARCH_DEP_BLOCK=$'depend = gtk4\ndepend = webkitgtk-6.0\ndepend = libsoup3\n'

copytree() { mkdir -p "$2"; cp -r "$1"/. "$2"/; }

payload_for() { # arch -> tar.gz path
  find "$PAYLOAD_DIR/linux-$1" -maxdepth 1 -name 'dsh-mygo-*-linux-'"$1"'.tar.gz' | head -1
}

deb_version_from() { # tar.gz name -> 0.3.0~rc.1
  local name version
  name=$(basename "$1")
  version=${name#dsh-mygo-}
  version=${version%-linux-*.tar.gz}
  echo "$version" | tr '-' '~'
}

arch_version_from() { # tar.gz name -> 0.3.0.rc.1
  local name version
  name=$(basename "$1")
  version=${name#dsh-mygo-}
  version=${version%-linux-*.tar.gz}
  echo "${version//-/.}-1"
}

build_deb() { # rootfs larch ver_deb outfile
  local rootfs="$1" larch="$2" ver="$3" out="$4" work
  work=$(mktemp -d)
  mkdir -p "$work/control-root" "$work/data"
  cp -r "$rootfs"/. "$work/data"/
  cat > "$work/control-root/control" <<EOF
Package: dsh-mygo
Version: $ver
Section: utils
Priority: optional
Architecture: $larch
Depends: $DEB_DEPS
Maintainer: $MAINTAINER
Description: dsh-mygo — DeepSeek Harness desktop shell
 Wails desktop shell for DeepSeek Harness, with bundled Node, DSH and host
 bundle. Installs under /opt/dsh-mygo.
EOF
  echo '2.0' > "$work/debian-binary"
  tar czf "$work/control.tar.gz" -C "$work/control-root" ./control
  tar czf "$work/data.tar.gz" -C "$work/data" opt usr
  rm -f "$out"
  ar rcs "$out" "$work/debian-binary" "$work/control.tar.gz" "$work/data.tar.gz"
  rm -rf "$work"
}

build_arch() { # rootfs parch ver_arch outfile
  local rootfs="$1" parch="$2" ver="$3" out="$4" work
  work=$(mktemp -d)
  mkdir -p "$work/pkg"
  cp -r "$rootfs"/. "$work/pkg"/
  cat > "$work/pkg/.PKGINFO" <<EOF
pkgname = dsh-mygo
pkgver = $ver
pkgdesc = DeepSeek Harness desktop shell (bundled Node/DSH)
url = https://github.com/acdcGGE/dsh_desktop-loong64
builddate = $(date +%s)
packager = $MAINTAINER
size = $(du -sb "$work/pkg" | cut -f1)
arch = $parch
license = MIT
${ARCH_DEP_BLOCK}EOF
  cat > "$work/pkg/.BUILDINFO" <<EOF
format = 2
pkgname = dsh-mygo
pkgbase = dsh-mygo
pkgver = $ver
pkgarch = $parch
pkgbuild_sha256sum = 0000000000000000000000000000000000000000000000000000000000000000
builddate = $(date +%s)
buildenv = full
options = strip !debug !lto
EOF
  mkdir -p "$work/mtree"
  (cd "$work/pkg" && bsdtar -cf "$work/mtree/.MTREE" --format=mtree \
    --options='!all,use-set,type,uid,gid,mode,size,link,time' .)
  cp "$work/mtree/.MTREE" "$work/pkg/.MTREE"
  rm -f "$out"
  (cd "$work/pkg" && tar --zstd --transform='s,^\./,,' -cf "$out" .)
  rm -rf "$work"
}

for arch in amd64 loong64; do
  case "$arch" in
    amd64) pkg_arch=x86_64 ;;
    *) pkg_arch=loong64 ;;
  esac

  tarball=$(payload_for "$arch")
  [ -n "$tarball" ] || { echo "no payload for $arch under $PAYLOAD_DIR" >&2; exit 1; }

  work=$(mktemp -d)
  mkdir -p "$work/payload"
  tar xzf "$tarball" -C "$work/payload" --touch
  [ -f "$work/payload/dsh-mygo" ] || { echo "payload has no dsh-mygo: $tarball" >&2; exit 1; }

  # One layout for both package formats: /opt/dsh-mygo holds the app and its
  # runtime, /usr holds the desktop entry, icons and the launcher command.
  rootfs="$work/rootfs"
  mkdir -p "$rootfs/opt/dsh-mygo" \
           "$rootfs/usr/share/applications" \
           "$rootfs/usr/share/icons/hicolor/256x256/apps" \
           "$rootfs/usr/share/icons/hicolor/512x512/apps" \
           "$rootfs/usr/bin"
  install -m0755 "$work/payload/dsh-mygo" "$rootfs/opt/dsh-mygo/dsh-mygo"
  copytree "$work/payload/host"    "$rootfs/opt/dsh-mygo/host"
  copytree "$work/payload/runtime" "$rootfs/opt/dsh-mygo/runtime"
  install -m0644 "$work/payload/icon.png"       "$rootfs/opt/dsh-mygo/icon.png"
  install -m0644 "$work/payload/menu-icon.png"  "$rootfs/opt/dsh-mygo/menu-icon.png"
  install -m0644 "$work/payload/dsh-mygo.desktop" "$rootfs/usr/share/applications/dsh-mygo.desktop"
  install -m0644 "$work/payload/dsh-mygo.png" "$rootfs/usr/share/icons/hicolor/256x256/apps/dsh-mygo.png"
  install -m0644 "$work/payload/dsh-mygo.png" "$rootfs/usr/share/icons/hicolor/512x512/apps/dsh-mygo.png"
  # The desktop entry runs "dsh-mygo" from PATH; the binary lives under /opt.
  # exec keeps os.Executable() pointing at the real binary so the shell can
  # find its runtime next to itself.
  cat > "$rootfs/usr/bin/dsh-mygo" <<'WRAPEOF'
#!/bin/sh
exec /opt/dsh-mygo/dsh-mygo "$@"
WRAPEOF
  chmod 0755 "$rootfs/usr/bin/dsh-mygo"
  find "$rootfs" -type d -exec chmod 0755 {} +

  mkdir -p "$OUT_DIR/linux-$arch"
  deb_ver=$(deb_version_from "$tarball")
  arch_ver=$(arch_version_from "$tarball")
  echo "== $arch: deb $deb_ver, Arch $arch_ver ($pkg_arch)"
  build_deb "$rootfs" "$arch" "$deb_ver" \
    "$OUT_DIR/linux-$arch/dsh-mygo_${deb_ver}_${arch}.deb"
  build_arch "$rootfs" "$pkg_arch" "$arch_ver" \
    "$OUT_DIR/linux-$arch/dsh-mygo-${arch_ver}-${pkg_arch}.pkg.tar.zst"
  rm -rf "$work"
done

( cd "$OUT_DIR" && find . -maxdepth 2 -type f \( -name '*.deb' -o -name '*.pkg.tar.zst' \) -printf '%P\n' | sort )
