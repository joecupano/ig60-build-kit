#!/usr/bin/env python3
"""IG60 Build Kit: write a file as dm-crypt "aes-xts-plain64" would.

Same result as Ezurio's mkrodata.sh, which writes the SquashFS image through
  dmsetup create ... --table "0 <sectors> crypt aes-xts-plain64 <key> 0 <loop> 0 1 sector_size:512"
onto a zero-filled image of <size> bytes:
  * each 512-byte sector n is AES-XTS encrypted with tweak = n as a 64-bit
    little-endian number padded with zeros (dm-crypt "plain64", iv_offset 0);
  * the key is the raw key file (64 bytes = AES-256-XTS, 32 = AES-128-XTS);
  * sectors past the end of the data are left as zeros, as dd never wrote them;
  * a final partial sector is completed the way the kernel does on a partial
    write: it reads (decrypts) the zero sector, overlays the data, re-encrypts.

usage: xts-encrypt.py (--key-file F | --key-string S) <in> <out> <size>
"""
import argparse, binascii, struct, sys
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

SECTOR = 512

def xts(key, n, block, decrypt=False):
    c = Cipher(algorithms.AES(key), modes.XTS(struct.pack("<Q", n) + bytes(8)))
    op = c.decryptor() if decrypt else c.encryptor()
    return op.update(block) + op.finalize()

def main():
    ap = argparse.ArgumentParser()
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--key-file"); g.add_argument("--key-string")
    ap.add_argument("src"); ap.add_argument("dst"); ap.add_argument("size", type=int)
    a = ap.parse_args()
    if a.key_file:
        key = open(a.key_file, "rb").read()
    else:
        # mkrodata.sh: echo "<string>" | xxd -p  -> the string plus a newline
        key = (a.key_string + "\n").encode()
    if len(key) not in (32, 64):
        sys.exit(f"key is {len(key)} bytes; AES-XTS needs 32 or 64")
    data = open(a.src, "rb").read()
    if len(data) > a.size:
        sys.exit("data is larger than the image size")
    out = bytearray(a.size)
    for off in range(0, len(data), SECTOR):
        n = off // SECTOR
        chunk = data[off:off + SECTOR]
        if len(chunk) < SECTOR:
            chunk += xts(key, n, bytes(SECTOR), decrypt=True)[len(chunk):]
        out[off:off + SECTOR] = xts(key, n, chunk)
    with open(a.dst, "wb") as f:
        f.write(out)

if __name__ == "__main__":
    main()
