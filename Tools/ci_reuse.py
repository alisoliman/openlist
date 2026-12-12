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


def api(path):
    result = subprocess.run(['gh', 'api', 'repos/' + os.environ['GITHUB_REPOSITORY'] + '/' + path],
                            capture_output=True, timeout=10, check=True)
    return json.loads(result.stdout)


def passed(job, *steps):
    if job.get('status') != 'completed' or job.get('conclusion') != 'success':
        return False
    done = {step['name'] for step in job['steps'] if step['conclusion'] == 'success'}
    return set(steps) <= done


def verified_jobs(base, head, tree, build):
    repo = os.environ['GITHUB_REPOSITORY']
    pulls = [p for p in api(f'commits/{head}/pulls')
             if p['merged_at'] and p['merge_commit_sha'] == head and p['base']['ref'] == 'main'
             and p['base']['repo']['full_name'] == repo and p['head']['repo']['full_name'] == repo]
    if len(pulls) != 1:
        return set()
    pr, = pulls
    sha = pr['head']['sha']
    # Never substitute a dispatch, a fork run, an older attempt after a
    # failure, or a run of another workflow with a similarly named job.
    runs = api(f'actions/workflows/ci.yml/runs?event=pull_request&head_sha={sha}')['workflow_runs']
    if not runs:
        return set()
    run = max(runs, key=lambda r: r['id'])
    match = re.fullmatch(rf"PR #{pr['number']} · ([0-9a-f]{{40}})", run['display_title'])
    if (not match or run['path'] != '.github/workflows/ci.yml' or run['event'] != 'pull_request'
            or run['head_repository']['full_name'] != repo or run['head_sha'] != sha):
        return set()
    started = datetime.datetime.strptime(run['created_at'], '%Y-%m-%dT%H:%M:%SZ').replace(tzinfo=datetime.timezone.utc)
    age = datetime.datetime.now(datetime.timezone.utc) - started
    if not datetime.timedelta() <= age <= datetime.timedelta(days=1):
        return set()
    # Both scope and checkout must see the same inputs. Comparing the PR
    # head alone misses changes which landed on main while the PR was open.
    tested = api(f'git/commits/{match[1]}')
    if tested['tree']['sha'] != tree or [p['sha'] for p in tested['parents']] != [base, sha]:
        return set()
    latest = api(f"actions/runs/{run['id']}/jobs?filter=latest")['jobs']
    jobs = {j['name']: j for j in latest
            if j['run_id'] == run['id'] and j['head_sha'] == sha and j['run_attempt'] == run['run_attempt']
            and (j['name'] == 'scope' or 'xcode-27' in j['labels'])}
    if not passed(jobs.get('scope', {})):
        return set()
    required = ['Regression checks']
    if build:
        required.append('Build and verify Apple Silicon app and widget')
    checks = {'check'} if passed(jobs.get('check', {}), *required) else set()
    names = ['check'] if checks else []
    for part in (1, 2, 3, 4):
        name = 'ios (iPad)' if part == 4 else f'ios ({part}/3)'
        if passed(jobs.get(name, {}), 'iOS build, unit and UI tests'):
            checks.add(part)
            names.append(name)
    if checks:
        used = ', '.join(names)
        message = f"Verified passes from [PR #{pr['number']}]({run['html_url']}) on tree `{tree}` for {used}."
        print(message, file=sys.stderr)
        if os.environ.get('GITHUB_STEP_SUMMARY'):
            with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as summary:
                print(message, file=summary)
    return checks


def reusable(base, head, build):
    try:
        def rev(ref):
            return subprocess.check_output(['git', 'rev-parse', '--verify', ref], text=True).strip()

        if rev('HEAD') == head and rev('HEAD^') == base:
            return verified_jobs(base, head, rev('HEAD^{tree}'), build)
    except (OSError, ValueError, TypeError, KeyError, subprocess.SubprocessError) as error:
        print(f'Could not verify previous CI ({type(error).__name__}). Running checks.', file=sys.stderr)
    return set()
