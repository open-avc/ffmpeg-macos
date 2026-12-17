# FFmpeg for macOS, built by OpenAVC

An LGPL build of [FFmpeg](https://ffmpeg.org) for Macs with Apple silicon
(arm64) and Intel processors (x86_64). OpenAVC's Video Panel and Present
plugins download it when they are installed on a Mac.

Each build is one self-contained `ffmpeg` program for macOS 11 and later.
Every library it uses besides macOS itself is built from source and linked
in.

## What is in it

- **FFmpeg** at the same commit as the Windows and Linux LGPL builds the
  plugins download (`n8.1.2-34-g9b6c8969e0`), so every platform runs the same
  FFmpeg code.
- **H.264 through VideoToolbox**, the encoder built into macOS. VideoToolbox
  uses the Mac's hardware encoder when one is free, and encodes in software
  when it is asked to allow that (`-allow_sw 1`).
- **OpenSSL** for TLS (`https`, `rtsps`) and SRT's encryption.
- **FreeType, HarfBuzz and FriBidi** for drawing text on video (`drawtext`).
- **SRT** for `srt://` input and output.

The exact versions and the SHA-256 of every source archive are in
[`versions.sh`](versions.sh).

## Licence

The `ffmpeg` program is licensed under the
[GNU Lesser General Public License, version 3](https://www.gnu.org/licenses/lgpl-3.0.html):
FFmpeg is configured with `--enable-version3`, and without `--enable-gpl` or
`--enable-nonfree`. It leaves out x264, x265 and OpenH264.

The libraries linked in keep their own licences, which are compatible with
that: OpenSSL (Apache-2.0), FreeType (the FreeType License), HarfBuzz (MIT),
FriBidi (LGPL-2.1 or later) and SRT (MPL-2.0). Each release's archive carries
every one of those licence texts in `licenses/`.

The scripts in this repository are licensed under the MIT licence
([LICENSE](LICENSE)).

## Releases

Each release, made only by this repository's workflow from a version tag,
holds:

- `ffmpeg-<version>-macos-arm64.tar.xz` and `ffmpeg-<version>-macos-x86_64.tar.xz`:
  the program (`bin/ffmpeg`), its licences and a README.
- `ffmpeg-<version>-macos-sources.tar`: every source archive the build used,
  exactly as downloaded, and the build files.
- `SHA256SUMS.txt`: the SHA-256 of each file above.

A release's files never change. A new build is a new version: the FFmpeg
version, then a build number (`8.1.2-34-g9b6c8969e0-1`).

## Building it yourself

On a Mac with the Xcode command line tools:

```sh
brew install cmake meson ninja pkgconf nasm   # nasm is needed on Intel Macs only
./build.sh                                    # builds into dist/
./test.sh build/$(uname -m)/prefix/bin/ffmpeg # the checks a release must pass
./build.sh sources                            # the sources archive
```

The build is for the processor of the Mac it runs on.
