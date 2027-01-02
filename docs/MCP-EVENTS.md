# Task events on Mac

Open **Settings › Agents › Local MCP server**. Turn on **Enable MCP server**,
then **Share task events**.
Leave **Allow changes without asking** off for read-only clients. Keep
Openlist running. Event sharing is independent of ChatGPT sign-in, T3 Code
and the private [My dot queue](CHATGPT.md).

| Event | When Openlist sends it |
| --- | --- |
| `task.changed` | A save on this Mac adds, edits, moves, completes, reopens, restores or removes a task in the list's history |
| `task.created` | A new task is saved on this Mac |
| `task.completed` | A task or a repeating occurrence is completed on this Mac |
| `task.overdue` | A scheduled task is still open when its time passes, or at the next local midnight for a date without a time |

An optional `list_id` UUID restricts a subscription to one list. Omit it for
all active lists. To keep a list up to date, use `task.changed`. It fires once
per affected task per save even when several fields change. Moving a task
in or out of a list counts. Recheck the task by ID and drop it from your view
if it no longer belongs there. A removal shares only the previously visible ID.
Changes inside archived lists and Trash are excluded.

Edits, failed saves, restores and incoming sync changes do not count as new captures. Changing a
schedule or completing a task updates the next deadline.

## Listen locally

Use the same endpoint and bearer as the library tools, or the bundled
`openlist-mcp` stdio helper. Discover the [Events extension](https://modelcontextprotocol.io/extensions/events/overview)
through `initialize` or `server/discover` and call `events/list` for the catalog.
Handshake clients can listen to one list with the request below. Replace the
example UUID with your list's ID.

```json
{
  "jsonrpc": "2.0",
  "id": 12,
  "method": "events/stream",
  "params": {
    "name": "task.completed",
    "arguments": { "list_id": "CC5CC8B1-9EC0-470B-87DC-13F62E911CB9" },
    "cursor": null
  }
}
```

For protocol version `2026-07-28`, include
`io.modelcontextprotocol/protocolVersion` and
`io.modelcontextprotocol/clientCapabilities` in the request’s `params._meta`.
Use the matching `MCP-Protocol-Version` and `Mcp-Method` HTTP headers. For a
named subscription or stream, set `Mcp-Name` to the event name too. The
stdio helper supplies these headers from each request.

The HTTP response uses server-sent events. Read `notifications/events/active`
first. Then each `notifications/events/event` carries the subscription request
ID in `params._meta["io.modelcontextprotocol/subscriptionId"]`, an event ID,
name, timestamp and `data.task_id`. A heartbeat keeps that same response open.
It needs no answer. Close the response to stop, or send this over stdio.

```json
{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":12}}
```

Streams are live only. After reconnecting, open the stream before reading
the current list once to reconcile changes. Deduplicate by event ID.
The library server allows eight streams so tool calls can continue. A ninth
subscription returns an error and leaves the existing streams open. Cancel
one to free a slot. A slow reader that exhausts its buffer must reconnect.

## Verified webhooks

Clients that support [OpenAI MCP Events](https://developers.openai.com/plugins/build/mcp-events)
can use `events/subscribe` and `events/unsubscribe`. The delivery mode is
`webhook`. Openlist verifies the callback challenge before saving a subscription.
Only HTTPS callbacks on OpenAI or ChatGPT domains are accepted. Openlist
checks the public destination for each delivery and refuses redirects.
The callback gets the same ID-only payload as the local stream.

Subscriptions last at most 24 hours. A client may refresh before the returned
`refreshBefore` time. Openlist never polls a receiver or renews a subscription
itself. Transient delivery failures get up to three retries with the same
event ID. A 410 response retires that subscription. No past events are replayed.
Turning off sharing, disabling the server or resetting the access token
disconnects subscribers. Keep the library server on loopback. For automatic
dot pickup, connect only the private handoff queue.
