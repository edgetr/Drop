---
name: drop-release
description: Ship or verify edgetr’s Drop macOS menu bar app, its Sparkle update, DMG installer or Drop website. Use for a ready Drop PR, stable release, interrupted draft or release check.
---

# Drop release

Use the matching worktree of `edgetr/Drop`. Confirm the remote and read current project instructions before acting. If invoked without a clear target, inspect and report candidates. A status check is read-only. For a dry run, isolate any generated changes and skip external writes, including notarization. Use only the merge, publication, deployment or installation authority in the request.

## Select the source

Check branch, status, worktrees, the requested PR's base, head SHA, files, approvals and checks. Compare the proposed release with the last published build as well as the PR diff. Flag unrelated changes before including them. For a release from main leave open PRs alone. Prepare any needed version and notes changes before final PR verification. For a requested merge, verify the exact head, follow project merge rules, confirm the resulting main SHA and rerun affected checks if the source changed. After a merge, follow the global "Clean up after merges" rule.

Before publishing, check for an existing tag, draft, release and in-flight upload. Use a clean checkout of the intended pushed main commit. Preserve local edits. Keep signing material private. If a step is interrupted, reconcile existing receipts and artifacts before retrying. Never replace an existing public version in place.

Read `RELEASING.md`, `README.md`, `Scripts/release`, `Scripts/distribute` and `Scripts/publish`. App code, embedded media tools, packaging and updater changes may need a stable release. Route `website/` separately. Skip binary publication for evidence, tests or documentation alone.

## Prepare a stable build

1. Inspect the existing public feed and GitHub drafts. Raise the dotted `CFBundleShortVersionString` in `Info.plist` and increase numeric `CFBundleVersion` beyond the signed feed. Write `Releases/v<version>.md` or confirm generated release notes are appropriate. Land the version and notes through the authorized workflow.
2. Use an Apple silicon Mac with Xcode, Python 3, XcodeGen, ffmpeg and ImageMagick. Run `Scripts/build` then `Scripts/check` with `LIVE` unset. Inspect results in the directory recorded by `.build/latest`. These use isolated fixtures. Check `Evidence/README.md` for what still requires Finder interactions. Use `Scripts/package` for requested local packaging.
3. Verify `DROP_SIGN_IDENTITY`, `DROP_NOTARY_PROFILE`, the Sparkle account (normally `edgetr.Drop`), `SUPublicEDKey` and `SUFeedURL` per the guide. Check overrides for unintended forks. Require empty `git status --porcelain`, including untracked files, and HEAD equal to the live GitHub main SHA. If local skill files keep the checkout dirty, use a separate clean clone of that same verified revision for packaging and publication. Leave the skills in place and keep the release script’s clean-tree check intact.

## Publish and verify

Run `Scripts/release` once for an authorized stable release. It builds and signs, collects media sources, notarizes, staples, regenerates the ZIP, signs the update and feed, checks the extracted ZIP, then promotes the draft to Latest. A standalone tag does not update installed copies. Keep experiments as prereleases.

If interrupted, compare the draft target and uploaded assets with the verified local build. Preserve the prior complete Latest until all files pass. Resume only missing steps for that exact build. If a bad build became public, ship a higher build number.

- Verify the tag SHA, Latest status, and the five files `Drop-<version>.dmg`, `Drop-<version>.zip`, `appcast.xml`, `Media-Sources.tar.gz` and `SHA256SUMS`. Compare the sums with local output and run `shasum -a 256 -c SHA256SUMS` in an isolated download directory.
- Fetch `https://github.com/edgetr/Drop/releases/latest/download/appcast.xml`. Repeat the feed and ZIP signature checks from `Scripts/publish` against the downloads. Verify the feed URL points to the exact ZIP, its build and length match, and the DMG passes staple and image checks. Test Check for Updates on a previous installation when available without replacing a personal install unasked.
- For site changes check the Vercel link in `website/` (project `drop-mac`), its Git integration and production alias before deploying. Confirm the intended revision on `https://drop-mac.vercel.app`. Check both the latest release lookup in `website/site.js` and the pinned fallback in `website/index.html`. Keep a working fallback until a new DMG exists.

Report the commit, version and build, release link, verification of the artifacts and live feed, actual update test status, and site results including any older fallback.
