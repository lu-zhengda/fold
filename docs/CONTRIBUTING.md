# Contributing to Fold

For ideas, bugs and feedback, [choose an issue form](https://github.com/lu-zhengda/fold/issues/new/choose). Read the [security policy](../SECURITY.md) for private reports.

Keep clipboard data on the Mac. Use sample clips in tests and screenshots. Leave out personal data, local paths and raw logs.

## Build from source

With Xcode 26 or later installed, run the build script.

```sh
./script/build_and_run.sh
```

The script builds and opens `dist/Fold.app`. You can open the bundle directly on subsequent launches or move it to Applications.

## Verify

With [Gitleaks 8.30.1](https://github.com/gitleaks/gitleaks/releases/tag/v8.30.1) on your PATH, run `./script/lint-secrets.sh` in a full clone. Like CI’s `secret-scan` job, it checks all local Git refs and the working tree with redaction enabled.

Run the app checks on a Mac with Xcode installed.

```sh
./script/verify.sh
```

The harness runs the Swift tests with coverage, builds a universal app using the release packaging code, and mounts the resulting DMG to check the app, signature, deployment targets, and Applications shortcut. CI also launches and quits the packaged app in a disposable GUI session and uploads `.build/verification/coverage.json`. For a local launch check that keeps the general clipboard unchanged, run `FOLD_SMOKE_ISOLATED=1 ./script/verify.sh --launch`. Without that variable the launch check writes synthetic copies to the general clipboard. The checker uses a disposable library and encryption key, verifies ordering and deduplication, and confirms that a confidential sample is masked in the index and preserved in the encrypted payload.

To verify a published release, use a Mac with Xcode, GitHub CLI, and jq.

```sh
./script/verify-release.sh v1.0.0
```

Omit the version for the latest stable release. This downloads the public assets, checks the SHA-256, applies download quarantine, and checks both the image and embedded app against Fold’s Developer ID team, notarization tickets, and Gatekeeper. Each published stable release triggers this check.

After updating the tap, run **Actions → Verify published Fold → Run workflow** with the Homebrew option enabled. The runner checks the current cask’s version, URL, digest, and app-only installation, installs it, and starts the installed executable to verify that it registers as a menu bar app. On a desktop Mac, open Fold from Applications to verify the first-launch experience in Finder. To reproduce that installation on a disposable Mac, run `./script/verify-release.sh --install-cask`. It installs Fold in Applications and leaves the Homebrew receipt available for inspection.

### Finder keyboard check

In Finder, copy a test folder containing a small file, then copy a different item. Open an empty destination folder. Press **Control–Option–V**, select the earlier folder with the arrow keys, and press **Return**. If the shelf button said **Copy**, press **Command–V** in Finder. Open the resulting folder and verify the file contents. Repeat after relaunching Fold to exercise the saved file grant. An accessible folder should restore immediately. For a folder that requires permission, cancelling the picker should preserve the clipboard. This interactive check complements the automated file-reference tests.

## Site

Edit static files in `site/public/`. Run `python3 site/check.py` from the repository root. Pages publishes this directory after a successful check on main. Site-only pull requests run the site validator as `test` and the same `secret-scan` as app changes. Mixed changes also run the app suite.

## Pull requests and releases

Open a pull request against main with a title like `fix(shelf): keep search focused`. Use the headings Why, What changed, Blast Radius and Verification at level two and a standalone `Refs ZHE-123` line with the issue number. Keep the body within 40 lines.

Maintainers squash merge changes. Only app releases need a semver label. See the [release guide](RELEASING.md) for signing, publishing and recovery.
