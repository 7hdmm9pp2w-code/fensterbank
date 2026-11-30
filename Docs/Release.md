# Release

## Local app bundle

```sh
./Scripts/build-app.sh
```

Output: `build/Release/Fensterbank.app` with the Finder extension in
`Contents/PlugIns/FensterbankFinderSync.appex`. The script signs with the first
installed code-signing certificate, with `FENSTERBANK_SIGNING_IDENTITY`, or ad hoc
(`FENSTERBANK_SIGNING_IDENTITY=-`). The app and the extension share no App Group: the
app writes the button's list to `~/Library/Application Support/Fensterbank/finder-button.json`,
which the extension may read through a read-only sandbox exception, so any signature
works.

The extension is signed first, with its sandbox entitlements, and the app around it
afterwards. Never use `codesign --deep` to sign: it would give the extension the app's
entitlements.

## Release package

```sh
./Scripts/package-release.sh
```

Builds a universal app (Apple silicon and Intel), signed ad hoc so the signature names
no person, checks both binaries for both architectures and writes
`build/Package/Fensterbank-<version>.zip` with its SHA-256. The unpacked app is built in
a temporary folder; a second copy in the project would register a second Finder
extension with the same identifier.

Then update the cask in `7hdmm9pp2w-code/homebrew-tap` (`Casks/fensterbank.rb`): set
`version` and `sha256` from the `.sha256` file.

Publish it as a GitHub release:

```sh
gh release create v<version> build/Package/Fensterbank-<version>.zip \
  build/Package/Fensterbank-<version>.zip.sha256 \
  --repo 7hdmm9pp2w-code/fensterbank --title "Fensterbank <version>" --notes-file <notes>
```

## Developer ID and notarization

Releases are not notarized yet. With a Developer ID Application certificate:

```sh
FENSTERBANK_SIGNING_IDENTITY="Developer ID Application: Example (TEAMID)" \
  ./Scripts/package-release.sh
xcrun notarytool submit build/Package/Fensterbank-<version>.zip \
  --keychain-profile FENSTERBANK_NOTARY --wait
# unpack the zip, staple the app, and pack it again with ditto
```

The build script uses `--timestamp=none`; notarization requires a secure timestamp, so
switch it to `--timestamp` for that build. The `FENSTERBANK_NOTARY` keychain profile is
created locally with `notarytool store-credentials`. Credentials are never stored in this
repository.

## Release checklist

- Run `swift test`.
- Install the packaged app on a clean account, switch on the Finder extension and add the button to the toolbar.
- From the Finder button: save the front window, restore it, delete it after confirmation.
- Verify the extension menu follows the language chosen in the app.
- Run the Finder manual test plan on macOS 14 and the current macOS release.
- Verify first-run Automation consent from the signed app bundle.
- Verify permission denial, later grant, and revocation.
- Verify Open and confirmed Replace modes.
- Close the main window and verify menu-bar Open results, errors, and Replace confirmation remain visible.
- Verify Save & Close never closes after a forced persistence failure.
- Verify display removal and at least one real multi-display arrangement.
- Confirm Finder tabs are described as best effort, not full fidelity.
- Verify separate Finder windows with identical bounds are not merged into one tab group.
- Verify duplicate tab titles are either matched unambiguously or rejected without writing.
- Verify overlapping multi-tab windows restore tabs into the intended physical window.
- Verify a failed Command-T is detected before changing the current tab target.
- Verify a newer unsupported workspace Schema is preserved and reported as incompatible rather than damaged.
- Confirm logs do not expose private paths in the release build.
- Notarize, staple, and assess the exact artifact to distribute.
