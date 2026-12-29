# Releasing SimDeck

SimDeck ships as `SimDeck-<version>.dmg`: a signed `SimDeck.app` and a shortcut to
`/Applications`, so people install it by dragging. Everything below runs on a Mac
with Xcode 16 or later, or on GitHub Actions.

## The scripts

| Script | What it does |
| --- | --- |
| `scripts/build-app.sh` | Builds `SimDeck` and `simdeckctl` in release mode for Apple silicon and Intel, joins them into universal binaries, assembles `dist/SimDeck.app`, draws the icon and signs it. |
| `scripts/make-icon.sh` | Turns the app icon (`assets/AppIcon-1024.png`) into `AppIcon.icns` with `sips` and `iconutil`. Called by `build-app.sh`; if it fails, the app keeps the default icon. To change the icon, edit `assets/AppIcon.svg` and run `scripts/render-icon.py` (needs Python with `cairosvg` and `Pillow`). |
| `scripts/make-dmg.sh` | Packs the app into `dist/SimDeck-<version>.dmg` with an `/Applications` shortcut. |
| `scripts/notarize.sh` | Sends the DMG to Apple's notary service and staples the ticket. Skips (exit 0) when no Apple credentials are set. |

```sh
scripts/build-app.sh                 # universal app, ad hoc signed
ARCHS="$(uname -m)" scripts/build-app.sh   # quicker: this Mac's architecture only
scripts/make-dmg.sh
scripts/notarize.sh                  # only does something with credentials set
open dist
```

### What goes into the bundle

```
SimDeck.app/Contents/
  Info.plist           CFBundleIdentifier io.github.abdelrahman-yasser-1.simdeck,
                       version from VERSION, build number = commit count,
                       LSUIElement false (a normal app with a Dock icon; Settings can hide it), macOS 14.0 minimum
  MacOS/SimDeck        the app
  Helpers/simdeckctl   the command line tool
  Resources/AppIcon.icns
```

The bundle ID is `io.github.abdelrahman-yasser-1.simdeck`, based on the GitHub account,
so it needs no domain. It is set in one place, `BUNDLE_ID` in `scripts/build-app.sh`.
Changing it later resets people's settings (they live under the bundle ID), so pick the
final one before the first public release.

## Cutting a release

1. Update `VERSION` (such as `0.2.0`) and merge it to `main`.
2. Tag it and push the tag:
   ```sh
   git tag v0.2.0
   git push origin v0.2.0
   ```
3. The **Release** workflow (`.github/workflows/release.yml`) builds the app and DMG on
   macOS 26 with Xcode 26 (so the Liquid Glass look is built in), uploads the DMG as a
   build artifact and creates the GitHub release `v0.2.0` with the DMG attached and notes
   made from the merged pull requests. Versions starting with 0 and tags with a suffix,
   such as `v1.0.0-beta.1`, are marked as pre-releases. It stops if the tag doesn't match `VERSION`.

To try a build without releasing, run the workflow by hand: **Actions › Release › Run workflow**.
The DMG is attached to the run as an artifact. Tick **publish** there to also make the tag
`v<VERSION>` from that commit and publish the release, without pushing a tag yourself.

## Signing and notarization (optional)

Without an Apple Developer account the app is signed **ad hoc**. It works, but on first
launch macOS says it can't check the app for malicious software, and people confirm it once
(right-click › Open on macOS 14; System Settings › Privacy & Security › Open Anyway on
macOS 15 and later). The README explains this.

With a Developer ID and notarization, macOS opens it without any warning. You need a paid
Apple Developer Program membership.

### One-time setup

1. In Xcode › Settings › Accounts, or at developer.apple.com › Certificates, create a
   **Developer ID Application** certificate.
2. In Keychain Access, export the certificate with its private key as a `.p12` file with a password.
3. Make an **app-specific password** for your Apple ID at account.apple.com › Sign-In and Security.
   (Or create an App Store Connect API key with the Developer role; see below.)
4. Find your 10-character **Team ID** at developer.apple.com › Membership details.

### Secrets for GitHub Actions

Add these under the repository's **Settings › Secrets and variables › Actions**:

| Secret | Value |
| --- | --- |
| `SIGN_IDENTITY` | The certificate's full name, such as `Developer ID Application: Your Name (ABCDE12345)` |
| `DEVELOPER_ID_P12_BASE64` | The `.p12` file as base64: `base64 -i DeveloperID.p12 \| pbcopy` |
| `DEVELOPER_ID_P12_PASSWORD` | The password you gave the `.p12` |
| `APPLE_ID` | Your Apple ID email |
| `TEAM_ID` | Your Team ID |
| `APP_PASSWORD` | The app-specific password |

The workflow then imports the certificate into a temporary keychain, signs the helper and
the app with the hardened runtime and a secure timestamp, signs the DMG, notarizes it and
staples the ticket. Each of these steps is skipped when its secrets are missing, so the
workflow keeps working without them. Set all six together: `SIGN_IDENTITY` without the
certificate makes signing fail.

### Signing on your own Mac

With the certificate in your login keychain:

```sh
export SIGN_IDENTITY="Developer ID Application: Your Name (ABCDE12345)"
scripts/build-app.sh
scripts/make-dmg.sh

# Either an app-specific password…
export APPLE_ID="you@example.com" TEAM_ID="ABCDE12345" APP_PASSWORD="abcd-efgh-ijkl-mnop"
# …or an App Store Connect API key:
# export API_KEY_PATH="$HOME/.keys/AuthKey_XXXX.p8" API_KEY_ID="XXXX" API_ISSUER_ID="uuid"
scripts/notarize.sh
```

Check the result:

```sh
codesign --verify --deep --strict --verbose=2 dist/SimDeck.app
spctl --assess --type execute --verbose=2 dist/SimDeck.app     # "source=Notarized Developer ID"
xcrun stapler validate dist/SimDeck-*.dmg
```

Notes:

- The app needs no entitlements: it isn't sandboxed (it runs `xcrun simctl` and `adb`),
  and the hardened runtime allows starting other programs.
- `notarize.sh` notarizes the DMG, which also covers the app inside it. The ticket is
  stapled to the DMG; a copied-out app is checked online on first launch. To staple the app
  too, notarize a zip of the app first (`ditto -c -k --keepParent dist/SimDeck.app SimDeck.zip`,
  submit, `xcrun stapler staple dist/SimDeck.app`), then make and notarize the DMG.
- If Apple rejects a submission, `notarize.sh` prints Apple's log, which names the file and problem.

## Automatic updates with Sparkle (later)

SimDeck doesn't check for updates yet: the first version has no third-party runtime
dependencies and there is no place to host an update feed. When that changes,
[Sparkle](https://sparkle-project.org) 2 is the usual choice for apps outside the App Store:

1. Add the package to `Package.swift`:
   `.package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0")`, and
   `.product(name: "Sparkle", package: "Sparkle")` to the `SimDeck` target.
2. `build-app.sh` must then copy `Sparkle.framework` into `Contents/Frameworks/`, add
   `@executable_path/../Frameworks` to the binary's run paths
   (`install_name_tool -add_rpath`), and sign the framework's helpers (`Autoupdate`,
   `Updater.app`, the XPC services) before the app, inside out.
3. Make an EdDSA key pair with Sparkle's `generate_keys` tool. Keep the private key as a
   repository secret (such as `SPARKLE_PRIVATE_KEY`); put the public key in Info.plist as
   `SUPublicEDKey`.
4. Add `SUFeedURL` to Info.plist, pointing at an `appcast.xml`. GitHub Pages on this repo
   works, such as `https://abdelrahman-yasser-1.github.io/simdeck/appcast.xml`.
5. In the app, keep one `SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)`
   (for example in `SimDeckApp`) and add a "Check for Updates…" button to the panel footer or Settings.
6. In the release workflow, after notarizing, run Sparkle's `sign_update` on the DMG and
   `generate_appcast` (or append an item by hand) and publish the updated `appcast.xml`.

Sparkle requires the app to be signed consistently between versions, so turn on Developer ID
signing before shipping the first build with Sparkle in it.
