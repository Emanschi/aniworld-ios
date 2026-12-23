FROM swift:6.2.4
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates gnupg curl git python3 file binutils \
  libcairo2 libpango-1.0-0 libpangocairo-1.0-0 libpangoft2-1.0-0 librsvg2-2 libgdk-pixbuf-2.0-0 fontconfig adwaita-icon-theme imagemagick \
  fonts-noto-core fonts-noto-color-emoji libwayland-client0 libwayland-cursor0 libwayland-egl1 libxkbcommon0 libegl1 libgles2 libgl1 \
  libx11-6 libxext6 libxrandr2 libxcursor1 libxi6 libxss1 libxtst6 libxfixes3 libpulse0 libasound2t64 libdbus-1-3 libudev1 \
  ffmpeg libwebkitgtk-6.0-4 libgtk-4-1 libpoppler-glib8 libsqlite3-0 zlib1g
RUN curl -fsSL https://apt.llvm.org/llvm-snapshot.gpg.key | gpg --dearmor -o /usr/share/keyrings/llvm.gpg \
 && echo "deb [signed-by=/usr/share/keyrings/llvm.gpg] http://apt.llvm.org/noble/ llvm-toolchain-noble-22 main" > /etc/apt/sources.list.d/llvm.list \
 && apt-get update && apt-get install -y --no-install-recommends clang-22 lld-22 llvm-22
ENV SDL_AUDIO_DRIVER=dummy ISIM_SWIFT_TOOLCHAIN=/ CLANG=/usr/lib/llvm-22/bin/clang USER=builder LOGNAME=builder
