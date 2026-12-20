#!/usr/bin/env python3
"""Set the WCN3990 board-2.bin regulatory domain for the OnePlus 6.

linux-firmware carries the OnePlus 6's stock bdwlan blob as the
bus=snoc,qmi-board-id=ff,qmi-chip-id=30214,variant=oneplus_sdm845 board-2.bin
entry, but with regdomain CTRY_DEFAULT (0x00000000), which ath10k treats as
US/DFS-FCC. Connecting to an EU 5 GHz channel such as 124 then trips a WLAN
firmware assertion (halphy_caldb.c:3021) and leaves Wi-Fi dead until reboot.

Patch only that entry's regdomain word (offset 0x14) and recompute the 16-bit
whole-blob XOR checksum (word at offset 0x0a; the XOR of all u16 LE words over
the bdwlan blob must be 0xffff). The device's calibration data is preserved.
"""

import argparse
import struct
import sys

SIGNATURE = b"QCA-ATH10K-BOARD"
SIG_TOTAL = 20
IE_BOARD, IE_BOARD_EXT = 0, 1
IE_NAME, IE_DATA = 0, 1
REGDOMAIN_OFFSET = 0x14
CHECKSUM_OFFSET = 0x0A
XOR_INVARIANT = 0xFFFF

TARGET = "bus=snoc,qmi-board-id=ff,qmi-chip-id=30214,variant=oneplus_sdm845"

# ISO 3166-1 numeric codes used by ath's COUNTRY_ERD regdomain values.
COUNTRIES = {
    "AT": 40, "AU": 36, "BE": 56, "BG": 100, "BR": 76, "CA": 124,
    "CH": 756, "CN": 156, "CY": 196, "CZ": 203, "DE": 276, "DK": 208,
    "EE": 233, "ES": 724, "FI": 246, "FR": 250, "GB": 826, "GR": 300,
    "HR": 191, "HU": 348, "IE": 372, "IN": 356, "IS": 352, "IT": 380,
    "JP": 392, "KR": 410, "LT": 440, "LU": 442, "LV": 428, "MT": 470,
    "MX": 484, "NL": 528, "NO": 578, "NZ": 554, "PL": 616, "PT": 620,
    "RO": 642, "SE": 752, "SG": 702, "SI": 705, "SK": 703, "TR": 792,
    "TW": 158, "US": 840, "ZA": 710,
}


def pad(n):
    return (-n) % 4


def xor_words(data):
    value = 0
    for i in range(0, len(data) - (len(data) & 1), 2):
        value ^= data[i] | (data[i + 1] << 8)
    return value


def regdomain_for(token):
    t = token.strip().lower()
    if t in ("world", "world-roam", "world-6c"):
        return 0x0000006C
    if t.startswith("0x"):
        return int(t, 16)
    u = token.strip().upper()
    if u in COUNTRIES:
        return 0x8000 | COUNTRIES[u]
    sys.exit(
        "unknown regdomain %r: use an ISO alpha2 code, 'world', or 0xHEX"
        % token
    )


def find_board_data(buf, target):
    if buf[: len(SIGNATURE)] != SIGNATURE or buf[len(SIGNATURE)] != 0:
        sys.exit("not a valid ath10k board-2.bin (bad signature)")
    off = SIG_TOTAL
    n = len(buf)
    while off < n:
        if off + 8 > n:
            sys.exit("truncated board-2.bin header")
        ie_id, ie_len = struct.unpack_from("<2i", buf, off)
        body = off + 8
        end = body + ie_len
        if end > n:
            sys.exit("truncated board-2.bin IE")
        if ie_id in (IE_BOARD, IE_BOARD_EXT):
            names = []
            data_off = data_len = None
            p = body
            while p < end:
                if p + 8 > end:
                    sys.exit("truncated board-2.bin sub-IE")
                sid, slen = struct.unpack_from("<2i", buf, p)
                p += 8
                if p + slen > end:
                    sys.exit("truncated board-2.bin sub-IE value")
                if sid == IE_NAME:
                    names.append(bytes(buf[p : p + slen]).decode("utf-8", "replace"))
                elif sid == IE_DATA:
                    data_off, data_len = p, slen
                p += slen + pad(slen)
            if target in names:
                if data_off is None:
                    sys.exit("matching board-2.bin entry has no data IE")
                return data_off, data_len
        off = end + pad(ie_len)
    sys.exit("board-2.bin has no %s entry" % target)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("board", help="path to ath10k WCN3990 board-2.bin")
    parser.add_argument(
        "--regdomain",
        default="world",
        help="'world' (default, world-roaming SKU), an ISO alpha2 code, or 0xHEX",
    )
    args = parser.parse_args()

    regdomain = regdomain_for(args.regdomain)
    buf = bytearray(open(args.board, "rb").read())
    data_off, data_len = find_board_data(buf, TARGET)
    if data_len < REGDOMAIN_OFFSET + 4:
        sys.exit("board data blob is too small")
    blob = buf[data_off : data_off + data_len]
    if xor_words(blob) != XOR_INVARIANT:
        sys.exit("board data blob fails the whole-blob XOR integrity check")
    old = struct.unpack_from("<I", buf, data_off + REGDOMAIN_OFFSET)[0]
    struct.pack_into("<I", buf, data_off + REGDOMAIN_OFFSET, regdomain)
    struct.pack_into("<H", buf, data_off + CHECKSUM_OFFSET, 0)
    blob = buf[data_off : data_off + data_len]
    checksum = xor_words(blob) ^ XOR_INVARIANT
    struct.pack_into("<H", buf, data_off + CHECKSUM_OFFSET, checksum)
    blob = buf[data_off : data_off + data_len]
    if xor_words(blob) != XOR_INVARIANT:
        sys.exit("internal error: checksum recompute failed")
    with open(args.board, "wb") as f:
        f.write(buf)
    print(
        "board-2.bin: %s regdomain 0x%08x -> 0x%08x (%s), xor 0x%04x"
        % (TARGET, old, regdomain, args.regdomain.strip().upper(), XOR_INVARIANT)
    )


if __name__ == "__main__":
    main()
