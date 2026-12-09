# IG60 Build Kit

Builds Ezurio Summit Linux images for the Sentrius IG60 inside an
Ubuntu 22.04 environment: native on an Ubuntu 22.04 host, or in a Podman
container on Ubuntu 24.04. No operating-system build knowledge needed.
Supported releases: 13.65.0.7 and 14.25.0.27. You name the release on
`fetch`, `build` and `dist`; there is no default.

Full documentation: Appendix A of the *Ezurio Sentrius IG60 Developer Guide*.

## Target hardware

Builds target the Ezurio Sentrius IG60 series. Test builds first on the
**IG60 Gateway Starter Kit Linux (455-00006)**, available from DigiKey. The
starter kit has no secure boot requirements (confirmed). Final production
builds will target IG60 models that support secure boot, so verify signing and
key handling (see "Your keys and signed updates") on those models before
release. A build that boots on the starter kit may not boot on a secure-boot
model.

IG60 models listed by DigiKey (Sentrius IG60 series, Ezurio). The DigiKey
listing does not say which models support secure boot; confirm that with
Ezurio.

| Part | DigiKey description | Radios | Interfaces |
| --- | --- | --- | --- |
| **455-00006** | IG60 Gateway Starter Kit Linux (**test target**) | Wi-Fi 802.11ac, Bluetooth 4.2, LTE | Ethernet, RS-232, RS-422/485, USB |
| 455-00008 | IG60 Gateway Kit AWS IoT GG | Wi-Fi 802.11ac, Bluetooth 5.0, LTE | Ethernet, RS-232, RS-422/485, USB |
| 455-00076, 455-00081 | IG60 Bluetooth 5 IoT Gateway | Wi-Fi 802.11ac, Bluetooth 5.0 | Ethernet, RS-232, RS-422/485, USB |
| 455-00084, 455-00085 | IG60-SERIAL-LTE Wireless IoT Gateway | Wi-Fi 802.11ac, Bluetooth 5.0, LTE | Ethernet, RS-232, RS-422/485, USB |
| 455-00088, 455-00089 | IG60-BL654-LTE Bluetooth 5 and LTE | Wi-Fi 802.11ac, Bluetooth 5.0, LTE | Ethernet, USB |

## Prebuilt Ezurio images

To get a generic gateway running quickly, without building, use the images
Ezurio publishes. They are Ezurio's stock builds: not built with this kit, not
signed with your keys, and using Ezurio's development keys (see "Your keys and
signed updates"), so use them for lab and test units only. Both releases offer
the SD card image (`ig60llsd`) and the NAND image and update package
(`ig60ll`). Install steps are in guide section 7.

| Release | Release page | SD card image (`ig60llsd`) | NAND image (`ig60ll`) |
| --- | --- | --- | --- |
| 14.25.0.27 | [LRD-REL-14.25.0.27](https://github.com/Ezurio/EZ-BSP-Buildroot-Release-Packages/releases/tag/LRD-REL-14.25.0.27) | [ig60llsd-summit-14.25.0.27.tar.bz2](https://github.com/Ezurio/EZ-BSP-Buildroot-Release-Packages/releases/download/LRD-REL-14.25.0.27/ig60llsd-summit-14.25.0.27.tar.bz2) (84 MB) | [ig60ll-summit-14.25.0.27.tar.bz2](https://github.com/Ezurio/EZ-BSP-Buildroot-Release-Packages/releases/download/LRD-REL-14.25.0.27/ig60ll-summit-14.25.0.27.tar.bz2) (83 MB) |
| 13.65.0.7 | [LRD-REL-13.65.0.7](https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages/releases/tag/LRD-REL-13.65.0.7) | [ig60llsd-summit-13.65.0.7.tar.bz2](https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages/releases/download/LRD-REL-13.65.0.7/ig60llsd-summit-13.65.0.7.tar.bz2) (660 MB) | [ig60ll-summit-13.65.0.7.tar.bz2](https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages/releases/download/LRD-REL-13.65.0.7/ig60ll-summit-13.65.0.7.tar.bz2) (659 MB) |

The 13.65.0.7 release page also has the
[release notes](https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages/releases/download/LRD-REL-13.65.0.7/EZ-RN-IG60LL-ezurio-13_65_0_7.pdf).
Ezurio archived that repository in July 2026, so download the files you need
and keep your own copy.

## Supported build hosts

- Ubuntu 22.04 on **x86-64**: a dedicated server, a virtual machine, or Ubuntu
  22.04 under **WSL2** on a Windows PC. The machine is assumed to be dedicated
  to building Summit Linux, so the kit builds **natively, without a container**
  (containers on 22.04 are deprecated).
- Ubuntu 24.04 on **x86-64**: a dedicated server, a virtual machine, or Ubuntu
  24.04 under **WSL2** on a Windows PC. Builds run in an Ubuntu 22.04 Podman
  container (guide section 6, "Choose your build host").
- On WSL2, keep the kit in your Ubuntu home folder, never under `/mnt/c`.
- About 50 GB free disk; 16 GB RAM recommended.

`./ig60 doctor` checks all of this.

## Quick start

```bash
# Ubuntu 24.04 only: the build runs in a container
sudo apt install -y podman

cd ~/ig60-build-kit
./ig60 doctor
./ig60 setup          # one time (22.04: installs build packages with sudo)
./ig60 fetch 14.25.0.27          # one time per release
./ig60 add-python paho-mqtt
./ig60 add-file ~/myapp /opt/myapp
./ig60 build 14.25.0.27         # first build takes hours; later builds are faster
./ig60 dist 14.25.0.27          # images + checksums in dist/
```

To install the image on a gateway's internal flash, follow guide section 7
(First NAND install). `./ig60 serve` offers `ig60ll.swu` over HTTP for
`fw_update`; from WSL2, copy it to a USB stick instead.

Run `./ig60 help` for all commands.

## The encrypted /rodata image (NAND build)

Ezurio's NAND build runs `sudo ./mkrodata.sh`, which writes the factory-data
image through a loop device and a dm-crypt (device-mapper) target. Those need
real root, which rootless Podman cannot give. The kit uses the same rootless
step on a native 22.04 host, so both hosts build the same image. The kit catches that one call
(`scripts/bin/sudo`) and runs `scripts/mkrodata-user.sh` instead: the same
steps, with the dm-crypt `aes-xts-plain64` encryption done in Python
(`scripts/xts-encrypt.py`). The result is the same encrypted image, built
without root. If a new Summit Linux release changes `mkrodata.sh`, the kit
stops with a message rather than guess. Release 14 and later builds `/rodata`
without root; the kit then hands your update certificate and REST server
certificates (`keys/`) to Ezurio's script as customer data instead. `ig60 verify-rodata` decrypts the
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
| `kit.conf` | Where each release is fetched from, active profiles, optional `IG60_SIGN_CMD` |
| `keys/` | Your signing and device keys (never committed; see `keys/README.md`) |
| `Containerfile` | Recipe for the Ubuntu 22.04 build container (24.04 hosts only) |
| `scripts/build-packages.txt` | Packages the build needs (native 22.04 install and the container) |
| `profiles/*.conf` | Option sets (`base`, `ccache`, `greengrass`) |
| `packages.conf` | Packages you added |
| `overlay/` | Files copied onto the gateway, by path |
| `scripts/kit-build.sh` | Build steps (run in the container on 24.04, directly on 22.04) |
| `work/`, `dl/`, `dist/`, `ccache/` | Created by the kit: source, download cache, finished images, compiler cache |
