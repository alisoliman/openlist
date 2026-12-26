#!/usr/bin/env python3
"""Hands a small task to the real Claude Code or Codex and follows it.

    live.py <openlist-mcp> <plugin writer> <claude|codex>

What it proves is what no stand-in can: that the agent loads Openlist's plugin,
that its hooks fire and are read, that it uses both tools and that the file it
was asked to change is changed. It works in temporary folders. Claude Code gets
the plugin for this one chat. Codex has to install it, so its settings are put
back as they were afterwards, and its chat is deleted.
"""
import json
import os
import pty
import re
import select
import shutil
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path

HELPER, WRITER, AGENT = sys.argv[1:4]
CODE = 'oh_' + (uuid.uuid4().hex + uuid.uuid4().hex)[:22]
LIMIT = 240
NAME = 'openlist-live-check'


def need(value, message):
    if not value:
        raise SystemExit(f'FAIL ({AGENT}): {message}')


def main():
    work = Path(tempfile.mkdtemp(prefix='openlist-live-')).resolve()
    shared, project = work / 'shared' / 'handoffs', work / 'lantern'
    (shared / 'tasks').mkdir(parents=True)
    project.mkdir()
    (project / 'greeting.txt').write_text('hello\n')
    subprocess.run(['git', 'init', '-q'], cwd=project, check=True)
    task = 'Say goodbye too\n\nAdd a second line to greeting.txt that says exactly: goodbye'
    (shared / 'tasks' / f'{CODE}.json').write_text(json.dumps({'text': task, 'files': [], 'isDone': False}))
    prompt = (task + f'\n\n---\nFrom Openlist, handoff code {CODE}. When you stop, send a short summary, links to the work and any follow-up tasks with the '
              'openlist_report tool. openlist_read_task gives you the files and the latest version. Keep the code out of commits and pull requests.')
    # The plugins as the app writes them, but for this helper and name.
    subprocess.run([WRITER, str(shared), HELPER, NAME], check=True)
    # Codex gives a server only the variables its entry names, so this check's folder goes in it.
    server = shared.parent / 'agents' / 'codex' / 'plugins' / NAME / '.mcp.json'
    entry = json.loads(server.read_text())
    entry['mcpServers']['openlist']['env'] = {'OPENLIST_HANDOFFS_FOLDER': str(shared)}
    server.write_text(json.dumps(entry))
    # As in a terminal of the person's own.
    keep = ('HOME', 'USER', 'SHELL', 'PATH', 'LANG', 'LOGNAME', 'TMPDIR', 'SSH_AUTH_SOCK')
    environment = {k: v for k, v in os.environ.items() if k in keep} | {'TERM': 'xterm-256color', 'OPENLIST_HANDOFFS_FOLDER': str(shared)}
    undo = lambda: None
    try:
        if AGENT == 'claude':
            plugin = shared.parent / 'agents' / 'claude' / NAME
            command = ['claude', '--plugin-dir', str(plugin), '--model', 'sonnet', '--permission-mode', 'acceptEdits', '--allowedTools=Bash,Read,Edit,Write', prompt]
        else:
            undo = install_codex(shared.parent / 'agents' / 'codex')
            # Without its screens, which ask a terminal things only a real one answers. The hooks are the ones just written.
            command = ['codex', 'exec', '--sandbox', 'workspace-write', '--dangerously-bypass-hook-trust', prompt]
        signals = run(command, project, environment, shared)
    finally:
        undo()
    kinds = [s['kind'] for s in signals]
    print(f'{AGENT}: ' + ' → '.join(s.get('text', s['kind'])[:60].replace('\n', ' ') if s['kind'] in ('update', 'report') else s['kind'] for s in signals))
    need('prompt' in kinds, 'nothing said that the prompt was sent')
    need('update' in kinds, 'no live update arrived')
    report = next((s for s in signals if s['kind'] == 'report'), None)
    need(report and report['outcome'] == 'finished' and report['text'], 'it never reported')
    need('ended' in kinds, 'nothing said that its turn ended')
    need('goodbye' in (project / 'greeting.txt').read_text(), 'the file is as it was')
    need(not list((shared / 'hello').glob('*.json')) == [], 'the plugin never said hello')
    print(f'{AGENT}: passed, with {kinds.count("update")} live updates')
    shutil.rmtree(work)


def run(command, project, environment, shared):
    """Runs it in a terminal of its own until its turn ends, agreeing only to work in the temporary folder."""
    pid, fd = pty.fork()
    if pid == 0:
        os.chdir(project)
        os.execvpe(command[0], command, environment)
    said, started, signals, trusted, chat = '', time.time(), [], False, None
    try:
        while time.time() - started < LIMIT:
            if select.select([fd], [], [], 0.3)[0]:
                try:
                    said += re.sub(r'\x1b\[[0-9;?]*[ -/]*[@-~]|\x1b\][^\x07]*\x07|\x1b[=>()][0-9A-Z]?', '', os.read(fd, 65536).decode('utf-8', 'replace'))
                except OSError:
                    break
            plain = re.sub(r'\s+', '', said).lower()
            if not trusted and 'trustthisfolder' in plain and ('entertoconfirm' in plain or 'entercontinue' in plain):
                time.sleep(0.5)
                # Claude Code starts on "No", Codex on "Trust and continue".
                if AGENT == 'claude':
                    os.write(fd, b'\x1b[B')
                    time.sleep(0.3)
                os.write(fd, b'\r')
                trusted, said = True, ''
            for file in sorted((shared / 'inbox').glob('*.json')) if (shared / 'inbox').exists() else []:
                signals.append(json.loads(file.read_text()))
                file.unlink()
            chat = next((s['chat'] for s in signals if s.get('chat')), chat)
            if any(s['kind'] == 'ended' for s in signals):
                break
    finally:
        close(pid, fd)
    if AGENT == 'codex' and chat:
        subprocess.run(['codex', 'delete', '--force', chat], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30)
    if AGENT == 'claude':
        # What it keeps of this temporary folder: the chat, the prompt and that the folder is trusted.
        subprocess.run(['claude', 'purge', '--yes', str(project)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60)
        shutil.rmtree(Path.home() / '.claude' / 'projects' / re.sub(r'[^A-Za-z0-9]', '-', str(project)), ignore_errors=True)
    if not signals:
        print(said[-1500:])
    return signals


def close(pid, fd):
    """Leaves as a person does, with Control-C twice. Its last words are read, or it would wait to say them."""
    for step in range(60):
        if step in (0, 3, 6):
            try:
                os.write(fd, b'\x03')
            except OSError:
                pass
        if step in (30, 50):
            os.kill(pid, 15 if step == 30 else 9)
        if select.select([fd], [], [], 0.2)[0]:
            try:
                os.read(fd, 65536)
            except OSError:
                pass
        if os.waitpid(pid, os.WNOHANG)[0]:
            return
    os.waitpid(pid, 0)


def install_codex(folder):
    """Adds the plugin, and returns what puts Codex's settings back."""
    home = Path(os.environ.get('CODEX_HOME', Path.home() / '.codex'))
    settings = home / 'config.toml'
    before = settings.read_bytes() if settings.exists() else None
    mode = settings.stat().st_mode if before is not None else None

    def undo():
        for command in (['codex', 'plugin', 'remove', f'{NAME}@{NAME}-app'], ['codex', 'plugin', 'marketplace', 'remove', f'{NAME}-app']):
            subprocess.run(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60)
        if before is None:
            settings.unlink(missing_ok=True)
        else:
            settings.write_bytes(before)
            settings.chmod(mode)
        shutil.rmtree(home / 'plugins' / 'cache' / f'{NAME}-app', ignore_errors=True)
    try:
        subprocess.run(['codex', 'plugin', 'marketplace', 'add', str(folder)], check=True, stdout=subprocess.DEVNULL, timeout=60)
        subprocess.run(['codex', 'plugin', 'add', f'{NAME}@{NAME}-app'], check=True, stdout=subprocess.DEVNULL, timeout=60)
    except BaseException:
        undo()
        raise
    return undo


main()
