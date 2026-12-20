# Mac App Store submission kit

**LocalioBC 1.3.0 (11) is Waiting for Review.** Apple received the corrected build for review on 2 December 2026 at 06:49:29 CET after rejecting build 10 under Guideline 4 (Design). The new **Window > LocalioBC** command reopens the editor after the main window closes. Apple validated the signed universal package.

The Mac App Store edition is a one-time **EUR 4.99** purchase with manual release after approval. The new direct edition is **1.4.0 (12)**. See [the submission history and verified status](STATUS.md).

## Version 1.4.0 (12)

LocalioSound adds a catalog, personal API keys, generated music and optional video processing. The uploaded binary and the version selected for App Review are tracked separately in [STATUS.md](STATUS.md). The 1.4.0 listing and review instructions in this directory are drafts. Resolve [the privacy and content checklist](PRIVACY-AND-COMPLIANCE.md) and arrange private reviewer access before a new review. Preserve the current review in the meantime.

## Historical submission and release integrity

Builds 3, 6, 7 and 9 were withdrawn for replacement. Apple received build 10 on 15 November 2026 at 05:02 CET and reported the window-management issue on 1 December. Build 10 included the paid-edition wording correction for the optional Bunny service. The distribution packages and published direct assets are immutable.

## Distribution artifacts

| Channel | Local artifact | Bytes | SHA-256 |
| --- | --- | ---: | --- |
| Mac App Store build 12 | `dist/app-store-1.4.0-build12/export/LocalioBC.pkg` | 4,314,694 | `9ccd9639a276bcf60b7944ba796fe16c00b13aefb6cc8b7ea0020279121a6400` |
| Free direct build 12 | `dist/v1.4.0-build12/LocalioBC-1.4.0-universal.dmg` | 3,400,523 | `f45480c256fad3f56655fc889ff28e989d3caa14fbed5b4df8c64e25a645e6b0` |
| Mac App Store build 11 | `dist/app-store-1.3.0-build11/export/LocalioBC.pkg` | 2,852,927 | `8d95f54ec26e1bada8c88872c6e833964dabc62930fb23921fdfd9dc93bd51a8` |
| Historical Store build 10 | `dist/app-store-1.3.0-build10/export/LocalioBC.pkg` | 2,845,501 | `e921705073641399c16cffdd7f4faddc8294f0778dbaf847adb18e95b3471970` |
| Free direct build 9 | `dist/v1.3.0-build9/LocalioBC-1.3.0-universal.dmg` | 2,617,903 | `f205d9f9947948f268749fd804d3f007d903568602da46a0171e915f8ebaf505` |

The Store archive for the current review is `dist/app-store-1.3.0-build11/LocalioBC-1.3.0-11.xcarchive`. It contains arm64/x86_64 code and symbols. Exported app signing is Apple Distribution, with a distribution profile; the installer uses the Apple-issued Mac Developer Installer certificate. Strict signature, sandbox, file/bookmark and network grants, privacy manifest, license and Store updater isolation checks passed for the actual packaged app. The Store package contains no Sparkle framework/helpers, SU configuration or updater mach exceptions.

The direct app and DMG are Developer ID signed, notarization Accepted and stapled; strict nested signatures and Gatekeeper assessments passed. Direct 9 and Store 10 contain the same media-upload privacy manifest. Store 10 bundles 316 source-matching English/Czech localization keys; the published direct 9 resources remain unchanged. Store customers receive updates from Apple; the direct edition uses Sparkle with Downloader XPC disabled because the host has outgoing-network access.

The `.pkg` is an App Store Connect/Transporter upload, not a customer installer. The DMG is the direct-distribution installer. Generated archives, packages, reports and signing material remain excluded from Git. For test detail and limitations, see [1.3.0 validation](../docs/releases/v1.3.0-development-validation.md).

## Saved listing and review material

- `metadata/en-US/` and `metadata/cs/`: localized name, subtitle, description, promotional text, keywords, version notes and public URLs for 1.4.0.
- `review/notes-en.txt` contains the draft reviewer instructions for 1.4.0 (12), including LocalioSound access and privacy.
- `review/notes-en-build11.txt`: build 11 window-menu verification steps, local/offline access, optional Bunny credentials, HTTPS/Keychain handling, separate service costs and disclosed affiliate signup.
- `review/demo-clips.zip`: original demo footage; no private media or account details.
- `PRIVACY-AND-COMPLIANCE.md`: source-specific App Privacy, manifest, age-rating, encryption and licensing preparation.
- `assets/icon-1024.png`: source icon; the shipping macOS AppIcon is bundled by Xcode.
- `screenshots/en-US/` and `screenshots/cs/`: existing six numbered 1280 × 800 RGB editor/crop/export artwork images retained in the listing because the underlying editing UI is unchanged. These are not fresh build 10 captures. The build 10 icon was observed in App Store Connect.
- `ReviewContact.local.json`: complete private App Review contact, ignored by Git. Never publish it or add credentials/account screenshots to the review attachment archive.

No app account or sign-in is needed for import, editing, previews or local export. Optional Bunny transfers require a user-owned Storage Zone and write password; no real Bunny upload or account login was used in the automated release checks. If Apple asks to test this optional network feature with dedicated credentials, provide limited test access privately through App Review.

## App Store configuration

| Field | Verified value |
| --- | --- |
| Platform | macOS |
| Name | LocalioBC |
| Primary language | English (US), with Czech localization |
| Bundle ID | com.localiobvideo.app |
| Submitted Store version/build | 1.3.0 / 11 |
| Category | Photo & Video |
| macOS requirement | 14.0 or later |
| Architectures | Apple Silicon and Intel |
| Monetization | One-time EUR 4.99 purchase; no app subscription or IAP |
| Availability | Public distribution in all 175 authorized countries/regions |
| Release | Manual after Apple approval |

Retain the existing Localio Labs team/app record. Verify active membership, Paid Apps Agreement, banking/tax, EU trader and DAC7 status in App Store Connect rather than inferring them from signing success. Germany EUR 4.99 and the Czech Republic CZK 99 equivalent were verified for this submission. The listing must not claim that the Store download is free. The free direct edition is a separate distribution channel and is not an app-feature unlock or alternate in-app payment flow.

## Published privacy and encryption disclosures for 1.3.0

For optional Bunny uploads, the published App Privacy label declares **Photos or Videos** and **Audio Data**, each used for **App Functionality**, **linked to the user** through their Bunny account, and **not used for tracking**. Direct 9 and Store 10 manifests contain those exact categories and purposes, no tracking domains, and the unchanged required-reason API declarations. Do not reuse the historical Data Not Collected answer or claim that video always stays on the Mac.

Local editing/export stays offline; only a confirmed upload sends final media, including retained audio, directly over HTTPS to the user's Bunny Storage account. Localio Labs does not receive the media or Storage Zone password. The password is stored in macOS Keychain. Connection settings, source bookmarks and queue history stay local. Bunny Storage/CDN charges belong to the user's separate Bunny account and do not unlock LocalioBC features.

The external signup link is clearly identified as affiliate and contains the same public referral code for everyone, without app/device identifiers or an embedded SDK/browser. Advertising = Yes was saved in the age-rating questionnaire for this promotion, and Apple displayed 4+. This is not advertising use of uploaded media or tracking; Apple calculates regional ratings.

The app uses system HTTPS/TLS and Keychain, so it does use encryption. The prepared `ITSAppUsesNonExemptEncryption = NO` means no non-exempt encryption; it does not mean unencrypted networking. See the [compliance preparation](PRIVACY-AND-COMPLIANCE.md) and Apple's current questionnaire.

## Completed delivery and deployment for 1.3.0

- Transporter delivered Store **1.3.0 (10)** at **04:55 CET** on 15 November. TestFlight Builds showed **Ready to Submit**, then build 10 was selected and saved for review.
- The prior Store 9 submission (04:34 CET) was withdrawn and showed Developer Rejected before replacement. Apple returned **1 Item Submitted**, then **Waiting for Review**, for Store 1.3.0 (10) at **05:02 CET**. The earlier build 7 replacement remains part of the historical record.
- English/Czech descriptions and promotional text, updated build 10 review notes, published media-upload privacy, age-rating answers, icon, price, 175 regions/public distribution and manual release were verified. The six existing editor/crop/export artwork images were retained; no fresh build 10 listing captures are claimed.
- [Direct release 1.3.0](https://github.com/bradacz/LocalioBC/releases/tag/v1.3.0) is public. An anonymous download matched the final DMG bytes. The initial website feature deployment `51fb2f9` passed with seven public resources returning HTTP 200. Latest SEO commit `8f8a5cd` also deployed successfully through Cloudflare; four English/Czech home/hosting URLs returned HTTP 200 with aligned headings, titles, descriptions, Open Graph/Twitter and JSON-LD. The published article was inspected and the owner-supplied screenshot stayed byte-for-byte unchanged.
- The public update feed matched the signed source and passed EdDSA verification. Its SHA-256 is `ec82ce23f972870977730c74eb6656a3426d0120f7995ae47a83b61e721fa3ca`.
- An unchanged signed 1.2.1 (7) copy offered build 9 from the live feed, downloaded, installed and relaunched into the new Bunny launch screen. Strict signatures, stapled ticket, Gatekeeper and final payload equality checks passed after installation.

The remaining Store work is to await Apple’s review, address any feedback and release build 11 manually after approval. Publish the Store link only after the paid edition actually becomes available. The build scripts themselves never upload or submit automatically.

## Rebuild and validate

Xcode automatic signing uses the existing Localio Labs account and keeps certificates/credentials in Keychain. The script exports locally and checks the actual packaged app. Use a new directory for every archive; future source changes require a new build number for the affected distribution channel and new artifacts; direct build 9 and submitted Store build 10 stay immutable. Historical packages must be validated with their matching source revision because current validators expect the Bunny manifest and network/bookmark grants.

```sh
python3 Scripts/validate-app-store.py --check-live-urls
RELEASE_VERSION=1.4.0 BUILD_NUMBER=12 bash Scripts/build-app-store.sh dist/app-store-1.4.0-build12-rebuild-01
python3 Scripts/validate-release-app.py store dist/app-store-1.4.0-build12-rebuild-01/LocalioBC-1.4.0-12.xcarchive/Products/Applications/LocalioBC.app --version 1.4.0 --build 12 --store-archive
```

For build 11, the 58 existing regression tests passed in one run. The new editor-window regression test passed separately. An independent combined rerun timed out in XCTest. The native window tests and the build 10 validation history are recorded in [STATUS.md](STATUS.md).

Run the shared suite with fresh result paths.

```sh
xcodebuild -project LocalioBC.xcodeproj -scheme LocalioBC \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/localiobc-1.4.0-store12-source-verify \
  -resultBundlePath /private/tmp/localiobc-1.4.0-store12-source-verify.xcresult \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 30 \
  -maximum-test-execution-time-allowance 60 test
```

Runtime checks used Apple Silicon on the available macOS host. Both architectures are present in the signed packages, but no physical Intel or macOS 14 runtime test is claimed. Ad-hoc isolated QA apps and synthetic queue harnesses are separate from the signed distribution packages.

## Upload a new build

Always increment the build number before a new delivery. The rebuild example above is for local checks only. Archive in a fresh directory, validate the package, then upload it with the App Store Connect key configured on the release Mac. Keep the private key in the standard local key directory and all service IDs and logs outside Git.

```sh
pkg="dist/app-store-${RELEASE_VERSION}-build${BUILD_NUMBER}/export/LocalioBC.pkg"
xcrun altool --validate-app "$pkg" --api-key "$ASC_KEY_ID" --api-issuer "$ASC_ISSUER_ID"
xcrun altool --upload-package "$pkg" --api-key "$ASC_KEY_ID" --api-issuer "$ASC_ISSUER_ID" --wait
```

Check the version, platform, build number and processing status in App Store Connect. An upload alone leaves an existing review in place. Record the upload and review states separately. Never replace a pending submission as a side effect of uploading a new binary.

## Reproduce screenshot artwork

For a future screenshot refresh, capture the current native editor, pending 9:16 crop and separate export in both languages. The current 1.3.0 listing retains the existing six artwork images and does not claim new build 10 captures. Use actual app-window captures; do not draw fake controls. Place ignored originals in `AppStore/screenshots/raw/{en,cs}-{editor,crop,export}.png`, with the pointer on the title bar. The standard window is 1180 × 760 logical points.

```sh
swiftc Scripts/build-store-screenshots.swift -o /private/tmp/localiobc-build-store-screenshots
/private/tmp/localiobc-build-store-screenshots
```

The existing compositor excludes the native title bar/screen-sharing indicator, preserves the app content and adds localized marketing headings. Output is 16:10, 1280 × 800 RGB PNG without alpha. Inspect all six final images before upload. Restore the app's system-language preference after screenshot work.

## Apple references

- [App Store provisioning](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/)
- [Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
- [Pricing](https://developer.apple.com/help/app-store-connect/manage-app-pricing/set-a-price/)
- [App privacy](https://developer.apple.com/app-store/app-privacy-details/)
- [Privacy manifest data declarations](https://developer.apple.com/documentation/technotes/tn3184-adding-data-collection-details-to-your-privacy-manifest)
- [Encryption documentation](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/)
