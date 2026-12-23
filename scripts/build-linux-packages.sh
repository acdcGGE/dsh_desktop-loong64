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
# The GTK application id of the shell. A Wayland session and Cinnamon find
# the desktop entry of a running window by it, so the entry is installed
# under this name as well.
APP_ID=${APP_ID:-com.acdcgge.dshmygo}
# The shell dlopens GTK4, WebKitGTK 6.0 and libsoup3 at runtime; see the
# `strings`/ldd check in docs/subsystem/packaging-updates.md.
DEB_DEPS='libgtk-4-1, libwebkitgtk-6.0-4 | libwebkit2gtk-6.0-4, libsoup-3.0-0'
# .PKGINFO does not accept "a|b" alternatives: pacman reads the whole string
# as one package name. Only real repository names may be listed here.
ARCH_DEP_BLOCK=$'depend = gtk4\ndepend = webkitgtk-6.0\ndepend = libsoup3\n'
ZERO_SHA256=0000000000000000000000000000000000000000000000000000000000000000

# The shell puts a shim for a pnpm shipped beside the binary at the front of
# the Host PATH, so plugin installs do not need a system pnpm. The payload may
# already carry it; otherwise the pinned version is fetched from the registry
# and staged into every package below.
PNPM_VERSION=${PNPM_VERSION:-10.33.0}
PNPM_STAGE_CACHE=${PNPM_STAGE_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/dsh-mygo-packaging/pnpm-$PNPM_VERSION}

copytree() { mkdir -p "$2"; cp -r "$1"/. "$2"/; }

# stage_pnpm copies a complete pnpm package into <dst>, downloading the pinned
# version once into the cache when neither the payload nor the cache has it.
stage_pnpm() { # dst
  local dst="$1"
  if [ ! -f "$PNPM_STAGE_CACHE/bin/pnpm.cjs" ]; then
    mkdir -p "$PNPM_STAGE_CACHE"
    local tgz
    tgz=$(mktemp)
    echo "== staging pnpm $PNPM_VERSION from the registry" >&2
    curl -fsSL --retry 3 -o "$tgz" \
      "https://registry.npmjs.org/pnpm/-/pnpm-$PNPM_VERSION.tgz" \
      || { echo "cannot download pnpm $PNPM_VERSION" >&2; rm -f "$tgz"; exit 1; }
    tar xzf "$tgz" -C "$PNPM_STAGE_CACHE" --strip-components=1 \
      --no-same-owner --no-same-permissions
    rm -f "$tgz"
    [ -f "$PNPM_STAGE_CACHE/bin/pnpm.cjs" ] \
      || { echo "pnpm $PNPM_VERSION has no bin/pnpm.cjs" >&2; exit 1; }
  fi
  copytree "$PNPM_STAGE_CACHE" "$dst"
}

# scale_icon writes a square copy of the source picture at the given size.
# The icon theme serves each size from its own directory, and a launcher asks
# for the size it draws; a picture of the wrong size is ignored there and
# leaves the launcher with a generic placeholder.
scale_icon() { # src size dst
  local src="$1" size="$2" dst="$3"
  if command -v magick >/dev/null 2>&1; then
    magick "$src" -resize "${size}x${size}" -background none -extent "${size}x${size}" \
      -strip "PNG32:$dst"
  elif command -v convert >/dev/null 2>&1; then
    convert "$src" -resize "${size}x${size}" -background none -extent "${size}x${size}" \
      -strip "PNG32:$dst"
  else
    # No scaler at hand: copy the picture, so the entry still resolves. The
    # theme scales it down when it draws it.
    cp "$src" "$dst"
  fi
}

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
  {
    printf 'Package: dsh-mygo\n'
    printf 'Version: %s\n' "$ver"
    printf 'Section: utils\n'
    printf 'Priority: optional\n'
    printf 'Architecture: %s\n' "$larch"
    printf 'Depends: %s\n' "$DEB_DEPS"
    printf 'Maintainer: %s\n' "$MAINTAINER"
    printf 'Description: dsh-mygo — DeepSeek Harness desktop shell\n'
    printf ' Wails desktop shell for DeepSeek Harness, with bundled Node, DSH and host\n'
    printf ' bundle. Installs under /opt/dsh-mygo.\n'
  } > "$work/control-root/control"
  # The icon theme and the desktop database cache what the panel reads. They
  # keep serving the state of before the install until they are rebuilt, and
  # the launcher then shows a generic placeholder instead of the icon.
  {
    printf '#!/bin/sh\n'
    printf 'set -e\n'
    printf 'if command -v gtk-update-icon-cache >/dev/null 2>&1; then\n'
    printf '  gtk-update-icon-cache -f -t /usr/share/icons/hicolor || true\n'
    printf 'fi\n'
    printf 'if command -v update-desktop-database >/dev/null 2>&1; then\n'
    printf '  update-desktop-database -q /usr/share/applications || true\n'
    printf 'fi\n'
    printf 'exit 0\n'
  } > "$work/control-root/postinst"
  {
    printf '#!/bin/sh\n'
    printf 'set -e\n'
    printf 'if command -v update-desktop-database >/dev/null 2>&1; then\n'
    printf '  update-desktop-database -q /usr/share/applications || true\n'
    printf 'fi\n'
    printf 'exit 0\n'
  } > "$work/control-root/prerm"
  chmod 0755 "$work/control-root/postinst" "$work/control-root/prerm"
  echo '2.0' > "$work/debian-binary"
  tar czf "$work/control.tar.gz" -C "$work/control-root" ./control ./postinst ./prerm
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
  # printf instead of a heredoc: a heredoc terminator that shares a line with
  # a variable expansion is not recognized, and the file then swallows the
  # rest of the script.
  {
    printf 'pkgname = dsh-mygo\n'
    printf 'pkgver = %s\n' "$ver"
    printf 'pkgdesc = DeepSeek Harness desktop shell (bundled Node/DSH)\n'
    printf 'url = https://github.com/acdcGGE/dsh_desktop-loong64\n'
    printf 'builddate = %s\n' "$(date +%s)"
    printf 'packager = %s\n' "$MAINTAINER"
    printf 'size = %s\n' "$(du -sb "$work/pkg" | cut -f1)"
    printf 'arch = %s\n' "$parch"
    printf 'license = MIT\n'
    printf '%s' "$ARCH_DEP_BLOCK"
  } > "$work/pkg/.PKGINFO"
  {
    printf 'format = 2\n'
    printf 'pkgname = dsh-mygo\n'
    printf 'pkgbase = dsh-mygo\n'
    printf 'pkgver = %s\n' "$ver"
    printf 'pkgarch = %s\n' "$parch"
    printf 'pkgbuild_sha256sum = %s\n' "$ZERO_SHA256"
    printf 'builddate = %s\n' "$(date +%s)"
    printf 'buildenv = full\n'
    printf 'options = strip !debug !lto\n'
  } > "$work/pkg/.BUILDINFO"

  # The two metadata files must stay separate: pacman parses .PKGINFO as the
  # package description and warns about every key it does not know.
  if grep -qE '^(format|pkgarch|pkgbuild_sha256sum|buildenv|options) =' "$work/pkg/.PKGINFO"; then
    echo ".PKGINFO contains .BUILDINFO keys" >&2
    exit 1
  fi
  for key in 'pkgname = dsh-mygo' "pkgver = $ver" "arch = $parch" 'depend = webkitgtk-6.0'; do
    grep -qxF "$key" "$work/pkg/.PKGINFO" || { echo ".PKGINFO misses: $key" >&2; exit 1; }
  done

  mkdir -p "$work/mtree"
  (cd "$work/pkg" && bsdtar -cf "$work/mtree/.MTREE" --format=mtree \
    --options='!all,use-set,type,uid,gid,mode,size,link,time' .)
  cp "$work/mtree/.MTREE" "$work/pkg/.MTREE"
  # The icon theme and the desktop database cache what the panel reads. They
  # keep serving the state of before the install until they are rebuilt, and
  # the launcher then shows a generic placeholder instead of the icon.
  # makepkg runs the functions below around the install.
  {
    printf '#!/bin/sh\n'
    printf '\n'
    printf 'refresh_caches() {\n'
    printf '  if command -v gtk-update-icon-cache >/dev/null 2>&1; then\n'
    printf '    gtk-update-icon-cache -f -t /usr/share/icons/hicolor || true\n'
    printf '  fi\n'
    printf '  if command -v update-desktop-database >/dev/null 2>&1; then\n'
    printf '    update-desktop-database -q /usr/share/applications || true\n'
    printf '  fi\n'
    printf '}\n'
    printf '\n'
    printf 'post_install() {\n'
    printf '  refresh_caches\n'
    printf '}\n'
    printf '\n'
    printf 'post_upgrade() {\n'
    printf '  refresh_caches\n'
    printf '}\n'
    printf '\n'
    printf 'post_remove() {\n'
    printf '  if command -v update-desktop-database >/dev/null 2>&1; then\n'
    printf '    update-desktop-database -q /usr/share/applications || true\n'
    printf '  fi\n'
    printf '}\n'
  } > "$work/pkg/.INSTALL"
  chmod 0755 "$work/pkg/.INSTALL"
  rm -f "$out"
  # Same member order as makepkg: metadata first, then the payload.
  (cd "$work/pkg" && tar --zstd --transform='s,^\./,,' -cf "$out" \
    .BUILDINFO .MTREE .PKGINFO .INSTALL opt usr)
  rm -rf "$work"
}

for arch in ${ARCHES:-amd64 loong64}; do
  case "$arch" in
    amd64) pkg_arch=x86_64 ;;
    loong64) pkg_arch=loong64 ;;
    *) echo "unsupported architecture: $arch" >&2; exit 1 ;;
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
           "$rootfs/usr/bin"
  install -m0755 "$work/payload/dsh-mygo" "$rootfs/opt/dsh-mygo/dsh-mygo"
  copytree "$work/payload/host"    "$rootfs/opt/dsh-mygo/host"
  copytree "$work/payload/runtime" "$rootfs/opt/dsh-mygo/runtime"
  install -m0644 "$work/payload/icon.png"       "$rootfs/opt/dsh-mygo/icon.png"
  install -m0644 "$work/payload/menu-icon.png"  "$rootfs/opt/dsh-mygo/menu-icon.png"
  # pnpm sits beside the binary, where the shell looks for pnpm/bin/pnpm.cjs
  # before putting its shim on the Host PATH.
  if [ -f "$work/payload/pnpm/bin/pnpm.cjs" ]; then
    copytree "$work/payload/pnpm" "$rootfs/opt/dsh-mygo/pnpm"
  else
    stage_pnpm "$rootfs/opt/dsh-mygo/pnpm"
  fi

  # The desktop entry the shell writes StartupWMClass for, but the mygo
  # release this build uses does not: an X11 session then cannot group the
  # window with the entry and falls back to a generic placeholder icon in the
  # taskbar. Add the key here, so the entry names the window it starts.
  desktop="$work/dsh-mygo.desktop"
  cp "$work/payload/dsh-mygo.desktop" "$desktop"
  if ! grep -q '^StartupWMClass=' "$desktop"; then
    printf 'StartupWMClass=dsh-mygo\n' >> "$desktop"
  fi
  # The window carries the GTK application id, which is how a Wayland
  # session and Cinnamon's own lookup find the entry. Name the file after
  # it as well, but hide that copy from menus: otherwise every launcher
  # lists dsh-mygo twice.
  hidden_desktop="$work/${APP_ID}.desktop"
  cp "$desktop" "$hidden_desktop"
  printf 'NoDisplay=true\n' >> "$hidden_desktop"
  install -m0644 "$hidden_desktop" "$rootfs/usr/share/applications/${APP_ID}.desktop"
  install -m0644 "$desktop" "$rootfs/usr/share/applications/dsh-mygo.desktop"

  # The icon theme serves each size from its own directory, and a panel asks
  # for the size it draws. The payload holds one 1024x1024 picture, so it is
  # scaled down into every directory a launcher may ask for; a file of the
  # wrong size is ignored by the theme and leaves the launcher with the
  # generic placeholder.
  for size in 16 22 32 48 64 128 256 512; do
    mkdir -p "$rootfs/usr/share/icons/hicolor/${size}x${size}/apps"
    scale_icon "$work/payload/dsh-mygo.png" "$size" \
      "$rootfs/usr/share/icons/hicolor/${size}x${size}/apps/dsh-mygo.png"
  done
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
