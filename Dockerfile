FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

# Yocto Project 5.0 (Scarthgap) headless host dependencies + SDT/gen-machineconf/QEMU/wic tools
RUN apt-get update && apt-get install -y --no-install-recommends \
    gawk wget git diffstat unzip texinfo gcc g++ build-essential \
    chrpath socat cpio python3 python3-pexpect \
    xz-utils debianutils iputils-ping python3-git python3-jinja2 \
    python3-subunit python3-yaml zstd lz4 file locales \
    libncurses6 libtinfo6 libncurses-dev libstdc++6 zlib1g libssl-dev \
    libglib2.0-dev libpixman-1-dev libslirp-dev \
    device-tree-compiler bc bison flex pkg-config \
    parted mtools dosfstools \
    ca-certificates curl gosu tmux tree \
    && locale-gen en_US.UTF-8 \
    && rm -rf /var/lib/apt/lists/* \
    && (userdel -r ubuntu 2>/dev/null || userdel ubuntu || true) \
    && groupadd -g 1000 yocto \
    && useradd -m -u 1000 -g 1000 -s /bin/bash yocto

ENV LANG=en_US.UTF-8
ENV LC_ALL=en_US.UTF-8

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

WORKDIR /workdir
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["/bin/bash"]
