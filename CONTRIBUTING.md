# Contributing to Openlist

Thanks for helping. Bug reports, ideas, documentation fixes and pull requests are
all welcome.

## Report a bug or suggest something

[Open an issue](https://github.com/alisoliman/openlist/issues/new/choose). For a
bug, include your Openlist and system versions and the steps that led to it.
Issues are public, so remove personal tasks and names from screenshots.

Report security problems [privately](SECURITY.md) instead.

## Make a change

1. For anything larger than a small fix, open an issue first so we can agree on
   what it should do.
2. Fork the repository and build it. You need macOS 27 and Xcode 27, but no Apple
   developer account:

   ```sh
   ./Tools/build-dev.sh --open
   ```

   This opens **Openlist Dev**, which has its own data and settings, so your own
   tasks are never involved.
3. Make the change on a branch. [Development](docs/DEVELOPMENT.md) explains where
   things live, and [Design](docs/DESIGN.md) covers colour, motion, wording and
   accessibility.
4. Run the checks for what you touched. `./Tools/check-changed.sh` runs the suites CI
   would and names any iOS tests your change needs. To choose for yourself:

   ```sh
   OPENLIST_CHECK_JOBS=2 ./Tools/check.sh  # all Mac suites, two workers
   ./Tools/check.sh capture voice          # only the suites you name
   ./Tools/run-ios-checks.sh               # iPhone build, unit and UI tests
   OPENLIST_IOS_PART=ipad ./Tools/run-ios-checks.sh
   ```

   CI runs the suites your change needs, so running the closest ones first is
   enough.
5. Open a pull request. Say what was wrong, what happens now, and what you checked.
   Add a screenshot or recording if something looks different.

## What makes a change easy to merge

- It does one thing, without unrelated formatting.
- It adds or updates a check when it changes logic, saved data, export or editing.
- Interface changes are tried in the real app, in light and dark, with the keyboard,
  and with larger text on iPhone.
- New fields on saved data are optional, so older libraries and backups still open.
- Test data is invented. Never use real people, companies or your own tasks.

## Merge a pull request

For maintainers. Once the repository requires CI's `done` check, let GitHub merge when
it passes:

```sh
gh pr merge --auto --merge <number>
```

`main` then reuses the tests that passed instead of running them again on the same files.
If `done` fails because GitHub had no Mac for a job, run `gh run rerun <run-id> --failed`,
and the merge goes ahead once it passes. Without that requirement, as for a pull request
into another branch, `--auto` merges at once.

`done` passes with a warning when GitHub's Macs can't run the iPhone and iPad tests, and
the merge doesn't stop for it. If a change could break one,
[run them yourself](docs/DEVELOPMENT.md#iphone-and-ipad) first.

Don't lift the requirement to get one change in: GitHub would then merge every pull
request that has auto-merge on, even after a failed check.

## Code of conduct

Everyone taking part is expected to follow the [code of conduct](CODE_OF_CONDUCT.md).

By contributing, you agree that your work is licensed under the repository's
[MIT license](LICENSE).
