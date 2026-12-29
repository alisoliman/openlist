"""Job-level reuse must never turn a missing check into a success."""
import datetime
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch


TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
import ci_reuse

spec = importlib.util.spec_from_file_location('ci_scope', TOOLS / 'ci-scope.py')
scope = importlib.util.module_from_spec(spec)
spec.loader.exec_module(scope)

REPO = 'owner/openlist'
BASE, PR_HEAD, MERGE, MAIN, TREE = [c * 40 for c in 'abcde']


def job(name, *steps):
    return dict(name=name, status='completed', conclusion='success', head_sha=PR_HEAD,
                run_attempt=1, run_id=42, labels=['xcode-27'],
                steps=[dict(name=s, conclusion='success') for s in steps])


class ReuseTests(unittest.TestCase):
    def setUp(self):
        repo = dict(full_name=REPO)
        self.pr = dict(number=112, merged_at='now', merge_commit_sha=MAIN,
                       base=dict(ref='main', repo=repo), head=dict(sha=PR_HEAD, repo=repo))
        now = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
        self.run = dict(id=42, event='pull_request', path='.github/workflows/ci.yml', created_at=now,
                        head_sha=PR_HEAD, head_repository=repo, display_title=f'PR #112 · {MERGE}',
                        run_attempt=1, html_url='https://example.test/42')
        self.merge = dict(tree=dict(sha=TREE), parents=[dict(sha=BASE), dict(sha=PR_HEAD)])
        self.mac = job('check', 'Regression checks and verified Mac build')
        self.jobs = [job('scope'), self.mac] + [
            job(f'ios ({part})', 'iOS unit and UI tests') for part in ('1/3', '2/3', '3/3', 'iPad')]
        self.responses = {
            f'commits/{MAIN}/pulls': [self.pr],
            f'actions/workflows/ci.yml/runs?event=pull_request&head_sha={PR_HEAD}': dict(workflow_runs=[self.run]),
            f'git/commits/{MERGE}': self.merge,
            'actions/runs/42/jobs?filter=latest': dict(jobs=self.jobs),
        }

    def jobs_passed(self, build=True, **options):
        with patch.dict(os.environ, GITHUB_REPOSITORY=REPO, GITHUB_STEP_SUMMARY=''), \
                patch.object(ci_reuse, 'api', self.responses.__getitem__):
            return ci_reuse.verified_jobs(BASE, MAIN, TREE, build, **options)

    def test_only_failed_ipad_repeats_and_release_runs_every_uncovered_suite(self):
        # The previous release had three green iPhone jobs and a partly
        # scoped Mac check while the iPad interaction kept failing.
        self.jobs[-1]['conclusion'] = 'failure'
        plan, _ = scope.scope(['openlist/Services/DeadlineNotices.swift', 'openlist/Next/NextTaskHistory.swift'])
        verified = self.jobs_passed()
        main = scope.remaining(plan, verified, False)
        self.assertEqual(main['check'], 'none')
        self.assertEqual(json.loads(main['parts']), [4])
        self.assertEqual(main['ios'], 'true')
        tag = scope.remaining(plan, verified, True)
        self.assertEqual(tag['release'], 'true')
        self.assertTrue(tag['suites'])
        self.assertTrue(plan['suites'])
        self.assertCountEqual(plan['suites'].split() + tag['suites'].split(), scope.all_suites())

    def test_failed_or_unfinished_steps_are_not_reused(self):
        self.mac['steps'][0]['conclusion'] = 'skipped'
        self.jobs[2]['status'] = 'in_progress'
        self.jobs[3]['run_attempt'] = 0
        self.jobs[4]['steps'][0]['conclusion'] = 'cancelled'
        self.assertEqual(self.jobs_passed(), {4})
        self.jobs[0]['conclusion'] = 'failure'
        self.assertFalse(self.jobs_passed())

    def test_test_only_pass_cannot_replace_a_build(self):
        self.mac['steps'] = job('check', 'Regression checks')['steps']
        self.assertIn('check', self.jobs_passed(build=False))
        self.assertNotIn('check', self.jobs_passed(build=True))

    def test_build_only_does_not_count_as_a_simulator_pass(self):
        ipad = self.jobs[-1]
        ipad['steps'][0]['conclusion'] = 'skipped'
        ipad['steps'].append(dict(name='Build and verify iOS test products', conclusion='success'))
        self.assertEqual(self.jobs_passed(), {'check', 1, 2, 3})

    def test_workflow_records_the_base_and_steps_used_for_reuse(self):
        workflow = (TOOLS.parent / '.github/workflows/ci.yml').read_text()
        self.assertIn("format('main · {0}', github.event.before)", workflow)
        for step in (self.mac['steps'][0], self.jobs[-1]['steps'][0]):
            self.assertIn(f"- name: {step['name']}\n", workflow)

    def test_main_waits_for_active_pr_then_uses_the_finished_checks(self):
        self.mac.update(status='in_progress', conclusion=None)
        def finish(_seconds):
            self.mac.update(status='completed', conclusion='success')
        with patch.object(ci_reuse.time, 'sleep', side_effect=finish) as sleep:
            self.assertEqual(self.jobs_passed(wait=900), {'check', 1, 2, 3, 4})
            sleep.assert_called_once_with(30)

    def test_wait_is_bounded_and_does_not_trust_a_new_attempt(self):
        self.mac.update(status='in_progress', conclusion=None)
        with patch.object(ci_reuse.time, 'monotonic', side_effect=[0, 0, 0, 30]), \
                patch.object(ci_reuse.time, 'sleep') as sleep:
            self.assertEqual(self.jobs_passed(wait=15), {1, 2, 3, 4})
            sleep.assert_called_once_with(15)
        def rerun(_seconds):
            self.responses[f'actions/workflows/ci.yml/runs?event=pull_request&head_sha={PR_HEAD}'] = \
                dict(workflow_runs=[dict(self.run, run_attempt=2)])
        with patch.object(ci_reuse.time, 'sleep', side_effect=rerun):
            self.assertFalse(self.jobs_passed(wait=900))

    def test_no_wait_on_queue_or_failure(self):
        with patch.object(ci_reuse.time, 'sleep') as sleep:
            self.mac.update(status='queued', conclusion=None)
            self.assertEqual(self.jobs_passed(wait=900), {1, 2, 3, 4})
            self.mac.update(status='in_progress')
            self.jobs[-1]['conclusion'] = 'failure'
            self.assertEqual(self.jobs_passed(wait=900), {1, 2, 3})
            sleep.assert_not_called()

    def push(self):
        run = dict(self.run, id=43, event='push', head_branch='main', head_sha=MAIN,
                   display_title=f'main · {BASE}')
        jobs = [dict(j, run_id=43, head_sha=MAIN) for j in self.jobs[:2]]
        self.responses[f'actions/workflows/ci.yml/runs?event=push&head_sha={MAIN}'] = dict(workflow_runs=[run])
        self.responses['actions/runs/43/jobs?filter=latest'] = dict(jobs=jobs)
        return run, jobs

    def test_release_reuses_only_exact_successful_main_scope(self):
        self.responses[f'commits/{MAIN}/pulls'] = []
        run, jobs = self.push()
        self.assertEqual(self.jobs_passed(release=True), {'check'})
        self.assertFalse(self.jobs_passed(build=False, release=True))
        self.assertFalse(self.jobs_passed())
        for obj, change in (
            (run, dict(display_title=f'main · {PR_HEAD}')), (run, dict(head_branch='other')),
            (run, dict(head_sha=MERGE)), (run, dict(event='workflow_dispatch')),
            (run, dict(created_at='2001-01-01T00:00:00Z')), (run, dict(path='other.yml')),
            (run, dict(head_repository=dict(full_name='fork/openlist'))),
            (jobs[0], dict(conclusion='failure')), (jobs[1], dict(labels=['other'])),
            (jobs[1], dict(run_attempt=0)), (jobs[1], dict(conclusion='skipped')),
            (jobs[1], dict(status='in_progress')), (jobs[1]['steps'][0], dict(conclusion='cancelled')),
        ):
            with self.subTest(change=change), patch.dict(obj, change):
                self.assertFalse(self.jobs_passed(release=True))
        jobs[1]['steps'][0]['name'] = 'Regression checks'
        self.assertEqual(self.jobs_passed(build=False, release=True), {'check'})
        self.assertFalse(self.jobs_passed(release=True))

    def test_skipped_push_falls_back_to_pr_without_holding_release_runner(self):
        _, jobs = self.push()
        jobs[1]['conclusion'] = 'skipped'
        self.jobs[-1].update(status='in_progress', conclusion=None)
        with patch.object(ci_reuse.time, 'sleep') as sleep:
            self.assertEqual(self.jobs_passed(release=True, wait=900), {'check', 1, 2, 3})
            sleep.assert_not_called()

    def test_failed_main_check_overrides_earlier_pr_success(self):
        push, jobs = self.push()
        for conclusion in ('failure', 'timed_out', 'cancelled'):
            with self.subTest(conclusion=conclusion):
                jobs[1]['conclusion'] = conclusion
                self.assertFalse(self.jobs_passed(release=True))
        push.update(run_attempt=2, status='in_progress')
        jobs[1].update(run_attempt=2, conclusion='failure')
        self.assertFalse(self.jobs_passed(release=True))
        push['status'] = 'completed'
        self.assertFalse(self.jobs_passed(release=True))

    def test_unrelated_or_stale_evidence_does_not_count(self):
        for obj, change in (
            (self.pr, dict(merge_commit_sha=MERGE)), (self.pr, dict(merged_at=None)),
            (self.pr['head'], dict(repo=dict(full_name='fork/openlist'))),
            (self.run, dict(event='workflow_dispatch')), (self.run, dict(path='other.yml')),
            (self.run, dict(display_title=f'PR #113 · {MERGE}')), (self.run, dict(head_sha=MAIN)),
            (self.run, dict(created_at='2001-01-01T00:00:00Z')),
            (self.merge, dict(tree=dict(sha=PR_HEAD))),
            (self.merge, dict(parents=[dict(sha=MAIN), dict(sha=PR_HEAD)])),
        ):
            with self.subTest(change=change), patch.dict(obj, change):
                self.assertFalse(self.jobs_passed())

    def test_complete_pr_pass_keeps_versioned_build_and_direct_push_falls_back(self):
        full, _ = scope.scope(['.github/workflows/ci.yml'])
        verified = self.jobs_passed()
        main = scope.remaining(full, verified, False)
        self.assertEqual((main['check'], main['ios']), ('none', 'false'))
        tag = scope.remaining(full, verified, True)
        self.assertEqual((tag['check'], tag['release']), ('none', 'true'))
        self.responses[f'commits/{MAIN}/pulls'] = []
        self.assertEqual(scope.remaining(full, self.jobs_passed(), False), full)
        self.assertEqual(scope.remaining(full, self.jobs_passed(), True)['suites'].split(), scope.all_suites())

    def test_lookup_failure_and_absent_mac_job_require_all_release_suites(self):
        with patch.object(subprocess, 'check_output', side_effect=[MAIN, BASE, TREE]), \
                patch.object(ci_reuse, 'verified_jobs', side_effect=subprocess.TimeoutExpired('gh', 10)):
            self.assertFalse(ci_reuse.reusable(BASE, MAIN, True))
        docs, _ = scope.scope(['README.md'])
        self.assertEqual(scope.remaining(docs, {'check'}, True)['suites'].split(), scope.all_suites())

    def test_mixed_mac_and_ios_changes_keep_ios_typechecks(self):
        plan, _ = scope.scope(['Tools/ReminderChecks/TaskNotificationChecks.swift', 'OpenlistiOS/App/PhoneRootView.swift'])
        self.assertIn('ios-core', plan['suites'].split())
        self.assertEqual(json.loads(plan['parts']), [1, 2, 3, 4])
