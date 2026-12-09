#!/bin/sh
# IG60 Build Kit: rootless replacement for Ezurio's mkrodata.sh.
# usage: mkrodata-user.sh <path to Ezurio's mkrodata.sh> <same arguments as mkrodata.sh>
#
# Ezurio's script (som-external/board/scripts-common/mkrodata.sh) builds a
# SquashFS image of the factory data, then writes it through a dm-crypt
# device: table "crypt aes-xts-plain64 <key> 0 <loop> 0 1 sector_size:512".
# That needs a loop device and device-mapper, i.e. real root. dm-crypt in that
# mode is AES-XTS per 512-byte sector, tweak = sector number (64-bit little
# endian, zero padded), so the kit encrypts the image in user space instead
# (scripts/xts-encrypt.py). Everything else follows Ezurio's script line for
# line. If Ezurio's script changes, this refuses to run rather than guess.

EZ_SCRIPT="$1"; shift

die() { echo "mkrodata-user: ${1}" >&2; exit 1; }

# Only stand in for the version of mkrodata.sh this was written against.
# shellcheck disable=SC2016,SC2015  # literal text from Ezurio's script
grep -qF 'crypt aes-xts-plain64 ${KEY_ASCII_HEX} 0 ${LOOP_DEVICE} 0 1 sector_size:512' "$EZ_SCRIPT" \
  && grep -qF 'mksquashfs ${RODATA_MNT_DIR} ${RODATA_SQUASHFS}' "$EZ_SCRIPT" \
  && grep -qF 'REST_SERVER_PROVISIONING_CERT_CHAIN_DEST=' "$EZ_SCRIPT" \
  || die "Ezurio's mkrodata.sh ($EZ_SCRIPT) differs from the version the kit supports. Update scripts/mkrodata-user.sh for this release."

[ $# -lt 6 ] && die "usage: mkrodata.sh <working_dir> <fscrypt_key> <update_pub_cert> <rest_server_cert> <rest_server_priv_key> <rest_server_certificate_chain> <optional customer data>"

WORKING_DIR="${1:-.}"
KEY_BIN="${2}"
UPDATE_PUB_CERT="${3}"
REST_SERVER_CERT="${4}"
REST_SERVER_PRIV_KEY="${5}"
REST_SERVER_CERT_CHAIN="${6}"
CUSTOMER_DIR="${7}"

RODATA_MNT_DIR="${WORKING_DIR}/mnt/rodata"
SECRET_DIR="${RODATA_MNT_DIR}/secret"
PUBLIC_DIR="${RODATA_MNT_DIR}/public"
REST_SERVER_SSL_DIR="${SECRET_DIR}/rest-server/ssl"
UPDATE_CERT_DIR="${PUBLIC_DIR}/ssl/misc"
UPDATE_CERT_DEST="${UPDATE_CERT_DIR}/update.pem"
RODATA_IMG="${WORKING_DIR}/rodata.img"
RODATA_SQUASHFS="${WORKING_DIR}/rodata.squashfs"

cleanup_fail() { echo "mkrodata-user: ${1}" >&2; rm -f "${RODATA_IMG}" "${RODATA_SQUASHFS}"; rm -rf "${RODATA_MNT_DIR}"; exit 1; }

# Use the kit's own keys (keys/ in the kit folder) in place of Ezurio's
# development keys where present. key-fs.bin stays Ezurio's for now: the
# gateway must hold the same key to open /rodata (see keys/README.md).
KIT_ROOT="${KIT_ROOT:-/kit}"
KIT_KEYS="$KIT_ROOT/keys"
if [ -f "${KIT_KEYS}/update_signing.crt" ]; then
  UPDATE_PUB_CERT="${KIT_KEYS}/update_signing.crt"
  echo "mkrodata-user: update certificate from keys/update_signing.crt"
fi
if [ -f "${KIT_KEYS}/rest-server/server.crt" ] && [ -f "${KIT_KEYS}/rest-server/server.key" ] && [ -f "${KIT_KEYS}/rest-server/ca.crt" ]; then
  REST_SERVER_CERT="${KIT_KEYS}/rest-server/server.crt"
  REST_SERVER_PRIV_KEY="${KIT_KEYS}/rest-server/server.key"
  REST_SERVER_CERT_CHAIN="${KIT_KEYS}/rest-server/ca.crt"
  echo "mkrodata-user: REST server certificate, key and CA from keys/rest-server/"
elif [ -e "${KIT_KEYS}/rest-server/server.crt" ] || [ -e "${KIT_KEYS}/rest-server/server.key" ] || [ -e "${KIT_KEYS}/rest-server/ca.crt" ]; then
  die "keys/rest-server/ needs all three of server.crt, server.key and ca.crt"
fi

if [ ! -f "${KEY_BIN}" ] && [ -z "${KEY_BIN}" ]; then die "Missing encryption key"; fi
[ -f "${UPDATE_PUB_CERT}" ] || die "Missing update public key"
[ -f "${REST_SERVER_CERT}" ] || die "Missing REST server certificate"
[ -f "${REST_SERVER_PRIV_KEY}" ] || die "Missing REST server private key"
[ -f "${REST_SERVER_CERT_CHAIN}" ] || die "Missing REST server certificate chain"

mkdir -p "${REST_SERVER_SSL_DIR}" || die "Failed to create ${REST_SERVER_SSL_DIR}"
cp "${REST_SERVER_CERT}"       "${REST_SERVER_SSL_DIR}/server.crt"           || die "Failed to populate REST server certificate"
cp "${REST_SERVER_PRIV_KEY}"   "${REST_SERVER_SSL_DIR}/server.key"           || die "Failed to populate REST server key"
cp "${REST_SERVER_CERT_CHAIN}" "${REST_SERVER_SSL_DIR}/ca.crt"               || die "Failed to populate REST server certificate chain"
cp "${REST_SERVER_CERT}"       "${REST_SERVER_SSL_DIR}/provisioning.crt"     || die "Failed to populate REST server provisioning certificate"
cp "${REST_SERVER_PRIV_KEY}"   "${REST_SERVER_SSL_DIR}/provisioning.key"     || die "Failed to populate REST server provisioning key"
cp "${REST_SERVER_CERT_CHAIN}" "${REST_SERVER_SSL_DIR}/provisioning.ca.crt"  || die "Failed to populate REST server provisioning certificate chain"

mkdir -p "${UPDATE_CERT_DIR}" || die "Failed to create ${UPDATE_CERT_DIR}"
openssl x509 -in "${UPDATE_PUB_CERT}" -pubkey -noout -outform pem -out "${UPDATE_CERT_DEST}" || die "Failed to generate update certificate"

if [ -d "${CUSTOMER_DIR}" ]; then
  rsync -rlpDWK --no-perms --exclude=.empty "${CUSTOMER_DIR}" "${RODATA_MNT_DIR}"/
fi

rm -f "${WORKING_DIR}/rodata_manifest.txt"
find "${RODATA_MNT_DIR}" -type f -exec md5sum {} \; >> "${WORKING_DIR}/rodata_manifest.txt"

# Files belong to root on the gateway, as with Ezurio's root-run script.
mksquashfs "${RODATA_MNT_DIR}" "${RODATA_SQUASHFS}" -all-root -noappend || cleanup_fail "Failed to create SquashFS image"

# Same image size as Ezurio's script: allocated blocks + 1, in 512-byte units.
RODATA_SIZE=$(stat -c %b "${RODATA_SQUASHFS}")
RODATA_SIZE=$(((RODATA_SIZE + 1) * 512))

if [ -f "${KEY_BIN}" ]; then
  /usr/bin/python3 "$KIT_ROOT/scripts/xts"-encrypt.py --key-file "${KEY_BIN}" "${RODATA_SQUASHFS}" "${RODATA_IMG}" "${RODATA_SIZE}" \
    || cleanup_fail "Failed to encrypt the SquashFS image"
else
  /usr/bin/python3 "$KIT_ROOT/scripts/xts"-encrypt.py --key-string "${KEY_BIN}" "${RODATA_SQUASHFS}" "${RODATA_IMG}" "${RODATA_SIZE}" \
    || cleanup_fail "Failed to encrypt the SquashFS image"
fi

rm -f "${RODATA_SQUASHFS}"
rm -rf "${RODATA_MNT_DIR}"
# Keep a copy for "ig60 verify-rodata"; Ezurio's script works in a temp dir.
mkdir -p "$KIT_ROOT/work/rodata" && cp -f "${RODATA_IMG}" "$KIT_ROOT/work/rodata/rodata.img"
echo "Successfully created factory data in ${RODATA_IMG} (IG60 Build Kit, rootless)"
