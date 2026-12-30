# Releasing

For maintainers. Contributors don't need any of this.

- [Mac](#mac)
- [iPhone and iPad](#iphone-and-ipad)
- [iCloud schema](#icloud-schema)
- [Signing](#signing)

## Mac

1. Check [the iCloud schema](#icloud-schema) if any model changed.
2. Fetch `main`, then tag a commit on it `vX.Y.Z` and push the tag.
3. The Release workflow builds from the tag while running the remaining checks.
   It signs, notarizes, verifies and publishes the DMG, ZIP and `SHA256SUMS.txt`.
4. Edit the generated notes: lead with what people will notice, in their words.

Let the workflow publish. A build made on your own Mac skips the clean checkout.
`Tools/verify-release.sh` rejects a build that contains the build machine's folder
names. The workflow keeps the debug symbols in its `release-logs` artifact for 90 days;
download them if you want to read crash reports from that version later.

The tag always gets its own versioned build. For each Mac suite, the workflow
requires a pass from this run or a matching CI run within the last day. It can
use a push to `main` with the same commit and diff base, or a pull request with
the same merge tree and parents. A partial pass covers only the suites CI
selected. Missing evidence means running the checks again.

### Automatic dot pickup

The Mac build downloads the arm64 runtime-only archive from
[OpenAI's tunnel release](https://github.com/openai/tunnel-client/releases/tag/v0.0.23).
`Tools/DotSetup/runtime.py` checks the archive and executable hashes before
embedding it. The app never downloads executable code. Packaging signs both
helpers for sandbox inheritance before signing Openlist. The app verifies
their identities before passing credentials.

When updating the pin, check both digests against the new release, review
the runtime flags and refresh `Tools/DotSetup/DependencyNotices.txt` from
the matching license inventory, Go toolchain and modules verified against
the runtime source archive's `go.sum`. The build also includes the upstream
license, notice and dependency inventory in `Contents/Resources/OpenAITunnel`.
Run `./Tools/check.sh mcp` to exercise the signed helpers with a disposable
local server, including teardown after a forced quit.

### Package locally

To test packaging without publishing:

```sh
./Tools/check.sh --build 0.1.0 1 &&
SIGNING_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
APP_PROVISION_PROFILE='/path/to/Openlist-DeveloperID.provisionprofile' \
NOTARY_PROFILE='your-notarytool-profile' \
  ./Tools/package-release.sh 0.1.0 1
```

Instead of `NOTARY_PROFILE`, you can set `NOTARY_KEY_PATH`, `NOTARY_KEY_ID` and
`NOTARY_ISSUER_ID`. Packages go to `dist/`. Check a fresh copy with
`codesign --verify --deep --strict`, `xcrun stapler validate` and
`spctl --assess --type execute`.

The app and DMG each need Apple's acceptance. If an accelerated upload aborts
with a connection timeout before any parts complete, the script tries the
direct endpoint once. After submission it records the ID in
`build/release/notarization.json` or `build/release/dmg-notarization.json`.
If waiting fails, look up that ID with `xcrun notarytool info` before rerunning
packaging. Repackaging creates fresh signatures and submits new files.

## iPhone and iPad

`Tools/prepare-ios-release.py` archives, exports and validates a build. It doesn't
upload anything. It reads an App Store Connect team key from
`~/.config/openlist/release/config.json` (`key_path`, `key_id`, `issuer_id`).

```sh
python3 Tools/prepare-ios-release.py 1.8 14            # version and an unused build number
python3 Tools/prepare-ios-release.py 1.8 14 --check    # again before uploading
```

- If it's interrupted, run the same command. It keeps the archive, the export and the logs
  in `~/Library/Application Support/OpenlistRelease`. It deletes Xcode's `DerivedData`
  there once the archive is stored, because nothing after that needs it.
- To start before a merge, add `--candidate <commit>`. After the merge, `--check`
  accepts the build only if the files are identical.
- If export fails with a cloud signing permission error, sign in to Xcode with an
  account that can sign for the team and add `--xcode-export`.

Check App Store Connect for an existing upload before sending a build or retrying
an interrupted transfer. To pass the exact validated path to `altool`, set
`API_PRIVATE_KEYS_DIR` to the key's directory and export it. Set `KEY_ID` and
`ISSUER_ID` to the corresponding values from the configuration.

```sh
ipa=$(python3 Tools/prepare-ios-release.py 1.8 14 --ipa-path) &&
  xcrun altool --upload-app -f "$ipa" --api-key "$KEY_ID" --api-issuer "$ISSUER_ID"
```

`--ipa-path` performs the same checks as `--check` and prints only the path.
Confirm processing, TestFlight, review and availability separately in App Store Connect.

## iCloud schema

Before the first iCloud release, and after any change to a model:

1. With a development-signed build, run `Tools/run-cloud-sync-checks.sh` with
   `--account-only`, `--connection`, `--initialize-schema` and `--run`. Stop if any step
   fails or can't confirm it cleaned up.
2. Review the record types, fields and indexes in CloudKit Console, then
   [deploy the schema to production](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema).
3. Install a Release build on two devices with the same Apple Account. Create, edit and
   delete tasks, add an image, go offline and back, and check the widgets, using data you
   can throw away.

CI can't do this, and passing tests don't show that production is ready. Never
initialize the schema from a production build.

## Signing

The Release workflow lists the secrets it needs. Keep their values, profiles and keys
out of the repository.

The Mac app needs a **Developer ID** provisioning profile for its App ID, because of
iCloud and push. The profile must allow the app's container, CloudKit, the production
iCloud environment and production push. Development and Mac App Store profiles won't
work. Make a new one after changing capabilities, containers or certificates, and before
it expires.

`Tools/prepare-release-signing.py` checks the profile, embeds it and compares the signed
app against it. `./Tools/run-signing-checks.sh` tests that with invented profiles and
never touches the Keychain. The widget and the MCP helper get neither iCloud nor push.

Apple's references:
[supported capabilities](https://developer.apple.com/help/account/reference/supported-capabilities-macos),
[provisioning profiles](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles)
and [debugging sync](https://developer.apple.com/documentation/technotes/tn3164-debugging-the-synchronization-of-nspersistentcloudkitcontainer).
