"""Verify GitHub's record of checks on the exact merge tree.

Only read job metadata. No binaries, caches or commands come from the PR.
Missing proof costs runner time and never counts as a pass.
"""
import datetime
import json
import os
import re
import subprocess
import sys
import time


def api(path):
    result = subprocess.run(['gh', 'api', 'repos/' + os.environ['GITHUB_REPOSITORY'] + '/' + path],
                            capture_output=True, timeout=10, check=True)
    return json.loads(result.stdout)


def passed(job, *steps):
    if job.get('status') != 'completed' or job.get('conclusion') != 'success':
        return False
    done = {step['name'] for step in job['steps'] if step['conclusion'] == 'success'}
    return set(steps) <= done


def latest_run(event, sha):
    repo = os.environ['GITHUB_REPOSITORY']
    runs = api(f'actions/workflows/ci.yml/runs?event={event}&head_sha={sha}')['workflow_runs']
    if not runs:
        return None
    run = max(runs, key=lambda r: r['id'])
    if (run['path'] != '.github/workflows/ci.yml' or run['event'] != event
            or run['head_repository']['full_name'] != repo or run['head_sha'] != sha):
        return None
    started = datetime.datetime.strptime(run['created_at'], '%Y-%m-%dT%H:%M:%SZ').replace(tzinfo=datetime.timezone.utc)
    age = datetime.datetime.now(datetime.timezone.utc) - started
    if datetime.timedelta() <= age <= datetime.timedelta(days=1):
        return run


def checked_jobs(run):
    latest = api(f"actions/runs/{run['id']}/jobs?filter=latest")['jobs']
    jobs = {j['name']: j for j in latest
            if j['run_id'] == run['id'] and j['head_sha'] == run['head_sha'] and j['run_attempt'] == run['run_attempt']
            and (j['name'] == 'scope' or 'xcode-27' in j['labels'])}
    return jobs if passed(jobs.get('scope', {})) else {}


def mac_passed(jobs, build):
    step = 'Regression checks and verified Mac build' if build else 'Regression checks'
    return passed(jobs.get('check', {}), step)


def report(run, source, tree, names):
    used = ', '.join(names)
    message = f"Verified passes from [{source}]({run['html_url']}) on tree `{tree}` for {used}."
    print(message, file=sys.stderr)
    if os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as summary:
            print(message, file=summary)


def verified_jobs(base, head, tree, build, *, release=False, wait=0):
    repo = os.environ['GITHUB_REPOSITORY']
    # A tag can reuse a successful check on the push itself. The same head
    # can have different scopes after a multi-commit push or history rewrite.
    # Require the exact diff base recorded by the workflow. A skipped check
    # on main is never evidence, so verify the original PR independently.
    if release:
        push = latest_run('push', head)
        if push and push['head_branch'] == 'main' and push['display_title'] == f'main · {base}':
            jobs = checked_jobs(push)
            if mac_passed(jobs, build):
                report(push, 'main', tree, ['check'])
                return {'check'}
            # A newer failed Mac job overrides earlier evidence on the PR.
            # A skipped job often means main reused that PR's pass.
            if not jobs and (push['run_attempt'] != 1 or push.get('status') == 'completed'):
                # Re-running only failed jobs can leave scope on an older
                # attempt. Don't revert to the earlier PR after such a run.
                return set()
            if jobs.get('check', {}).get('conclusion') not in (None, 'skipped'):
                return set()

    pulls = [p for p in api(f'commits/{head}/pulls')
             if p['merged_at'] and p['merge_commit_sha'] == head and p['base']['ref'] == 'main'
             and p['base']['repo']['full_name'] == repo and p['head']['repo']['full_name'] == repo]
    if len(pulls) != 1:
        return set()
    pr, = pulls
    sha = pr['head']['sha']
    # Never substitute a dispatch, a fork run, an older attempt after a
    # failure, or a run of another workflow with a similarly named job.
    run = latest_run('pull_request', sha)
    if not run:
        return set()
    match = re.fullmatch(rf"PR #{pr['number']} · ([0-9a-f]{{40}})", run['display_title'])
    if not match:
        return set()
    # Both scope and checkout must see the same inputs. Comparing the PR
    # head alone misses changes which landed on main while the PR was open.
    tested = api(f'git/commits/{match[1]}')
    if tested['tree']['sha'] != tree or [p['sha'] for p in tested['parents']] != [base, sha]:
        return set()
    jobs = checked_jobs(run)
    # Only a push on Linux can wait. Give already running PR jobs time to
    # finish before requesting the same Mac slots again. Never wait on a
    # queue, failure, different attempt, or the release runner itself.
    deadline = time.monotonic() + (0 if release else wait)
    while (time.monotonic() < deadline and any(j['status'] == 'in_progress' for j in jobs.values())
           and all(j.get('conclusion') in (None, 'success', 'skipped') for j in jobs.values())):
        print(f"Waiting for active PR checks on {tree}", file=sys.stderr)
        time.sleep(min(30, max(0, deadline - time.monotonic())))
        current = latest_run('pull_request', sha)
        if not current or any(current[k] != run[k] for k in ('id', 'run_attempt', 'display_title')):
            return set()
        jobs = checked_jobs(run)
    checks = {'check'} if mac_passed(jobs, build) else set()
    names = ['check'] if checks else []
    for part in (1, 2, 3, 4):
        name = 'ios (iPad)' if part == 4 else f'ios ({part}/3)'
        if passed(jobs.get(name, {}), 'iOS build, unit and UI tests'):
            checks.add(part)
            names.append(name)
    if checks:
        report(run, f"PR #{pr['number']}", tree, names)
    return checks


def reusable(base, head, build, *, release=False, wait=0):
    try:
        def rev(ref):
            return subprocess.check_output(['git', 'rev-parse', '--verify', ref], text=True).strip()

        if rev('HEAD') == head and rev('HEAD^') == base:
            return verified_jobs(base, head, rev('HEAD^{tree}'), build, release=release, wait=wait)
    except (OSError, ValueError, TypeError, KeyError, subprocess.SubprocessError) as error:
        print(f'Could not verify previous CI ({type(error).__name__}). Running checks.', file=sys.stderr)
    return set()
