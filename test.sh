#!/bin/bash
# Check a built ffmpeg before it is published:  ./test.sh <path to ffmpeg>
#
# It must be self-contained, LGPL, carry what OpenAVC's Video Panel and
# Present plugins ask it for, and run their command lines: Video Panel's
# transcode published over RTSP, Present's connect card piped into its
# encoder, SRT with a passphrase, the RTMP fallback and a snapshot.
#
# Set REQUIRE_HARDWARE_ENCODER=1 to also require VideoToolbox's hardware
# H.264 encoder (a virtual machine often has none, so CI leaves it off).

set -uo pipefail

FFMPEG="${1:?usage: test.sh <path to ffmpeg>}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=versions.sh
source "$HERE/versions.sh"
TMP="$(mktemp -d)"
FAILED=0
PIDS=()

cleanup() {
    for pid in "${PIDS[@]:-}"; do
        [ -n "$pid" ] && kill "$pid" 2>/dev/null
    done
    rm -rf "$TMP"
}
trap cleanup EXIT

pass() { echo "ok    $1"; }
fail() { echo "FAIL  $1"; FAILED=1; }

check() {  # check <description> <command...>
    local what="$1"
    shift
    if "$@" >"$TMP/last.log" 2>&1; then
        pass "$what"
    else
        fail "$what"
        sed 's/^/      /' "$TMP/last.log" | tail -15
    fi
}

ff() { "$FFMPEG" -hide_banner -nostdin -loglevel error "$@"; }

wait_for() {  # wait_for <seconds> <pid>: the process's exit code, or 124 if it ran over
    local deadline=$((SECONDS + $1)) pid=$2
    while kill -0 "$pid" 2>/dev/null; do
        if [ $SECONDS -ge $deadline ]; then
            kill "$pid" 2>/dev/null
            wait "$pid" 2>/dev/null
            return 124
        fi
        sleep 0.2
    done
    wait "$pid"
}

free_port() {
    python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'
}

# ---- What the binary is --------------------------------------------------

linked_libraries_are_the_systems() {
    otool -L "$FFMPEG" | tail -n +2 | awk '{print $1}' | while read -r lib; do
        case "$lib" in
            /usr/lib/*|/System/Library/*) ;;
            *) echo "links outside macOS: $lib"; return 1 ;;
        esac
    done
}

built_for_this_processor() {
    [ "$(lipo -archs "$FFMPEG")" = "$(uname -m)" ]
}

# Each check reads a command's whole output into a variable first: grep -q
# stops reading at its first match, and under pipefail the writer it leaves
# behind would fail the check.
runs_on_the_oldest_supported_macos() {
    local build
    build="$(vtool -show-build "$FFMPEG")"
    grep -q "minos $MACOS_MIN" <<<"$build"
}

is_signed() {
    codesign -v "$FFMPEG"
}

is_lgpl_version_3() {
    local conf licence
    conf="$("$FFMPEG" -hide_banner -buildconf)"
    licence="$("$FFMPEG" -hide_banner -L)"
    grep -q -- "--enable-version3" <<<"$conf" &&
        ! grep -q -- "--enable-gpl" <<<"$conf" &&
        ! grep -q -- "--enable-nonfree" <<<"$conf" &&
        grep -q "GNU Lesser General Public" <<<"$licence" &&
        grep -q "version 3" <<<"$licence"
}

leaves_out_gpl_and_openh264_encoders() {
    local encoders
    encoders="$("$FFMPEG" -hide_banner -encoders)"
    ! grep -E -q "libx264|libx265|libopenh264" <<<"$encoders"
}

reports_its_commit() {
    local version
    version="$("$FFMPEG" -version)"
    grep -q "^ffmpeg version $FFMPEG_DESCRIBE" <<<"$version"
}

has() {  # has <-encoders|-decoders|-muxers|-demuxers|-filters|-protocols> <name...>
    local kind="$1" list
    shift
    list="$("$FFMPEG" -hide_banner "$kind")"
    for name in "$@"; do
        if [ "$kind" = "-protocols" ]; then
            grep -q -x "  $name" <<<"$list" || { echo "no $name in $kind"; return 1; }
        else
            grep -E -q "^ [A-Z. ]+ $name( |$)" <<<"$list" || { echo "no $name in $kind"; return 1; }
        fi
    done
}

check "links only macOS's own libraries" linked_libraries_are_the_systems
check "built for $(uname -m)" built_for_this_processor
check "runs on macOS $MACOS_MIN and later" runs_on_the_oldest_supported_macos
check "carries a valid code signature" is_signed
check "is licensed LGPL version 3" is_lgpl_version_3
check "has no GPL or OpenH264 encoders" leaves_out_gpl_and_openh264_encoders
check "reports the FFmpeg commit it was built from" reports_its_commit
check "encoders" has -encoders h264_videotoolbox mpeg2video s302m aac mjpeg
check "decoders" has -decoders h264 hevc mpeg2video aac s302m mjpeg pcm_s16le
check "muxers" has -muxers rtsp mpegts flv image2 null
check "demuxers" has -demuxers rtsp mpegts flv mjpeg
check "filters" has -filters drawtext scale format aformat aresample color anullsrc testsrc2 sine
check "protocols" has -protocols srt rtmp tcp udp tls https file pipe

# ---- The plugins' command lines -------------------------------------------

FONT=""
for candidate in /System/Library/Fonts/Supplemental/Arial.ttf /System/Library/Fonts/Helvetica.ttc; do
    [ -f "$candidate" ] && FONT="$candidate" && break
done

# Video Panel's transcode in VideoToolbox's software mode, published over
# RTSP/TCP to an ffmpeg listening as the server (in place of MediaMTX).
rtsp_publish() {
    local encode=("$@") port
    port="$(free_port)"
    ff -rtsp_flags listen -listen_timeout 20 -i "rtsp://127.0.0.1:$port/live" \
        -f null - >"$TMP/server.log" 2>&1 &
    local server=$!
    PIDS+=("$server")
    sleep 1
    ff -re -f lavfi -i testsrc2=size=1280x720:rate=30 -t 3 \
        "${encode[@]}" -b:v 4M -g 30 -an \
        -f rtsp -rtsp_transport tcp "rtsp://127.0.0.1:$port/live" || return 1
    wait_for 15 "$server" || { cat "$TMP/server.log"; return 1; }
}

check "Video Panel transcode: VideoToolbox (software allowed) to RTSP" \
    rtsp_publish -c:v h264_videotoolbox -allow_sw 1 -profile:v baseline -realtime 1

if [ "${REQUIRE_HARDWARE_ENCODER:-0}" = "1" ]; then
    check "Video Panel transcode: VideoToolbox hardware to RTSP" \
        rtsp_publish -c:v h264_videotoolbox -profile:v baseline -realtime 1
fi

# Present's connect card: color + drawtext + silence as MPEG-2 and SMPTE 302M
# in MPEG-TS, piped into its encoder (H.264 + AAC) published over RTSP.
present_card_to_encoder() {
    [ -n "$FONT" ] || { echo "no system font found"; return 1; }
    printf 'Room 101' > "$TMP/space.txt"
    local port
    port="$(free_port)"
    ff -rtsp_flags listen -listen_timeout 20 -i "rtsp://127.0.0.1:$port/out" \
        -f null - >"$TMP/server.log" 2>&1 &
    local server=$!
    PIDS+=("$server")
    sleep 1
    local card="drawtext=textfile=$TMP/space.txt:reload=1:fontfile=$FONT:fontcolor=0xf2f4f3:fontsize=64:x=(w-text_w)/2:y=260"
    card="$card,drawtext=text=Join code:fontfile=$FONT:fontcolor=0x9aa59f:fontsize=40:x=(w-text_w)/2:y=710"
    ff -re -f lavfi -i color=c=0x101512:s=1920x1080:r=30 \
        -re -f lavfi -i anullsrc=r=48000:cl=stereo -t 3 \
        -map 0:v -map 1:a -vf "$card" \
        -af aformat=sample_fmts=s16:channel_layouts=stereo \
        -c:v mpeg2video -b:v 20M -g 15 -c:a s302m -strict experimental \
        -f mpegts pipe:1 |
    ff -f mpegts -i pipe:0 -map 0:v:0 -map 0:a:0 \
        -c:v h264_videotoolbox -allow_sw 1 -profile:v baseline -realtime 1 \
        -b:v 6M -g 30 -maxrate 6M -bufsize 6M \
        -c:a aac -b:a 128k -ar 48000 -ac 2 \
        -f rtsp -rtsp_transport tcp "rtsp://127.0.0.1:$port/out" || return 1
    wait_for 15 "$server" || { cat "$TMP/server.log"; return 1; }
}

check "Present connect card piped into its encoder, to RTSP" present_card_to_encoder

srt_with_passphrase() {
    local port url
    port="$(free_port)"
    url="srt://127.0.0.1:$port?passphrase=openavc-acceptance&pbkeylen=16"
    ff -i "$url&mode=listener" -f null - >"$TMP/srt.log" 2>&1 &
    local listener=$!
    PIDS+=("$listener")
    sleep 1
    ff -re -f lavfi -i testsrc2=size=640x360:rate=30 -t 3 \
        -c:v mpeg2video -f mpegts "$url&mode=caller" || return 1
    wait_for 15 "$listener" || { cat "$TMP/srt.log"; return 1; }
}

check "SRT with a passphrase" srt_with_passphrase

check "RTMP fallback: H.264 and AAC in FLV" \
    ff -f lavfi -i testsrc2=size=640x360:rate=30 -f lavfi -i sine=frequency=440 -t 2 \
        -c:v h264_videotoolbox -allow_sw 1 -c:a aac -f flv "$TMP/out.flv"

check "snapshot to JPEG" \
    ff -f lavfi -i testsrc2=size=1280x720 -frames:v 1 -f image2 "$TMP/snap.jpg"

check "a TrueType collection font draws" \
    ff -f lavfi -i color=c=black:s=640x360 -frames:v 1 \
        -vf "drawtext=text=OpenAVC:fontfile=/System/Library/Fonts/Helvetica.ttc:fontsize=40:fontcolor=white" \
        -f null -

if [ "$FAILED" -ne 0 ]; then
    echo "Some checks failed."
    exit 1
fi
echo "All checks passed."
