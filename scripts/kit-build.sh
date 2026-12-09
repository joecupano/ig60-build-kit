#!/usr/bin/env bash
# Runs in the build environment (the container on Ubuntu 24.04, the host itself on 22.04). Called by "ig60 build".
# Usage: kit-build.sh <buildroot-target> <fragment-file>
#   buildroot-target: ig60llsd (SD image) or ig60ll (NAND image)
set -euo pipefail

TARGET="$1"
FRAGMENT="$2"
KIT_ROOT="${KIT_ROOT:-/kit}"   # /kit in the container, the kit folder on a native host
SRC="$KIT_ROOT/work/ig60_${IG60_RELEASE:?}"
OVERLAY="$KIT_ROOT/overlay"
# Kit stand-ins come first on PATH. scripts/bin/sudo catches Ezurio's
# "sudo ./mkrodata.sh" (root-only: loop device + dm-crypt) and runs the kit's
# rootless version. Buildroot keeps this PATH for its post-build scripts.
export PATH="$KIT_ROOT/scripts/bin:$PATH"
# Every build goes through Ezurio's wrapper (som-external/build-rules.mk).
# BR2_SUMMIT_BUILD_VERSION names the image and .swu. The wrapper computes it
# from VERSION but does not export it, so Buildroot's own make (which runs the
# packaging scripts) falls back to 0.<branch>.0.0. Passing it on the command
# line sends it to every make and script below.
EZ_MAKE=(make -C "$SRC/som-external/" "VERSION=${IG60_RELEASE}" "BR2_SUMMIT_BUILD_VERSION=${IG60_RELEASE}")

# Ezurio's build writes to <source>/output/<target>; older layouts used
# <source>/buildroot/output/<target>. Use whichever holds a configuration.
find_out() {
    local d
    for d in "$SRC/output/$TARGET" "$SRC/buildroot/output/$TARGET"; do
        [[ -f "$d/.config" ]] && { echo "$d"; return 0; }
    done
    return 1
}

cd "$SRC"

# 0. Your keys in /rodata, release 14 and later. Ezurio's mkrodata.sh no longer
#    needs root, so the kit's rootless stand-in (scripts/mkrodata-user.sh, used
#    through scripts/bin/sudo) is not called. Ezurio's script instead merges an
#    optional "customer data" folder (ENCRYPTED_FILESYSTEM_DATA_DIR) into
#    /rodata: secret/rest-server/ssl/ replaces the stock REST server
#    certificates, and public/ssl/misc/update.pem replaces the update public
#    key. Put the kit's keys there. Release 13 gets them from mkrodata-user.sh.
if grep -qF 'dmcrypt_image' "$SRC/som-external/board/scripts-common/mkrodata.sh" 2>/dev/null; then
    KEYS="$KIT_ROOT/keys"
    DATA="$KIT_ROOT/work/rodata-data-${IG60_RELEASE}"
    rm -rf "$DATA"
    if [[ -f "$KEYS/update_signing.crt" ]]; then
        mkdir -p "$DATA/public/ssl/misc"
        openssl x509 -in "$KEYS/update_signing.crt" -pubkey -noout -outform pem \
            -out "$DATA/public/ssl/misc/update.pem"
        echo ">>> /rodata: update public key from keys/update_signing.crt"
    fi
    if [[ -f "$KEYS/rest-server/server.crt" && -f "$KEYS/rest-server/server.key" && -f "$KEYS/rest-server/ca.crt" ]]; then
        ssl="$DATA/secret/rest-server/ssl"
        mkdir -p "$ssl"
        cp "$KEYS/rest-server/server.crt" "$ssl/server.crt"
        cp "$KEYS/rest-server/server.crt" "$ssl/provisioning.crt"
        cp "$KEYS/rest-server/server.key" "$ssl/server.key"
        cp "$KEYS/rest-server/server.key" "$ssl/provisioning.key"
        cp "$KEYS/rest-server/ca.crt"     "$ssl/ca.crt"
        cp "$KEYS/rest-server/ca.crt"     "$ssl/provisioning.ca.crt"
        echo ">>> /rodata: REST server certificate, key and CA from keys/rest-server/"
    elif [[ -e "$KEYS/rest-server/server.crt" || -e "$KEYS/rest-server/server.key" || -e "$KEYS/rest-server/ca.crt" ]]; then
        echo "ERROR: keys/rest-server/ needs all three of server.crt, server.key and ca.crt" >&2; exit 1
    fi
    if [[ -d "$DATA" ]]; then export ENCRYPTED_FILESYSTEM_DATA_DIR="$DATA"; fi
fi

# 1. First build for this target: let Ezurio's build create the output
#    directory and its configuration (this also does a full build).
if ! OUT="$(find_out)"; then
    echo ">>> First build of $TARGET: running Ezurio's build (this takes a while)"
    "${EZ_MAKE[@]}" "$TARGET"
    OUT="$(find_out)" || { echo "ERROR: Ezurio's build finished but no output/$TARGET/.config was found." >&2; exit 1; }
fi
echo ">>> Using build output ${OUT#"$KIT_ROOT"/}"

cd "$OUT"

# 2. Add the kit overlay to any overlays Ezurio's configuration already uses.
current="$(sed -n 's/^BR2_ROOTFS_OVERLAY="\(.*\)"$/\1/p' .config)"
case " $current " in
    *" $OVERLAY "*) ;;
    *) current="${current:+$current }$OVERLAY" ;;
esac
sed -i '/^BR2_ROOTFS_OVERLAY=/d' .config
echo "BR2_ROOTFS_OVERLAY=\"$current\"" >> .config

# 3. Apply the kit's profile and package options, then let Buildroot
#    resolve dependencies.
if [[ -s "$FRAGMENT" ]]; then
    echo ">>> Applying kit options:"
    sed 's/^/    /' "$FRAGMENT"
    while IFS= read -r line; do
        sym="${line%%=*}"
        sed -i "/^${sym}=/d; /^# ${sym} is not set/d" .config
        echo "$line" >> .config
    done < "$FRAGMENT"
fi
# 3b. Signed updates (NAND image only). Ezurio's swupdate config has signature
#     checking off. With IG60_SIGNED_UPDATES=yes the kit points Buildroot at a
#     copy with CONFIG_SIGNED_IMAGES and raw RSA turned on. Ezurio's own scripts
#     then make the gateway check every update against /rodata's update.pem
#     (post_build_common.sh), and "ig60 build" signs ig60ll.swu with your key.
# shellcheck disable=SC2016  # literal Buildroot variable, expanded by make
EZ_SWU_CONF='$(BR2_EXTERNAL_SUMMIT_SOM_PATH)/board/configs-common/swupdate.config'
KIT_SWU_CONF="$KIT_ROOT/work/swupdate-signed.config"
if [[ "$TARGET" == ig60ll ]]; then
    if [[ "${IG60_SIGNED_UPDATES:-yes}" == yes ]]; then
        grep -v -E '^(# )?CONFIG_(SIGNED_IMAGES|SIGALG_[A-Z]+|SSL_IMPL_[A-Z]+)[ =]' \
            "$SRC/som-external/board/configs-common/swupdate.config" > "$KIT_SWU_CONF.tmp"
        printf '%s\n' '# Added by the IG60 Build Kit: require signed updates' \
            CONFIG_SIGNED_IMAGES=y CONFIG_SIGALG_RAWRSA=y CONFIG_SSL_IMPL_OPENSSL=y >> "$KIT_SWU_CONF.tmp"
        mv -f "$KIT_SWU_CONF.tmp" "$KIT_SWU_CONF"
        want="\"$KIT_SWU_CONF\""
        echo ">>> Signed updates: on (gateways will accept only .swu files signed with your key)"
    else
        want="\"$EZ_SWU_CONF\""
        echo ">>> Signed updates: OFF (IG60_SIGNED_UPDATES=no): gateways will accept unsigned updates" >&2
    fi
    sed -i '/^BR2_PACKAGE_SWUPDATE_CONFIG=/d' .config
    echo "BR2_PACKAGE_SWUPDATE_CONFIG=$want" >> .config
    # Buildroot does not rebuild a package when its config file changes:
    # rebuild swupdate whenever the setting or the file contents change.
    stamp="$( { echo "$want"; if [[ "$want" == "\"$KIT_SWU_CONF\"" ]]; then cat "$KIT_SWU_CONF"; fi; } | sha256sum | cut -d' ' -f1)"
    if [[ "$(cat .kit-swupdate-stamp 2>/dev/null)" != "$stamp" ]]; then
        echo ">>> swupdate configuration changed: rebuilding swupdate"
        make swupdate-dirclean >/dev/null || true
        echo "$stamp" > .kit-swupdate-stamp
    fi
fi

make olddefconfig

# 4. Report any requested option Buildroot dropped (missing dependency).
dropped=0
if [[ -s "$FRAGMENT" ]]; then
    while IFS= read -r line; do
        if ! grep -qxF "$line" .config; then
            echo "WARNING: Buildroot did not keep '$line' (a dependency is missing)." >&2
            dropped=1
        fi
    done < "$FRAGMENT"
fi

# 5. Incremental build with the kit options and overlay, through Ezurio's
#    wrapper. The edited .config is newer than Ezurio's defconfig, so the
#    wrapper keeps it rather than regenerating it.
echo ">>> Building $TARGET (version $IG60_RELEASE)"
"${EZ_MAKE[@]}" "$TARGET"

echo ">>> Done. Images are in: ${OUT#"$KIT_ROOT"/}/images"
if [[ "$dropped" -ne 0 ]]; then
    echo ">>> Some requested options were not applied; see the warnings above." >&2
fi
