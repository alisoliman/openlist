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

Don't expose the port through a proxy or tunnel.

## Handing tasks to agents

[This](docs/HANDOFFS.md) is in beta and off by default. When it's on:

- An agent can read only the task you handed it, with a random code in that task's prompt. It
  can't read or change the rest of your library, and the MCP server doesn't have to be on.
- Openlist's plugin for Claude Code and Codex runs a program inside Openlist.app at set moments
  in every chat. It checks each prompt for a code on this Mac, and keeps nothing from chats
  without one. It opens no port and uses no network.
- The plugin and Openlist exchange files in `~/.openlist`, which only your Mac account can read.
  It's the one place outside its sandbox that Openlist can write to without asking you.
- In Claude Code, the plugin lets Openlist's own two tools run without asking. They read that
  one task and report on it. Everything else is still yours to allow.
- Openlist connects to T3 Code only on this Mac, after you approve it there, and keeps the
  sign-in in the Keychain. It asks for automatic mode, never full access.
- An agent runs as you, with its own rules about what it may do. Openlist can't promise more
  than those do.
