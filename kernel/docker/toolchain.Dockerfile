# Cross compiler for the kernel and u-boot, built from source: the exact GCC
# release the stock 5.6.1.1 kernel was compiled with (Linaro 4.5-2011.05-0),
# C only, no libc. Build context: /Users/owner/kindle-build/kernel/dl
FROM debian:bookworm-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends gcc g++ make libc6-dev bison flex texinfo m4 gawk file bzip2 xz-utils libgmp-dev libmpfr-dev libmpc-dev zlib1g-dev perl python3 autotools-dev
COPY binutils-2.21.1a.tar.bz2 gcc-linaro-4.5-2011.05-0.tar.bz2 /src/
WORKDIR /src
RUN echo "cdecfa69f02aa7b05fbcdf678e33137151f361313b2f3e48aba925f64eabf654  binutils-2.21.1a.tar.bz2" | sha256sum -c && \
    echo "8be065d59b79effadb3772074c06781bff6fa533683a9c248c91a9bb82d5f231  gcc-linaro-4.5-2011.05-0.tar.bz2" | sha256sum -c && \
    tar xjf binutils-2.21.1a.tar.bz2 && tar xjf gcc-linaro-4.5-2011.05-0.tar.bz2
# the 2011 scripts do not know arm64 hosts
RUN for d in binutils-2.21.1 gcc-linaro-4.5-2011.05-0; do cp /usr/share/misc/config.guess /usr/share/misc/config.sub $d/; done
# -fno-strict-aliasing -fwrapv: 2011 compiler code is not clean by today's rules
ENV CFLAGS="-O2 -std=gnu89 -fcommon -fno-strict-aliasing -fwrapv -w" MAKEINFO=missing
RUN mkdir b && cd b && ../binutils-2.21.1/configure --target=arm-linux-gnueabi --prefix=/opt/cross --disable-nls --disable-werror --disable-gdb && \
    make -j8 MAKEINFO=true && make install MAKEINFO=true
RUN mkdir g && cd g && PATH=/opt/cross/bin:$PATH ../gcc-linaro-4.5-2011.05-0/configure --target=arm-linux-gnueabi --prefix=/opt/cross \
      --enable-languages=c --without-headers --with-newlib --disable-nls --disable-shared --disable-threads --disable-libssp \
      --disable-libgomp --disable-libmudflap --disable-libquadmath --disable-lto --disable-plugin --disable-multilib --disable-decimal-float \
      --with-arch=armv7-a --with-float=softfp --with-fpu=vfpv3-d16 --with-mode=arm && \
    make -j8 all-gcc MAKEINFO=true && make -j8 all-target-libgcc MAKEINFO=true && make install-gcc install-target-libgcc MAKEINFO=true

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends gcc libc6-dev make perl python3 bc bzip2 xz-utils patch cpio kmod file u-boot-tools libgmp10 libmpfr6 libmpc3 zlib1g libncurses-dev diffutils
COPY --from=build /opt/cross /opt/cross
ENV PATH=/opt/cross/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
RUN arm-linux-gnueabi-gcc --version
