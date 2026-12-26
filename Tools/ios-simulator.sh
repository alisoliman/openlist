# Sourced by the scripts that use a simulator. Two simulators starting side by
# side starve each other until neither finishes, and one run can take ten
# gigabytes of disk, mostly as swap. So a script calls take_simulator_turn
# before it builds or boots anything. A script of your own can too, with
# `take_simulator_turn || exit 1`. Until it ends, what it runs shares its turn.
#   OPENLIST_IOS_MIN_FREE_GB   free disk a run needs to start (default 5)
#   OPENLIST_IOS_ALLOW_BOOTED  1 goes on beside a simulator that is already booted
#   OPENLIST_IOS_ALL_SERVICES  1 boots with everything iOS runs, to see whether a test needs it

# What boot_simulator takes out: Siri and suggestions, Photos, Health and Fitness, Wallet,
# stores and ads, Mail, Reminders and other accounts, Safari's data, Home and Watch, places,
# Screen Time. Everything Openlist or its tests use must stay: calendars, notifications,
# widgets, Live Activities, Spotlight, Shortcuts, speech, on-device models, iCloud.
UNUSED_SERVICES=(assistantd siriknowledged sirittsd intelligenceflowd intelligenceplatformd generativeexperiencesd
    suggestd spotlightknowledged.updater hybridsearchd parsec-fbf triald
    assetsd
    fitcore activityawardsd fitnesscoachingd healthappd healthd
    passd storekitd appstored itunesstored amsengagementd amsaccountsd videosubscriptionsd ap.adprivacyd
    email.maild icloudmailagent remindd dataaccess.dataaccessd
    Safari.passwordbreachd SafariBookmarksSyncAgent
    homed nanoprefsyncd nanoregistrylaunchd nanotimekitcompaniond wcd
    weatherd navd geoanalyticsd findmy.findmylocated
    ScreenTimeAgent)

# Boots the simulator $1 and waits until it's ready. A new one then starts all of iOS, and
# for a quarter of an hour the services above keep the Mac busier than the tests do.
# They're back the next time it boots.
boot_simulator() {
    local root service services=()
    xcrun simctl bootstatus "$1" -b || return 1
    if [[ "${OPENLIST_IOS_ALL_SERVICES:-}" == 1 ]]; then return; fi
    # Another iOS may not have them all, and the tests can do with any that stay.
    root=$(xcrun simctl getenv "$1" IPHONE_SIMULATOR_ROOT) || return 0
    for service in "${UNUSED_SERVICES[@]}"; do
        service="$root/System/Library/LaunchDaemons/com.apple.$service.plist"
        if [[ -f "$service" ]]; then services+=("$service"); fi
    done
    # Without a service this would take out every one of them.
    if (( ${#services[@]} == 0 )); then return; fi
    xcrun simctl spawn "$1" launchctl bootout user/foreground "${services[@]}" ||
        echo "Some of iOS's unused services are still running, so the tests may take longer."
}

# In megabytes, on the checkout's disk or the one with the simulators and swap,
# whichever has less.
free_disk() {
    df -Pk . "$HOME" | awk 'NR == 2 || (NR > 2 && $4 < free) { free = $4 } END { if (NR > 1) print int(free / 1024) }'
}

# Prints why a run shouldn't start now, or nothing.
simulator_refusal() {
    local need=${OPENLIST_IOS_MIN_FREE_GB:-5} free override='' devices booted memory
    free=$(free_disk)
    free=$(( ${free:-0} / 1024 ))
    # A limit that isn't a whole number is an error here, so it refuses too.
    if ! (( free >= need )); then
        # Under 1 GB the tests would be stopped at once.
        (( free == 0 )) || override=", or set OPENLIST_IOS_MIN_FREE_GB=$free to go on"
        echo "Only $free GB of disk is free, and a simulator run needs about $need. Free some space$override."
        return
    fi
    devices=$(xcrun simctl list devices) || return 1
    # The one the caller chose to test on doesn't count.
    booted=$(echo "$devices" | sed -nE 's/^ +(.+) \((Booted|Booting)\).*/\1/p' |
        grep -viF "(${OPENLIST_IOS_UDID:-none})" || true)
    if [[ -z "$booted" ]]; then return; fi
    booted="Already booted on this Mac: ${booted//$'\n'/, }."
    memory=$(( $(sysctl -n hw.memsize) / 1073741824 ))
    if (( memory < 32 )) && [[ "${OPENLIST_IOS_ALLOW_BOOTED:-}" != 1 ]]; then
        echo "$booted With $memory GB of memory, a second simulator seldom finishes. Shut down any that nothing needs, have run-ios-checks.sh use one with OPENLIST_IOS_UDID, or set OPENLIST_IOS_ALLOW_BOOTED=1 to go on."
    else
        echo "$booted A second simulator slows both down." >&2
    fi
}

# Waits until no other run is using a simulator, then keeps the turn until the
# script ends. If the run shouldn't start, it says why and returns 1. If the disk
# nearly fills during the tests, it stops them and says so in the file $1.
take_simulator_turn() {
    local note=${1:-/dev/null} refusal='' lock waited=0
    # Each of GitHub's runners is a new machine with one job.
    if [[ "${GITHUB_ACTIONS:-}" == true ]]; then return; fi
    # Set for whatever the script with the turn runs, which mustn't wait for it.
    if ! kill -0 "${OPENLIST_SIMULATOR_TURN:-none}" 2> /dev/null; then
        lock=/private/tmp/openlist-simulator-$(id -u).lock
        exec 9>>"$lock" || return 1
        # Each try gives up at once, as lockf uses a whole core while it waits.
        # The first can fail because a run ended seconds ago, so say nothing yet.
        until lockf -s -t 0 9; do
            if (( waited == 7200 )); then
                refusal="Gave up after waiting two hours for another simulator run: $(<"$lock"). If it is stuck, stop it and try again."
                break
            fi
            if (( waited % 300 == 5 )); then echo "Waiting for another simulator run to end: $(<"$lock")"; fi
            sleep 5
            waited=$((waited + 5))
        done
        [[ -n "$refusal" ]] || echo "${0##*/} in $PWD (pid $$, since $(date '+%a %H:%M'))" > "$lock"
    fi
    # exec closes the lock for good. With 9>&- after the function's name bash
    # keeps a copy open, and a simctl that hangs would hold the turn after a kill.
    [[ -n "$refusal" ]] || refusal=$(exec 9>&-; simulator_refusal) ||
        refusal="Couldn't check the disk and the booted simulators; the error is above."
    if [[ -n "$refusal" ]]; then
        exec 9>&-
        echo "$refusal" >&2
        return 1
    fi
    # The lock lasts as long as any process has descriptor 9, and a build service
    # or git's file watcher can outlive the script. So only this loop keeps it. It
    # ignores the signals that stop a script, which still has a simulator to
    # delete then, and ends once the script has. It prints nothing, or whoever
    # reads the script's output would wait for the loop too. The outer parentheses
    # keep it out of the script's jobs, or a plain `wait` there would never return.
    ( (
        set +e
        trap '' HUP INT TERM
        # Until its parent collects it, a script that has ended is a zombie and
        # still answers kill.
        while kill -0 $$ && [[ "$(ps -o stat= -p $$)" != Z* ]]; do
            # A full disk would fail more than this run.
            if (( $(free_disk) < 1024 )) && pgrep -P $$ -f 'xcodebuild -xctestrun'; then
                grep -qs "Stopped the tests" "$note" || echo "Stopped the tests when the disk had under 1 GB free" >> "$note"
                pkill -P $$ -f 'xcodebuild -xctestrun'
            fi
            sleep 5
        done
    ) > /dev/null 2>&1 & )
    exec 9>&-
    export OPENLIST_SIMULATOR_TURN=$$
}
