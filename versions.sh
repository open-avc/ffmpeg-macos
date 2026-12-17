# The exact sources each build is made from, read by build.sh.
#
# Every archive is checked against its SHA-256 before it is unpacked, and
# every one is published beside the binary in the release's sources archive.
#
# FFmpeg is the commit the Windows and Linux LGPL builds OpenAVC's plugins
# download are made from (n8.1.2-34-g9b6c8969e0, on FFmpeg's release/8.1
# branch), so all three platforms run the same FFmpeg code.

# A build number for the packaging itself: raise it when anything here or in
# build.sh changes while FFmpeg's commit stays the same.
BUILD_NUMBER=1

FFMPEG_DESCRIBE="n8.1.2-34-g9b6c8969e0"
FFMPEG_COMMIT="9b6c8969e05b4f0b29f0f85cd501be6b3e582e6b"
FFMPEG_URL="https://github.com/FFmpeg/FFmpeg/archive/${FFMPEG_COMMIT}.tar.gz"
FFMPEG_SHA256="7e779215eae16ad7e93ddad59bd82822bd3d34e4dc61f9996f9481b2c0605bc3"

OPENSSL_VERSION="3.5.10"
OPENSSL_URL="https://github.com/openssl/openssl/releases/download/openssl-${OPENSSL_VERSION}/openssl-${OPENSSL_VERSION}.tar.gz"
OPENSSL_SHA256="809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03"

FREETYPE_VERSION="2.15.0"
FREETYPE_URL="https://download.savannah.gnu.org/releases/freetype/freetype-${FREETYPE_VERSION}.tar.xz"
FREETYPE_SHA256="93cd47eb719c325107f2d3cf087d06299e944c3b48a40b55537302304dea1dd5"

FRIBIDI_VERSION="1.0.18"
FRIBIDI_URL="https://github.com/fribidi/fribidi/releases/download/v${FRIBIDI_VERSION}/fribidi-${FRIBIDI_VERSION}.tar.xz"
FRIBIDI_SHA256="1de5e8073d035388b71d0b2d452b1da1f8caeea8a7702997b401fe1b6250727f"

HARFBUZZ_VERSION="15.2.0"
HARFBUZZ_URL="https://github.com/harfbuzz/harfbuzz/releases/download/${HARFBUZZ_VERSION}/harfbuzz-${HARFBUZZ_VERSION}.tar.xz"
HARFBUZZ_SHA256="e2ec49090744383cdbe7df808c1cedaafba06a97be8dc4211fe546ba585f12cb"

SRT_VERSION="1.5.7"
SRT_URL="https://github.com/Haivision/srt/archive/refs/tags/v${SRT_VERSION}.tar.gz"
SRT_SHA256="017cd1e437ef2073a4dd10ddf7b55e86bc3d6ebac0393d13bd22f6a57055d32b"

# The oldest macOS the binary runs on, the same as OpenAVC's Mac app.
MACOS_MIN="11.0"
