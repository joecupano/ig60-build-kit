# Ezurio Sentrius IG60 Developer Guide

Oct 23, 2026 · @Joe

## Start here

The Sentrius IG60 is a Linux gateway: an ARM Cortex-A5 computer that collects Bluetooth sensor data and sends it to the cloud over Wi-Fi, Ethernet or LTE. This guide takes you from the hardware to running your own Python code, updating firmware and rebuilding the operating system from source.

Read the sections in order the first time through. Each one builds on the vocabulary of the one before it.

### Contents

1. **Preparation**
   - Which IG60 do you have?
   - What you need on your desk
2. **Hardware**
   - Two Bluetooth radios, not one
3. **Firmware and operating system**
   - The boot chain
   - How the NAND is laid out
   - What is in the image
   - Where AWS IoT Greengrass fits
4. **Running applications, with a focus on Python**
   - Get a shell
   - Check what Python you have
   - Copy and run a script
   - Talk to Bluetooth devices from Python
   - Send data to the cloud
   - Make it permanent
   - Other languages
5. **Updating firmware**
   - Developer SD card
   - Routine OS updates (A/B)
   - BL654: smartBASIC apps and firmware
   - BL654: replace smartBASIC with a Zephyr HCI controller
6. **Compiling the Operating System from Source on Ubuntu 22.04 or 24.04**
   - What a container is, and why you need one
   - Choose your build host
   - Install Podman and create the folders
   - Write the Containerfile
   - Build the image (once)
   - Open a build shell
   - Fetch the source
   - Run the build inside the container
   - Change the configuration
   - Add your own files and apps
   - Keep your own copy
   - Day-to-day workflow
   - Container problems and fixes
7. **First NAND install**
   - What the install replaces
   - Before you start
   - Install procedure
   - Verify the install
   - If something goes wrong
8. **AWS IoT Greengrass V2**
   - Overview
   - What Greengrass does on the IG60
   - Get Greengrass V2 onto the IG60
   - Example: publish IG60 data through Greengrass
   - Manage the IG60 through Greengrass
   - Watch-outs on a 256 MB gateway
9. **Remote management of the IG60**
   - Overview of the options
   - Canvas Device Manager
   - EdgeIQ
   - AWS IoT Core
   - AWS IoT Greengrass V2
10. **Troubleshooting, glossary and sources**
    - Common problems · Glossary · Sources

**Appendix A. IG60 Build Kit**: the section 6 build packaged as one command, `ig60`, for application developers

**Appendix B. Inside the IG60**: the software stack from NAND flash up to your apps, and the key that protects each layer.

## 1. Preparation

Identify your unit and gather your kit before you power anything up.

### Which IG60 do you have?

The part number on the label tells you two things: whether the unit has an LTE modem, and which software it shipped with. The hardware inside the four BL654 models is otherwise the same, and they are Not Recommended for New Design (NRND) ([Ezurio product page](https://www.ezurio.com/iot-devices/bluetooth-iot-devices/sentrius-ig60-bl654-and-ig60-bl654-lte-wireless-iot-gateway)).

| Part number | Model | Shipped software |
| --- | --- | --- |
| 455-00006 | IG60 Gateway Starter Kit Linux | Linux. **The test target for this project** (see below) |
| 455-00076 | IG60-BL654 | Laird Linux (now called Summit Linux) |
| 455-00081 | IG60-BL654 | AWS IoT Greengrass edition |
| 455-00088 | IG60-BL654-LTE | Laird Linux, LTE Cat-1 modem |
| 455-00089 | IG60-BL654-LTE | AWS IoT Greengrass edition, LTE Cat-1 modem |

DigiKey lists 455-00006 with Bluetooth 4.2, where the BL654 models list Bluetooth 5.0, so do not assume it matches them exactly. This project tests builds first on the 455-00006 starter kit, which has no secure boot requirements (confirmed). Final production builds will target IG60 models that support secure boot, so confirm with Ezurio which part numbers those are, and verify signing and key handling (Appendix A, Appendix B) on them before release.

The "LL" (Laird Linux) units are the developer-friendly ones. A Greengrass-edition unit can be reflashed to Summit Linux, which is what the rest of this guide assumes.

### What you need on your desk

- An IG60 and a power supply. None ships in the box; the US adapter is part 223-00007, and the input range is 9–30 V DC.
- A microSD card (2 GB or larger) for the developer image.
- A USB-to-USB null-modem cable for the serial console: FTDI USB NMC-2.5M (DigiKey 768-1076-ND, about $35). It has a USB-A plug with a built-in FTDI FT232R serial chip at each end, so it replaces the old two-adapter-plus-DB-9 setup. One end goes into the IG60's USB port, the other into your laptop's USB-A port. For a USB-C-only laptop, add a USB-C (male) to USB-A (female) adapter on the laptop end only; the IG60 end must stay USB-A. On Amazon, search for "FTDI USB NMC-2.5M USB to USB null modem cable" and check that the listing names FTDI and the FT232R chip. Do not buy a plain USB-A-to-A cable or a "USB data transfer / easy transfer / bridge" cable: neither is a serial cable, and a plain A-to-A cable can short the two USB power supplies together.
- An Ethernet cable and a network with DHCP.
- A build host running Ubuntu 22.04 or 24.04 on x86-64: a dedicated server, a virtual machine, or a Windows PC with WSL2. On 22.04 the build runs natively; on 24.04 it runs in a Podman container. Section 6 sets up either.

## 2. Hardware

The IG60 is three radios wrapped around one small Linux computer. The computer is Ezurio's 60 Series SOM (system-on-module), which carries the CPU, memory and the Wi-Fi/Bluetooth radio. Beside it sit a separate BL654 Bluetooth module and, on LTE models, a cellular modem ([IG60 page](https://www.ezurio.com/iot-devices/bluetooth-iot-devices/sentrius-ig60-bl654-and-ig60-bl654-lte-wireless-iot-gateway), [60 Series SOM page](https://www.ezurio.com/system-on-module/microchip/60-series-som-wifi-80211ac-and-bluetooth-51)).

&#91;embedded content: IG60 hardware blocks · SOM, BL654, LTE modem, ports\]

Everything inside the dashed SOM outline is managed by Linux directly; the BL654 is reached over a serial link and the modem over USB.

| Block | What it is | Why you care |
| --- | --- | --- |
| CPU | Microchip SAMA5, single Arm Cortex-A5 at 536 MHz | 32-bit ARMv7. Everything you run must be cross-compiled for it, and it is slow, so build on your workstation, never on the gateway. |
| RAM | 256 MB LPDDR | Plan Python apps to use tens of MB, not hundreds. |
| Storage | 512 MB NAND flash, plus a microSD slot | NAND holds two copies of the OS (A and B) and a small data area. Big payloads (Greengrass, Java) go on the SD card. |
| Wi-Fi + Bluetooth radio | NXP (formerly Marvell) 88W8997 on the SOM: 802.11ac Wave 2, 2x2 MIMO, Bluetooth 5.1 dual-mode | Shows up in Linux as `wlan0` and as Bluetooth controller `hci0`. |
| BL654 module (internally "BL654IG") | Nordic nRF52840 Bluetooth 5 module with its own 2 MB SPI flash | A second, independent Bluetooth radio. It runs its own firmware and talks to Linux over the serial port `/dev/ttyS2` at 115200 baud. The nRF52840 also supports 802.15.4 (Thread, Zigbee). |
| LTE modem (-LTE models only) | LTE Cat-1 | Off by default. Turned on through a GPIO, it then appears as network interface `usb0`. Needs an active SIM. |
| Wired | 2x Ethernet (`eth0`, `eth1`), 1x USB 2.0 host | The USB port doubles as the serial-console connection (with a USB-to-serial adapter). |
| Other | 3x SMA antenna connectors, one configurable I/O pin (pin 4 of the power connector: input, output or ADC) | Antennas must be attached before you transmit. |
| Power and environment | 9–30 V DC, −30 to +85 °C, 85 × 22 × 100 mm, DIN-rail or wall mount | Industrial-rated; no power supply in the box. |
| Security | Hardware root of trust and a signed chain of trust (bootloader → kernel → rootfs) | You will meet this again as signed FIT images in section 3. |

### Two Bluetooth radios, not one

This trips up most newcomers. The 88W8997 on the SOM is a normal Linux Bluetooth controller: BlueZ (the Linux Bluetooth stack) sees it as `hci0` straight away. The BL654 is different: out of the box it is a self-contained computer running Ezurio's smartBASIC firmware, and Linux talks to it with text commands over `/dev/ttyS2`. You can reflash the BL654 to behave like a second BlueZ controller (`hci1`); section 5 shows how.

Linux controls the BL654 through two GPIO lines under `/sys/devices/platform/gpio/` ([smartBASIC guide](https://lairdcp.github.io/guides/ig60-bl654-smartbasic-docs/1.0/smartbasic-ig60-bl654.html)):

- `card_nreset`: write 0 to hold the BL654 in reset, 1 to release it.
- `bt_nautorun`: 0 lets the BL654 start its `$autorun$` app at boot; 1 stops it, leaving the module in interactive mode.

## 3. Firmware and operating system

The IG60 runs Summit Linux, Ezurio's embedded Linux distribution built with Buildroot. It was called Laird Linux until release 12; the newest release is 14.25.0.27 ([release page](https://github.com/Ezurio/EZ-BSP-Buildroot-Release-Packages/releases/tag/LRD-REL-14.25.0.27)), and this guide's examples use 13.65.0.7 ([release page](https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages/releases/tag/LRD-REL-13.65.0.7)). Everything on the NAND, from the first bootloader to your app, comes out of one Buildroot build.

### The boot chain

1. **U-Boot SPL** (first-stage bootloader) lives at the start of NAND. It verifies and loads U-Boot.
2. **U-Boot** is packaged as a FIT image (`u-boot.itb`). It carries its own device tree and the public keys used to check the kernel.
3. **Kernel FIT image** (`kernel.itb`) bundles the Linux kernel, its device tree and a script that mounts the root filesystem. With dm-verity enabled, that script also checks the rootfs hash, so a kernel and its rootfs must always be flashed as a pair.
4. **Root filesystem** is a read-only SquashFS image. Your changes go to a separate writable overlay volume.

A "FIT image" is simply a signed container: each stage refuses to run the next one unless its signature checks out. That is the "chain of trust" on the spec sheet.

### How the NAND is laid out

The kernel, rootfs and overlay all sit as named volumes inside one UBI disk, which spreads wear across the flash. There are two copies of the kernel and rootfs, side **a** and side **b**. The U-Boot variable `bootside` picks which one boots. An update always writes to the side you are *not* running, so a failed update leaves the working side untouched (section 5).

### What is in the image

| Component | What it does |
| --- | --- |
| Linux kernel | Ezurio fork of an upstream long-term-support kernel, with the `lrdmwl` Wi-Fi driver for the 88W8997 |
| Buildroot userspace | Busybox core tools plus packages Ezurio selects from Buildroot's 2,200+ |
| NetworkManager (`nmcli`) | Ezurio's customized fork; configures Ethernet, Wi-Fi, hotspots and the LTE link |
| BlueZ | Linux Bluetooth stack (`bluetoothctl`, `btattach`) |
| SWUpdate + `fw_update` | A/B over-the-air updater |
| `fw_printenv` / `fw_setenv` | Read and write U-Boot variables from Linux |
| ModemManager | Controls the LTE modem |
| BL654 tools | `btpa_utility.py`, `btpa_firmware_loader.py` and `microcom` for the BL654 on `/dev/ttyS2` |
| Python 3 | Present on the developer image (the BL654 tools are Python scripts) |
| Optional packages | AWS IoT Device SDK for Python (v2), EdgeIQ device-management agent, Greengrass V2 support |

The radios carry firmware of their own. The 88W8997's firmware ships inside each Summit Linux image, so it updates with the OS. The BL654 keeps its firmware in its own flash and is updated separately (section 5).

### Where AWS IoT Greengrass fits

Greengrass is AWS software that turns a gateway into a managed edge device: AWS deploys code to it, and it relays messages to AWS IoT Core. Two generations matter here.

- **Greengrass V1** ran on the Greengrass-edition IG60s (455-00081 and 455-00089), which shipped with Greengrass built in and three years of Laird over-the-air updates. **AWS ended Greengrass V1 support on October 7, 2026; V1 cloud resources are no longer reachable** ([AWS notice](https://docs.aws.amazon.com/greengrass/v1/developerguide/vpc-interface-endpoints.html)). A V1-edition unit can no longer receive V1 deployments, so treat it as hardware to reflash.
- **Greengrass V2** is the current generation and runs on Summit Linux. Section 8 covers it in full: what it does on the IG60, installing it, publishing data and managing the gateway.

For most new work, a plain Python app using the AWS IoT Device SDK (section 4) is simpler than Greengrass and fits the hardware better.

## 4. Running applications, with a focus on Python

Treat the IG60 as a deployment target, not a development machine. Write and test code on your workstation, copy it to the gateway, and bake anything permanent into the OS image. Ezurio does not support compiling on the device; its 536 MHz CPU and 256 MB RAM are too small ([FAQ](https://ezurio.com/support/faqs/is-it-possible-to-build-software-packages-directly-on-som60-ig60)).

### Get a shell

1. Flash the developer SD image (see “Developer SD card” in section 5) and boot from it.
2. **Serial console:** plug one end of the FTDI USB NMC-2.5M null-modem cable into the IG60's USB port and the other into your laptop (through a USB-C-to-A adapter if needed). On Linux the laptop end appears as /dev/ttyUSB0; on Windows, as a COM port in Device Manager; on macOS, as /dev/tty.usbserial-\*. Open a terminal at **115200 baud**. Log in as `root` with the default password `summit`, then change it with `passwd`.
3. **Network:** recent images ship with no Ethernet profile, so create one from the console:

```bash
nmcli con add type ethernet con-name eth-dhcp ifname eth1
nmcli con show            # confirm it is active
ip addr show eth1         # note the DHCP address
```

4. From now on, use SSH: `ssh root@<ip-address>`.

Wi-Fi works the same way: `nmcli dev wifi connect "<SSID>" password "<passphrase>"`.

### Check what Python you have

```bash
python3 --version
python3 -c "import serial; print('pyserial OK')"
python3 -c "import awsiot; print('AWS IoT SDK OK')"
python3 -c "help('modules')" | less     # everything installed
```

Do not assume `pip` exists, or that it can install packages that need compiling. If a module is missing, add it to the image with Buildroot (see “Make it permanent” below).

### Copy and run a script

The root filesystem is read-only; changes land in a writable overlay. Keep your app in its own directory, for example `/opt/myapp`, so it is easy to find and to package later. Run `mount` to see the writable areas on your image.

```bash
# on your workstation
scp app.py root@<ip-address>:/opt/myapp/
# on the IG60
python3 /opt/myapp/app.py
```

### Talk to Bluetooth devices from Python

Pick one of three routes, depending on which radio you use and how you want to program it.

| Route | Radio | How Python reaches it | Best for |
| --- | --- | --- | --- |
| A. smartBASIC on the BL654 | BL654 | Text commands over `/dev/ttyS2` using pyserial | Keeping Ezurio's stock firmware; offloading BLE logic to the module |
| B. BlueZ on the built-in radio | 88W8997 (`hci0`) | BlueZ over D-Bus (for example the `bleak` or `dbus` libraries), or by calling `bluetoothctl` | Fastest start; no reflashing |
| C. BlueZ on the BL654 | BL654 as `hci1` after reflashing to Zephyr HCI firmware | Same as B | nRF52840 range and features with standard Linux tools |

**Route A example:** ask the BL654 for its device information. `AT I 0` is a standard smartBASIC info query. Stop the `$autorun$` app first (see “BL654: smartBASIC apps and firmware” in section 5), or it will not answer.

```python
#!/usr/bin/env python3
"""Query the BL654 over its UART (smartBASIC interactive mode)."""
import serial

with serial.Serial("/dev/ttyS2", 115200, timeout=2) as port:
    port.reset_input_buffer()
    port.write(b"AT I 0\r")
    reply = port.read(64)
    print(reply.decode(errors="replace").strip())
```

**Route B quick check** needs no code: `bluetoothctl`, then `scan on`. If you see advertisements, Python BLE libraries built on BlueZ will work too.

### Send data to the cloud

Summit Linux packages the AWS IoT Device SDK for Python (v2), which gives you MQTT over mutual TLS to AWS IoT Core without Greengrass. A minimal publisher:

```python
#!/usr/bin/env python3
import json, time
from awscrt import mqtt
from awsiot import mqtt_connection_builder

conn = mqtt_connection_builder.mtls_from_path(
    endpoint="<your-endpoint>-ats.iot.<region>.amazonaws.com",
    cert_filepath="/opt/myapp/certs/device.pem.crt",
    pri_key_filepath="/opt/myapp/certs/private.pem.key",
    ca_filepath="/opt/myapp/certs/AmazonRootCA1.pem",
    client_id="ig60-001",
)
conn.connect().result()
conn.publish(
    topic="ig60/telemetry",
    payload=json.dumps({"ts": time.time(), "temp_c": 21.5}),
    qos=mqtt.QoS.AT_LEAST_ONCE,
)
conn.disconnect().result()
```

Keep the private key out of version control, and readable by root only (`chmod 600`).

### Make it permanent

Copying files by hand is fine for experiments. For anything you ship, put it in the image so every unit is identical and survives an update.

- **Run at boot:** check the init system with `ps -p 1 -o comm=`. If it prints `systemd`, add a unit file like the one below and run `systemctl enable --now myapp`.
- **Add stock Python modules:** in the Buildroot configuration (“Change the configuration” in section 6), enable them under *Target packages → Interpreter languages and scripting → python3 → External python modules*. Buildroot names do not always match PyPI names: pyserial, for example, is the package python-serial, option `BR2_PACKAGE_PYTHON_SERIAL`.
- **Add your own app:** package it in a br2-external tree using Buildroot's `python-package` infrastructure, or drop files in with a root-filesystem overlay (`BR2_ROOTFS_OVERLAY`), as “Add your own files and apps” in section 6 shows.

```ini
# /etc/systemd/system/myapp.service
[Unit]
Description=IG60 telemetry app
After=network-online.target bluetooth.target
Wants=network-online.target

[Service]
ExecStart=/usr/bin/python3 /opt/myapp/app.py
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
```

### Other languages

- **C/C++:** download `ig60llsd-sdk-<version>.tar.bz2` from the release page, extract it, and run `./relocate-sdk.sh` in its top directory. Compile with the cross-compiler under the SDK's `bin/` directory (the file ending in `-gcc`), then copy the binary over. Point CMake or your IDE at the same toolchain.
- **smartBASIC** runs on the BL654 itself; see “BL654: smartBASIC apps and firmware” in section 5.
- **Greengrass V2 components** (Python or Java) are covered in section 8.

## 5. Updating firmware

There are two separate firmware updates. The **OS update** replaces bootloaders, kernel and rootfs on the NAND, including the Wi-Fi radio's firmware. The **BL654 update** reflashes the Bluetooth module over its serial port. Neither one touches the other.

| What | File | Tool | Section |
| --- | --- | --- | --- |
| Developer SD card | `ig60llsd-summit-<ver>.tar.bz2` | `mksdcard.sh` (on the build host) | Developer SD card |
| NAND OS, both sides (first install) | `ig60ll.swu` | `fw_update` (booted from SD) | Section 7: First NAND install |
| NAND OS, routine A/B update | `ig60ll.swu` | `fw_update` | Routine OS updates (A/B) |
| BL654 smartBASIC app | `.uwc` | `btpa_utility.py` | BL654: smartBASIC apps and firmware |
| BL654 smartBASIC firmware | `.uwf` (BL654IG build, from Ezurio support) | `btpa_firmware_loader.py` | BL654: smartBASIC apps and firmware |
| BL654 Zephyr HCI firmware | `.uwf` you sign yourself | `bl654_bl_util.py` + `btpa_firmware_loader.py` | BL654: replace smartBASIC with a Zephyr HCI controller |

### Developer SD card

Download the SD image from the [release page](https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages/releases), then write it from the build host. Check the device name with `lsblk` first: the script erases the whole disk.

```bash
tar -xf ig60llsd-summit-13.65.0.7.tar.bz2
sudo ./mksdcard.sh /dev/sdX      # answers a y/n prompt, then partitions and copies
```

Insert the card and press the reset button; the IG60 boots from the SD image. To install Summit Linux on the internal NAND, follow section 7.

### Routine OS updates (A/B)

On a unit already running from NAND, one command does the right thing:

```bash
fw_update /path/or/url/to/ig60ll.swu
```

`fw_update` checks which side is running and writes the other one. Running on side a, it applies the `main-b` collection (kernel and rootfs for side b), then flips `bootside` on success. The `full-a`/`full-b` collections also rewrite the bootloaders; leave those to Ezurio's guidance. The URL form lets you serve updates from any web server, for example with `python3 -m http.server 8000` in the build's images directory.

**Signed updates.** A gateway running an image from the IG60 Build Kit (Appendix A) checks every update's signature against the certificate in its `/rodata`. `fw_update` then refuses any `.swu` not signed with your key; swupdate reports the signature error. Check a package with `ig60 verify-swu` before you ship it. Ezurio's stock 13.65 images do not check signatures at all.

To see or change the active side by hand:

```bash
fw_printenv bootside        # prints a or b
fw_setenv bootside a        # boot side a next time (only if side a holds a good image)
```

Because a kernel and its rootfs are verified as a pair, never mix one side's kernel with the other side's rootfs.

### BL654: smartBASIC apps and firmware

The BL654 ships with smartBASIC firmware and usually an `$autorun$` app that starts at power-up ([guide](https://lairdcp.github.io/guides/ig60-bl654-smartbasic-docs/1.0/smartbasic-ig60-bl654.html)).

**Step 1: stop the autorun app** so the module enters interactive mode. Both loaders need this.

```bash
echo 1 > /sys/devices/platform/gpio/bt_nautorun/value   # disable autorun
echo 0 > /sys/devices/platform/gpio/card_nreset/value   # hold BL654 in reset
echo 1 > /sys/devices/platform/gpio/card_nreset/value   # release reset
echo 0 > /sys/devices/platform/gpio/bt_nautorun/value   # re-arm autorun for next boot
microcom -s 115200 /dev/ttyS2                           # optional: talk to it; Ctrl-X exits
```

**Step 2a: load an app.** Compile your `.sb` source to `.uwc` with Ezurio's online XCompiler, choosing the BL654IG target and your firmware version. Copy the `.uwc` file to the IG60, clear the module's file system with `AT&F*` in microcom, then upload:

```bash
btpa_utility.py /dev/ttyS2 115200 upload myapp myapp.uwc
btpa_utility.py /dev/ttyS2 115200 upload '$autorun$' myapp.uwc   # start at power-up
btpa_utility.py /dev/ttyS2 115200 list
```

Quote `$autorun$` with single quotes; otherwise the shell treats `$autorun` as an empty variable.

**Step 2b: update the smartBASIC firmware itself.** The IG60's module needs a special BL654IG build; a regular BL654 firmware file will not work. Request it from support@ezurio.com, then:

```bash
btpa_firmware_loader.py /dev/ttyS2 115200 /path/to/firmware.uwf
```

### BL654: replace smartBASIC with a Zephyr HCI controller

This turns the BL654 into a standard BlueZ controller (`hci1`), so Python BLE libraries can drive it (route C in “Talk to Bluetooth devices from Python”, section 4). Ezurio documents the full procedure ([HCI guide](https://www.ezurio.com/documentation/enabling-hci-interface-on-the-ig60-s-internal-bl654-1)); in outline:

1. **On your workstation,** build Zephyr's `hci_uart` sample for board `bl654_dvk`. Add `CONFIG_FLASH_LOAD_OFFSET=0x1000` to `prj.conf` so the image sits above the module's bootloader:

```bash
west build -b bl654_dvk samples/bluetooth/hci_uart --pristine -d my_firmware
```

2. If your firmware uses the SPI flash, add a devicetree overlay: the IG60 has an MX25V1635F (2 MB), not the DVK's MX25R6435F.
3. **Sign and package** `zephyr.hex` into `hci_uart.uwf` with Ezurio's `UBUtil` tool (the exact command line is in the guide).
4. **On the IG60,** erase the old firmware and key, flash the new image, and attach it to BlueZ:

```bash
python bl654_bl_util.py erase
python btpa_firmware_loader.py /dev/ttyS2 115200 hci_uart.uwf
btattach -B /dev/ttyS2 -P h4 -S 115200 &
ls /sys/class/bluetooth/        # expect hci0 (88W8997) and hci1 (BL654)
```

**Before you do this,** note that going back to smartBASIC needs the BL654IG firmware from Ezurio support. Ask for that file first and keep it.

## 6. Compiling the Operating System from Source on Ubuntu 22.04 or 24.04

All IG60 images in this guide are built from **Ezurio IG60 Summit Linux 13.65.0.7** ([release LRD-REL-13.65.0.7](https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages/releases/tag/LRD-REL-13.65.0.7)). The build runs on an **x86-64** host with **Ubuntu 22.04** or **Ubuntu 24.04**: a dedicated server, a virtual machine, or Ubuntu under WSL2 on Windows. Ubuntu 22.04 is the environment Ezurio's instructions assume, so a 22.04 host builds **natively, with no container** (the machine is assumed to be dedicated to building Summit Linux; containers on 22.04 are deprecated). The hand-run steps below use 13.65.0.7. Release 14.25.0.27 comes from a different manifest repository (`https://github.com/Ezurio/EZ-BSP-Buildroot-Release-Packages.git`, branch `lrd-14.25.0.x`, manifest `ig60_14.25.0.27.xml`: add `-b lrd-14.25.0.x` to `repo init`); the build kit in Appendix A handles both. A 24.04 host builds inside a Podman container that holds Ubuntu 22.04. **The container and Podman subsections below apply to Ubuntu 24.04 only.** On 22.04, run `./ig60 setup`, which installs the build packages with `apt`.

One build produces the whole image: bootloaders, kernel, root filesystem and the update package. The first build downloads and compiles everything, so it takes hours; later builds reuse the download cache and finish much faster. No prior container experience is assumed; follow the subsections in order.

### What a container is, and why you need one

Ubuntu 24.04 ships newer compilers and Python than the IG60 BSP was tested with, and some of Buildroot's host tools can fail to build against them. A container gives the build its own Ubuntu 22.04 while the host stays on 24.04.

A **container** is an isolated set of Linux files and programs (here, a small Ubuntu 22.04) that runs on your existing kernel. It has its own packages and compiler but shares your CPU, memory and disk. It is not a virtual machine: there is no second operating system booting, so builds run at full speed.

**Podman** is the tool that creates and runs containers. It uses the same commands as Docker, but needs no background service and runs as your normal user, not root.

Three words you will meet:

| Term | Plain meaning | In this guide |
| --- | --- | --- |
| Image | A read-only template, built from a recipe file; like an installer disk | `ig60-build`, built once from `~/ig60/Containerfile` |
| Container | A running copy of an image; throwaway | Started each time you want to build, deleted when you exit |
| Bind mount | A folder on the build host that also appears inside the container | `~/ig60/src` appears as `/work`; `~/ig60/dl` appears as `/dl` |

**The one rule to remember:** anything saved inside the container is lost when you exit, *except* what is in `/work` or `/dl`. Those two folders really live on the build host, so the source tree, build output and download cache survive.

### Choose your build host

Supported hosts are Ubuntu 22.04 (native build) and Ubuntu 24.04 (Podman build), each as a dedicated server, a virtual machine, or under WSL2 on a Windows PC. They differ in setup, and in how you reach SD cards and gateways.

|  | Dedicated server or VM (Ubuntu 22.04 or 24.04) | Ubuntu 22.04 or 24.04 under WSL2 |
| --- | --- | --- |
| Best for | Shared team builds, long or nightly builds | A developer's Windows PC |
| CPU architecture | x86-64 | x86-64 (an Arm-based Windows PC will not work) |
| Writing SD cards | Directly, with a USB card reader | Pass the reader through with usbipd-win, or use a Linux machine |
| Serving `ig60ll.swu` to gateways | Any web server on the LAN | Gateways cannot reach WSL2 by default: copy to a USB stick, or enable mirrored networking (Windows 11) |
| Long builds | Run in `tmux` over SSH | Keep Windows awake: sleep stops the build |

**Requirements for any host.** Ubuntu 22.04 or 24.04 on **x86-64**: `uname -m` must print `x86_64`, because Ezurio's prebuilt Bootlin cross-compiler is an x86-64 Linux program. Allow at least 50 GB of free disk for one release; 16 GB of RAM is recommended. On Ubuntu 24.04 your user must also be able to run rootless containers: `grep "^$USER:" /etc/subuid /etc/subgid` must print two lines.

**Dedicated server or virtual machine.** Install Ubuntu 22.04 or 24.04 Server (x86-64), create a normal user account for building, and connect over SSH. Do all build work in that user's home folder.

**WSL2.** On the Windows PC:

1. In PowerShell as administrator, install Ubuntu 22.04 or 24.04 (use `Ubuntu-22.04` in place of `Ubuntu-24.04` below) and confirm it runs under WSL version 2:

```powershell
wsl --install -d Ubuntu-24.04
wsl --list --verbose          # the VERSION column must show 2
```

2. Give WSL enough memory and CPUs. WSL uses half of the PC's memory by default; set limits in `%UserProfile%\.wslconfig`, then run `wsl --shutdown` and reopen Ubuntu:

```ini
[wsl2]
memory=16GB
processors=8
```

3. In Ubuntu, confirm systemd is on: `/etc/wsl.conf` should contain `[boot]` followed by `systemd=true`. Add it if missing, then run `wsl --shutdown` from PowerShell.
4. **Keep everything on the Linux side, in your Ubuntu home folder.** Create `~/ig60` in your Ubuntu home folder, never under `/mnt/c`. Builds on the Windows drive are much slower and fail on Linux file permissions and case-sensitive names. Windows can still open your files at `\\wsl.localhost\Ubuntu-24.04\home\<user>\ig60`, the easy way to copy `ig60ll.swu` to a USB stick.
5. **SD cards (optional).** WSL2 cannot see USB card readers on its own. Install [usbipd-win](https://github.com/dorssel/usbipd-win), then in PowerShell as administrator run `usbipd list`, `usbipd bind --busid <id>` and `usbipd attach --wsl --busid <id>`. Check with `lsblk` in Ubuntu. If the card does not appear, write it from a Linux machine instead.

### Install Podman and create the folders

On the Ubuntu 24.04 build host (server, VM or WSL2; skip this on Ubuntu 22.04):

```bash
sudo apt update
sudo apt install -y podman
podman --version                                 # confirms the install
podman run --rm docker.io/library/hello-world    # prints a greeting if containers work
mkdir -p ~/ig60/src ~/ig60/dl
```

| On the build host | Inside the container | Holds |
| --- | --- | --- |
| `~/ig60/src` | `/work` | The IG60 source tree and all build output |
| `~/ig60/dl` | `/dl` | Buildroot's download cache |
| `~/ig60/Containerfile` | (not visible) | The recipe for the build image |

### Write the Containerfile

A **Containerfile** is a short recipe: start from a base image, then run commands to add software. Create `~/ig60/Containerfile` in any text editor with exactly this content:

```dockerfile
# Start from the official Ubuntu 22.04 image
FROM docker.io/library/ubuntu:22.04

# Install the build tools the IG60 BSP needs, without interactive prompts
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y \
    build-essential git repo python3 python3-setuptools python3-pyelftools \
    swig libncurses-dev libssl-dev libelf-dev flex bison bc cpio rsync \
    unzip wget file device-tree-compiler locales ca-certificates sudo \
 && locale-gen en_US.UTF-8 \
 && rm -rf /var/lib/apt/lists/*

# Tools for the NAND image's encrypted /rodata step. In their own layer, so
# adding a tool here later does not repeat the big install above.
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y \
    squashfs-tools python3-cryptography \
 && rm -rf /var/lib/apt/lists/*

# Ezurio's scripts call sudo. Allow it without a password inside the
# container only, keeping your PATH so Buildroot's own tools are found.
RUN printf '%s\n' 'Defaults !secure_path' 'ALL ALL=(ALL) NOPASSWD: ALL' \
      > /etc/sudoers.d/ig60 && chmod 0440 /etc/sudoers.d/ig60

# Some build tools need a UTF-8 locale
ENV LANG=en_US.UTF-8
```

It installs the same tools as the IG60 Build Kit's Containerfile (Appendix A), so builds by hand and with the kit run in the same environment.

### Build the image (once)

```bash
podman build -t ig60-build ~/ig60
podman images            # ig60-build should be listed
```

`-t ig60-build` names the image. You only repeat this step if you change the Containerfile, for example to add a missing tool.

### Open a build shell

Save this as `~/ig60/ig60-shell.sh` so you never have to retype it:

```bash
#!/bin/bash
# Start a throwaway Ubuntu 22.04 build shell for the IG60
exec podman run -it --rm \
  --userns=keep-id \
  -e HOME=/work -e BR2_DL_DIR=/dl \
  -v "$HOME/ig60/src":/work \
  -v "$HOME/ig60/dl":/dl \
  -w /work \
  ig60-build bash
```

Make it executable once with `chmod +x ~/ig60/ig60-shell.sh`. What each option does:

| Option | Effect |
| --- | --- |
| `-it` | Gives you an interactive terminal inside the container |
| `--rm` | Deletes the container when you exit (your bind-mounted files stay) |
| `--userns=keep-id` | You are your own user inside the container, not root, so files you create are owned by you on the build host, and Buildroot's "do not build as root" checks pass |
| `-e HOME=/work` | Saves your Git settings in `/work`, so they persist |
| `-e BR2_DL_DIR=/dl` | Points Buildroot at the shared download cache |
| `-v host:container` | The bind mounts described in “What a container is, and why you need one” |
| `-w /work` | Starts you in `/work` |

Run it with `~/ig60/ig60-shell.sh`. Your prompt changes; `cat /etc/os-release` should report Ubuntu 22.04. Type `exit` to leave.

### Fetch the source

The BSP is spread across about ten Git repositories. A **manifest** file lists them and pins each to a release tag, and Google's `repo` tool clones them all into the right layout ([release notes](https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages/releases/tag/LRD-REL-13.65.0.7)).

Open the build shell (see “Open a build shell”) and run, the first time only:

```bash
git config --global user.name  "Your Name"
git config --global user.email "you@example.com"
mkdir -p /work/ig60_13.65.0.7 && cd /work/ig60_13.65.0.7
repo init -u https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages.git \
          -m ig60_13.65.0.7.xml
repo sync -j"$(nproc)"
```

You now have `buildroot/` (Ezurio's Buildroot fork), `som-external/` (IG60 board support, plus the kernel, U-Boot and Ezurio tools under `som-external/externals/`) and `summit-radio-external/` (Wi-Fi radio support).

### Run the build inside the container

In the build shell, build both targets from the source folder. The launcher script already sets `BR2_DL_DIR`, and the release downloads its own prebuilt Bootlin cross-compiler, so you install no toolchain yourself.

```bash
cd /work/ig60_13.65.0.7
V=13.65.0.7
make -C som-external/ ig60llsd VERSION=$V BR2_SUMMIT_BUILD_VERSION=$V    # developer SD image + SDK
make -C som-external/ ig60ll   VERSION=$V BR2_SUMMIT_BUILD_VERSION=$V    # NAND image + ig60ll.swu
```

`BR2_SUMMIT_BUILD_VERSION` is the release number Ezurio's packaging scripts put in the image and update-package names, for example `ig60llsd-summit-13.65.0.7.tar.bz2`. Ezurio's wrapper works it out from `VERSION` but does not pass it on to the Buildroot step that does the packaging, so set both. Without them the names fall back to `0.13.0.0`.

**The NAND build has one step that needs root.** Near the end, Ezurio's script `mkrodata.sh` builds the encrypted `/rodata` image (the update-signing certificate and the REST server keys). It writes that image through a loop device and a dm-crypt (device-mapper) target, and the Linux kernel only allows those to real root, never inside a rootless container. In this build shell the `ig60ll` build therefore stops there, with `losetup: ... No such device` or `/dev/mapper/control: mknod failed`. The SD build (`ig60llsd`) does not have this step and builds normally. **Build NAND images with the IG60 Build Kit (Appendix A)**: it does this one step without root, writing the same encrypted image, and `ig60 verify-rodata` checks the result with the host's real dm-crypt.

The keys in that image come from `som-external/board/configs-common/keys/`. They are Ezurio's development keys, published with the source, including the private key that signs updates. Ezurio's stock swupdate configuration also leaves update signature checking off. That is fine on the bench only. The build kit builds images with your own keys that accept only updates signed by you; see “Use your own keys and signed updates” in Appendix A.

| Target | Output directory | Key files |
| --- | --- | --- |
| `ig60llsd` | `output/ig60llsd/images/` | `mksdcard.sh`, `kernel.itb`, `u-boot.itb`, rootfs |
| `ig60ll` | `output/ig60ll/images/` | `ig60ll.swu` (the update package), `rootfs.squashfs`, `kernel.itb` |

The images land on the build host at `~/ig60/src/ig60_13.65.0.7/output/<target>/images/`. **Write SD cards from the build host, not from inside the container**: the container cannot see your SD card reader. Open a normal terminal, `cd` to that `images/` folder and run `sudo ./mksdcard.sh /dev/sdX` (on WSL2, attach the card reader first; see “Choose your build host”). To put the image on a gateway's internal flash, continue with section 7.

### Change the configuration

Run the configuration menus through Ezurio's build wrapper, from the source folder in the build shell, so every step sees the same settings as a full build:

```bash
cd /work/ig60_13.65.0.7
V=13.65.0.7
make -C som-external/ ig60ll-menuconfig                                     # packages, Python modules, system settings
make -C som-external/ ig60ll-linux-menuconfig                               # kernel options
make -C som-external/ ig60ll VERSION=$V BR2_SUMMIT_BUILD_VERSION=$V         # rebuild with your changes
make -C som-external/ ig60ll-sdk VERSION=$V BR2_SUMMIT_BUILD_VERSION=$V     # optional: an SDK matching your custom image
```

Ezurio's own extras (for example a Wi-Fi-to-Ethernet bridge) appear under an *Ezurio / Packages* menu.

### Add your own files and apps

- **Quickest:** a root-filesystem overlay. Set `BR2_ROOTFS_OVERLAY` to a directory; its contents are copied into the image relative to `/`. Your script at `overlay/opt/myapp/app.py` and your unit at `overlay/etc/systemd/system/myapp.service` then ship in every build.
- **Cleanest:** a **br2-external tree**, a directory beside `som-external` holding your own `configs/`, `board/` and `package/` folders. It keeps your work out of Ezurio's tree, so you can move to a new release by changing only the manifest. The minimum is `external.desc` (a name), `Config.in`, `external.mk`, a `configs/<target>_defconfig`, and a `Makefile` that sets `MK_DIR`, `BR_DIR` and `TARGETS`, then includes Ezurio's build engine for customer trees with `include $(BR_DIR)/../som-external/build-rules.mk`. Use the lines above the `include` in `som-external/Makefile` as your template. The engine adds your tree to Buildroot's external list next to `som-external`; build with `make -C <your-dir> <your-target> VERSION=13.65.0.7 BR2_SUMMIT_BUILD_VERSION=13.65.0.7`.

A custom Python package inside that tree is two small files:

```make
# package/myapp/myapp.mk
MYAPP_VERSION = 1.0.0
MYAPP_SITE = $(BR2_EXTERNAL_DEMO_PATH)/package/myapp/src
MYAPP_SITE_METHOD = local
MYAPP_SETUP_TYPE = setuptools
$(eval $(python-package))
```

```text
# package/myapp/Config.in
config BR2_PACKAGE_MYAPP
    bool "myapp"
    depends on BR2_PACKAGE_PYTHON3
    select BR2_PACKAGE_PYTHON_SERIAL
```

`DEMO` is the name set in `external.desc`. Pull extra Git repositories into the tree by adding `project` entries to a local manifest at `.repo/manifests/custom.xml`, then run `repo sync`.

### Keep your own copy

Ezurio archived the IG60 release repository (13.65.0.7 and earlier) on July 9, 2026; it is now read-only. Any product you maintain for years should not depend on it staying online. Mirror each repository in the manifest to your own Git server (`git clone --mirror`), point the manifest's `remote` at that server, and archive your `BR2_DL_DIR` download cache and the toolchain tarball. With those in place, you can rebuild an identical image offline.

### Day-to-day workflow

1. Edit source files on the build host with your usual editor; changes appear inside the container instantly.
2. Run `~/ig60/ig60-shell.sh`, then `cd /work/ig60_13.65.0.7`.
3. Rebuild with `make -C som-external/ ig60ll VERSION=13.65.0.7 BR2_SUMMIT_BUILD_VERSION=13.65.0.7` (or the target you need).
4. Type `exit`. The container is deleted; your source, output and cache remain.

A long build stops if you close the terminal. Start `tmux` on the build host first, then open the build shell inside it; you can detach and come back later.

### Container problems and fixes

| Symptom | Cause | Fix |
| --- | --- | --- |
| `hello-world` test fails | Podman not installed correctly | Reinstall `podman`; log out and back in |
| Podman asks which registry to use | Short image name | Use the full name, `docker.io/library/ubuntu:22.04` |
| `Permission denied` writing to `/work` | Folder owned by root, or `--userns=keep-id` missing | `sudo chown -R $USER: ~/ig60` and use the script in “Open a build shell” |
| `command not found` for a build tool | Tool missing from the image | Add the package to the Containerfile and rerun “Build the image (once)” |
| Files vanished after `exit` | Saved outside `/work` or `/dl` | Keep everything under `/work` |
| `mksdcard.sh` cannot find the SD card | Run inside the container | Run it on the build host (see “Run the build inside the container”) |
| Disk filling up | Old images and stopped containers | `podman system prune`; your `~/ig60` folders are not touched |
| Build very slow, or fails on file permissions (WSL2) | Source tree under `/mnt/c` on the Windows drive | Move `~/ig60` into the Ubuntu home folder (“Choose your build host”) |
| Build stops with `Killed` or out-of-memory errors | Too little RAM for WSL2 or the server | Raise `memory` in `.wslconfig`, or build one target at a time |
| Podman reports no subuid or subgid ranges | Rootless containers not set up for your account | `sudo usermod --add-subuids 100000-165535 --add-subgids 100000-165535 $USER`, then `podman system migrate` |
| SD card reader missing from `lsblk` (WSL2) | WSL2 has no USB access by default | Attach it with usbipd-win, or write the card on a Linux machine |
| Toolchain fails with `Exec format error` | Host is not x86-64 | Build on an x86-64 server or PC |
| `ig60ll` stops at `mkrodata.sh` with a `losetup` or `/dev/mapper/control` error | The encrypted /rodata step needs a loop device and dm-crypt, which rootless Podman cannot use | Build the NAND image with the IG60 Build Kit (Appendix A), then run `ig60 verify-rodata` |

## 7. First NAND install

The first NAND install puts your Summit Linux 13.65.0.7 image on the IG60's internal flash, replacing everything there: partition layout, bootloaders, and both the A and B copies of the operating system. It is the one update with no working copy to fall back to, so finish every preparation step before you start. Do it once per gateway: on a new unit, when converting a Greengrass-edition unit, or when first moving a unit to an image you built in section 6. After that, use the A/B updates in “Routine OS updates (A/B)” in section 5.

### What the install replaces

When the IG60 is running from an SD card, `fw_update` applies the `complete` collection, which repartitions and programs the entire NAND, sides a and b ([release notes](https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages/releases/tag/LRD-REL-13.65.0.7)).

| Replaced or erased | Not touched |
| --- | --- |
| U-Boot SPL and U-Boot | The BL654 Bluetooth module's firmware (section 5) |
| Kernel and root filesystem, sides a and b | The SD card you booted from |
| Everything saved on the gateway: network profiles, certificates, your apps and settings | The LTE modem's firmware |
| Device identity stored on the unit: Greengrass, EdgeIQ or AWS IoT certificates |  |

Treat the MAC addresses as lost too: set them after the install, from the label.

### Before you start

Work through this list for every gateway. Tick items off as you go.

**Images and files**

- [ ] SD image (`ig60llsd`) and NAND update package (`ig60ll.swu`) built from the **same** 13.65.0.7 source tree in section 6. The kernel and root filesystem are verified as a pair, so never mix files from different builds.
- [ ] SHA-256 checksum of `ig60ll.swu` recorded (`sha256sum ig60ll.swu`, or the `SHA256SUMS` file from Appendix A's `ig60 dist`).
- [ ] `ig60 verify-swu` reports OK for the `ig60ll.swu` you will install, and `ig60 verify-rodata` shows `update.pem` matching your certificate (Appendix A). From then on the gateway accepts updates only when signed with that key, so the key must be backed up.
- [ ] The SD image has booted on a test IG60 at least once, so you know the build works before it goes on NAND.

**Hardware on the bench**

- [ ] Steady 9–30 V DC power that will not be interrupted. A bench supply or UPS is best: losing power while the NAND is being written can leave a unit that only boots from SD.
- [ ] Serial console connected and working at 115200 baud (“What you need on your desk” in section 1). It is the only way to see progress and errors if the network is down.
- [ ] microSD card (2 GB or larger, industrial grade preferred) written with the SD image, and labelled with the release number. Keep it afterwards as recovery media.
- [ ] `ig60ll.swu` on a FAT32 USB stick, or on a web server the gateway can reach on eth1. From a WSL2 build host, use the USB stick (see “Choose your build host” in section 6).
- [ ] Antennas attached, if you will test Wi-Fi, Bluetooth or LTE afterwards.

**Information to save from the unit**

- [ ] Part number and the ELAN MAC address from the label. Photograph the label.
- [ ] If the unit still boots: its current MACs (`fw_printenv ethaddr eth1addr`) and its network profiles (`nmcli con show`).
- [ ] Anything on the gateway you need to keep (app data, configuration, certificates), copied off with `scp`.
- [ ] Any cloud identity the unit had: Greengrass thing name, EdgeIQ unique ID, AWS IoT thing name. You will provision it again afterwards (sections 8 and 9).

### Install procedure

1. **Write the SD card** on the build host: `sudo ./mksdcard.sh /dev/sdX` from `output/ig60llsd/images/` (see “Run the build inside the container” in section 6), or `ig60 flash-sd` from Appendix A.
2. **Put `ig60ll.swu` where the gateway can read it**: copy it to the USB stick, or serve it from the build host's NAND images folder with `python3 -m http.server 8000`.
3. **Boot from the SD card.** Connect the serial console and power, insert the SD card, then press the reset button. Watch the console: U-Boot starts, then Linux boots from the card. Log in.
4. **Insert the USB stick and check the file.** Summit Linux mounts USB storage under `/run/media/` (the release notes' example is `/run/media/sda1`). Compare the checksum with the one you recorded:

```bash
ls /run/media/
sha256sum /run/media/sda1/ig60ll.swu
```

5. **Install to NAND.** Running from SD, `fw_update` applies the `complete` collection automatically:

```bash
fw_update /run/media/sda1/ig60ll.swu
# or, from a web server:
fw_update http://<build-host>:8000/ig60ll.swu
```

Do not remove power, press reset or pull the USB stick until `fw_update` reports success and returns to the prompt.

6. **Boot from NAND.** Power off, remove the SD card and the USB stick, then power on. The console shows the unit starting from NAND.
7. **Program the MAC addresses.** Generic units ship without them, and a fresh install may not keep them. The label's ELAN MAC is `eth1addr`; `ethaddr` (eth0) is the label MAC plus 1. Using the release notes' example label `C0:EE:40:29:B3:86`:

```bash
fw_setenv eth1addr c0:ee:40:29:b3:86   # label MAC
fw_setenv ethaddr  c0:ee:40:29:b3:87   # label MAC + 1
reboot
```

8. **Finish setup**: change the root password and create a network profile (“Get a shell” in section 4), then provision any cloud identity again (sections 8 and 9).

### Verify the install

| Check | Command | Expected |
| --- | --- | --- |
| Running from NAND, card removed | `lsblk` | No SD card (typically `mmcblk0`) listed |
| Active side | `fw_printenv bootside` | `a` or `b` |
| MAC addresses | `fw_printenv ethaddr eth1addr` and `ip link` | eth1 = label MAC, eth0 = label MAC + 1 |
| Network | `nmcli dev status` | eth1 connected after you create a profile |
| Built-in Bluetooth | `ls /sys/class/bluetooth` | `hci0` |
| BL654 module | `AT I 0` over `/dev/ttyS2` (“Talk to Bluetooth devices from Python” in section 4) | A reply, once autorun is stopped |
| Your application | `systemctl status <your-service>` | `active (running)` |
| A/B updates work | Run `fw_update` again with the same `ig60ll.swu`, then reboot | `fw_printenv bootside` shows the other side |

The last check proves routine updates will work in the field before the unit leaves the bench.

### If something goes wrong

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| `fw_update` fails before writing | Wrong path, damaged file, or `.swu` from a different build | Check the path and checksum; the NAND has not been changed yet |
| Power lost or reset pressed during the install | NAND partly written | Boot from the SD card again and rerun step 5; `complete` rewrites everything |
| Unit does not boot after removing the card | Bad image or failed write | Read the serial console log, boot from SD, rerun step 5. If it fails again, test with Ezurio's prebuilt release images to tell a build problem from a hardware one |
| No network after the install | Fresh images ship without an Ethernet profile | Create one from the serial console (“Get a shell” in section 4) |
| Two gateways share a MAC address | MACs not programmed | Step 7, using each unit's own label |
| Device shows offline in Greengrass, EdgeIQ or AWS IoT | Its identity was erased | Provision it again (sections 8 and 9) |

## 8. AWS IoT Greengrass V2

Greengrass V2 turns the IG60 into a managed edge device. You package your Python app as a Greengrass **component**, AWS installs and updates it on the gateway, and the app publishes data to AWS IoT Core through the Greengrass runtime. Current Summit Linux supports Greengrass V2 and Java, with one constraint: because the NAND is only 512 MB, Java and Greengrass must live on an SD card while the IG60 boots from NAND ([release notes](https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages/releases/tag/LRD-REL-13.65.0.7)). Ezurio's FAQ adds that its V2 support involves integrating Canvas Device Manager and EdgeIQ, offered to high-volume customers ([FAQ](https://www.ezurio.com/support/faqs/does-ig60-support-greengrass-v2)). Treat the steps below as AWS's standard Linux installation, and confirm production support with Ezurio.

### Overview

Greengrass V2 is AWS software that runs on the gateway and is managed from the AWS cloud. Everything on the device is a component, and the cloud tells the device which components to run through a deployment.

&#91;embedded content: Greengrass V2 on the IG60 · component, nucleus, AWS services\]

Your code never talks to AWS directly: it hands messages to the nucleus over IPC, and the nucleus holds the connection, the credentials and the update channel.

| Concept | What it is | On the IG60 |
| --- | --- | --- |
| Core device | A device running the Greengrass Core software, registered as an AWS IoT "thing" | The IG60 itself |
| Nucleus | The Greengrass runtime: it installs, starts, stops and updates components | Runs from the SD card |
| Component | A software module: a recipe plus its artifacts | Your Python app, or AWS-provided ones such as the log manager |
| Recipe | A YAML or JSON file naming the component, its version, how to run it, its default settings and its permissions | `com.example.IG60Telemetry-1.0.0.yaml` in the example below |
| Artifact | The files a recipe runs (scripts, binaries), stored in Amazon S3 for cloud deployments | `telemetry.py` |
| Deployment | A cloud instruction: install these component versions, with this configuration, on this device or thing group | How you roll out and update apps |
| Thing group | A named set of devices that receive the same deployment | Your IG60 fleet |
| IPC | The local API components use to talk to the nucleus: publish to AWS IoT Core, local publish/subscribe, read configuration | `publish_to_iot_core()` in the example |

There are two Greengrass runtimes. Both run the same components and use the same cloud APIs.

|  | Greengrass nucleus (Java) | Greengrass nucleus lite |
| --- | --- | --- |
| Written in | Java; needs a Java runtime (JRE) 8 or later | C; no language runtime needed |
| Footprint | At least 96 MB RAM and 256 MB disk for the core software alone | Under 15 MB RAM, 5 MB storage |
| Other requirements | glibc 2.25 or later, `sudo`, `/tmp` mounted with exec; Armv7l (the IG60's CPU type) is officially supported | Linux with systemd |
| Lambda functions | Supported | Not supported |
| On the IG60 | The path Ezurio's release notes describe (Java on SD) | Not covered by Ezurio's documentation; worth evaluating, given the IG60's 256 MB RAM |

Sources: [nucleus requirements](https://docs.aws.amazon.com/greengrass/v2/developerguide/greengrass-nucleus-component.html), [nucleus lite](https://docs.aws.amazon.com/greengrass/v2/developerguide/greengrass-nucleus-lite-component.html).

### What Greengrass does on the IG60

- **Sensor-to-cloud gateway.** A component reads Bluetooth sensors (see “Talk to Bluetooth devices from Python” in section 4) and publishes readings to AWS IoT Core over MQTT.
- **App updates without reflashing.** Ship a new component version from the cloud to one IG60 or the whole fleet. If a deployment fails, Greengrass rolls the device back to the previous versions by default.
- **Remote configuration.** Change settings such as a reporting interval through a deployment, with no new code.
- **Offline buffering.** When the uplink drops, the nucleus queues outgoing MQTT messages in a spooler (2.5 MB in memory by default; a disk spooler is available).
- **Fleet monitoring.** Each core device reports its status and component health to the Greengrass console, and the log manager component can upload logs to CloudWatch.
- **Splitting an app into parts.** Components can talk to each other through local publish/subscribe, for example a BLE scanner component feeding an uploader component.

Greengrass manages **applications**, not the operating system. Summit Linux, the bootloaders and the BL654 firmware are still updated as described in section 5.

### Get Greengrass V2 onto the IG60

**Where Java comes from.** The Greengrass nucleus is a Java program. To fit OpenJDK on the 512 MB NAND, Ezurio's summit-openjdk-ggv2 option (`BR2_SUMMIT_OPENJDK_GGV2`, turned on by the build kit's `greengrass` profile) moves Java's large `modules` file out of the NAND root filesystem during the build. In its place the image has a symbolic link, `/usr/lib/jvm/lib/modules` → `/run/media/mmcblk0p1/jdk/lib/modules`, which points at the first partition of the SD card. The real file is packed as `openjdk.tar.gz` (holding `jdk/lib/modules`) inside the release tarball `ig60ll-summit-13.65.0.7.tar.bz2`. It is **not** inside `ig60ll.swu`, so keep the whole release tarball, not just the update package. Until the file is on the SD card, Java on the gateway cannot start.

To put it in place, copy `openjdk.tar.gz` to the gateway (for example with `scp`), then on the gateway unpack it at the top of the SD card's first partition and check Java:

```bash
# on the build host
tar -xjf ig60ll-summit-13.65.0.7.tar.bz2 openjdk.tar.gz
scp openjdk.tar.gz root@<gateway-ip>:/tmp/

# on the gateway
mount | grep mmcblk0p1                       # must show /run/media/mmcblk0p1
tar -xzf /tmp/openjdk.tar.gz -C /run/media/mmcblk0p1
ls -l /usr/lib/jvm/lib/modules               # the link now resolves
java -version
```

The SD card must stay inserted, and its first partition must be the one mounted at `/run/media/mmcblk0p1`: the link is fixed in the image. Use the same card for the Greengrass files below.

1. Run Summit Linux from NAND (see section 7) and insert an SD card for Greengrass. Run `mount` to check that its first partition is mounted at /run/media/mmcblk0p1. The Java link in the image points there (see “Where Java comes from” above), so keep Greengrass on the same partition; the examples use `/run/media/mmcblk0p1`.
2. Check that the image has what the Java nucleus needs. Anything missing is added in Buildroot (see “Change the configuration” in section 6).

```bash
java -version                      # JRE 8 or later
ldd --version | head -1            # glibc 2.25 or later
which sudo useradd groupadd        # needed by the installer
mount | grep ' /tmp '              # /tmp must not be mounted noexec
python3 -c "import awsiot.greengrasscoreipc.clientv2" && echo "IPC SDK OK"
```

3. On your workstation, download the installer from `https://d2s8p88vqu9w66.cloudfront.net/releases/greengrass-nucleus-latest.zip`, unzip it, and copy the `GreengrassInstaller` folder to the SD card.
4. On the IG60, export temporary AWS credentials that are allowed to provision Greengrass devices, then run the installer with its root folder on the SD card:

```bash
sudo -E java -Droot="/run/media/mmcblk0p1/greengrass/v2" -Dlog.store=FILE \
  -jar /run/media/mmcblk0p1/GreengrassInstaller/lib/Greengrass.jar \
  --aws-region us-east-1 \
  --thing-name IG60-001 \
  --thing-group-name IG60-Fleet \
  --component-default-user ggc_user:ggc_group \
  --provision true \
  --setup-system-service true \
  --deploy-dev-tools true
```

`--provision true` creates the AWS IoT thing, its certificate and policies. `--deploy-dev-tools true` adds the Greengrass CLI for local testing. After installing, unset the AWS credentials: from now on the IG60 authenticates with its own X.509 certificate. The device appears in the AWS console under *IoT Greengrass → Core devices*.

### Your Python component, from code to fleet

A Greengrass app has two halves. The **image** carries the runtime and the Python modules your code imports; the **component** (your code and its recipe) is deployed by Greengrass and is never baked into the image. That split is what lets you update the app without reflashing.

1. **Image, once (platform owner).** Set `PROFILES="base greengrass"` in the build kit's `kit.conf` (Appendix A). The profile adds Java, `sudo`, the Java split onto the SD card, and the AWS IoT Device SDK for Python (`BR2_PACKAGE_PYTHON_AWSIOTSDK`, which provides `awsiot.greengrasscoreipc`). Add any other module your code imports with `ig60 add-python <name>` (`ig60 search <word>` if unsure), then build, check and install the image (section 7, or an A/B update from section 5).
2. **Gateway, once per unit.** Put Java's `modules` file on the SD card and install the nucleus, as in “Get Greengrass V2 onto the IG60” above.
3. **Write the component** on your PC in this layout, which `greengrass-cli` expects:

```text
~/gg/
  recipes/com.example.MyApp-1.0.0.yaml
  artifacts/com.example.MyApp/1.0.0/main.py
```

4. **Test it on one gateway.** Copy the folder over (`scp -r ~/gg root@<gateway-ip>:~/`), deploy it locally with `greengrass-cli deployment create`, and watch its log, as in the example below.
5. **Release it.** Upload the artifact to S3, register the component version and deploy it to the thing group (“Manage the fleet” below).
6. **Update it.** Raise `ComponentVersion`, put the new artifact under the new version's folder, and repeat steps 4 and 5. If a deployment fails, Greengrass rolls the device back to the previous version.

Import only the standard library and modules that are in the image. Do not install packages from the recipe with `pip`: it may not be on the gateway, and it cannot build compiled packages such as `awscrt`. When new code needs a new module, add it with `ig60 add-python`, rebuild, and roll the image out with `fw_update` **before** you deploy the component version that uses it.

### Example: publish IG60 data through Greengrass

This component publishes basic gateway health every 30 seconds to the topic `ig60/<thing name>/telemetry`. Replace the readings with your Bluetooth sensor data once it works.

**The recipe** (`~/gg/recipes/com.example.IG60Telemetry-1.0.0.yaml`) names the component, sets a default interval, and grants permission to publish only to this device's own topic:

```yaml
---
RecipeFormatVersion: '2020-01-25'
ComponentName: com.example.IG60Telemetry
ComponentVersion: '1.0.0'
ComponentDescription: Publishes IG60 gateway telemetry to AWS IoT Core.
ComponentPublisher: Example Corp
ComponentConfiguration:
  DefaultConfiguration:
    intervalSeconds: 30
    accessControl:
      aws.greengrass.ipc.mqttproxy:
        com.example.IG60Telemetry:mqttproxy:1:
          policyDescription: Publish this device's telemetry only.
          operations:
            - aws.greengrass#PublishToIoTCore
          resources:
            - ig60/{iot:thingName}/telemetry
Manifests:
  - Platform:
      os: linux
    Lifecycle:
      Run: python3 -u {artifacts:path}/telemetry.py {configuration:/intervalSeconds}
```

`{iot:thingName}` inside `accessControl` needs nucleus 2.6.0 or later with `interpolateComponentConfiguration` set to `true` in the nucleus configuration.

**The code** (`~/gg/artifacts/com.example.IG60Telemetry/1.0.0/telemetry.py`) uses the Greengrass IPC client, which needs AWS IoT Device SDK for Python v2 version 1.5.4 or later:

```python
#!/usr/bin/env python3
"""IG60 telemetry component: publishes gateway health through Greengrass IPC."""
import json
import os
import sys
import time

import awsiot.greengrasscoreipc.clientv2 as clientV2

THING = os.environ["AWS_IOT_THING_NAME"]          # set by Greengrass
TOPIC = f"ig60/{THING}/telemetry"
INTERVAL = int(sys.argv[1]) if len(sys.argv) > 1 else 30


def uptime_s():
    with open("/proc/uptime") as f:
        return float(f.read().split()[0])


def mem_available_kb():
    with open("/proc/meminfo") as f:
        for line in f:
            if line.startswith("MemAvailable:"):
                return int(line.split()[1])
    return None


ipc = clientV2.GreengrassCoreIPCClientV2()
try:
    while True:
        msg = {
            "thing": THING,
            "ts": int(time.time()),
            "uptime_s": uptime_s(),
            "load1": os.getloadavg()[0],
            "mem_available_kb": mem_available_kb(),
        }
        ipc.publish_to_iot_core(topic_name=TOPIC, qos="1", payload=json.dumps(msg))
        print(f"published to {TOPIC}: {msg}", flush=True)
        time.sleep(INTERVAL)
finally:
    ipc.close()
```

**Test it on the IG60** with a local deployment, before involving the cloud:

```bash
GG=/run/media/mmcblk0p1/greengrass/v2
sudo $GG/bin/greengrass-cli deployment create \
  --recipeDir ~/gg/recipes --artifactDir ~/gg/artifacts \
  --merge "com.example.IG60Telemetry=1.0.0"
sudo $GG/bin/greengrass-cli component list             # state should be RUNNING
sudo tail -f $GG/logs/com.example.IG60Telemetry.log    # the print() output
```

**See the data arrive:** in the AWS console, open *AWS IoT → MQTT test client* and subscribe to `ig60/+/telemetry`. A JSON message should appear every 30 seconds.

### Manage the IG60 through Greengrass

Once the component works locally, publish it to the cloud and let Greengrass manage it.

1. **Upload the artifact and register the component.** Add an `Artifacts` entry to the recipe's manifest pointing at S3, then create the component version:

```yaml
    Artifacts:
      - URI: s3://<your-bucket>/com.example.IG60Telemetry/1.0.0/telemetry.py
```

```bash
aws s3 cp telemetry.py s3://<your-bucket>/com.example.IG60Telemetry/1.0.0/telemetry.py
aws greengrassv2 create-component-version \
  --inline-recipe fileb://com.example.IG60Telemetry-1.0.0.yaml
```

The device's token exchange role must allow `s3:GetObject` on that bucket, or the download fails.

2. **Deploy to the fleet,** here with a 60-second interval instead of the default 30:

```bash
aws greengrassv2 create-deployment \
  --target-arn arn:aws:iot:<region>:<account-id>:thinggroup/IG60-Fleet \
  --deployment-name ig60-telemetry \
  --components '{"com.example.IG60Telemetry": {"componentVersion": "1.0.0",
      "configurationUpdate": {"merge": "{\"intervalSeconds\": 60}"}}}'
```

Every IG60 in the `IG60-Fleet` thing group, including ones added later, receives the component.

| Task | How |
| --- | --- |
| Roll out a new app version | Register version 1.0.1, then revise the deployment to use it. A failed update rolls back by default. |
| Change settings, no new code | Revise the deployment with a new `configurationUpdate` merge. |
| Check device health | *Core devices* page in the console, or `aws greengrassv2 get-core-device --core-device-thing-name IG60-001` and `aws greengrassv2 list-installed-components --core-device-thing-name IG60-001` |
| Read logs remotely | Deploy the AWS-provided `aws.greengrass.LogManager` component to upload logs to CloudWatch Logs. |
| Cap memory use | Set the nucleus `jvmOptions` (AWS's example uses `-Xmx64m`) and per-component `systemResourceLimits`. |
| Update Greengrass itself | Deploy a newer `aws.greengrass.Nucleus` version. Pin component versions in every deployment: AWS warns that unpinned dependencies can update, and a nucleus update restarts the device's Greengrass software. |
| Remove an app | Revise the deployment without that component. |
| Debug on the device | `greengrass-cli component list`, `greengrass-cli component restart --names com.example.IG60Telemetry`, and the logs under `$GG/logs/`. |

### Watch-outs on a 256 MB gateway

- The Java nucleus needs at least 96 MB RAM before your own components run. Check headroom with `free -m` under load, cap the Java heap with `jvmOptions`, and consider nucleus lite if your image uses systemd.
- Keep everything Greengrass writes (root folder, component store, logs) on the SD card. Use an industrial-grade card, since the NAND cannot hold it.
- TLS to AWS fails if the clock is wrong. Make sure the IG60 syncs time (NTP) before Greengrass starts.
- The memory spooler is lost on power loss. For long offline periods, deploy the disk spooler.

## 9. Remote management of the IG60

Four platforms can manage an IG60 in the field. Canvas Device Manager and EdgeIQ manage the **gateway** (health, configuration, software packages). AWS IoT Core and Greengrass manage **devices and applications** inside your own AWS account. They are not exclusive: a common pattern is EdgeIQ or Canvas for the gateway itself, and Greengrass for the apps on it.

### Overview of the options

|  | Canvas Device Manager | EdgeIQ | AWS IoT Core (device management) | AWS IoT Greengrass V2 |
| --- | --- | --- | --- | --- |
| Provided by | Ezurio | EdgeIQ (Ezurio partner) | AWS | AWS |
| What it is | Ezurio's device management service for its gateways and sensors, powered by EdgeIQ | The device management platform under Canvas; also sold directly | Device management services built into your AWS account | Edge runtime that deploys and runs app components |
| Agent on the IG60 | EdgeIQ agent, supported by Summit Linux | EdgeIQ agent (EdgeIQ now calls it Coda) | AWS IoT Device Client, or your own code using the AWS IoT Device SDK | Greengrass nucleus on the SD card |
| Transport | MQTT over TLS to EdgeIQ | MQTT over TLS, port 443 | MQTT over TLS with an X.509 device certificate | MQTT over TLS plus HTTPS for downloads |
| Best for | Ezurio-supported fleet operations with the least integration work | The same capabilities, if you contract with EdgeIQ directly | Teams already on AWS who want full control | Deploying and updating application code |
| Main limitation | Ezurio-managed offering; confirm availability for an NRND product | Separate subscription and portal | You build or port the device agent | Manages apps, not the OS; heavy on 256 MB RAM |

### Canvas Device Manager

**What it does.** Canvas Device Manager is Ezurio's platform for configuring and maintaining fleets of Ezurio devices, **powered by EdgeIQ**. Ezurio launched it in May 2023 with the IG60-BL654 (including the LTE model) among the first supported products ([announcement](https://ezurio.com/resources/blog/now-available-canvas-device-manager), [product page](https://www.lairdconnect.com/canvas-device-manager)).

**Remote management features** (from Ezurio's product material):

- Fleet management: device groups, search and filtering, and the profile, software version and status of every device
- Zero-touch configuration and provisioning
- Monitoring and alerts: device wellness reports, connectivity status, logging
- Software management: batch configuration and software or firmware updates to a fleet
- Diagnostics and decommissioning

**How it is deployed.** Canvas is a hosted service that Ezurio provides; you get access through Ezurio rather than signing up on your own. On the IG60, it uses the same EdgeIQ agent described in the next subsection, so device setup follows the EdgeIQ steps. Ezurio's Greengrass V2 FAQ also ties official V2 support to integrating Canvas Device Manager and EdgeIQ, offered to high-volume customers ([FAQ](https://www.ezurio.com/support/faqs/does-ig60-support-greengrass-v2)).

**How it talks to and manages the IG60.** Through the EdgeIQ agent on the gateway, which holds an outbound encrypted MQTT connection to the platform. The portal sends commands (software packages, configuration, reboot) down that connection, and the agent reports heartbeats and status back up. No inbound ports need to be opened on the gateway's network.

The IG60 is NRND and the Canvas announcement dates from 2023. Before planning around Canvas, confirm with Ezurio that it is still offered for the IG60 and on what terms.

### EdgeIQ

**What it does.** EdgeIQ is a device operations (“DeviceOps”) platform. Its agent runs on Linux gateways and lets a web portal or API manage them. The IG60 is supported as the device type *LCI Sentrius IG60* ([Ezurio EdgeIQ guide](https://lairdcp.github.io/guides/device-management-docs/1.0/Create_Devices_EdgeIQ.html)).

**How it is deployed on the IG60.**

1. Summit Linux includes support for provisioning the EdgeIQ runtime ([release notes](https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages/releases/tag/LRD-REL-13.65.0.7)). Make sure it is enabled in your image, and connect the IG60 to the internet.
2. In the EdgeIQ portal, choose *Devices → + Create Device*. Set the device type to *LCI Sentrius IG60*. Set the **unique ID** to the IG60's eth1 MAC address in **lowercase**: this is how the gateway's agent is matched to its portal record.
3. Set local and forwarded log levels, tags, location and the **heartbeat** contents and interval.
4. For many gateways, upload a CSV file instead of creating them one by one.

Once the gateway checks in, it shows a green *online* status and is manageable.

**Remote management features.** EdgeIQ describes management in terms of device “abilities” ([EdgeIQ docs](https://dev.edgeiq.io/docs/device-type-abilities)). Those relevant to a Linux gateway include:

| Ability | What it lets you do |
| --- | --- |
| Software Update | Push a software package: files plus an executable script that runs on the gateway |
| File Transfer | Upload files to, or download files from, the gateway |
| Send Config | Make the gateway download its configuration from EdgeIQ |
| Reboot / Reset | Restart the gateway, or factory-reset it |
| Log Level | Change logging on the device; forward logs to the portal |
| Prompt Heartbeat | Ask for a status report on demand |
| Update Edge | Update the EdgeIQ agent itself |
| AWS IoT & Greengrass | Integration with AWS IoT Core and Greengrass V1/V2 |

**How it talks to and manages the IG60.** The agent connects out to EdgeIQ's MQTT broker over TLS on port 443 ([EdgeIQ MQTT docs](https://dev.edgeiq.io/docs/connecting-devices-via-mqtt)). It sends heartbeats on the period you set; one missed heartbeat marks the device *At Risk*, and more than three mark it *Offline*. Commands travel down the same connection.

**Example: run a command on the gateway.** Ezurio's guide updates Greengrass on an IG60 this way ([guide](https://lairdcp.github.io/guides/device-management-docs/1.0/Update_GG_Core_EdgeIQ.html)), and the same pattern works for any shell task:

1. *DeviceOps → Software → Create Package.* Give it a name, paste a shell script into **Executable Script**, choose device type *LCI Sentrius IG60*, and optionally upload files.
2. *DeviceOps → Devices*, select the IG60, click **Command → Update Software**, pick the package and send it.

The agent downloads the package and runs the script on the gateway. A script that calls `fw_update` with a URL to an `.swu` file is one way to roll out a Summit Linux update this way (see “Routine OS updates (A/B)” in section 5); test it on one unit first.

### AWS IoT Core

**What it does.** AWS IoT Core is AWS's managed MQTT service. Its device management services work on any device registered as an AWS IoT “thing”, with or without Greengrass:

| Service | What it lets you do |
| --- | --- |
| Jobs | Send a job (a JSON document describing remote actions) to one device or a thing group, and track per-device progress |
| Device Shadow | Keep a cloud copy of each device's desired and reported state, for configuration that survives disconnects |
| Secure Tunneling | Open an SSH session to a gateway behind a firewall, with no inbound ports |
| Fleet Provisioning | Have devices exchange a shared claim certificate for their own certificate on first boot |
| Fleet Indexing / Fleet Hub | Search the fleet by state or attribute, and view fleet dashboards |
| Device Defender | Collect security metrics and alert on unusual behaviour |

**How it is deployed on the IG60.** Two choices:

- **AWS IoT Device Client.** AWS's open-source agent, written in C++, with ready-made modules for Jobs, Secure Tunneling, Device Defender, Fleet Provisioning and Named Shadows. It supports armv7l and needs CMake 3.10+, a C++11 compiler and OpenSSL 3.0 or later ([GitHub](https://github.com/awslabs/aws-iot-device-client)). Cross-compile it for the IG60 as a br2-external package (see “Add your own files and apps” in section 6), or with the SDK toolchain (see “Other languages” in section 4).
- **Your own agent in Python.** The AWS IoT Device SDK for Python v2, already packaged in Summit Linux, includes clients for Jobs and Device Shadow. Use this if you only need one or two services.

Either way, register the IG60 as a thing with its own X.509 certificate, and attach an IoT policy that allows only the topics it needs.

**How it talks to and manages the IG60.** The agent keeps an MQTT connection open to your account's AWS IoT endpoint, authenticated by the device certificate. Jobs and shadow updates arrive on reserved MQTT topics; the agent acts on them and reports status back. Secure Tunneling opens its session on demand through the same agent.

**Example: a job that updates Summit Linux.** With the Device Client's Jobs feature, place a handler script on the gateway (for example `/opt/jobs/fw-update.sh` that calls `fw_update "$1"`), then send a job document such as:

```json
{
  "version": "1.0",
  "steps": [{
    "action": {
      "name": "Update Summit Linux",
      "type": "runHandler",
      "input": {
        "handler": "fw-update.sh",
        "args": ["https://<your-server>/ig60ll.swu"],
        "path": "/opt/jobs"
      },
      "runAsUser": "root"
    }
  }]
}
```

```bash
aws iot create-job --job-id ig60-os-13-65 \
  --targets arn:aws:iot:<region>:<account-id>:thinggroup/IG60-Fleet \
  --document file://fw-update-job.json
```

The console shows each IG60's job status as queued, in progress, succeeded or failed. Use a staged rollout configuration so a bad image stops after the first few failures.

### AWS IoT Greengrass V2

**What it does.** Greengrass deploys, runs and updates application components on the IG60, and reports their health. Section 8 covers it in full; this subsection places it among the management options.

**How it is deployed.** The Greengrass nucleus is installed on the SD card and registers the IG60 as a Greengrass core device (see “Get Greengrass V2 onto the IG60” in section 8).

**Remote management features.** Component deployments to thing groups with automatic rollback; remote configuration changes; component and device status in the console; log upload to CloudWatch with the log manager component; per-component memory and CPU limits; nucleus updates. AWS-provided components add more: Shadow manager syncs device shadows, and the Secure tunneling component enables remote SSH sessions without the separate Device Client.

**How it talks to and manages the IG60.** The nucleus holds one MQTT connection to AWS IoT Core over TLS, using the device certificate. It downloads recipes and artifacts over HTTPS (artifacts from Amazon S3). Greengrass builds on AWS IoT Core, so the IoT Core services above also apply to a Greengrass device.

**What it does not manage:** the operating system, bootloaders and BL654 firmware. For those, pair Greengrass with an AWS IoT job, an EdgeIQ software package, or the manual methods in section 5.

## 10. Troubleshooting, glossary and sources

### Common problems

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| No IP address on Ethernet; cannot SSH | Recent images have no default Ethernet profile | From the serial console: `nmcli con add type ethernet con-name eth-dhcp ifname eth1` |
| MAC address changes on every reboot | Generic units ship unprogrammed | `fw_setenv eth1addr <label MAC>` and `fw_setenv ethaddr <label MAC + 1>`, then reboot (section 7) |
| BL654 ignores commands on `/dev/ttyS2` | An `$autorun$` app is running | Run the GPIO sequence in “BL654: smartBASIC apps and firmware” (section 5) |
| BL654 firmware upload fails | Module not in interactive mode, or a non-IG60 firmware file | Stop autorun first; use only BL654IG `.uwf` files |
| `usb0` missing on an LTE model | Modem is powered off by default | `echo 0 > /sys/devices/platform/gpio/lte_on/value` |
| SoftAP clients drop every 30 minutes | Adaptive World Mode re-scans for the regulatory domain | Set the regulatory domain explicitly, or disable the `adaptive_ww` service, when hosting an AP |
| `ImportError` in Python | Module not in the image | Enable it in Buildroot (“Make it permanent” in section 4; “Change the configuration” in section 6) rather than hand-copying |
| Build fails on Ubuntu 24.04 | Host tools newer than the BSP expects | Build inside the Podman container (section 6), which `ig60` does for you on 24.04. On Ubuntu 22.04 no container is needed |
| `fw_update` fails with a signature error | The gateway runs a kit image with signed updates on, and the package is unsigned or signed with another key | Sign it with your key (`ig60 sign-swu`) and check with `ig60 verify-swu` (Appendix A) |

To check the Wi-Fi radio's driver, firmware version and country code: `cat /sys/class/ieee80211/phy0/device/lrd/info`.

### Glossary

| Term | Meaning |
| --- | --- |
| BSP | Board support package: everything needed to build Linux for one board |
| Buildroot | Make-based tool that builds a complete embedded Linux image from source |
| br2-external | A directory of your own Buildroot packages and configs, kept outside Ezurio's tree |
| FIT image | Signed container holding a kernel or bootloader plus its device tree |
| UBI | Linux layer that manages raw NAND as wear-levelled volumes |
| A/B (dual-copy) update | Two OS copies; updates write the idle copy, so a failure leaves the running one intact |
| SWUpdate / `.swu` | The update framework on the IG60, and its single-file update package |
| HCI | Host Controller Interface: the standard link between a Bluetooth chip and the host's Bluetooth stack |
| BlueZ | The Linux Bluetooth stack |
| smartBASIC | Ezurio's scripting language that runs on the BL654 itself |
| `.uwc` / `.uwf` | Compiled smartBASIC app / BL654 firmware image |
| NRND | Not Recommended for New Design: still sold, but new products should pick a successor |

### Sources

- [Ezurio: IG60-BL654 product page, specs and FAQ](https://www.ezurio.com/iot-devices/bluetooth-iot-devices/sentrius-ig60-bl654-and-ig60-bl654-lte-wireless-iot-gateway)
- [Ezurio: 60 Series SOM](https://www.ezurio.com/system-on-module/microchip/60-series-som-wifi-80211ac-and-bluetooth-51)
- [IG60 Summit Linux release 13.65.0.7 and reference guide](https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages/releases/tag/LRD-REL-13.65.0.7)
- [IG60 Summit Linux release repository (archived)](https://github.com/Ezurio/IG60-Summit-Linux-Release-Packages)
- [Working with smartBASIC on the IG60-BL654](https://lairdcp.github.io/guides/ig60-bl654-smartbasic-docs/1.0/smartbasic-ig60-bl654.html)
- [Enabling the HCI interface on the IG60's internal BL654](https://www.ezurio.com/documentation/enabling-hci-interface-on-the-ig60-s-internal-bl654-1)
- [Ezurio FAQ: building on the SOM60/IG60](https://ezurio.com/support/faqs/is-it-possible-to-build-software-packages-directly-on-som60-ig60)
- [Ezurio FAQ: Greengrass V2 on the IG60](https://www.ezurio.com/support/faqs/does-ig60-support-greengrass-v2)
- [AWS: Greengrass nucleus requirements](https://docs.aws.amazon.com/greengrass/v2/developerguide/greengrass-nucleus-component.html)
- [AWS: Greengrass nucleus lite](https://docs.aws.amazon.com/greengrass/v2/developerguide/greengrass-nucleus-lite-component.html)
- [AWS: Publish/subscribe AWS IoT Core MQTT messages (IPC)](https://docs.aws.amazon.com/greengrass/v2/developerguide/ipc-iot-core-mqtt.html)
- [Ezurio: Canvas Device Manager announcement](https://ezurio.com/resources/blog/now-available-canvas-device-manager)
- [Ezurio: Device Management with EdgeIQ (IG60 guide)](https://lairdcp.github.io/guides/device-management-docs/1.0/Create_Devices_EdgeIQ.html)
- [Ezurio: Update Greengrass Core via EdgeIQ](https://lairdcp.github.io/guides/device-management-docs/1.0/Update_GG_Core_EdgeIQ.html)
- [EdgeIQ: Device profile abilities](https://dev.edgeiq.io/docs/device-type-abilities)
- [EdgeIQ: Connecting devices via MQTT](https://dev.edgeiq.io/docs/connecting-devices-via-mqtt)
- [AWS IoT Device Client (GitHub)](https://github.com/awslabs/aws-iot-device-client)
- [AWS: Greengrass V1 end-of-support notice](https://docs.aws.amazon.com/greengrass/v1/developerguide/vpc-interface-endpoints.html)

## Appendix A. IG60 Build Kit

The IG60 Build Kit packages section 6 into one command, `ig60`, so that you can produce a custom IG60 operating system image without learning how operating systems are built. You tell the kit *what* you want on the gateway (Python modules, your app's files, Greengrass prerequisites); the kit handles the build environment (a container on Ubuntu 24.04, the host itself on 22.04), the source download, Buildroot and the image files.

It is written for developers who build Python or Greengrass V2 applications for the IG60. You need an Ubuntu 22.04 or 24.04 x86-64 build host (a server, a virtual machine, or WSL2 on Windows), an internet connection and about 50 GB of free disk. You do not need to know Buildroot, the kernel or containers.

### When you need the kit, and when you don't

| You want to... | Use |
| --- | --- |
| Try a Python script on one gateway | No kit needed: copy it over (see “Copy and run a script” in section 4) |
| Use a Python module the stock image lacks | Kit: `ig60 add-python` |
| Ship your app inside the image so every gateway is identical | Kit: `ig60 add-file` |
| Prepare gateways for Greengrass V2 | Kit: `greengrass` profile |
| Produce an update file (`.swu`) for a fleet | Kit: `ig60 build <release>`, then `ig60 dist <release>` |
| Change the kernel, bootloader or device tree | Not the kit: follow section 6 or ask the platform owner |

### What is in the kit

| File or folder | What it is | Do you edit it? |
| --- | --- | --- |
| `ig60` | The command you run | No |
| `kit.conf` | Where each Summit Linux release is downloaded from, active profiles, signed updates on or off (IG60\_SIGNED\_UPDATES), and an optional signing command for a KMS or HSM (IG60\_SIGN\_CMD) | Rarely: to add a profile or a new release |
| `packages.conf` | The extra packages you asked for | Through `ig60 add-python` / `add-package`, or by hand |
| `keys/` | Your update-signing certificate and key, and REST server certificates, used in place of Ezurio's development keys. Never stored in Git; `keys/README.md` explains each file | Platform owner only |
| `overlay/` | Files that will appear on the gateway, at the same path (for example `overlay/opt/myapp/app.py` becomes `/opt/myapp/app.py`) | Through `ig60 add-file`, or by hand |
| `profiles/base.conf` | Options applied to every build: Python 3 and pyserial | Platform owner only |
| `profiles/greengrass.conf` | Greengrass V2 prerequisites, including the AWS IoT Device SDK for Python: Ezurio's summit-openjdk-ggv2 option plus `sudo` and a Java runtime | Platform owner only |
| `profiles/ccache.conf` | Compiler cache: rebuilds of code already compiled once are much faster. On by default (`PROFILES="base ccache"`) | Platform owner only |
| `Containerfile` | Recipe for the Ubuntu 22.04 build container (24.04 hosts only) | Platform owner only |
| `scripts/build-packages.txt` | Packages the build needs (used by the container and by native 22.04 setup) | Platform owner only |
| `scripts/kit-build.sh` | Build steps (inside the container on 24.04, on the host on 22.04) | Platform owner only |
| `scripts/mkrodata-user.sh`, `scripts/xts-encrypt.py`, `scripts/bin/sudo` | Rootless stand-in for Ezurio's root-only `mkrodata.sh`: builds the NAND image's encrypted /rodata without a loop device or dm-crypt | Platform owner only, when a new release changes `mkrodata.sh` |
| `work/`, `dl/`, `dist/` | Created by the kit: source code, download cache, finished images | Never; not stored in Git |
| `ccache/` | Created by the kit: the compiler cache (up to 50 GB). Kept by `ig60 clean`; delete the folder to empty it | Never; not stored in Git |

### How the kit works

You never run Buildroot yourself, but knowing the order of events helps when something goes wrong.

1. **`ig60 setup`** prepares the build environment. On Ubuntu 24.04 it builds a container image holding Ubuntu 22.04 and the build tools (see section 6 for what a container is). On Ubuntu 22.04 it installs the same build tools on the host with `apt` (it asks for `sudo`) and builds natively, with no container.
2. **`ig60 fetch <release>`** downloads the Summit Linux source for the release you name (13.65.0.7 or 14.25.0.27) into `work/ig60_<release>/`. There is no default release, so `fetch`, `build` and `dist` always need one. `kit.conf` says which manifest repository each release comes from. Several releases can be fetched side by side; commands that need source use the only one fetched, or take `--release <release>`.
3. **`ig60 build <release>`**, the first time for each target, runs Ezurio's own build unchanged. This is the slow step (hours) and creates the standard configuration.
4. The kit then **adds your changes on top**: the options from the active profiles and `packages.conf`, and your `overlay/` folder (added alongside Ezurio's own overlay, not replacing it).
5. Buildroot checks dependencies and **rebuilds only what changed**. Later builds skip step 3 and usually take minutes, not hours.
6. **`ig60 dist <release>`** copies the finished images into a dated folder under `dist/` with a checksum file and a record of what was built.

Before building, the kit checks that every option you asked for exists in this Summit Linux release. After configuring, it warns if Buildroot dropped one because of a missing dependency.

`ig60 setup`, `ig60 fetch` and `ig60 build` also stop at once on a host that cannot build: one that is not x86-64, a 24.04 host without rootless Podman ids, or a WSL2 setup with the kit on the Windows drive. A host other than Ubuntu 22.04 or 24.04 gets a warning.

Two things the kit does for you that a hand-run build in section 6 does not. It passes the release number to Ezurio's build (`VERSION` and `BR2_SUMMIT_BUILD_VERSION`), so images are named `...-summit-<release>...` rather than `0.13.0.0`. And it builds the NAND image's encrypted `/rodata` without root. In release 13.65.0.7, Ezurio's `mkrodata.sh` needs a loop device and dm-crypt, so the kit catches that one call and runs `scripts/mkrodata-user.sh`, which follows the same steps and does the dm-crypt `aes-xts-plain64` encryption in Python; if that script changes, the kit stops with a message rather than guess. From release 14 on, Ezurio's script runs without root, so the kit instead hands your update certificate and REST server certificates to it as customer data.

It also secures the update path, which Ezurio's defaults leave open (their development keys, including the update-signing private key, ship in the public source, and their swupdate does not check signatures). With your keys in `keys/`, the kit builds your certificates into `/rodata`, turns on signature checking in the NAND image's swupdate, signs `ig60ll.swu` after each NAND build, and asks before building with any Ezurio development key that is still in use.

### Install the kit (one time)

1. **Ubuntu 24.04 only** (skip on 22.04, which builds natively): install Podman and confirm containers work:

```bash
sudo apt update && sudo apt install -y podman
podman run --rm docker.io/library/hello-world
```

2. Get the kit from your team's Git repository (or unzip `ig60-build-kit.zip`) into your home folder, then check the host: x86-64, Ubuntu 22.04 or 24.04, on 24.04 rootless Podman and, on WSL2, that the kit is not under /mnt/c:

```bash
cd ~/ig60-build-kit
./ig60 doctor
```

3. Prepare the build environment (on 22.04 this installs packages with `sudo`) and download the source:

```bash
./ig60 setup     # a few minutes
./ig60 fetch 14.25.0.27   # downloads about ten Git repositories
```

4. Optional: put the kit on your `PATH` so you can type `ig60` from anywhere: `mkdir -p ~/.local/bin && ln -s ~/ig60-build-kit/ig60 ~/.local/bin/ig60`. The examples below assume this.

### Everyday workflow

```bash
ig60 add-python paho-mqtt            # 1. say what you need
ig60 add-file ~/src/myapp /opt/myapp # 2. add your app
ig60 build 14.25.0.27                # 3. build SD and NAND images (signs ig60ll.swu)
ig60 verify-swu                      # 4. check the update package
ig60 dist 14.25.0.27                 # 5. collect the results
```

Run the first build in `tmux`, or leave the terminal open: closing it stops the build.

### Recipes

**Add a Python module.** Use the module's normal name; the kit translates it to Buildroot's option name and checks it exists.

```bash
ig60 add-python paho-mqtt     # adds BR2_PACKAGE_PYTHON_PAHO_MQTT
ig60 search mqtt              # not sure of the name? search
```

If a module is not packaged in this Summit Linux release, `add-python` says so and lists similar names. Unpackaged modules need a custom Buildroot package (see “Add your own files and apps” in section 6); ask the platform owner rather than copying `pip` downloads onto the gateway.

**Bake your Python app into the image and start it at boot.**

```bash
ig60 add-file ~/src/myapp /opt/myapp
ig60 add-file ~/src/myapp/myapp.service /etc/systemd/system/myapp.service
```

Use the unit file shown in “Make it permanent” in section 4. Check first that the image uses systemd: on a running gateway, `ps -p 1 -o comm=` must print `systemd`. Copying a unit file installs it but does not enable it; run `systemctl enable myapp` once on the gateway, or ask the platform owner to enable it in the image.

**Prepare an image for Greengrass V2.** Add the `greengrass` profile in `kit.conf`, then build:

```bash
PROFILES="base greengrass"
```

The profile adds `sudo` and the OpenJDK Java runtime, which the Greengrass nucleus needs, and turns on Ezurio's summit-openjdk-ggv2 option (BR2\_SUMMIT\_OPENJDK\_GGV2). That option splits Java's large 'modules' file out of the root filesystem during the build so it can live on the SD card, as section 8 requires. If this release lacks one of them, `ig60 build` stops with a clear message before building. Greengrass itself is still installed onto the SD card after flashing, as in “Get Greengrass V2 onto the IG60” in section 8. The split-out Java file arrives as openjdk.tar.gz inside the release tarball, not inside ig60ll.swu, so ig60 dist keeps the whole tarball. The profile also adds the AWS IoT Device SDK for Python (BR2\_PACKAGE\_PYTHON\_AWSIOTSDK), which Greengrass components use to talk to the nucleus. For the whole path from code to a deployed component, see “Your Python component, from code to fleet” in section 8.

**Put the image on a developer SD card.** Insert the card, find its name with `lsblk` (for example `/dev/sdb`), then:

```bash
ig60 flash-sd /dev/sdb
```

The kit refuses partitions and your computer's own disk, and makes you type the device name twice before erasing anything.

On WSL2, attach the card reader with usbipd-win first (see “Choose your build host” in section 6). If the card is not visible, `flash-sd` says so and tells you how to attach it.

**Install the image on a gateway's internal flash.** Follow section 7. For step 5 there, `ig60 serve` offers the newest `ig60ll.swu` over HTTP and prints its checksum and the exact `fw_update` command to run on the gateway. On WSL2, gateways usually cannot reach that server: `ig60 dist` prints the Windows path of the images, so copy `ig60ll.swu` to a USB stick from there instead.

**Ship an update to gateways.** After `ig60 dist <release>`, the update file is `dist/ig60-<release>-<date>/nand/ig60ll.swu`. Install it on one gateway with `fw_update` (see “Routine OS updates (A/B)” in section 5), then roll it out with one of the remote management options in section 9. Keep the whole `dist/` folder: `SHA256SUMS` proves which file you shipped, and `packages.conf` and `BUILD-INFO` record what was in it.

**Build a C/C++ SDK that matches your image.** `ig60 sdk` (after building the SD image). The tarball lands in the build output's `images/` folder.

**Start over cleanly.** `ig60 clean nand` (or `sd`) deletes that target's build output; the next build repeats the long first step. Do this after removing a package, because Buildroot does not uninstall packages from an existing build.

**Check a NAND image before installing it.** After `ig60 build <release> nand`, run:

```bash
ig60 verify-rodata
```

It takes the `/rodata` image out of the NAND root filesystem, opens it with the build host's real dm-crypt and the build key (it asks for your sudo password), and lists what is inside. Install the image only when it ends with `OK`. The key reaches `dmsetup` on standard input, so it never shows in the process list.

**Faster rebuilds.** The `ccache` profile is on by default. The first build after turning it on is no faster; later builds of the same code reuse the cached compiler output. The cache lives in `ccache/` and survives `ig60 clean`.

**Use your own keys and signed updates.** Put your keys in `keys/` (the platform owner does this once; `keys/README.md` lists the files). For a lab set:

```bash
ig60 keys-init "Your Company lab"   # update-signing key + certificate, REST server certificates
ig60 build 14.25.0.27 nand          # lists your keys, signs ig60ll.swu
ig60 verify-rodata                  # update.pem in /rodata matches keys/update_signing.crt
ig60 verify-swu                     # signed by your key, every image intact
```

Back up `keys/update_signing.key` offline: gateways built with its certificate accept updates only from it. For production, generate the keys on a secured machine or in an HSM, and set `IG60_SIGN_CMD` in `kit.conf` so signing happens there and the private key never sits on the build host.

If any Ezurio development key would still be used, `ig60 build` lists it and asks `Continue with Ezurio development keys? [y/N]`. Unattended builds stop unless you add `--allow-dev-keys`. One key always remains Ezurio's until production provisioning: `key-fs.bin`, which encrypts `/rodata`. It is written both into `/rodata` and into U-Boot's device tree, and changes only through Ezurio's secure-boot provisioning (`KEYS_DIR`, Microchip licence files, a customer secure-boot key). Answer `y` for lab and test builds.

### Command reference

| Command | What it does |
| --- | --- |
| `ig60 doctor` | Checks the host (x86-64, Ubuntu 22.04 or 24.04, and on WSL2 that the kit is not on the Windows drive). On 24.04 also rootless Podman ids, Podman and the build image; on 22.04 the installed build packages. Then the source and free disk space |
| `ig60 setup` | One time: on 24.04 builds the Ubuntu 22.04 build container; on 22.04 installs the build packages on the host |
| `ig60 fetch <release>` | Downloads the Summit Linux source for the named release, for example 14.25.0.27 |
| `ig60 add-python <name>` | Adds a packaged Python module, for example `paho-mqtt` |
| `ig60 add-package <OPTION>` | Adds any Buildroot option, for example `BR2_PACKAGE_HTOP` |
| `ig60 remove <name or OPTION>` | Removes a package you added (then clean and rebuild) |
| `ig60 add-file <source> <path>` | Copies a file or folder to that path on the gateway |
| `ig60 search <word>` | Lists Buildroot packages whose name contains the word |
| `ig60 list` | Shows release, profiles, your packages and added files |
| `ig60 build <release> [sd\|nand\|both]` | Builds images for the named release; default is both. Asks before using any Ezurio development key (--allow-dev-keys for unattended builds) and signs ig60ll.swu after a NAND build |
| `ig60 dist <release>` | Copies the named release's images to `dist/` with checksums and build info |
| `ig60 flash-sd <device>` | Writes the SD image to a card, with safety checks |
| `ig60 serve [port]` | Serves the newest `ig60ll.swu` over HTTP (default port 8000) and prints the checksum and the `fw_update` command to run on the gateway |
| `ig60 sdk [sd\|nand]` | Builds a C/C++ SDK matching your image |
| `ig60 verify-rodata [image] [key]` | Opens the NAND image's encrypted /rodata with the host's real dm-crypt (sudo) and checks it holds a valid SquashFS |
| `ig60 verify-swu [swu] [cert]` | Checks that `ig60ll.swu` is signed by your key and that every image matches its SHA-256 |
| `ig60 sign-swu` | Signs `ig60ll.swu` again (a NAND build does this for you) |
| `ig60 keys-init [name]` | Creates a lab key set in `keys/`; never overwrites existing keys |
| `ig60 shell` | Opens a shell in the build environment (inside the container on 24.04) |
| `ig60 menuconfig [sd\|nand]` | Advanced: Buildroot's menu. Changes are lost on clean; keep them with `add-package` |
| `ig60 clean [sd\|nand\|all]` | Deletes build output; `all` also deletes the source (downloads are kept) |

### Rules that keep builds repeatable

- Change the image only through the kit: `packages.conf`, `overlay/` and profiles. Never edit files under `work/`; they are replaced on the next fetch or clean.
- Commit `packages.conf` and `overlay/` to Git with your app. Anyone with the same kit version rebuilds the same image. The kit's `.gitignore` already excludes `work/`, `dl/` and `dist/`.
- Never put secrets (AWS keys, device certificates, Wi-Fi passwords) in `overlay/`: they would be identical on every gateway and readable by anyone with the image. Provision them per device.
- Never commit `keys/` (the kit's `.gitignore` excludes it) and never copy the update-signing key to a developer machine. Ship only packages that pass `ig60 verify-swu`.
- Test every new image on one gateway, from SD first, before shipping the `.swu` to a fleet.

### Troubleshooting

| Message or symptom | Cause | Fix |
| --- | --- | --- |
| `Build image missing. Run: ig60 setup` | Container image not built, or deleted by `podman system prune` | `ig60 setup` |
| `Source not fetched` | `ig60 fetch` not run for that release, or `ig60 clean all` | `ig60 fetch <release>` |
| `Several releases are fetched` | More than one `work/ig60_*` folder | Add `--release <release>` |
| `Option ... does not exist in release` | Typo, or package not in this Summit Linux release | `ig60 search <word>`; fix `packages.conf` or the profile |
| `Buildroot did not keep '...'` | A dependency of that package is not enabled | Ask the platform owner which option it needs, then `ig60 add-package` it |
| `No Buildroot package for Python module` | Module not packaged for Buildroot | Pick a listed alternative, or ask for a custom package |
| Build stopped when the terminal closed | The build runs in your terminal | Use `tmux`, then rerun `ig60 build <release>`; it resumes |
| Removed package still on the gateway | Buildroot does not uninstall | `ig60 clean <sd\|nand>`, then `ig60 build <release>` |
| Disk full | Build output, downloads and old `dist/` folders | Delete old `dist/` folders; `ig60 clean` a target you are not using |
| Container errors (permissions, registry) | Podman setup | See “Container problems and fixes” in section 6 |
| `This host is aarch64` (or another architecture) | Not an x86-64 machine; Ezurio's cross-compiler cannot run | Build on an x86-64 server or Windows PC |
| `The kit is on the Windows drive` | Kit under `/mnt/c` on WSL2 | Move it into your Ubuntu home folder with the `mv` command the message prints |
| `no subuid/subgid ranges` | Rootless Podman not set up for your account | Run the `usermod` command the message prints |
| `flash-sd` says the device is not found (WSL2) | Card reader not attached to WSL2 | Attach it with usbipd-win, or write the card on a Linux machine |
| `fw_update` cannot connect to `ig60 serve` | Building under WSL2, or a firewall on the server | Use a USB stick; on a server with a firewall, open the port (for example `sudo ufw allow 8000/tcp`) |
| `Ezurio's mkrodata.sh ... differs from the version the kit supports` | A new Summit Linux release changed Ezurio's /rodata script | Platform owner updates `scripts/mkrodata-user.sh` to match, rebuilds, and checks with `ig60 verify-rodata` |
| `verify-rodata` says the decrypted image has no SquashFS header | Wrong key, or a broken /rodata image | Do not install the image. Check the key path the command printed, rebuild, and ask the platform owner |
| `Not continuing without confirmation` | Unattended build would use an Ezurio development key | Add your keys to `keys/`, or rerun with `--allow-dev-keys` for a lab build |
| `Signature does NOT verify` or `Not signed` | Package signed with another key, not signed, or checked against the wrong certificate | Do not install. Run `ig60 sign-swu`, then `ig60 verify-swu`; check the key and certificate in `keys/` are a pair |
| `IG60_SIGN_CMD failed` | The KMS or HSM signing command returned an error | Check its credentials and that it writes a raw RSA SHA-256 signature to standard output |

### Maintaining the kit (platform owner)

- **Version it.** Keep the kit in its own Git repository and tag releases (for example `kit-13.65.0.7-1`). Developers record the kit tag next to their `packages.conf`.
- **Moving to a new Summit Linux release:** run `ig60 fetch <new release>` (add its manifest location to `kit_manifest_for` in `kit.conf` if it is not in the EZ-BSP repository), build it on a test machine with `ig60 build <new release>`, and check that every profile option still exists (the build checks this for you). Then tag a new kit version.
- **Pin the build environment.** For long-term builds, replace the `FROM` line in the `Containerfile` with an image digest (`ubuntu:22.04@sha256:...`) so that every rebuild uses identical tools.
- **Mirror the source.** Point `IG60_MANIFEST_URL_OVERRIDE` (and `IG60_MANIFEST_BRANCH_OVERRIDE`) at your own mirror of the Ezurio repositories, and archive `dl/`, so that builds keep working if upstream sites change (see “Keep your own copy” in section 6). This matters because Ezurio archived the IG60 release repository in July 2026.
- **Add a profile** for any option set your team reuses: create `profiles/<name>.conf` with one `BR2_...=y` line per option, and document it here.
- **Own the keys.** Generate production keys in an HSM or KMS, keep an offline backup of the update-signing key, and give the build host only the certificates plus `IG60_SIGN_CMD`. Agree with Ezurio how `key-fs.bin` and the secure-boot key are provisioned before the first production build; the signing and key security briefing lists the open questions.

## Appendix B. Inside the IG60: the software stack

An IG60 boots from the bottom up, and each layer is loaded and checked by the one below it, from the processor's boot ROM to your Python app. This appendix shows what lives where, what you can change, and which key protects each layer. Details are for Summit Linux 13.65.0.7 on the 256 MB IG60 (`som60x2` in Ezurio's update description).

&#91;embedded content: IG60 software stack · 8 layers, processor to apps\]

Read it from the bottom: each layer is loaded by the one beneath it, and everything from the root filesystem down is read-only on a running gateway.

### NAND flash layout

The 512 MB NAND chip is raw flash: it has bad blocks and wears out, so it is not used like a disk. It is split twice. First into **MTD partitions**, fixed regions the bootloaders read directly:

| Partition | Size | Holds |
| --- | --- | --- |
| `u-boot-spl` | 128 KiB | `boot.bin`, the first-stage loader the boot ROM reads |
| `u-boot` | 512 KiB | `u-boot.itb`, the full U-Boot |
| `u-boot-env-a`, `u-boot-env-b` | 128 KiB each | U-Boot settings such as `bootside`, kept twice for safety |
| `ubi` | 508 MiB | Everything else, managed by UBI |

Then **UBI**, a layer that spreads wear and hides bad blocks, divides the `ubi` partition into named volumes. The 13.65 layout:

| Volume | Size | Holds |
| --- | --- | --- |
| `kernel_a`, `kernel_b` | 12 MiB each | `kernel.itb` for side A and side B |
| `rootfs_a`, `rootfs_b` | 176 MiB each | The read-only root filesystem for each side |
| `rootfs_data_a`, `rootfs_data_b` | 20 MiB each | Writable data belonging to that side (`/data`) |
| `perm` | 67.2 MiB | Data that survives updates (`/perm`, the system journal) |

Summit Linux 12.x used a different layout, with separate `rodata` and `ig` (`/gg`) volumes. Moving a 12.x unit to 13.65 therefore needs the `complete` collection, which repartitions and wipes the NAND (section 7).

### Boot chain, A/B sides, kernel and root filesystem

1. **Boot ROM.** Code inside the SAMA5D36 reads `boot.bin` from `u-boot-spl`. On a unit provisioned for secure boot, the ROM first checks it with a customer key programmed into the processor (Ezurio's provisioning; see the signing and key security briefing).
2. **U-Boot SPL** is small enough to run from on-chip memory. It starts the DRAM, then loads and verifies U-Boot.
3. **U-Boot** reads `bootside` from its environment and picks side A (`kernel_a` + `rootfs_a`) or side B. It checks the kernel image's signature against a key built into U-Boot. Its device tree also carries the key that later opens `/rodata`, which it passes to the kernel.
4. **The kernel** (Linux 6.12) is `kernel.itb`, a FIT image holding the kernel and its device tree, signed together. It brings up UBI, the radios, device-mapper and the key ring used for `/rodata`.
5. **The root filesystem** is a read-only SquashFS, mounted through **dm-verity** (`/dev/dm-0`, named `vroot`). Every block is checked against a hash tree when read, so one changed byte makes the read fail. That is why a kernel and its root filesystem are always flashed together, and why nothing under `/` can be changed on a running gateway: apps go in through a build (the kit's overlay) or onto writable storage.
6. **`/rodata`** is a file inside the root filesystem, `/etc/rodata/rodata.img`. At boot `mount_rodata.service` attaches it to a loop device, opens it with dm-crypt (`aes-xts-plain64`) using the key from the kernel's key ring, and mounts the SquashFS inside at `/rodata`. It holds the REST server certificates and `update.pem`, the certificate gateways check updates against.

**A/B updates.** `fw_update` writes the side that is not running, then flips `bootside`. If the new side fails, the old side is still intact (section 5).

### Writable storage, services and your apps

Everything that changes at run time lives off the root filesystem:

| Mount | Backed by | Survives an A/B update? | Used for |
| --- | --- | --- | --- |
| `/data` | UBIFS on `rootfs_data_a` or `_b` | No: erased when that side is rewritten | Settings for the running image |
| `/perm` | UBIFS on `perm` | Yes (only `complete` wipes it) | System journal, persistent device data |
| `/var`, `/tmp`, `/run` | RAM (tmpfs) | No: gone at every reboot | Runtime files and logs, kept off the flash |
| `/run/media/mmcblk0p1` | SD card, dm-crypt (`sdcard`) + f2fs | Yes | Greengrass, Java's `modules` file (`jdk/`), swap |

Two choices keep the image inside 512 MB of NAND: bulky software (Java, Greengrass) goes on the SD card, and `/var` lives in RAM so logs do not wear the flash.

On top of that:

- **systemd** starts every service. `mount_rodata.service` runs early, and services that need `/rodata` wait for it.
- **swupdate**, behind `fw_update`, checks each update's hardware revision, collection (`main-a/b`, `full-a/b`, `complete`) and, in build-kit images, its signature against `/rodata/public/ssl/misc/update.pem`.
- **Networking and radios:** NetworkManager for Ethernet, Wi-Fi and LTE; BlueZ for the 88W8997's Bluetooth (`hci0`); the BL654 on a serial port, or as `hci1` with HCI firmware (sections 2 and 5).
- **Your apps:** Python apps baked into the root filesystem through the kit's overlay (Appendix A), and Greengrass components running under the Java nucleus on the SD card (section 8).

### How each layer is updated and protected

Each layer is only as trustworthy as the key that protects it. The build kit controls the update-signing key and the certificate in `/rodata`; the bottom three keys come from Ezurio's production provisioning.

| Layer | Updated by | Protected by | Key it depends on |
| --- | --- | --- | --- |
| U-Boot SPL, U-Boot | `full-a/b` or `complete` (rarely) | Secure boot in the processor's ROM | Customer key programmed into the processor (Ezurio provisioning) |
| Kernel + root filesystem | `main-a/b` through `fw_update` (routine) | Signed FIT image + dm-verity | Key built into U-Boot (named `dev` in stock builds) |
| `/rodata` | Ships inside the root filesystem | dm-crypt | `key-fs.bin`, also stored in U-Boot's device tree |
| The update package (`.swu`) | n/a | swupdate signature check (build-kit images) | Your update-signing key; its certificate is in `/rodata` |
| SD card | Your own provisioning | dm-crypt | Device key; source not yet traced |

In stock builds from Ezurio's public source, most of the keys in the last column are Ezurio's published development keys. Appendix A's “Use your own keys and signed updates” recipe replaces the ones the kit can; the signing and key security briefing covers the rest.
