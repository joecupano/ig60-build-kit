# IG60 Build Kit: Ubuntu 22.04 build container (used on Ubuntu 24.04 hosts; 22.04 hosts build natively)
# Build environment for Summit Linux
FROM docker.io/library/ubuntu:22.04

# The package list is shared with native Ubuntu 22.04 hosts. It includes the
# tools for the kit's rootless /rodata step (scripts/mkrodata-user.sh), which
# stands in for Ezurio's root-only mkrodata.sh: SquashFS plus AES-XTS in Python.
COPY scripts/build-packages.txt /tmp/build-packages.txt
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y \
    $(grep -v '^[[:space:]]*\(#\|$\)' /tmp/build-packages.txt) \
 && locale-gen en_US.UTF-8 \
 && rm -rf /var/lib/apt/lists/* /tmp/build-packages.txt

# Ezurio's scripts call sudo. The kit catches the mkrodata.sh call
# (scripts/bin/sudo); allow passwordless sudo inside the container for any
# other call, keeping the caller's PATH (Buildroot's host tools).
RUN printf '%s\n' \
      'Defaults !secure_path' \
      'ALL ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/ig60-kit \
 && chmod 0440 /etc/sudoers.d/ig60-kit

ENV LANG=en_US.UTF-8
