# Publishing updates

Use `Scripts/release` from a trusted Mac. A tag or a release created in the GitHub website alone will not update installations. Every stable **Latest** release needs the signed `appcast.xml` and the exact ZIP it references. Keep experiments marked as prereleases.

## One-time setup

* Install the [build dependencies](README.md#build-and-test) and GitHub CLI. Authenticate with write access to the repository.
* Install the Developer ID Application identity in Keychain and configure a Keychain profile with `xcrun notarytool store-credentials`. Export `DROP_SIGN_IDENTITY` and `DROP_NOTARY_PROFILE` with the identity and profile names.
* Use the existing Sparkle private key in the releasing Mac’s Keychain under account `edgetr.Drop`. Keep a secure offline backup. Never commit private keys or tokens. Running `Scripts/sparkle` followed by `.build/sparkle/bin/generate_keys --account edgetr.Drop -p` prints only the public key for comparison with `SUPublicEDKey` in Info.plist.

## Each release

1. Increase the numeric `CFBundleVersion` and the dotted `CFBundleShortVersionString` in Info.plist. For example, after 1.2 (3), use 1.3 (4).
2. Write `Releases/v1.3.md` for that version, or let GitHub generate notes. Commit the changes, push main, and check that the working tree is clean.
3. Run `Scripts/release`. It validates the release settings, builds the app, collects corresponding media sources, signs and notarizes the app and installer, signs the ZIP and feed, and tests the extracted ZIP. It uploads all assets to a draft before making it public and marking it Latest.
4. Open the release on GitHub. Verify the public feed and test **Check for updates…** on a previous installation.

If publishing is interrupted, check the draft and its assets before retrying. Keep the last complete release marked Latest until the new one is ready. Correct a bad public build by shipping a higher build number.

## Forks

Use a new bundle identifier, your own `SUFeedURL`, an independent Sparkle key pair and your own Developer ID. Set `DROP_REPO` to your owner/repository and `DROP_UPDATE_ACCOUNT` to your new key account. See [Sparkle’s signing guide](https://sparkle-project.org/documentation/) before distributing builds.
