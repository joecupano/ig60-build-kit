# IG60 Build Kit: Ubuntu 22.04 build environment for Summit Linux
FROM docker.io/library/ubuntu:22.04

RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y \
    build-essential git repo python3 python3-setuptools python3-pyelftools \
    swig libncurses-dev libssl-dev libelf-dev flex bison bc cpio rsync \
    unzip wget file device-tree-compiler locales ca-certificates sudo \
 && locale-gen en_US.UTF-8 \
 && rm -rf /var/lib/apt/lists/*

# Tools for the kit's rootless /rodata step (scripts/mkrodata-user.sh), which
# stands in for Ezurio's root-only mkrodata.sh: SquashFS plus AES-XTS in
# Python. Kept in their own layer so adding a tool here does not repeat the
# big install above.
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y \
    squashfs-tools python3-cryptography \
 && rm -rf /var/lib/apt/lists/*

# Ezurio's scripts call sudo. The kit catches the mkrodata.sh call
# (scripts/bin/sudo); allow passwordless sudo inside the container for any
# other call, keeping the caller's PATH (Buildroot's host tools).
RUN printf '%s\n' \
      'Defaults !secure_path' \
      'ALL ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/ig60-kit \
 && chmod 0440 /etc/sudoers.d/ig60-kit

ENV LANG=en_US.UTF-8
