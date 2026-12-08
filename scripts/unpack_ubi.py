#!/usr/bin/env python3
import os
import struct
import sys

UBI_EC_HDR_MAGIC = b"UBI#"
UBI_VID_HDR_MAGIC = b"UBI!"
UBI_LAYOUT_VOLUME_ID = 0x7FFFEFFF

def unpack_ubi(ubi_path, out_dir):
    os.makedirs(out_dir, exist_ok=True)
    with open(ubi_path, "rb") as f:
        data = f.read()

    # Detect PEB size by finding second UBI# header
    first = data.find(UBI_EC_HDR_MAGIC)
    if first != 0:
        raise ValueError(f"Expected UBI# at offset 0, found at {first}")
    second = data.find(UBI_EC_HDR_MAGIC, 4096)
    peb_size = second - first
    num_pebs = len(data) // peb_size
    print(f"File size: {len(data)}, PEB size: {peb_size} ({peb_size//1024} KiB), PEBs: {num_pebs}")

    # Parse EC header from PEB 0:
    # magic(4s), version(B), padding(3s), ec(Q), vid_hdr_offset(I), data_offset(I), image_seq(I)
    _, ver, _, ec, vid_hdr_offset, data_offset, img_seq = struct.unpack(">4sB3sQIII", data[0:28])
    leb_size = peb_size - data_offset
    print(f"UBI version: {ver}, vid_hdr_offset: {vid_hdr_offset}, data_offset: {data_offset}, LEB size: {leb_size}")

    volumes = {}  # vol_id -> {lnum: bytes}
    vtbl_data = None

    for i in range(num_pebs):
        base = i * peb_size
        if data[base:base+4] != UBI_EC_HDR_MAGIC:
            continue
        vid_base = base + vid_hdr_offset
        if data[vid_base:vid_base+4] != UBI_VID_HDR_MAGIC:
            continue
        # VID header: magic(4s), version(B), vol_type(B), copy_flag(B), compat(B), vol_id(I), lnum(I), pad(4s), data_size(I), used_ebs(I), data_pad(I), data_crc(I)
        _, vver, vol_type, copy_flag, compat, vol_id, lnum, _, data_size, used_ebs, data_pad, data_crc = struct.unpack(
            ">4sBBBBII4sIIII", data[vid_base:vid_base+36]
        )
        leb = data[base + data_offset : base + peb_size]
        if vol_id == UBI_LAYOUT_VOLUME_ID:
            if lnum == 0:
                vtbl_data = leb
        else:
            if vol_type == 2 and data_size > 0:  # static volume
                leb = leb[:data_size]
            volumes.setdefault(vol_id, {})[lnum] = leb

    # Parse volume table (128 records of 172 bytes each)
    vol_names = {}
    if vtbl_data:
        for vid in range(128):
            rec = vtbl_data[vid*172 : (vid+1)*172]
            if len(rec) < 172:
                break
            reserved_pebs, alignment, data_pad, vol_type, upd_marker, name_len = struct.unpack(">IIIBBH", rec[:16])
            if reserved_pebs == 0:
                continue
            name = rec[16:16+name_len].decode("utf-8", errors="replace")
            vol_names[vid] = (name, vol_type, reserved_pebs)
            print(f"Volume {vid}: name='{name}', type={vol_type}, reserved_pebs={reserved_pebs}")

    for vid, lebs in sorted(volumes.items()):
        name = vol_names.get(vid, (f"vol_{vid}", 0, 0))[0]
        safe_name = name.replace("/", "_")
        out_path = os.path.join(out_dir, f"{vid}_{safe_name}.bin")
        max_lnum = max(lebs.keys())
        with open(out_path, "wb") as out:
            for l in range(max_lnum + 1):
                if l in lebs:
                    out.write(lebs[l])
                else:
                    out.write(b"\xff" * leb_size)
        size = os.path.getsize(out_path)
        print(f"Extracted {out_path} ({size} bytes, {len(lebs)} LEBs)")

if __name__ == "__main__":
    unpack_ubi(sys.argv[1], sys.argv[2])
