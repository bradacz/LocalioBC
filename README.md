<p align="center">
  <img src="Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="128" alt="LocalioBC icon">
</p>

# LocalioBC

**A free, open-source video editor for macOS. Trim, crop, merge and compress videos entirely on your Mac.**

Edit and export offline without an account, subscription or watermark. Connect LocalioSound to add music, or upload finished exports to your own Bunny Storage account. These optional services have separate plans. LocalioBC uses SwiftUI, AppKit and AVFoundation and is part of the LocalioBuzz family.

**[LocalioBC 1.4.0 (build 12)](docs/releases/v1.4.0.md)** adds music from LocalioSound, separate volume controls and a choice of fitting the music to your video or the video to your music. See [Mac App Store status](AppStore/STATUS.md) for the separate paid edition.

![LocalioBC English interface](docs/screenshots/editor-en.png)

## Download for macOS

[**Download LocalioBC 1.4.0 for Mac**](https://github.com/bradacz/LocalioBC/releases/download/v1.4.0/LocalioBC-1.4.0-universal.dmg) · [All releases](https://github.com/bradacz/LocalioBC/releases)

Requires **macOS 14 or later**. One universal DMG supports **Apple Silicon and Intel**. Open the disk image, drag **LocalioBC.app** into **Applications**, then eject the image and launch the app.

Public release builds are Developer ID signed and Apple notarized. A SHA-256 checksum is provided with the release.

## Features

- **Import** — Drag and drop MP4, MOV and M4V files, or use the file picker.
- **Speed** — Use a continuous 0.25×–4× slider, with 1× at its center, a precise readout and a reset button. The original audio follows the speed and changes pitch. Added music keeps its tempo and pitch.
- **Trim** — Adjust clip beginnings and endings on a thumbnail timeline with precise seeking.
- **Crop** — Use 16:9, 9:16, 1:1, 4:5, 4:3 or a custom frame. Move or resize the frame, then apply or cancel your changes.
- **Batch crop** — Apply a crop to one clip or every clip. Presets preserve aspect ratio, relative zoom and position across different dimensions and orientations. Custom crops use relative image coordinates.
- **Merge** — Reorder clips and combine videos with different dimensions, frame rates and orientations. The first clip determines the output canvas. The editor fits the remaining clips inside it.
- **Separate export** — Save each clip as its own file with its own trim, crop, speed and audio mix. Files go into a new, uniquely named subfolder with numbered names to avoid collisions.
- **Formats** — Export MP4 or MOV with H.264 or HEVC, at original resolution or with 1080p, 720p or 480p long-edge limits.
- **Compression** — Choose a quality preset or a target size in decimal MB. The editor checks the target against the encoder’s bitrate limits and flags impossible sizes. In separate mode, the target applies to **each clip**.
- **Lossless mode** — Copy compatible single-clip video without re-encoding when there is no crop, speed change, added music or resolution change. Trimming may depend on source keyframes. Incompatible containers fall back to encoding.
- **Original audio** — Mute individual clips or remove the original audio from all clips, including compatible lossless exports. Added music stays audible.
- **[Music](#music-and-audio)** — Find a track, generate one with or without vocals, mix it with the original sound and preview the result before exporting.
- **Preview** — Switch between the source clip and the composed output before exporting.
- **Export controls** — View progress, cancel, reveal output in Finder or open the result. Cancelling a batch keeps files that have already finished.
- **Bunny Storage** — Optional direct uploads of merged/separate exports to your own account, with Keychain credentials, a persistent queue, progress, cancellation, retry and CDN links.
- **Preferences** — Choose Czech, English or the system language and select light, dark or system appearance. Settings persist between launches.
- **Updates** — The direct edition includes optional daily checks and automatic downloads through Sparkle. Signed updates install after processing finishes and confirmation of closing in-memory edits. Native update dialogs follow the selected language after relaunch. The Store edition updates through Apple.
- **About** — Feature overview, license, project links and contact information.

## Quick start

1. Import one or more clips.
2. Select a clip and adjust its trim range. Drag the **Speed** slider beside the play controls, or use **1×** to reset it.
3. Choose a crop preset or **Edit**, adjust the frame, then select **Apply to clip** or **Apply to all**. The crop panel stays visible so opening it does not move the video preview.
4. Choose **Merge into one video** or **Each clip separately** in the output panel.
5. Set the container, codec, resolution, audio and compression options.
6. Select **Export video…** or **Export clips…**. The export button remains visible at the bottom of the sidebar.

Use **⌘O** to import, **⌘E** to export and **⌘,** to change language, appearance or service connections. If you close the editor, choose **Window → LocalioBC** to reopen it while the app is running.

## Music and audio

1. Select a clip. The speaker button mutes just its original sound. **Remove original audio** in Export affects all clips and keeps the added music.
2. Open **Music** to browse the public LocalioSound catalog. Playback, downloads and generation require an active paid [LocalioSound plan](https://localiosound.com/account/). In **Settings → LocalioSound**, enter a personal API key with `music:read` and `music:write` permissions. The app stores the key in macOS Keychain. Disconnecting removes the local copy.
3. Filter tracks, ask for suggestions, manage favorites or choose one of your own LocalioSound tracks. **Create** lets you request a 15- or 30-second instrumental or vocal track. The app displays the credit cost before generation. Review each track’s rights before publishing.
4. In **Mix**, set the track start, fade times and both volume levels. **Fit music to video** trims music at the end of the clip and can loop short tracks. **Fit video to music** adjusts the speed of the trimmed clip to match the remaining recording, within 0.25×–4×. The music keeps its tempo. Preview and choose **Apply to clip**. The chosen video speed stays in effect if you remove the music. Use **1×** to reset it.

### Where your media goes

- **Standard export** keeps your video on your Mac. Adding music requires re-encoding. LocalioBC uses temporary audio files to preview and mix each clip, including in merged and separate exports.
- **Music requests** send your search terms, recommendation settings or generation inputs to LocalioSound. These can include the clip duration, a description and lyrics. Optional usage logging is off by default. If enabled, it sends a public track ID, random clip ID and event when you add, remove or export music.
- **Export MP4 online…** uploads an edited clip to LocalioSound after you confirm. Clips must be 10–30 seconds long and at most 40 MiB. The uploaded clip is available for 24 hours and the result for 30 days. It uses its own audio levels and normalization and may count the export against your plan. **The first successful online export may make a generated track available to other users in the public library.**

## Preferences

A dedicated settings panel provides a fixed navigation sidebar, visual appearance choices, immediate language switching and a structured About page. Preferences are saved automatically.

![English settings in light appearance](docs/screenshots/settings-en-light.png)

[View the dark appearance](docs/screenshots/settings-en-dark.png).

## Bunny Storage

After exporting one merged video or a batch of separate clips, choose **Upload to Bunny.net…**. Review the files and destination, then start the transfer explicitly. Editing and export remain local; only the selected finished outputs are uploaded directly from your Mac to your own Bunny account. Bunny's storage and delivery charges are separate from LocalioBC.

In **Settings → Bunny Storage**, enter the Storage Zone name, its primary region, destination folder, connected Pull Zone/CDN HTTPS URL and the zone's read/write password. Use the **Storage Zone password**, not the global Bunny account API key or a Stream key. A dedicated zone is recommended. Passwords are stored in macOS Keychain and are excluded from preferences, queue files and logs.

Transfers use file-backed HTTPS requests, an uppercase SHA-256 checksum, progress, cancellation and bounded retries. The local queue retains source permissions and file fingerprints independently of the editor. Interrupted transfers can be retried after relaunch; HTTP uploads restart the file from the beginning. Keep the app open during uploading. Missing or changed files require re-selection. Successful batch items remain available when another upload fails. The app does not delete your local exports or silently overwrite existing remote assets. Public links require a correctly connected Pull Zone and its access rules; uploading is not itself a privacy setting for the CDN.

[Create a Bunny.net account](https://bunny.net?ref=gm93y8cppz) — **affiliate link**. Bunny.net is a separately paid service; it is not included with the free LocalioBC app. The official Bunny rabbit/wordmark assets are Bunny's trademarks, used to identify the service; they are not relicensed under this repository's MIT code licence.

## Build from source

The fixed [design requirements](AGENTS.md) apply to future changes: one clean export surface, no decorative section frames or darker backgrounds, and all editing/export controls visible without scrolling at the default and supported minimum window sizes. Feature work does not authorize a redesign. Native checks must cover Czech/English, light/dark appearance and the relevant export states before a layout change is complete.

Requires **macOS 14 or later** and **Xcode 16 or later with Swift 6**. Development and tests are verified with Xcode 27.2. Xcode resolves the pinned **Sparkle 2.10.1** binary package for the direct target. The separate Store target has no Sparkle dependency. The repository includes `Package.resolved`.

```sh
git clone https://github.com/bradacz/LocalioBC.git
cd LocalioBC
open LocalioBC.xcodeproj
```

Select the **LocalioBC** scheme and run. The project uses local ad-hoc signing for development. App Store distribution or notarized distribution requires your own signing configuration.

Command-line build and tests:

```sh
xcodebuild -project LocalioBC.xcodeproj -scheme LocalioBC \
  -configuration Debug -derivedDataPath /tmp/LocalioBC-build build

xcodebuild -project LocalioBC.xcodeproj -scheme LocalioBC \
  -configuration Debug -derivedDataPath /tmp/LocalioBC-build \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 30 \
  -maximum-test-execution-time-allowance 60 test
```

## Project layout

- `Models/` — clip metadata, export settings, appearance, language and localization helpers.
- `Services/` — video inspection, timeline composition and export pipelines.
- `ViewModels/` — editor state, crop drafts, preview generation and cancellable batch exports.
- `Views/` — editor, timeline, crop overlay, export sidebar and settings/about UI.
- `Resources/` — Czech and English translations.
- `LocalioBCTests/` — synthetic media integration tests and state-management regressions.
- `Scripts/` — reproducible app-icon and screenshot-demo asset generators.

## Icon and screenshots

The icon follows the parent LocalioBuzz identity: cobalt blue, orange, golden yellow, cream, a bold LB monogram and an integrated video-play symbol. Its editable vector source is [docs/icon.svg](docs/icon.svg). Regenerate every macOS icon size with:

```sh
swift Scripts/generate-icon.swift
```

The English screenshot uses synthetic demonstration footage created for this repository, rather than personal videos. To generate the demo clip:

```sh
swift Scripts/generate-demo.swift /tmp/LocalioBC-demo.mov
```

Open that clip in the app and choose English in Settings before capturing a screenshot.

## Practical notes

Target sizes are estimates because variable-bitrate encoding and container overhead vary. HEVC support depends on the codecs available on the Mac. The lossless option preserves the source video codec; choosing a different codec requires normal encoding. Edits are held in memory for the current session; project save/load is not currently implemented.

## Links and contact

- [LocalioBuzz](https://www.localiobuzz.com)
- [MyLocalio](https://mylocalio.com)
- [GitHub repository](https://github.com/bradacz/LocalioBC)
- [info@mylocalio.com](mailto:info@mylocalio.com)

## License

[MIT](LICENSE). The direct/GitHub edition is free to use and build from source. A separately distributed Mac App Store edition is prepared as a EUR 4.99 one-time purchase; it remains open source.

## Build a distributable DMG

Packaging uses the optional development tool `dmgbuild`; it is not bundled with the app.

```sh
python3 -m venv /tmp/LocalioBC-dmg-tools
/tmp/LocalioBC-dmg-tools/bin/python -m pip install -r Scripts/requirements-dmg.txt

SIGN_IDENTITY='Developer ID Application: Your Company (TEAMID)' \
DEVELOPMENT_TEAM='TEAMID' \
NOTARY_PROFILE='your-keychain-profile' \
DMGBUILD_BIN=/tmp/LocalioBC-dmg-tools/bin/dmgbuild \
bash Scripts/build-dmg.sh
```

Use your own Developer ID certificate and an existing `notarytool` Keychain profile. Credentials stay in the Keychain and must never be committed. Packaging requires a real Developer ID identity. A public release also requires `NOTARY_PROFILE`; an image without notarization is rejected by the update-feed generator.

The script archives both architectures in Release mode and performs a Developer ID export, which signs Sparkle's nested helpers. It notarizes/staples the app, creates and notarizes/staples a branded DMG, then verifies both architectures, signatures and Gatekeeper acceptance. Artifacts and the checksum are written to `dist/`. Version/build defaults come from the project; `RELEASE_VERSION` and `BUILD_NUMBER` can override them for testing. Use a fresh output directory for each build.

## Mac App Store edition

The [Store status record](AppStore/STATUS.md) tracks the build submitted to Apple, review progress and availability independently of the direct release.

The separate `LocalioBC-AppStore` target/scheme archives the paid Store configuration with sandboxing, a bundled privacy manifest and licence, and copy appropriate for a one-time purchase. It shares editing sources with the direct target, while physically excluding Sparkle, its helpers, update configuration and sandbox exceptions. Both archives and exported Store packages are checked for updater isolation. The public GitHub DMG remains the free direct edition.

The complete [submission kit](AppStore/README.md) includes English/Czech metadata, screenshots, reviewer instructions and original demo clips, privacy/compliance answers, export options and a repeatable build script. Pricing is prepared at **EUR 4.99**, with manual release after Apple approval. Account-side pricing and review submission are not performed by the scripts.

[Product website](https://localiobc.mylocalio.com/) · [Support](https://localiobc.mylocalio.com/support/) · [Privacy policy](https://localiobc.mylocalio.com/privacy/)

## Automatic updates

Direct editions from **1.2.0** onward include the updater. To install 1.4.0 from an earlier updater-enabled version, choose **Check for Updates…** in the LocalioBC menu. If you use 1.1.0 or earlier, install the current direct release manually once to gain the updater. The [Mac App Store manages its own updates](https://developer.apple.com/app-store/review/guidelines/#hardware-compatibility).

- [Sparkle 2.10.1](https://sparkle-project.org/documentation/) supplies **Check for Updates…** in the app menu and Settings. Its native consent prompt offers daily checks and optional automatic downloads; preferences can be changed in Settings. System profiling is disabled. The privacy policy describes the connection metadata sent during an update check.
- The stable feed is `https://localiobc.mylocalio.com/updates/appcast.xml`. It points to immutable, versioned GitHub DMGs and embeds Czech/English markdown release notes inside the signed feed, avoiding a separate notes request or HTML player.
- Both the feed/notes and downloaded DMG require **Ed25519 signatures**. Downloads are verified before extraction; signature failures do not expire into acceptance. Apple Developer ID signing, hardened runtime and notarization provide a separate trust layer. Source files and edits are not sent in update requests.
- Updates defer while exporting, importing, building a preview or uploading to Bunny Storage. An installation waiting for the current session can be resumed from Settings. The ordinary quit path also confirms closing in-memory edits, including install-on-quit paths that bypass Sparkle's relaunch hook.
- The public key is in direct `Info.plist`; the private key stays in the login Keychain under account `com.localiolabs.LocalioBC.sparkle`. Keep an encrypted backup outside the repository. Loss of the signing key requires the documented Sparkle key-rotation procedure or a manually installed recovery release; never publish the private key.

Release order: tests → universal Archive/Developer ID export → notarization/stapling → verified final DMG → Sparkle signing → GitHub upload/verification → signed feed and website publication. Always increase `CFBundleVersion`. Correct a bad release using a higher build, with reverted source if needed.

After `build-dmg.sh` completes, generate the signed feed using the matching Sparkle tools from Xcode's `SourcePackages/artifacts/sparkle/Sparkle/bin`:

```sh
python3 Scripts/generate-update-feed.py dist/v1.4.0-build12/LocalioBC-1.4.0-universal.dmg \
  --app dist/v1.4.0-build12/export/LocalioBC.app \
  --tools-dir /path/to/SourcePackages/artifacts/sparkle/Sparkle/bin
```

The generator verifies Apple tickets, matches the Keychain public key to the app, signs the final payload, and signs the appcast with localized notes from `docs/releases/`. It refuses a feed downgrade or replacement of an existing build with different payload bytes. Upload and verify the DMG **before** committing/publishing the feed. Do not reformat signed XML, alter the DMG after signing, or enable CDN transformations that rewrite the feed. Verify served bytes and signatures after deployment. [Sparkle publishing guide](https://sparkle-project.org/documentation/publishing/).
