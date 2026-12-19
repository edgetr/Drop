# Third-party components

Drop uses [Sparkle 2.11.0](https://github.com/sparkle-project/Sparkle/tree/2.11.0) for updates. The framework license and accompanying notices are in the app at `Contents/Resources/Sparkle-LICENSE.txt`.

Drop invokes [FFmpeg](https://ffmpeg.org/) as a separate process for media operations. The executable and its libraries come from Homebrew. Packaging changes dynamic library paths for portability and signs the binaries. The app includes FFmpeg copying terms and a component list in `Contents/Resources/Media`.

Each [binary release](https://github.com/edgetr/Drop/releases) includes **Media-Sources.tar.gz**. This archive includes corresponding source, upstream licenses, Homebrew formulae with configuration options and patches, the Homebrew license and the relocation script. Version 1.2 bundles FFmpeg, dav1d, LAME, libvmaf, libvpx, mpg123, OpenSSL, Opus, SVT-AV1, x264, x265 and XZ. See each package’s source archive for its own terms and notices.

To rebuild the media components, use the included formulae with Homebrew on Apple silicon and build from source. Put the resulting ffmpeg executable on PATH before running `Scripts/package`. The packaging script copies the executable and its non-system dynamic dependencies into the app bundle.
