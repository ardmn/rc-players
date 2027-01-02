# ghcr.io/yschimke/ios-lab-runner: ios-lab (https://github.com/aglose/apksim-ios-lab) with the patches of this folder, Swift's compiler and
# Swift Testing, for building and running the iOS tests of this repository on arm64 Linux. An unofficial build.
# .github/workflows/ios-lab-runner.yml builds and publishes it.
FROM public.ecr.aws/docker/library/ubuntu:24.04@sha256:541f4bc68ba6724c7bbf055e3f8e9fd1be134f690a5521a22e7904249ed82f09 AS build
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates clang-18 curl fonts-noto-core gcc git libasound2-dev libbrotli-dev libc6-dev libcairo2-dev libcurl4-openssl-dev \
      libfreetype-dev libharfbuzz-dev libjpeg-dev liblz4-dev liblzma-dev libopenjp2-7-dev libpcre2-dev libpng-dev libssl-dev libstdc++6 \
      libuuid1 lld-18 llvm-18 openssl patch python3 zlib1g-dev
COPY . /image
RUN /image/prepare.sh
# One face for each script, as ios-lab's own image has: with the whole of fonts-noto-core, each search for a missing character would open
# hundreds of files.
RUN mkdir /faces && cd /usr/share/fonts/truetype/noto \
    && for script in Bengali Devanagari Gujarati Gurmukhi Kannada Khmer Lao Malayalam Myanmar Oriya Sinhala Tamil Telugu Thai; do \
         cp "NotoSans$script-Regular.ttf" /faces/ || exit 1; done && cp NotoSerifTibetan-Regular.ttf /faces/

FROM public.ecr.aws/docker/library/ubuntu:24.04@sha256:541f4bc68ba6724c7bbf055e3f8e9fd1be134f690a5521a22e7904249ed82f09
LABEL org.opencontainers.image.source="https://github.com/yschimke/rc-players" \
      org.opencontainers.image.description="Runs iOS tests on arm64 Linux: an unofficial, patched build of aglose/apksim-ios-lab, with Swift 6.2.4. Licences are in /opt/ios-lab/licenses." \
      org.opencontainers.image.licenses="Apache-2.0"
COPY --from=build /faces/ /usr/share/fonts/truetype/noto/
COPY --from=build /usr/share/doc/fonts-noto-core/copyright /usr/share/doc/fonts-noto-core/copyright
# The libraries and fonts of ios-lab's own image, and what compiling and linking the tests needs.
RUN apt-get update && apt-get install -y --no-install-recommends \
      libcairo2 libharfbuzz0b libasound2t64 libfreetype6 libcurl4t64 libjpeg-turbo8 libopenjp2-7 libpng16-16t64 libpcre2-16-0 libsqlite3-0 \
      libwebp7 libbrotli1 liblz4-1 liblzma5 ca-certificates tzdata fonts-inter fonts-dejavu-core fonts-droid-fallback fonts-noto-color-emoji \
      libstdc++6 libuuid1 lld-18 llvm-18 python3 zlib1g \
    && rm -rf /var/lib/apt/lists/*
COPY --from=build /opt/ios-lab/ /opt/ios-lab/
RUN ln -s /opt/ios-lab/runner/apksim-ios-linux /usr/local/bin/apksim-ios-linux
