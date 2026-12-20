#!/usr/bin/env bash
set -euo pipefail
src="${1:?usage: roothide-repack.sh rootless.deb roothide.deb}"
dst="${2:?usage: roothide-repack.sh rootless.deb roothide.deb}"
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT

dpkg-deb -R "$src" "$root"
if [[ -d "$root/var/jb" ]]; then
    cp -a "$root/var/jb/." "$root/"
    rm -rf "$root/var"
fi

repack_binary() {
    local binary="$1"
    local install_name="$2"
    [[ -f "$binary" ]] || return 0
    install_name_tool -id "$install_name" "$binary"
    if command -v ldid >/dev/null 2>&1; then
        ldid -S "$binary" || true
    fi
}

repack_binary "$root/Library/MobileSubstrate/DynamicLibraries/FadeTorch.dylib" \
    '@loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/FadeTorch.dylib'

repack_binary "$root/Library/PreferenceBundles/FadeTorchPrefs.bundle/FadeTorchPrefs" \
    '@loader_path/.jbroot/Library/PreferenceBundles/FadeTorchPrefs.bundle/FadeTorchPrefs'

sed -i.bak 's/^Architecture:.*/Architecture: iphoneos-arm64e/; s/^Version:.*/Version: 1.0.0+roothide.1/' "$root/DEBIAN/control"
rm -f "$root/DEBIAN/control.bak"
mkdir -p "$(dirname "$dst")"
dpkg-deb -Zlzma --root-owner-group -b "$root" "$dst" || dpkg-deb -Zgzip --root-owner-group -b "$root" "$dst"
