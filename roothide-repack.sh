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
# The PreferenceLoader icon paths are absolute (/var/jb/... in the rootless
# package); strip the /var/jb prefix for the roothide layout.
plist="$root/Library/PreferenceLoader/Preferences/FadeTorch.plist"
if [[ -f "$plist" ]]; then
    tmp_plist="$(mktemp)"
    plutil -convert xml1 -o "$tmp_plist" "$plist"
    sed -i.bak 's#/var/jb/Library/PreferenceLoader/Preferences/#/Library/PreferenceLoader/Preferences/#g' "$tmp_plist"
    plutil -convert binary1 -o "$plist" "$tmp_plist"
    rm -f "$tmp_plist" "$tmp_plist.bak"
fi

sed -i.bak 's/^Architecture:.*/Architecture: iphoneos-arm64e/; s/^Version:.*/Version: 1.3.0+roothide.1/' "$root/DEBIAN/control"
rm -f "$root/DEBIAN/control.bak"
mkdir -p "$(dirname "$dst")"
dpkg-deb -Zlzma --root-owner-group -b "$root" "$dst" || dpkg-deb -Zgzip --root-owner-group -b "$root" "$dst"
