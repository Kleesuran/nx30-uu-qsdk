#!/usr/bin/env bash
# Build OpenWrt .ipk packages into dist/ without requiring the full OpenWrt SDK.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJ_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DIST_DIR="$PROJ_DIR/dist"
mkdir -p "$DIST_DIR"

build_one() {
    local pkg_dir="$1"
    local ctrl_file="$pkg_dir/CONTROL/control"
    local name version arch ipk_name work_dir installed_size

    name=$(awk -F': ' '/^Package:/ {print $2}' "$ctrl_file")
    version=$(awk -F': ' '/^Version:/ {print $2}' "$ctrl_file")
    arch=$(awk -F': ' '/^Architecture:/ {print $2}' "$ctrl_file")
    ipk_name="${name}_${version}_${arch}.ipk"

    work_dir="$(mktemp -d)"
    trap 'rm -rf "$work_dir"' RETURN

    mkdir -p "$work_dir/control" "$work_dir/data"
    cp -a "$pkg_dir/files/." "$work_dir/data/"

    # Ensure executable permissions on init scripts and helper scripts
    [ -d "$work_dir/data/etc/init.d" ] && chmod 755 "$work_dir/data/etc/init.d/"*
    [ -f "$work_dir/data/usr/share/uu_h3c/monitor.sh" ] && chmod 755 "$work_dir/data/usr/share/uu_h3c/monitor.sh"
    if [ -d "$work_dir/data/usr/share/uu_h3c/lib" ]; then
        chmod 755 "$work_dir/data/usr/share/uu_h3c/lib/"*
        ln -sf libstdc++.so.6.0.21 "$work_dir/data/usr/share/uu_h3c/lib/libstdc++.so.6"
    fi

    # Build data.tar.gz
    tar --numeric-owner --owner=0 --group=0 -czf "$work_dir/data.tar.gz" -C "$work_dir/data" .
    installed_size=$(stat -c %s "$work_dir/data.tar.gz")

    # Prepare CONTROL files with Installed-Size
    cp -a "$pkg_dir/CONTROL/." "$work_dir/control/"
    grep -v '^Installed-Size:' "$ctrl_file" > "$work_dir/control/control"
    echo "Installed-Size: ${installed_size}" >> "$work_dir/control/control"
    for s in postinst prerm postrm preinst; do
        [ -f "$work_dir/control/$s" ] && chmod 755 "$work_dir/control/$s"
    done

    tar --numeric-owner --owner=0 --group=0 -czf "$work_dir/control.tar.gz" -C "$work_dir/control" .
    printf '2.0\n' > "$work_dir/debian-binary"

    # OpenWrt opkg uses tar.gz outer archive
    tar --numeric-owner --owner=0 --group=0 -czf "$DIST_DIR/$ipk_name" \
        -C "$work_dir" ./debian-binary ./data.tar.gz ./control.tar.gz

    echo "Built: dist/$ipk_name ($(ls -lh "$DIST_DIR/$ipk_name" | awk '{print $5}'))"
}

build_one "$PROJ_DIR/packages/h3c-uuplugin"
build_one "$PROJ_DIR/packages/luci-app-h3c-uuplugin"

(cd "$DIST_DIR" && sha256sum *.ipk > SHA256SUMS)
echo "Checksums written to dist/SHA256SUMS:"
cat "$DIST_DIR/SHA256SUMS"
