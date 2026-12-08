#!/usr/bin/env bash
# Extract the 5 soft-float runtime libs and monitor.sh from H3C RT3000/NX30 stock UBI firmware.
set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <path-to-RT3000-stock.ubi>"
    exit 1
fi

UBI_FILE="$1"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJ_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "[1/3] Unpacking UBI volumes from $UBI_FILE ..."
python3 "$SCRIPT_DIR/unpack_ubi.py" "$UBI_FILE" "$TMP_DIR/volumes"

ROOTFS_IMG="$TMP_DIR/volumes/3_ubi_rootfs.bin"
if [ ! -f "$ROOTFS_IMG" ]; then
    echo "Error: 3_ubi_rootfs.bin not found in extracted UBI volumes." >&2
    exit 1
fi

echo "[2/3] Extracting SquashFS rootfs ..."
unsquashfs -d "$TMP_DIR/rootfs" -no-progress "$ROOTFS_IMG" >/dev/null

echo "[3/3] Copying soft-float libs and adapting monitor.sh ..."
LIB_DST="$PROJ_DIR/packages/h3c-uuplugin/files/usr/share/uu_h3c/lib"
mkdir -p "$LIB_DST"

cp -f "$TMP_DIR/rootfs/lib/libc.so"              "$LIB_DST/libc.so"
cp -f "$TMP_DIR/rootfs/lib/libgcc_s.so.1"        "$LIB_DST/libgcc_s.so.1"
cp -f "$TMP_DIR/rootfs/lib/libstdc++.so.6.0.21"  "$LIB_DST/libstdc++.so.6.0.21"
cp -f "$TMP_DIR/rootfs/usr/lib/libssl.so.1.1"    "$LIB_DST/libssl.so.1.1"
cp -f "$TMP_DIR/rootfs/usr/lib/libcrypto.so.1.1" "$LIB_DST/libcrypto.so.1.1"
chmod 755 "$LIB_DST/"*

sed \
  -e 's|^PLUGIN_MOUNT_DIR="/var/tmp/plugmnt"|PLUGIN_MOUNT_DIR="/usr/share/uu_h3c/plugmnt"|' \
  -e 's|^PLUGIN_DIR="/var/tmp/plugmnt/uu"|PLUGIN_DIR="/usr/share/uu_h3c/plugmnt/uu"|' \
  -e 's|grep -v "${H3C_INFO}"|grep -v "h3c_info"|g' \
  "$TMP_DIR/rootfs/etc/monitor.sh" > "$PROJ_DIR/packages/h3c-uuplugin/files/usr/share/uu_h3c/monitor.sh"
chmod 755 "$PROJ_DIR/packages/h3c-uuplugin/files/usr/share/uu_h3c/monitor.sh"

echo "Done! Libraries and monitor.sh updated in packages/h3c-uuplugin/files/."
