# Security policy

The latest release gets security fixes. Please update before reporting.

## Report a vulnerability

Use [GitHub's private reporting](https://github.com/alisoliman/openlist/security/advisories/new).
Include the version, the steps to reproduce it and what someone could do with it.
Please don't open a public issue, and leave out personal lists, credentials and
attachments.

## Downloads

Releases are signed with a Developer ID certificate and notarized by Apple. Each one
includes `SHA256SUMS.txt`, so you can check a download from the folder it's in:

```sh
shasum -a 256 -c SHA256SUMS.txt --ignore-missing
```

## The MCP server

The server that lets AI clients use Openlist is off by default. When it's on:

- It listens only on this Mac (`127.0.0.1`) and refuses requests without its token,
  which is kept in the Keychain.
- Clients can read every list, and the titles and times of events in calendars you've
  connected. They can change things only if you turn on **Allow changes**.
- A client may send what it reads to its own model provider.
- The configuration you copy contains the token, so keep it private. Resetting the
  token in **Settings › Agents** locks out every client that has the old one.
- **Share task events** is a separate opt-in. Any holder of the library token can
  then open a filtered local stream or register a verified OpenAI webhook. Events
  identify a task and the type and time of the change. Turning off sharing closes
  streams and removes callbacks. Reset the token to revoke client access as well.

Don't expose the port through a proxy or tunnel.

## ChatGPT and Dots

[ChatGPT handoff](docs/CHATGPT.md) and automatic title checks have separate
switches. Both start off. Openlist keeps the account credentials and local
draft encryption key in Keychain. Sending a request shares the answers and
instructions you see in the app. Including a task note is optional.

On Mac, a dot can use a separate queue with its own token. It can see work
sent to **My dot**, ask questions and return drafts. It has no library
tools. For automatic pickup, connect only this queue through a private
tunnel. Anyone with tunnel access can claim pending assignments. The Mac
release verifies the signed runtime before supplying a restricted key. It
inherits the app sandbox and exits when Openlist closes. Disconnect to remove
the saved key and subscription. Keep the key and queue configuration private. Turning off
the queue revokes its local token. Remove access to the tunnel and plugin
separately in your OpenAI account. See [the setup guide](docs/CHATGPT.md#automatic-pickup).

## Coding agents on Mac

[Project handoffs](docs/HANDOFFS.md) start off. Each assignment gives
the selected coding agent access to that task.

- The plugin uses a random code in the prompt to read the assigned task and report progress.
  That grant gives it no access to other tasks. The library MCP server can stay off.
- **Suggest project work** is a separate opt-in. The chosen agent can read titles, notes and
  subtasks of up to 20 eligible tasks a day in lists with a project folder. ChatGPT skips
  those lists during automatic title checks.
- Openlist's plugin for Claude Code and Codex runs a program inside Openlist.app at set moments
  in every chat. It checks each prompt for a code on this Mac, and keeps nothing from chats
  without one. It opens no port and uses no network.
- The plugin and Openlist exchange files in `~/.openlist`, which only your Mac account can read.
  It's the one place outside its sandbox that Openlist can write to without asking you.
- In Claude Code, the plugin lets Openlist's own two tools run without asking. They read that
  one task and report on it. Everything else is still yours to allow.
- Words that may be someone else's, such as a saved web page's, go to an agent only after you've
  read them in Openlist. If they change before it starts, you see them again.
- Openlist connects to T3 Code only on this Mac, after you approve it there, and keeps the
  sign-in in the Keychain. It asks for automatic mode, never full access.
- T3 subscriptions use that same local endpoint and approval. Only the IDs of
  unfinished chats are subscribed. Openlist reads the chat again to confirm
  changes before presenting a question, permission or result.
- Before Openlist sends that sign-in, whatever answers on T3 Code's port has to say it's T3 Code.
  macOS doesn't let Openlist check that. So while T3 Code is closed, a program that runs on your
  Mac and pretends to be it could get the sign-in. **Disconnect** in **Settings › Agents** ends
  it.
- Openlist covers passwords and keys it recognises in the commands it shows. Optional handoff
  alerts leave out task titles, commands, answers and agent output. Clicking one opens the
  current assignment for review. It never approves a command.
- An agent runs as you, with its own rules about what it may do. Openlist can't promise more
  than those do.
