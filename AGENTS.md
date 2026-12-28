# For coding agents

[Development](docs/DEVELOPMENT.md) is the full guide. These rules keep builds and tests from
overloading the Mac you work on, or the five Macs CI can use.

- **Build and test with the scripts in `Tools/`**, such as `./Tools/build-dev.sh`, not your own
  `xcodebuild`. If none fits, copy the closest one's command: a new `-derivedDataPath` compiles
  everything again. For a simulator, name one device or add `ARCHS=arm64`, to leave out Intel.
- **Run the checks your change needs.** `python3 Tools/ci-scope.py --files <every changed path>`
  lists them (relative paths only). CI runs its `suites` on the pull request, so as you work run
  only the closest, in one `./Tools/check.sh <suites>` to share compiled code. Run every suite if it
  says `check=full` and names none, and before you package a release. Leave `--build` to CI.
- **Run one build, check or simulator at a time**, counting other checkouts and agents you start.
  Look first: `lsof -bw -a -d cwd -c xcodebuild -c swift-frontend` shows each build's folder, and
  `xcrun simctl list devices booted` the simulators. Each takes a core or more: shut yours down
  when you stop testing. Wait for the rest, but don't stop what you didn't start. Scripts that use
  a simulator take turns by themselves: `Waiting for another simulator run to end`, every five
  minutes, is not a stall. After half an hour, ask, or leave the check to CI and say so.
- **Run only the iOS tests you need**, all in one `./Tools/run-ios-checks.sh`, by naming them in
  `OPENLIST_IOS_TEST="unit TaskSwipeUITests ShellUITests/testTabsCaptureAndSettings"`. `unit` is
  the unit tests. To run others before you edit, add `--test-without-building`.
  Ten minutes after waiting and building, or thirty on a busy Mac, it should have printed
  `Booted the simulator`, unless you set `OPENLIST_IOS_UDID`. If not, stop it and the simulator
  `build/ios/boot.log` names. Retry once, with nothing else running and 15 GB of disk free. Once
  booted, leave it alone: it ends by itself if no test starts or one hangs, which can take an hour.
  If the retry stalls too, or a run says `These tests did not run`, report that and stop there.
- **Don't edit sources while a check compiles them.** It fails, or passes on a mix of old and new.
- **Merge only after the pull request's CI has passed**, within a day, so `main` and releases can
  reuse its results. Wait with one `gh run watch <run-id> --exit-status --interval 60`, and rerun
  jobs that never got a Mac, twice at most. If `gh run view` warns of a simulator issue, CI only
  built the iOS app. Run `ci-scope.py`'s `parts` on a Mac with `OPENLIST_IOS_PART=1/3`, or `ipad`
  for 4, or start CI by hand: `ios_test` runs one test, `try_simulators` all, in three Mac-hours.
- **After a merge, delete** simulators you made, and `build` and `.build` in the finished worktree.
