#!/usr/bin/env python3
"""A stand-in for T3 Code's local MCP server, for the handoff checks.

    stand_in_t3.py <log file> <handoff-checks> <container> <run id> <openlist-mcp> <fixtures>

It answers as T3 Code 0.1.18 does (its public source is what this follows):
sign-in with a code challenge, MCP sessions over HTTP, tool results as JSON in
text, refusals with a code. Nothing is ever started. What its "agents" do is
told by the task's title, and a check moves them on by calling /_check/<verb>.
It passes its bound port to the checks and writes every call to <log file>.
"""
import base64
import hashlib
import json
import subprocess
import sys
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlencode, urlparse

LOG_FILE, program, container, run_id, helper, fixtures = sys.argv[1:]
LOCK = threading.RLock()
CHANGES = threading.Condition(LOCK)
MILESTONES = []
STREAMS = {}
TRAFFIC = {'requests': 0, 'opens': 0, 'heartbeats': 0, 'waits': 0, 'reads': 0}
STATE = {'codes': {}, 'tokens': set(), 'sessions': set(), 'threads': {}, 'projects': [], 'uploads': {}, 'level': 'auto', 'brief': {}, 'sse': False,
         # Agents it has set up, seconds it takes over a project, whether it can stop a chat, and what it says it is.
         'agents': ['claudeAgent', 'codex'], 'slow': 0, 'stops': True, 'name': 'T3 Code', 'greeted': 0, 'strangers': 0}


class Refusal(Exception):
    def __init__(self, code, message):
        super().__init__(message)
        self.code = code


def log(kind, value):
    with LOCK, open(LOG_FILE, 'a') as f:
        f.write(json.dumps({'kind': kind, 'value': value}) + '\n')


def thread(args):
    found = STATE['threads'].get(args['threadId'])
    if not found:
        raise Refusal('thread_not_found', 'No thread has that id.')
    return found


def item(t, kind, text, **more):
    t['items'].append({'position': len(t['items']), 'itemId': str(uuid.uuid4()), 'type': kind, 'status': 'completed', 'text': text, **more})


def finish(t, status='completed', output=None, message=None):
    if message:
        item(t, 'assistant_message', message)
    t.update(status=status, output=output)


def tool(name, a):
    threads = STATE['threads']
    if name == 'orchestrator_capabilities':
        return {'runtimeMode': STATE['level'], 'interactionMode': 'default', 'providers': [p for p in [
            {'providerInstanceId': 'claudeAgent', 'driverKind': 'claudeAgent', 'displayName': 'Claude', 'constraints': [],
             'models': [{'id': 'claude-opus-5-6', 'options': [{'id': 'effort', 'values': ['low', 'high']}]}]},
            {'providerInstanceId': 'codex', 'driverKind': 'codex', 'displayName': 'Codex', 'constraints': [],
             'models': [{'id': 'gpt-6.3-astra', 'options': [{'id': 'reasoningEffort', 'values': ['low', 'medium']}]}]},
            {'providerInstanceId': 'cursor', 'driverKind': 'cursor', 'displayName': 'Off', 'constraints': ['Provider instance is disabled.'], 'models': []}]
            if p['constraints'] or p['providerInstanceId'] in STATE['agents']]}
    if name == 't3_project_list':
        return {'projects': STATE['projects'], 'nextCursor': None}
    if name == 't3_project_create':
        if STATE['level'] != 'full-access':
            raise Refusal('capability_denied', 'Adding a project needs Full access.')
        made = {'id': f"proj-{len(STATE['projects']) + 1}", 'title': a['title'], 'workspaceRoot': a['workspaceRoot'], 'repositoryIdentity': None}
        STATE['projects'].append(made)
        return made
    if name == 't3_attachment_prepare_upload':
        key = str(uuid.uuid4())
        STATE['uploads'][key] = None
        return {'attachmentId': f'pending-{key}', 'uploadUrl': f'http://127.0.0.1:{PORT}/api/attachments/upload/{key}', 'expiresAt': 0}
    if name == 't3_thread_launch':
        if 'projectId' not in a and not a.get('scratch'):
            raise Refusal('target_required', 'Pass projectId: this MCP client is not running inside a T3 thread.')
        if a.get('runtimeMode') == 'full-access' and STATE['level'] != 'full-access':
            raise Refusal('runtime_mode_escalation_denied', 'That mode is above this sign-in.')
        for known in threads.values():
            if known['request'] == a.get('clientRequestId'):
                return known['launched']
        key = f'mcp:launch:{len(threads) + 1}'
        run = f'run:{key}:1' if a.get('message') else None
        t = {'id': key, 'request': a.get('clientRequestId'), 'asked': a, 'status': 'running' if run else 'idle', 'run': run, 'items': [], 'output': None,
             'pending': 0, 'question': None, 'answers': None, 'sent': [], 'archived': False, 'pulls': [],
             'branch': 'openlist/work' if (a.get('workspaceStrategy') or {}).get('type') == 'worktree' else None}
        threads[key] = t
        t['launched'] = {'threadId': key, 'link': f'https://app.t3.codes/threads/env-1/{key.replace(":", "%3A")}', 'projectId': a.get('projectId'),
                         'runId': run, 'status': 'preparing' if run else None}
        # Asked to look at a task ahead of time, it answers with what the check gave it for that title.
        if 'suits' in json.dumps(a.get('outputSchema') or {}):
            brief = next((b for title, b in STATE['brief'].items() if title in a['message']), {'suits': False, 'plan': [], 'check': '', 'questions': []})
            finish(t, output=brief)
        return t['launched']
    if name == 't3_thread_wait':
        t = thread(a)
        if a.get('timeoutMs', 0) > 45000:
            raise Refusal('invalid_request', 'timeoutMs is at most 45000.')
        over = t['status'] not in ('running', 'preparing', 'waiting')
        reply = {'threadId': t['id'], 'runId': t['run'], 'status': t['status'], 'timedOut': not over}
        if over and t['output'] is not None:
            reply['output'] = t['output']
        return reply
    if name == 't3_thread_read':
        t = thread(a)
        kinds = ('user_message', 'assistant_message', 'proposed_plan') if a.get('view', 'messages') == 'messages' else None
        items = [i for i in t['items'] if not kinds or i['type'] in kinds]
        limit = a.get('limit', 10)
        # From a position on, the oldest first. Otherwise the newest page, and only that one names pull requests.
        newer = [i for i in items if i['position'] > a['afterPosition']] if 'afterPosition' in a else items
        shown = newer[:limit] if 'afterPosition' in a else newer[-limit:]
        facts = {'threadId': t['id'], 'status': t['status'], 'latestRunId': t['run'], 'branch': t['branch'], 'pendingRequestCount': t['pending'],
                 'link': t['launched']['link']}
        if t['pulls'] and 'afterPosition' not in a:
            facts['pullRequests'] = [{'url': url, 'state': 'open'} for url in t['pulls']]
        return {'thread': facts, 'items': shown, 'nextPosition': shown[-1]['position'] if shown else None,
                'hasMore': 'afterPosition' in a and len(newer) > limit}
    if name == 't3_thread_send':
        t = thread(a)
        if STATE.pop('rejectNextMessage', False):
            raise Refusal('orchestration_error', 'This message was not accepted.')
        t['sent'].append(a['message'])
        # Like T3, a new output request always needs its own turn. Otherwise
        # auto can steer the current run or wait for the next one.
        working = t['status'] == 'running'
        steer = working and 'outputSchema' not in a and a.get('mode') in ('auto', 'steer')
        if steer and not STATE.pop('queueNextMessage', False):
            delivery = 'steered'
        else:
            delivery = 'queued' if working else 'started'
            t.update(status='running', output=None, run=f"run:{t['id']}:{len(t['sent']) + 1}")
        t['lastSend'] = {'delivery': delivery, 'requestedResult': 'outputSchema' in a}
        return {'threadId': t['id'], 'runId': t['run'], 'status': t['status'], 'delivery': delivery}
    if name == 't3_pending_request':
        t = thread(a)
        if a['action'] == 'list':
            return {'requestIds': [t['question'][0]['id']] if t['question'] else []}
        if a['action'] == 'read':
            return {'requestId': a['requestId'], 'questions': t['question']}
        if list(a['answers']) != [q['id'] for q in t['question']]:
            raise Refusal('orchestration_error', 'No question has that id.')
        t.update(answers=a['answers'], question=None, pending=0)
        return {'sequence': 1}
    if name == 't3_thread_interrupt':
        t = thread(a)
        if not STATE['stops']:
            raise Refusal('orchestration_error', 'It could not be stopped.')
        if t['status'] == 'running':
            t.update(status='interrupted', pending=0, question=None)
        return {'threadId': t['id'], 'status': 'interrupt_requested'}
    if name == 't3_thread_organize':
        thread(a)['archived'] = a['action'] == 'archive'
        return {'sequence': 2}
    raise Refusal('invalid_request', f'No tool named {name}.')


def check(verb, a):
    """What a check asks for: `title` finds the thread its task started."""
    if verb == 'traffic':
        return {**TRAFFIC, 'streams': list(STREAMS.values())}
    if verb == 'set':
        STATE.update(a)
        return {}
    if verb == 'threads':
        return {'threads': [{k: v for k, v in t.items() if k != 'launched'} for t in STATE['threads'].values()], 'uploads': [len(u or b'') for u in STATE['uploads'].values()],
                'greeted': STATE['greeted'], 'strangers': STATE['strangers']}
    if verb == 'restart':
        STATE['sessions'].clear()
        STREAMS.clear()
        CHANGES.notify_all()
        return {}
    if verb == 'revoke':
        STATE['tokens'].clear()
        STREAMS.clear()
        CHANGES.notify_all()
        return {}
    t = next(t for t in reversed(list(STATE['threads'].values())) if t['asked']['title'] == a['title'])
    if verb == 'step':
        item(t, a.get('type', 'command_execution'), a.get('text', ''), **a.get('more', {}))
    elif verb == 'finish':
        t['pulls'] = a.get('pulls', t['pulls'])
        finish(t, a.get('status', 'completed'), a.get('output'), a.get('message'))
    elif verb == 'ask':
        t.update(question=a['question'] if isinstance(a['question'], list) else [a['question']], pending=1)
    elif verb == 'permission':
        item(t, 'approval_request', a['text'])
        t['pending'] = 1
    elif verb == 'allowed':
        t['pending'] = 0
    name = {'finish': 'thread.run_settled', 'ask': 'thread.needs_input', 'permission': 'thread.needs_input',
            'allowed': 'thread.input_resolved'}.get(verb)
    if name:
        MILESTONES.append((name, t['id']))
        CHANGES.notify_all()
    return {}


class Handler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *args):
        pass

    def reply(self, status, body=b'', kind='application/json', **headers):
        body = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        self.send_header('Content-Type', kind)
        self.send_header('Content-Length', str(len(body)))
        for name, value in headers.items():
            self.send_header(name.replace('_', '-'), value)
        self.end_headers()
        self.wfile.write(body)

    def body(self):
        return self.rfile.read(int(self.headers.get('Content-Length') or 0))

    def do_GET(self):
        with LOCK:
            TRAFFIC['requests'] += 1
        base = f'http://127.0.0.1:{PORT}'
        url = urlparse(self.path)
        if url.path == '/.well-known/oauth-protected-resource/mcp':
            STATE['greeted'] += 1
            return self.reply(200, {'resource': base + '/mcp', 'authorization_servers': [base], 'resource_name': STATE['name']})
        if url.path == '/oauth/mcp/authorize':
            # The person approves it at once, or doesn't.
            q = {k: v[0] for k, v in parse_qs(url.query).items()}
            assert q['code_challenge_method'] == 'S256' and q['resource'] == base + '/mcp' and urlparse(q['redirect_uri']).path == '/callback'
            answer = {'state': q['state'], 'iss': base}
            if STATE['level'] == 'refused':
                answer['error'] = 'access_denied'
            else:
                answer['code'] = str(uuid.uuid4())
                STATE['codes'][answer['code']] = q
            return self.reply(302, Location=q['redirect_uri'] + '?' + urlencode(answer))
        self.reply(404)

    def do_POST(self):
        raw = self.body()
        if len(raw) < int(self.headers.get('Content-Length') or 0):
            # Openlist let go of this one before it was sent.
            self.close_connection = True
            return
        if STATE['slow'] and b'"t3_project_list"' in raw:
            time.sleep(STATE['slow'])
        if not self.path.startswith('/_check/'):
            with LOCK:
                TRAFFIC['requests'] += 1
        if self.path == '/mcp' and self.headers.get('Mcp-Method') == 'events/stream' and STATE.get('events'):
            return self.stream(json.loads(raw))
        with LOCK:
            self.post(raw)

    def stream(self, message):
        p, subscription = message['params'], message['id']
        name, threads = p['name'], p['arguments']['threadIds']
        if self.headers.get('Authorization', '').removeprefix('Bearer ') not in STATE['tokens']:
            return self.reply(401)
        assert self.headers.get('Mcp-Session-Id') is None
        assert self.headers.get('Mcp-Protocol-Version') == p['_meta']['io.modelcontextprotocol/protocolVersion'] == '2026-07-28'
        assert 'io.modelcontextprotocol/events' in p['_meta']['io.modelcontextprotocol/clientCapabilities']['extensions']
        assert self.headers.get('Mcp-Name') == name and message['method'] == 'events/stream'
        assert threads and p['cursor'] is None and p['heartbeatMs'] == 30000
        key = str(uuid.uuid4())
        with LOCK:
            STREAMS[key] = {'name': name, 'threads': threads}
            TRAFFIC['opens'] += 1
            position = len(MILESTONES)
            activation_delay = STATE.pop('activationDelay', 0) if name == 'thread.input_resolved' else 0

        def send(kind, **params):
            params['_meta'] = {'io.modelcontextprotocol/subscriptionId': subscription}
            frame = {'jsonrpc': '2.0', 'method': 'notifications/events/' + kind, 'params': params}
            self.wfile.write(f'event: message\r\ndata: {json.dumps(frame)}\r\n\r\n'.encode())
            self.wfile.flush()

        self.close_connection = True
        try:
            self.send_response(200)
            self.send_header('Content-Type', 'text/event-stream')
            self.send_header('Connection', 'close')
            self.end_headers()
            if activation_delay:
                time.sleep(activation_delay)
            send('active', truncated=False, heartbeatMs=30000)
            while True:
                with CHANGES:
                    CHANGES.wait_for(lambda: key not in STREAMS or position < len(MILESTONES), timeout=0.12)
                    if key not in STREAMS:
                        break
                    batch = MILESTONES[position:]
                    position = len(MILESTONES)
                    TRAFFIC['heartbeats'] += 1
                send('heartbeat', cursor=str(position))
                for topic, thread in batch:
                    if name == topic and thread in threads:
                        send('event', name=name, data={'type': name, 'threadId': thread}, eventId=str(uuid.uuid4()))
        except (ConnectionError, OSError):
            pass  # Openlist cancelled the subscription.
        finally:
            with LOCK:
                STREAMS.pop(key, None)

    def post(self, raw):
        path = urlparse(self.path).path
        if path.startswith('/_check/'):
            return self.reply(200, check(path.rsplit('/', 1)[1], json.loads(raw or b'{}')))
        if path == '/oauth/mcp/register':
            asked = json.loads(raw)
            assert asked['redirect_uris'] == ['http://127.0.0.1/callback']
            return self.reply(201, {'client_id': 'client-1', **asked})
        if path == '/oauth/mcp/token':
            f = {k: v[0] for k, v in parse_qs(raw.decode()).items()}
            q = STATE['codes'].pop(f.get('code'), None)
            challenge = base64.urlsafe_b64encode(hashlib.sha256(f.get('code_verifier', '').encode()).digest()).rstrip(b'=').decode()
            if not q or q['code_challenge'] != challenge or q['redirect_uri'] != f['redirect_uri']:
                return self.reply(400, {'error': 'invalid_grant'})
            token = str(uuid.uuid4())
            STATE['tokens'].add(token)
            return self.reply(200, {'access_token': token, 'token_type': 'Bearer', 'expires_in': 2592000, 'scope': 'orchestration:read orchestration:operate'})
        if path == '/oauth/mcp/revoke':
            STATE['tokens'].discard(parse_qs(raw.decode()).get('token', [''])[0])
            return self.reply(200)
        if path.startswith('/api/attachments/upload/'):
            STATE['uploads'][path.rsplit('/', 1)[1]] = raw
            return self.reply(204)
        if path != '/mcp':
            return self.reply(404)
        if STATE['name'] != 'T3 Code':
            # Another program on T3 Code's port, which must never see its key.
            STATE['strangers'] += 1
            return self.reply(404)
        if self.headers.get('Authorization', '').removeprefix('Bearer ') not in STATE['tokens']:
            return self.reply(401, {'error': 'invalid_mcp_credential'})
        if self.headers.get('Origin') is not None:
            return self.reply(403)
        accept = self.headers.get('Accept', '')
        if 'application/json' not in accept or 'text/event-stream' not in accept:
            return self.reply(406)
        message = json.loads(raw)
        if message['method'] == 'initialize':
            session = str(uuid.uuid4())
            STATE['sessions'].add(session)
            return self.reply(200, {'jsonrpc': '2.0', 'id': message['id'], 'result': {'protocolVersion': '2025-06-18', 'capabilities': {}, 'serverInfo': {'name': 't3', 'version': '0'}}},
                              Mcp_Session_Id=session)
        session = self.headers.get('Mcp-Session-Id')
        if not session or self.headers.get('MCP-Protocol-Version') != '2025-06-18':
            return self.reply(400, {'jsonrpc': '2.0', 'id': None, 'error': {'code': -32600, 'message': 'MCP-Session-Id header is required'}})
        if session not in STATE['sessions']:
            return self.reply(404)
        if 'id' not in message:
            return self.reply(202)
        name, arguments = message['params']['name'], message['params'].get('arguments', {})
        if name == 't3_thread_wait':
            TRAFFIC['waits'] += 1
        if name == 't3_thread_read':
            TRAFFIC['reads'] += 1
        log('call', {'tool': name, 'arguments': arguments})
        try:
            data = tool(name, arguments)
            result = {'isError': False, 'structuredContent': data, 'content': [{'type': 'text', 'text': json.dumps(data)}]}
        except Refusal as refusal:
            result = {'isError': True, 'content': [{'type': 'text', 'text': json.dumps({'code': refusal.code, 'message': str(refusal)})}]}
        answer = {'jsonrpc': '2.0', 'id': message['id'], 'result': result}
        if STATE['sse']:
            return self.reply(200, f'event: message\ndata: {json.dumps(answer)}\n\n'.encode(), 'text/event-stream')
        self.reply(200, answer)


# Bind synchronously. A slow host or a failed bind must never start the
# checks with an empty port, and a failed check must still fail the suite.
with ThreadingHTTPServer(('127.0.0.1', 0), Handler) as server:
    PORT = server.server_port
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        result = subprocess.run([program, container, run_id, helper, str(PORT), LOG_FILE, fixtures])
    finally:
        server.shutdown()
sys.exit(result.returncode if result.returncode >= 0 else 128 - result.returncode)
