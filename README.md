<img src="assets/icon.svg" width="64" height="64" alt="">

# OpenerUsage

An unofficial fork of [OpenUsage](https://github.com/robinebers/openusage) that adds **Kimi Code** usage.
It is not affiliated with or endorsed by OpenUsage.

This repository holds no copy of upstream. It holds the changes, and splices them into every upstream
release.

## Kimi

Add a **Kimi** account for an international kimi.ai account, or **Kimi (CN)** for a mainland China
kimi.com account, from the app's Accounts screen, and approve the device code on that site. The card
shows the 5-hour session, weekly, and monthly windows Kimi reports, and the membership plan. API keys
are not supported.

## What else differs from upstream

- Name, icon, logo, bundle id (`wtf.shrimp.openerusage`), Keychain items, and update feed, so it installs
  beside OpenUsage. Accounts are added again.
- No analytics or crash reports. The usage-sharing setting upstream shows has nothing to send.
- The command-line helper keeps the name `openusage`; installing it replaces upstream's link.
- Builds are ad-hoc signed, without the hardened runtime, and not notarized. macOS blocks the first launch: open the app once from
  System Settings > Privacy & Security, or run `xattr -dr com.apple.quarantine /Applications/OpenerUsage.app`.
  Updates are verified with the fork's own EdDSA key. After an update, macOS may ask again whether the app
  may read its Keychain items.

## How releases are trailed

[`.github/workflows/splice.yml`](.github/workflows/splice.yml) checks hourly for upstream releases that
have none here. For each it runs [`splice.sh`](splice.sh), upstream's tests, the rename, and upstream's
own `script/release.sh`, then publishes the DMG and appcast under the same tag and channel. A release
whose code moved too far fails the splice and opens an issue; nothing ships without Kimi.

`splice/apply.py` holds every edit to upstream files, each anchored on upstream text. `splice/kimi/` and
`splice/brand/` hold the files copied in. The app icon's source is `assets/AppIcon.icon`; after changing
it, recompile `splice/brand/assets/AppIcon.prebuilt` with upstream's `script/compile_icon.sh` steps
(`xcrun actool assets/AppIcon.icon --compile splice/brand/assets/AppIcon.prebuilt --app-icon AppIcon ...`). After fixing a splice, rebuild a tag from the workflow's
**Run workflow** button; give a revision if that tag is already published here.

## Build locally

```sh
./splice.sh v0.8.2-beta.1
cd build/v0.8.2-beta.1
script/test_quiet.sh
python3 -I ../../splice/apply.py brand .
CODESIGN_IDENTITY=- SPARKLE_PUBLIC_KEY="..." \
  OPENUSAGE_VERSION=0.8.2-beta.1 ALLOW_UNNOTARIZED=1 \
  FEED_URL=https://shrimpwtf.github.io/openerusage/appcast.xml ./script/release.sh
```

## Setting up publishing

The repository is `shrimpwtf/openerusage`, with GitHub Pages serving the `gh-pages` branch. Each
release job runs in the `release` environment, which waits for the owner's approval in the Actions tab
before it builds upstream's code and signs the update feed. Both settings belong to that environment.

| Setting | Kind | Value |
|---|---|---|
| `SPARKLE_PUBLIC_KEY` | variable | base64 EdDSA public key |
| `SPARKLE_PRIVATE_KEY` | secret | its base64 private key |

The private key is also kept in the owner's login Keychain under the Sparkle account `openerusage`.

GitHub pauses scheduled workflows in a repository with no commits for 60 days; re-enable it from the
Actions tab if upstream goes quiet.

## Credits

OpenUsage is MIT-licensed work by Robin Ebers and contributors. The Kimi mark and notes on Kimi's usage
API come from [CodexBar](https://github.com/steipete/CodexBar) (MIT).
