# For coding agents

[Development](docs/DEVELOPMENT.md) is the full guide. These rules keep builds and tests from
overloading the Mac you work on, or the five Macs CI can use.

- **Build and test with the scripts in `Tools/`**, such as `./Tools/build-dev.sh`, not your own
  `xcodebuild`. If none fits, copy the closest one's command: a new `-derivedDataPath` compiles
  everything again. For a simulator, name one device or add `ARCHS=arm64`, to leave out Intel.
- **Run the checks your change needs.** `python3 Tools/ci-scope.py --files <every changed path>`
  lists them (relative paths only). CI runs them all on the pull request, so as you work run only
  the closest `suites`: `./Tools/check.sh <suites>`. Run every suite if it says `check=full` and
  names none, and before you package a release.
- **Run one build, check or simulator at a time**, counting other checkouts and agents you start.
  Look first: `lsof -bw -a -d cwd -c xcodebuild -c swift-frontend` shows each build's folder, and
  `xcrun simctl list devices booted` the simulators. Each takes a core or more: shut yours down
  when you stop testing. Wait for the rest, but don't stop what you didn't start. After half an
  hour, ask, or leave the check to CI and say so.
- **Run single UI tests** with `OPENLIST_IOS_TEST=Class/testMethod ./Tools/run-ios-checks.sh`. Ten
  minutes after the build, or thirty on a busy Mac, it should have printed `Booted the simulator`
  and logged `Test Case` or `Test run started` in `build/ios/test.log`. If not, stop it, any
  `xcodebuild` it left in your checkout and the simulator `build/ios/boot.log` names. Retry once,
  with nothing else running and 15 GB of disk free. If that stalls too, say the test didn't run.
- **Don't edit sources while a check compiles them.** It fails, or passes on a mix of old and new.
- **Merge only after the pull request's CI has passed**, so `main` and releases can reuse its
  results. Wait with one `gh run watch <run-id> --exit-status --interval 60`, and rerun jobs that
  never got a Mac, twice at most. If it says the machine can't run a simulator, the lowest-numbered
  `ios` job only builds and the others do nothing: don't wait for them, and run `ci-scope.py`'s
  `parts` on a Mac with `OPENLIST_IOS_PART=1/3 ./Tools/run-ios-checks.sh`, or `ipad` for part 4.
- **After a merge, delete** simulators you made, and `build` and `.build` in the finished worktree.
