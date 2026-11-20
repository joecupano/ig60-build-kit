<<<<<<< HEAD
# ig60-build-kit
=======
# IG60 Build Kit

Builds Ezurio Summit Linux 13.65.0.7 images for the Sentrius IG60 inside an
Ubuntu 22.04 Podman container. No operating-system build knowledge needed.

Full documentation: Appendix A of the *Ezurio Sentrius IG60 Developer Guide*.

## Supported build hosts

- Ubuntu 24.04 on **x86-64**: a dedicated server, or Ubuntu 24.04 under **WSL2**
  on a Windows PC (guide section 6, "Choose your build host").
- On WSL2, keep the kit in your Ubuntu home folder, never under `/mnt/c`.
- About 50 GB free disk; 16 GB RAM recommended.

`./ig60 doctor` checks all of this.

## Quick start

```bash
sudo apt install -y podman
cd ~/ig60-build-kit
./ig60 doctor
./ig60 setup          # one time
./ig60 fetch          # one time per release
./ig60 add-python paho-mqtt
./ig60 add-file ~/myapp /opt/myapp
./ig60 build          # first build takes hours; later builds are faster
./ig60 dist           # images + checksums in dist/
```

To install the image on a gateway's internal flash, follow guide section 7
(First NAND install). `./ig60 serve` offers `ig60ll.swu` over HTTP for
`fw_update`; from WSL2, copy it to a USB stick instead.

Run `./ig60 help` for all commands.

## The encrypted /rodata image (NAND build)

Ezurio's NAND build runs `sudo ./mkrodata.sh`, which writes the factory-data
image through a loop device and a dm-crypt (device-mapper) target. Those need
real root, which rootless Podman cannot give. The kit catches that one call
(`scripts/bin/sudo`) and runs `scripts/mkrodata-user.sh` instead: the same
steps, with the dm-crypt `aes-xts-plain64` encryption done in Python
(`scripts/xts-encrypt.py`). The result is the same encrypted image, built
without root. If a new Summit Linux release changes `mkrodata.sh`, the kit
stops with a message rather than guess. `ig60 verify-rodata` decrypts the
built image with the real dm-crypt on the host (needs sudo) as a cross-check.

## Your keys and signed updates

Ezurio's development keys ship in its public source, so they protect nothing.
Put your own in `keys/` (see `keys/README.md`; `ig60 keys-init` makes a lab
set). The kit then:

- builds your update-signing certificate and REST server certificates into
  `/rodata` instead of Ezurio's;
- signs `ig60ll.swu` after every NAND build (`sw-description.sig`), with
  `keys/update_signing.key` or, if set, `IG60_SIGN_CMD` in `kit.conf` (a KMS
  or HSM);
- checks a package with `ig60 verify-swu`: signed by your key, and every image
  matching its checksum;
- turns on signature checking in the NAND image's swupdate
  (`IG60_SIGNED_UPDATES="yes"` in `kit.conf`, the default). Ezurio's scripts
  then make gateways verify every update against `/rodata`'s `update.pem`,
  your certificate. Without the signing key, such gateways cannot be updated.

If any Ezurio development key would be used, `ig60 build` lists them and asks
whether to continue. Unattended runs stop unless given `--allow-dev-keys`.
`key-fs.bin` (the `/rodata` encryption key) is not replaceable yet.

## Files

| File | Purpose |
| --- | --- |
| `ig60` | The command you run |
| `kit.conf` | Release number, manifest URL, active profiles, optional `IG60_SIGN_CMD` |
| `keys/` | Your signing and device keys (never committed; see `keys/README.md`) |
| `Containerfile` | Recipe for the Ubuntu 22.04 build container |
| `profiles/*.conf` | Option sets (`base`, `ccache`, `greengrass`) |
| `packages.conf` | Packages you added |
| `overlay/` | Files copied onto the gateway, by path |
| `scripts/kit-build.sh` | Build steps run inside the container |
| `work/`, `dl/`, `dist/`, `ccache/` | Created by the kit: source, download cache, finished images, compiler cache |
>>>>>>> 1bef4b6 (Initial)
