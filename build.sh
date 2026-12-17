#!/bin/bash
# Build an LGPL FFmpeg for macOS, for this Mac's processor (arm64 or x86_64).
#
#   ./build.sh            build everything, then package into dist/
#   ./build.sh ffmpeg     rebuild FFmpeg alone over libraries already built
#   ./build.sh sources    gather the source archives into dist/
#
# The result is one self-contained ffmpeg program: every library it needs
# besides macOS itself is built from source here and linked in, so nothing
# needs installing beside it. It is licensed under the LGPL version 3 (FFmpeg
# configured with --enable-version3 and without --enable-gpl or
# --enable-nonfree), and leaves out x264, x265 and OpenH264. H.264 is encoded
# by VideoToolbox, the encoder built into macOS.
#
# What is linked in, and why:
#   OpenSSL    TLS (https, rtsps) and SRT's encryption        Apache-2.0
#   FreeType   drawing text on video (the drawtext filter)      FreeType License
#   HarfBuzz   text shaping for drawtext                         MIT
#   FriBidi    right-to-left text for drawtext                   LGPL-2.1+
#   SRT        srt:// input and output                           MPL-2.0
#
# Needs: Xcode command line tools, cmake, meson, ninja, pkg-config, and nasm
# on an Intel Mac (brew install cmake meson ninja pkgconf nasm).

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=versions.sh
source "$HERE/versions.sh"

ARCH="$(uname -m)"
case "$ARCH" in
    arm64|x86_64) ;;
    *) echo "Unsupported processor: $ARCH" >&2; exit 1 ;;
esac

VERSION="${FFMPEG_DESCRIBE#n}-${BUILD_NUMBER}"
NAME="ffmpeg-${VERSION}-macos-${ARCH}"
SOURCES="$HERE/build/sources"
WORK="$HERE/build/$ARCH"
PREFIX="$WORK/prefix"
DIST="$HERE/dist"
JOBS="$(sysctl -n hw.ncpu)"

export MACOSX_DEPLOYMENT_TARGET="$MACOS_MIN"
export CFLAGS="-O2 -mmacosx-version-min=$MACOS_MIN"
export CXXFLAGS="$CFLAGS"
export LDFLAGS="-mmacosx-version-min=$MACOS_MIN"
# Only the libraries built here are visible to every configure step, so a
# library installed on the build machine (Homebrew's, say) is never linked.
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
unset PKG_CONFIG_PATH

fetch() {  # fetch <file name> <url> <sha256>
    local file="$SOURCES/$1"
    mkdir -p "$SOURCES"
    if [ ! -f "$file" ]; then
        curl -fsSL --retry 3 -o "$file.part" "$2"
        mv "$file.part" "$file"
    fi
    if ! echo "$3  $file" | shasum -a 256 -c - >/dev/null; then
        echo "Checksum mismatch for $1: expected $3, got $(shasum -a 256 "$file" | cut -d' ' -f1)" >&2
        exit 1
    fi
}

fetch_all() {
    fetch "ffmpeg-${FFMPEG_DESCRIBE}.tar.gz" "$FFMPEG_URL" "$FFMPEG_SHA256"
    fetch "openssl-${OPENSSL_VERSION}.tar.gz" "$OPENSSL_URL" "$OPENSSL_SHA256"
    fetch "freetype-${FREETYPE_VERSION}.tar.xz" "$FREETYPE_URL" "$FREETYPE_SHA256"
    fetch "fribidi-${FRIBIDI_VERSION}.tar.xz" "$FRIBIDI_URL" "$FRIBIDI_SHA256"
    fetch "harfbuzz-${HARFBUZZ_VERSION}.tar.xz" "$HARFBUZZ_URL" "$HARFBUZZ_SHA256"
    fetch "srt-${SRT_VERSION}.tar.gz" "$SRT_URL" "$SRT_SHA256"
}

unpack() {  # unpack <archive name>: a fresh copy in $WORK/src, its directory printed
    local dest="$WORK/src/${1%.tar.*}"
    rm -rf "$dest"
    mkdir -p "$dest"
    tar -xf "$SOURCES/$1" -C "$dest" --strip-components 1
    echo "$dest"
}

build_openssl() {
    local src
    src="$(unpack "openssl-${OPENSSL_VERSION}.tar.gz")"
    (
        cd "$src"
        ./Configure "darwin64-${ARCH}-cc" no-shared no-tests no-docs no-apps \
            --prefix="$PREFIX" --libdir=lib "-mmacosx-version-min=$MACOS_MIN"
        make -j"$JOBS"
        make install_sw
    )
}

build_freetype() {
    local src
    src="$(unpack "freetype-${FREETYPE_VERSION}.tar.xz")"
    (
        cd "$src"
        ./configure --prefix="$PREFIX" --enable-static --disable-shared \
            --with-zlib=no --with-bzip2=no --with-png=no --with-harfbuzz=no \
            --with-brotli=no
        make -j"$JOBS"
        make install
    )
}

meson_build() {  # meson_build <archive name> <meson options...>
    local src
    src="$(unpack "$1")"
    shift
    (
        cd "$src"
        meson setup build --prefix="$PREFIX" --libdir=lib --buildtype=release \
            --default-library=static "$@"
        ninja -C build
        ninja -C build install
    )
}

build_fribidi() {
    meson_build "fribidi-${FRIBIDI_VERSION}.tar.xz" \
        -Ddocs=false -Dbin=false -Dtests=false
}

build_harfbuzz() {
    meson_build "harfbuzz-${HARFBUZZ_VERSION}.tar.xz" \
        -Dfreetype=enabled -Dglib=disabled -Dgobject=disabled -Dcairo=disabled \
        -Dchafa=disabled -Dpng=disabled -Dzlib=disabled -Dicu=disabled \
        -Draster=disabled -Dvector=disabled -Dgpu=disabled -Dgpu_demo=disabled \
        -Dsubset=disabled -Dtests=disabled -Dintrospection=disabled \
        -Ddocs=disabled -Dutilities=disabled
}

build_srt() {
    local src
    src="$(unpack "srt-${SRT_VERSION}.tar.gz")"
    (
        cd "$src"
        cmake -S . -B build -G Ninja \
            -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_INSTALL_LIBDIR=lib \
            -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOS_MIN" \
            -DCMAKE_PREFIX_PATH="$PREFIX" \
            -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DENABLE_APPS=OFF \
            -DENABLE_ENCRYPTION=ON -DUSE_ENCLIB=openssl-evp \
            -DOPENSSL_ROOT_DIR="$PREFIX" -DOPENSSL_USE_STATIC_LIBS=TRUE
        cmake --build build
        cmake --install build
    )
}

build_ffmpeg() {
    local src
    src="$(unpack "ffmpeg-${FFMPEG_DESCRIBE}.tar.gz")"
    (
        cd "$src"
        # A source archive carries no git history, so name the version here
        # (ffmpeg -version then reports the commit it was built from).
        echo "$FFMPEG_DESCRIBE" > VERSION
        # Every library is named here: nothing is picked up because it happens
        # to be installed on the build machine.
        ./configure \
            --prefix="$PREFIX" \
            --pkg-config=pkg-config --pkg-config-flags=--static \
            --extra-cflags="-I$PREFIX/include" \
            --extra-ldflags="-L$PREFIX/lib" \
            --extra-libs="-lc++ -liconv" \
            --extra-version="openavc-macos-${BUILD_NUMBER}" \
            --enable-version3 \
            --disable-autodetect \
            --enable-pthreads \
            --enable-zlib --enable-iconv \
            --enable-videotoolbox --enable-audiotoolbox \
            --enable-openssl \
            --enable-libfreetype --enable-libharfbuzz --enable-libfribidi \
            --enable-libsrt \
            --disable-debug --disable-doc --disable-ffplay --disable-ffprobe
        make -j"$JOBS"
        make install
    )
    # An ad-hoc signature, which Apple silicon requires: its linker adds one
    # by itself and Intel's does not, so both builds ship signed the same way.
    codesign --force --sign - "$PREFIX/bin/ffmpeg"
}

gather_sources() {
    # The exact sources and build files, published beside the binary.
    local name="ffmpeg-${VERSION}-macos-sources"
    local stage="$WORK/$name"
    rm -rf "$stage"
    mkdir -p "$stage/build-files" "$DIST"
    cp "$SOURCES"/*.tar.* "$stage/"
    cp "$HERE/build.sh" "$HERE/versions.sh" "$HERE/test.sh" "$HERE/README.md" \
        "$HERE/LICENSE" "$stage/build-files/"
    tar -cf "$DIST/$name.tar" -C "$WORK" "$name"
}

package() {
    local stage="$WORK/$NAME"
    rm -rf "$stage"
    mkdir -p "$stage/bin" "$stage/licenses" "$DIST"
    cp "$PREFIX/bin/ffmpeg" "$stage/bin/ffmpeg"
    local s="$WORK/src"
    cp "$s/ffmpeg-${FFMPEG_DESCRIBE}/COPYING.LGPLv3" "$stage/licenses/FFmpeg-COPYING.LGPLv3"
    cp "$s/ffmpeg-${FFMPEG_DESCRIBE}/COPYING.GPLv3" "$stage/licenses/FFmpeg-COPYING.GPLv3"
    cp "$s/ffmpeg-${FFMPEG_DESCRIBE}/LICENSE.md" "$stage/licenses/FFmpeg-LICENSE.md"
    cp "$s/openssl-${OPENSSL_VERSION}/LICENSE.txt" "$stage/licenses/OpenSSL-LICENSE.txt"
    cp "$s/freetype-${FREETYPE_VERSION}/docs/FTL.TXT" "$stage/licenses/FreeType-FTL.TXT"
    cp "$s/fribidi-${FRIBIDI_VERSION}/COPYING" "$stage/licenses/FriBidi-COPYING"
    cp "$s/harfbuzz-${HARFBUZZ_VERSION}/COPYING" "$stage/licenses/HarfBuzz-COPYING"
    cp "$s/srt-${SRT_VERSION}/LICENSE" "$stage/licenses/SRT-LICENSE"
    "$stage/bin/ffmpeg" -hide_banner -L > "$stage/licenses/ffmpeg-L.txt"
    cat > "$stage/README.txt" <<EOF
FFmpeg ${FFMPEG_DESCRIBE} for macOS (${ARCH}), built by OpenAVC.

Licensed under the GNU Lesser General Public License version 3 (licenses/).
FFmpeg commit: ${FFMPEG_COMMIT}
Linked in: OpenSSL ${OPENSSL_VERSION}, FreeType ${FREETYPE_VERSION},
FriBidi ${FRIBIDI_VERSION}, HarfBuzz ${HARFBUZZ_VERSION}, SRT ${SRT_VERSION}.

The exact sources and the build files are published in the same release as
ffmpeg-${VERSION}-macos-sources.tar, and at
https://github.com/open-avc/ffmpeg-macos
EOF
    tar -cJf "$DIST/$NAME.tar.xz" -C "$WORK" "$NAME"
}

fetch_all
case "${1:-all}" in
    sources)
        gather_sources
        echo "Gathered $DIST/ffmpeg-${VERSION}-macos-sources.tar"
        exit 0
        ;;
    ffmpeg) ;;
    all)
        rm -rf "$PREFIX"
        build_openssl
        build_freetype
        build_fribidi
        build_harfbuzz
        build_srt
        ;;
    *) echo "Unknown step: $1" >&2; exit 1 ;;
esac
build_ffmpeg
package
echo "Built $DIST/$NAME.tar.xz"
