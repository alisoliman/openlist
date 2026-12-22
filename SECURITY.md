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
