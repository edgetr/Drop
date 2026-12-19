# Drop 1.2 verification

The [packaged app](1.2/Release.txt) passed all 76 generated-fixture checks on macOS 27.3, Apple silicon. The run extracted the release ZIP into a separate directory. Tests cover migration from 1.0, conversion, workflows, cancellation, missing inputs and loopback sharing. Apple accepted both the signed app and the illustrated DMG for notarization. The older screenshots below document the UI and manual tests of the versions indicated.

# Drop 1.1 verification

December 19, 2026 · Apple silicon · macOS 27.3

[Release log](1.1/Release.txt) · [SHA-256](SHA256.txt) · [Dark](1.1/EmptyDark.png) and [light](1.1/Empty.png) windows · [MOV](1.1/MOV.png) · [Converted file](1.1/Converted.png) · [Photo](1.1/Photo.png) · [Mixed files](1.1/Shelf.png)

* The extracted release ZIP passed 76 checks with generated fixtures. The upgrade test merged two 1.0 lists and retained order, duplicate entries and workflow settings through save and reload. No existing Drop library was accessed.
* Verified quick MOV to MP4 with video and audio tracks, saving the converted file, HEIC to JPEG, JPEG to PNG, batch photo conversion, TIFF and AVIF decoding, WebM and MKV round trips, and mixed selection filtering. Confirmed the original MOV bytes were unchanged.
* During development, dragged a generated MOV and PNG from Finder. Clicked the direct conversion control and chose HEIC from the photo format menu. Inspected the resulting tracks and HEIC dimensions.
* The custom DMG passed checksum, Applications link, strict code signature and contents checks. Copied the app into an isolated folder, ejected the test disk and launched the copied build with its own storage. Pressed **Convert to MP4** via Accessibility. Verified H.264 and AAC with ffprobe and checked that **Save MP4** appeared. Left the installed app and previous disk alone.
* Tested locally on one Mac with generated media. HDR fidelity, every camera codec, notarization and cross-device sharing were not verified. Network tests used loopback only.

# Drop 1.0 verification

December 19, 2026 · Apple silicon · macOS 27.3 · one display

## Final standalone package

The [release log](Release.txt) has 64 passes, zero failures and zero skips. [SHA-256](SHA256.txt) identifies the ZIP. The preceding [62-check run](First-release.txt) was a separate build.

- Built Release, copied FFmpeg and its transitive libraries into the app, relocated their links, signed locally, created a ZIP and extracted it into an isolated temporary folder. Deep strict signature validation passed. Inspection of the app and media binaries found no absolute Homebrew library dependencies.
- Ran the extracted executable with generated fixtures, an isolated application support root, a private pasteboard and a loopback listener. Startup logged macOS sandbox extension warnings. The app loaded the fixtures and displayed Quick Look successfully.
- Separately launched the extracted app via Launch Services with a new test root and a text file plus an image. Both appeared on the [shelf](Standalone.png). Sent Control–Option–V and Control–Option–D and read back the clipboard and shelf accessibility trees. Capture was off. Closed the test instance.
- Inspected both compiled App Intents in Metadata.appintents. Exercised the Finder Services handler with a generated file. Did not execute a user Shortcut or verify the Finder Services menu on another installation.

## What was exercised

- Finder tests used generated folders in a separate live debug session. Mouse events dragged a file into an empty shelf, then back out to Finder. The original remained and cmp confirmed identical bytes. Control–Option–D hid the shelf. A horizontal [shake](Finder-Shake.png) during a second drag summoned it and accepted the file. A two-file drag added both. The first vertical drag selected a range. After enabling vertical drag initiation, [reordering](Reorder.png) moved the first row to the end. The test windows were closed.
- Used native controls to save and run a [resize workflow](Workflow.png). The exported PNG measured 1,280 px across. The automated suite saved, reloaded and ran a [four-stage workflow](Chain.png) twice. It reopened the movie with AVFoundation and confirmed unique names.
- Verified image decoding, output dimensions, opaque black redaction pixels, OCR, QR decoding, generated-subject segmentation, readable movie and audio durations, a known transcribed word, PDF page counts and rotation, ZIP integrity and text output. English-to-Turkish translation ran using the app’s installed-language check. A separate command-line probe reported only supported. The unavailable-language error was tested separately.
- Tested pause, age, app exclusions, concealed and sensitive items, search, restoring text, retaining shelf copies after history clears, missing sources, read-only destinations, recursive copies, invalid video, cancellation, abandoned working folders and collision handling.
- On loopback, verified exact download bytes, rejection of an altered path, expiry, stop and connection refusal after stop. Tested multi-file archive staging and rejection of symbolic links. No user file or general clipboard content was used as test data.

## Visual checks and limits

Inspected the [empty state](Empty.png), [light shelf](Shelf.png), [dark shelf](Dark.png), [history](History.png), [Quick Look](QuickLook.png), [redaction](Redaction.png), [trim preview](Trim.png) and [workflow editor](Chain.png). Captures show generated fixtures.

No second-device LAN or firewall prompt test, physical multi-display test, VoiceOver session, system Reduce Motion toggle, Intel run, notarization or clean-machine compatibility test was performed. Preview and recognition support depend on local system assets. The suite samples supported formats and settings. It does not certify every codec, input combination or PDF feature.

## Illustrated disk image

Opened [Drop-1.0.dmg](../dist/Drop-1.0.dmg) through macOS and [inspected the mounted Finder window](Installer.png). Verified the image checksum, the Applications link target, app contents against the original release and deep strict code signature. Copied Drop into an isolated Applications directory, ejected the disk, launched the copy with separate test storage and confirmed that its shelf appeared. The real Applications folder was left unchanged.
