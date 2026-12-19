# NadbineOS ISO 构建容器（Debian 13 / trixie）
# 用于在非 Debian 主机（如 macOS）上构建 ISO
FROM debian:trixie-slim

ENV DEBIAN_FRONTEND=noninteractive \
    LC_ALL=C.UTF-8

# 目标架构由 docker build --platform 传入（amd64 / arm64）
ARG TARGETARCH

RUN apt-get update && apt-get install -y --no-install-recommends \
        live-build \
        debootstrap \
        xorriso \
        mtools \
        dosfstools \
        squashfs-tools \
        rsync \
        python3 \
        ca-certificates \
        curl \
        git \
    && if [ "$TARGETARCH" = "arm64" ]; then \
         apt-get install -y --no-install-recommends grub-efi-arm64-bin ; \
       else \
         apt-get install -y --no-install-recommends \
             isolinux syslinux-common syslinux-efi grub-efi-amd64-bin grub-pc-bin ; \
       fi \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build
CMD ["./build.sh"]
