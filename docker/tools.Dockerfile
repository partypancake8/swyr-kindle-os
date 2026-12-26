# Native tools: filesystem, ARM emulation, readelf, ssh client.
FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends e2fsprogs qemu-user-static qemu-system-arm binutils-arm-linux-gnueabi file python3 u-boot-tools curl ca-certificates squashfs-tools make patch xz-utils bzip2 cpio dosfstools mtools fdisk dash busybox shellcheck openssh-client kmod unzip zip procps iproute2
