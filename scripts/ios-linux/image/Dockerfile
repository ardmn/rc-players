# ghcr.io/yschimke/ios-lab-runner: the image of ios-lab (https://github.com/aglose/apksim-ios-lab) with its SDK, Swift's compiler, Swift
# Testing and the patches of this folder, for building and running the iOS tests of this repository on arm64 Linux. An unofficial build.
# .github/workflows/ios-lab-runner.yml builds and publishes it.
FROM public.ecr.aws/docker/library/ubuntu:24.04@sha256:541f4bc68ba6724c7bbf055e3f8e9fd1be134f690a5521a22e7904249ed82f09 AS build
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates clang-18 curl git libstdc++6 libuuid1 lld-18 llvm-18 patch python3 zlib1g
COPY . /image
RUN /image/prepare.sh

# The runner. The tag is IOS_LAB_COMMIT of versions.env, which prepare.sh checks.
FROM ghcr.io/aglose/apksim-ios-linux:eb15912e8aa2af48f6032e7d4dedd3293a0a9ab3@sha256:f8646d708181eebe0458b8f9cb23bc6fc4c5297130e9ace4e69d12c8dc41fdb8
LABEL org.opencontainers.image.source="https://github.com/yschimke/rc-players" \
      org.opencontainers.image.description="Builds and runs iOS tests on arm64 Linux: the runner of aglose/apksim-ios-lab, patched, with Swift 6.2.4. Unofficial. Licences are in /opt/ios-lab/licenses and /opt/apksim-ios-linux." \
      org.opencontainers.image.licenses="Apache-2.0"
# What compiling and linking the tests needs.
RUN apt-get update && apt-get install -y --no-install-recommends libstdc++6 libuuid1 lld-18 llvm-18 python3 zlib1g \
    && rm -rf /var/lib/apt/lists/*
COPY --from=build /opt/ios-lab/ /opt/ios-lab/
# The one library of the runner that patches/ios-lab.patch changes. Goes once ios-lab has the fix.
COPY --from=build /opt/ios-lab-patched/ /opt/apksim-ios-linux/
ENTRYPOINT []
