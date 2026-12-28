# Drop

Collect files from different folders in one floating window. Drop in a movie to convert it to MP4, turn a HEIC photo into a JPEG, or drag a whole batch into another app. Drop keeps the originals in place and processes files on your Mac.

**[Download Drop for Mac](https://github.com/edgetr/Drop/releases/latest)** · Apple silicon · macOS 26 or later · [Release notes](https://github.com/edgetr/Drop/releases)

<img src="assets/MOV.png" width="344" alt="A MOV file selected in Drop with Convert to MP4 available"> <img src="assets/Converted.png" width="344" alt="The MP4 copy selected below the original, marked In Drop, with Save MP4 available">

## Install

Open the latest **.dmg**, drag **Drop** onto **Applications**, eject the disk and open Drop from Applications. Look for the stack in the menu bar. Drop has no Dock icon or login item. [See the illustrated installer](Evidence/Installer.png).

Upgrading from 1.0 or 1.1? Quit the old app and replace it once. Drop combines earlier shelves into one list in order.

Starting with 1.2, the official app is Developer ID signed and notarized. It uses [Sparkle](https://sparkle-project.org/) to check GitHub for stable releases about every four hours while running. It downloads verified updates automatically and installs them when you quit. Use **… → Check for updates…** to update sooner or turn off automatic updates in **Settings**. Update requests contact GitHub and its download servers. They do not send your files or clipboard history.

## Use Drop

* Press **Control–Option–D** or click the menu bar icon. Drop files into the window, click the empty area to browse or press **Command–V** to paste. Shaking horizontally while dragging from Finder brings Drop to your pointer. Finder also offers **Open With → Drop** and, where available, **Services → Add to Drop**.
* To work without dragging, press **Command–O** to choose files. Use **Up** or **Down** to select a file, **Shift–Up/Down** to extend the selection or **Command–A** to select all. **Command–Return** runs the suggested conversion when the button shows a specific format. Press **Command–S** to save copies or **Command–C** to copy the selection.
* Drop a MOV and click **Convert to MP4**. For a HEIC photo, click **Convert to JPEG**. Use the arrow beside it to pick another format. Drop selects the copy marked **In Drop**. Drag it out or click **Save MP4…** or **Save JPEG…**, choose a folder and click **Save copy**.
* Select multiple items with Shift or Command to convert a batch. With a mixed selection, use **Convert** and pick the format under the media type you want. Other files stay untouched. With nothing selected, actions use the whole list.
* Press Space to preview, Delete to remove or **Command–Z** to undo a list change. Drag to reorder, or use Option–Up/Down.
* **…** holds clipboard history, workflows, settings, favorite folders and extra media actions. For other files use **Actions** at the bottom. To save a workflow, add a file and choose **… → Workflows → New workflow…**. Use **Add step** to combine actions, then **Save workflow…** to name it.
* Click a suggested workflow or press **Command–1** to run it on the selection, or on the whole list when nothing is selected. Check the destination under its name. **Drop** adds the results to the list, and a folder saves copies there. Hover to see the steps and full destination. The arrow beside the workflow shows other matches. **… → Workflows** still lists every workflow to run, edit or delete.
* **Control–Option–V** opens clipboard history. To enable capture, turn on **Save copied items on this Mac** in **Settings**. Search by name, link or copied text. Press **Down** to select the first match, then **Command–Return** to add it to Drop. Escape clears a search. Use **Pause** to stop capture temporarily. In Settings, list apps to skip (names or bundle IDs, separated by commas), choose how long to keep items or delete the history. Deleting history keeps items you added to Drop and leaves capture settings unchanged. Change either global shortcut in Settings.
* In Shortcuts, look for **Add Files to Drop** and **Show Drop**. The Files action imports a copy. macOS may need to register the app after its first launch.
* To share, select regular files, choose **… → Share with QR code**, choose when the link expires and click **Start sharing**. Use a trusted private LAN. The link is an unencrypted HTTP bearer link. Anyone who has it and can reach this Mac can download until expiry or **Stop sharing**. Multiple files become a ZIP. Archive folders separately. Closing the sheet stops the server.

## Storage and privacy

The list persists between launches until you remove the items. Local files are references. Keep originals in place. Pasted data, Shortcuts imports and action results live inside Drop’s private working directory. Export anything you want to keep **before** removing it. One list edit can be undone. Undo never deletes an exported file. Copies are numbered on collision. A cancelled batch may leave already completed copies in the destination. Cancellation of a native operation or file copy can wait until the current step returns.

If only part of a batch was saved, check the message before trying again. When Drop selects the unsaved items, press **Command–S** to save just those copies. This also works for unfinished exports from a workflow. If Drop can’t confirm a copy or you changed the selection, check the destination first to avoid duplicates.

The index, workflows and generated files are under `~/Library/Application Support/local.egesuren.Drop`. History is off by default, stored locally without separate encryption and limited to 200 entries plus the chosen age limit. Marked concealed, transient and recognizable sensitive items are skipped. Detection is imperfect. Exclusions depend on the frontmost app at sampling time. Delete clipboard history separately from the list. All conversions run locally.

## Format notes

- Photo outputs include JPEG, PNG, HEIC, TIFF and AVIF. Images export as a single still. JPEG flattens transparency onto white. Redact burns one rectangular area per step into a new PNG. Percentages apply to all selected images. Inspect the output before sharing. Device frames are generic. Image compression uses JPEG and loses transparency. Compression may increase the size of already efficient files.
- PDF compression rasterizes pages. Use unlocked PDFs. To extract pages, enter a range such as `1-3,5`. Check copies for forms, annotations, signatures and layout before relying on them.
- Media conversion uses local FFmpeg. Movie conversion supports MP4, MOV and MKV with H.264, plus WebM with VP9. Conversions re-encode video and strip metadata. Normalize on video requires audio and an MP4-compatible video stream. Audio choices include WAV, FLAC, MP3 and M4A. GIF uses a short segment at 480 px wide. Native previews depend on system codec support.
- Transcription requires an installed Apple speech model and audio readable by AVFoundation. Pick one of the installed languages, and convert unsupported inputs to WAV first. Translation uses installed macOS language pairs only. Text actions expect UTF-8 up to 16 MB.

## Build and test

Install Xcode and Python 3. Then run the following on an Apple silicon Mac.

```sh
brew install xcodegen ffmpeg imagemagick
Scripts/build
Scripts/check
```

The build downloads a checksum-pinned Sparkle framework and generates the Xcode project. Debug builds and isolated tests skip the updater. Tests use the Samantha voice, a private pasteboard, generated files and a loopback-only listener. The test folder path is in `.build/latest`. [Verification notes](Evidence/README.md) distinguish automated checks from live Finder interactions.

Use `Scripts/package` for a standalone local build and `Scripts/dmg` for the illustrated installer. The latter installs dmgbuild in a project-local virtual environment. See [Publishing updates](RELEASING.md) for release signing, testing and distribution.

## License

Drop is open source under the [GNU General Public License v3.0 only](LICENSE). Bundled dependencies retain their own licenses. [Third-party notices](THIRD_PARTY.md) explain where to find their licenses and corresponding source.
