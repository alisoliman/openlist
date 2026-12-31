# ChatGPT handoff

The beta is a local feature of the Mac, iPhone and iPad apps. It uses
[Sign in with ChatGPT for open-source apps](https://developers.openai.com/siwc/token-sharing-open-source).
Direct handoffs need no developer API key, Openlist backend or hosted callback. The user approves the connection in an OpenAI browser
session. Eligibility, available models and usage limits belong to that account.
See the [user instructions](../README.md#hand-off-a-task-beta) and
[privacy policy](PRIVACY.md#chatgpt-handoff-beta).

## Start with a task on Mac

Open a task and choose **More › Ask ChatGPT…**. Choose **Continue with
ChatGPT** and approve plan use in your browser. You come back to the
same task. Signing in shares no task. Automatic suggestions and alerts
start off.

You can also connect from **Settings › Agents**. Click your account to
switch accounts, sign in again or sign out. If you turn ChatGPT off,
the shortcut disappears from **More**. You can reconnect from Settings.

On the next task, click **Ask…**. Choose **Suggest** to share its title
with ChatGPT. If you already have something in mind, describe the outcome and
choose **Plan with ChatGPT**. Openlist sends the title and those words.
You can edit the proposed request before starting any work. **Actions**
skips planning if you know you want research, a checklist, a
note or a code draft.

**Suggest help on new tasks** checks titles as you create tasks on this
device. Each check uses your plan, even when ChatGPT finds no useful work.
Openlist skips web captures, shared and imported tasks, and tasks created
by agents. Turning on suggestions leaves existing tasks alone.

In **Other connections** you can enable **Codex draft** with the same
account, [connect a private dot](#connect-a-dot-on-mac), or manage
**Coding agents**. Signing in to ChatGPT leaves all of these off.

With more than one agent enabled, choose a **Default agent**. Press
**H** to start or return to the current request. Saved projects keep their
own choices. **Automatic** starts with ChatGPT for tasks outside saved projects
when you’re signed in. Turning off your default resets it to **Automatic**. If the
connection drops, you can reconnect or choose another agent.

## From quick capture to a reviewed result

On Mac, [coding agents](HANDOFFS.md) have a separate opt-in. If **Suggest
project work** is on, titles from linked project lists skip ChatGPT's automatic
checks. **Draft code** returns a snippet. **Work in a project** lets you choose
a coding agent and a folder to make changes. The two choices keep separate
permissions. Questions and answers for a ChatGPT draft stay out of the project
handoff.

For “Find hotels in Auckland”, choose **Guests** and **Dates** under
the task title. Click the arrival and departure in one calendar, or set
the number of nights. Add budget or preferences in **Details**. The
note stays private unless you choose **Include task note**.

Click the pencil to edit the request. The **…** menu holds the model,
usage, other actions and **Dismiss suggestion**. The information button
beside the agent previews exactly which parts of the task will be shared.
Choose **Search the web** when ready. Research never books anything.

<img src="images/mac-handoff.png" width="820" alt="The Auckland task with two guests, a date range and a suggested search">

Click **Agents** at the foot of the sidebar on Mac, open **Handoffs** on
iPad or use the paper plane on Today on iPhone. On Mac, a running request
leaves Today until it needs you or there's a result. A suggestion alone
leaves the task in place. Questions and results waiting for review come first.
Unsent offers stay in **Suggestions**. They never create a badge or an alert.
Open a running request to follow its progress or stop it. **Request
details** shows what you sent. For a ChatGPT plan with answers, choose
**Stop and edit request** to correct them. This stops the current run
locally. Nothing runs again until you send, which uses your plan again.
A dot waiting for manual pickup offers
**Copy pickup request**. Closing this sheet leaves the handoff active.

<img src="images/mac-handoff-waiting.png" width="542" alt="Adding a coffee break while waiting for a dot to pick up a handoff">

If you turn on notifications, clicking one opens the relevant handoff.
The Lock Screen hides the task title and contents. On Mac, **H** returns
to the existing request. With only ChatGPT enabled, **H** on an
unassigned task opens **Ask…** in the task.

For a short checklist, choose the steps right in the task. Squares
select what to add. **Add steps** puts those items under the task and
leaves them open. For edits, a longer draft or separate tasks, open
**Review**. Both views keep the same selection.

<img src="images/mac-handoff-steps.png" width="820" alt="Picking one of two suggested steps under Plan the team welcome">

**Undo** reverses the addition and brings the draft back with your
selections intact. It never sends another request. If you clear the
recent list, sign out or reassign the task, Undo still reverses the
library edit but won't reopen that draft. Expand **History** to see
what you saved. On Mac it also shows recent project work.

The Mac task inspector stays tucked away while you use Agents.
Choose **Open task** from a handoff’s menu to return to its list.

If you asked for steps but wanted research, open the draft and choose
**More › New request**. Ask for a suggestion or choose **Research**
from the action menu. Your current draft stays available until
you send the replacement. **More › Edit request** reopens the original
instructions and answers instead.

On Mac, a short comparison appears right in the task. Bookmark the
options worth keeping and open **Compare** for all the fields and links.
**Save all to note** changes to the number you selected. The note keeps caveats and
the sources for your selection. **Clear** restores the full comparison.
Copy uses the same selection. Openlist checks for conflicting edits
before it changes a task.

<img src="images/mac-handoff-review.png" width="780" alt="Three fictional stays compared by price, location and cancellation terms, with two bookmarked">

To revise a ChatGPT result, type in **Ask for a change…** and send it.
On Mac you can do this in the original task or in full review.
This uses your plan again. It includes your request, the current draft
or selection and your changes so far. Research runs a fresh web search.
Openlist keeps your choices when the same titles return in a different
order, including whether to add steps or separate tasks. It skips
ambiguous matches.
**Keep draft** cancels a revision. **More › Restore previous draft**
brings back the last version without making another request.

### On iPhone and iPad

Start in a task with **More › Ask ChatGPT…** or use **Continue with
ChatGPT** in Settings. Once connected, open a task and tap **Ask…**.
Tap **Suggest** to use just the title, or describe the help
you want and tap **Plan with ChatGPT**. Use **Actions** to pick a draft
type yourself. **Guests** and **Dates** open one detail at a time. Tap arrival
and departure on one calendar, then **Done**. **Cancel** keeps the
last answer. Use **Details** to add preferences. Tap **What’s shared?**
to check the outgoing text. If you include the task note, this button
says **Includes note**.

Open **Handoffs** to return to work in progress. In a short comparison,
tap an option to see its details and sources. Bookmark the ones to keep.
You can ask for changes and undo a save.

<p>
  <img src="images/iphone-handoff-range.png" width="195" alt="A single calendar for arrival and departure with the length set to three nights">
  <img src="images/iphone-handoff-stay.png" width="195" alt="Two guests and a three-night stay in Auckland">
  <img src="images/iphone-handoff-preferences.png" width="195" alt="Selecting free cancellation in Details">
  <img src="images/iphone-handoff-comparison.png" width="195" alt="Three fictional prices and the cancellation terms for the first stay">
</p>

## Connect a dot on Mac

This is a private beta. ChatGPT sign-in alone gives Openlist no access
to a dot. In **Settings › Agents**, open **My dot · Private beta** and
enable **Private queue on this Mac**.
Choose [automatic pickup](#automatic-pickup) to wake a dot when you send a
task, or use the local connection below. These are independent. Neither
requires enabling the library MCP server. Keep Openlist open on this Mac.

### On-demand pickup

Give your dot access to [this Mac](https://learn.chatgpt.com/docs/dots/computers-and-apps).
No tunnel or Platform key is needed.

1. Choose **Local setup…** next to **On-demand pickup**.
2. In [ChatGPT Desktop](https://learn.chatgpt.com/docs/extend/mcp), open
   **Settings › MCP servers › Add server**. Choose **STDIO**. Copy the
   name, command and both environment variables from Openlist. Save, then
   choose **Restart**. If **openlist-handoffs** already exists, update that
   entry instead of adding another.
3. Openlist shows the time when a client requests the tools. Only a verified
   dot subscription turns on automatic pickup.

**Keep credentials and configuration out of chat.** Openlist clears an
unchanged configuration clipboard after one minute. To configure a different
client, use **Copy configuration (…)** for TOML or JSON. Keep any existing
library connection separate.

### Pick up a task

1. Choose **My dot** in a handoff. With on-demand pickup, choose **Copy
   pickup request** after sending, or use the copy button in task details.
   Paste that request into your dot’s chat. It contains only
   instructions and the handoff ID. It gives no access on its own.
   If automatic pickup says **Sent to my dot** but work hasn’t started,
   **Request details** offers the same copy button until the dot picks up.
   Copying leaves the original request in place.
2. If the dot asks a question, pick an answer and click **Reply** for
   automatic pickup. With on-demand pickup, click **Queue reply** and
   send the new pickup request to your dot.

<img src="images/mac-dot-reply.png" width="820" alt="Answering a dot’s question about the team meeting inside the task">

### Message your dot

Open a request in **Agents**, or press **H** in the task’s details. Type
“Add a lunch break” in **Message my dot** and press Return. With on-demand
pickup the field says **Queue for my dot**. Copy and send the new pickup
request each time.

**Request details** shows your sent updates. When a question or draft
arrives, the history button opens those updates. The status changes when
your dot picks up the latest version. Only that version can return a draft.

<img src="images/mac-dot-message.png" width="820" alt="Sending a message to a working dot from task details">

Use **Ask for a change** in review to send feedback. Your dot gets the
original assignment, your updates and its own draft. Edits you made in the
review stay private. This Mac remembers unchecked steps and bookmarks
for matching titles, and keeps any renames on steps the dot left unchanged.
**Keep draft** stops a revision and restores your
edits. After a new draft arrives, **More → Restore previous draft** brings
back the previous version. **New request** starts without the conversation.

### Automatic pickup

OpenAI supports [private connections](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels) over a tunnel. Public plugin distribution requires a separate, publicly reachable endpoint.

The Mac release includes [OpenAI’s tunnel runtime](https://github.com/openai/tunnel-client/releases/tag/v0.0.23).
No Terminal, additional app or local MCP configuration is needed. OpenAI
must allow you to use a [Secure MCP Tunnel](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels),
add a custom MCP server and use [MCP Events](https://developers.openai.com/plugins/build/mcp-events)
with your dot.

<img src="images/mac-dot-automatic.png" width="460" alt="Openlist's automatic pickup setup with links to create a tunnel and a restricted key">

1. In **Settings › Agents › My dot · Private beta**, choose **Set up…** next to **Automatic pickup**.
   Use **Create tunnel** to make a personal [Platform tunnel](https://platform.openai.com/settings/organization/tunnels).
   Name it **Openlist Handoffs**, link your own ChatGPT workspace and paste its
   ID in Openlist. **Anyone with use of this tunnel could claim your requests,
   including any already waiting.** Use on-demand pickup in a shared workspace.
2. Use **Create key** for a [restricted runtime key](https://platform.openai.com/settings/organization/api-keys)
   with just **Tunnels Read and Use**. This permission can include other tunnels
   available to your account. Paste it in the secure field and choose **Save & connect**.
   The key stays in this Mac’s Keychain for the signed-in account. Never paste it
   into chat or give Openlist an admin key.
3. In [ChatGPT Plugins](https://chatgpt.com/plugins), choose **+ → Add custom MCP server**.
   Name it **Openlist Handoffs**. Select **Tunnel**, then your tunnel.
   Only if it is accessible solely to you, select **No authentication**.
   Review the four tools and the connection in ChatGPT. Choose **I added it**
   in Openlist.
4. Choose **Copy instructions** and paste them into your dot’s chat. Approve
   the subscription in ChatGPT. Wait for **Your dot is subscribed** in Openlist.
   A working connection alone does not confirm the subscription.

Try a task such as “Draft a checklist for a welcome lunch”. Send it to **My dot**.
Look in **Agents** to see when your dot claims it. Replies and changes wake
the dot again. It returns a draft for your review.

**Between tasks.** Setup opens the tunnel for five minutes. It pauses after
the last result, question or cancellation. Unclaimed requests stay queued
when the pickup window ends. There are no tunnel requests while paused.
Openlist starts the client when a subscribed dot has work. It also stops the
client on quit. The private queue remains on your Mac.

**Renew or disconnect.** A paused tunnel cannot accept remote renewals.
Subscriptions last up to 24 hours. Settings shows the expiry. Choose **Reconnect
my dot…** in your task or **Renew…** in Settings. Choose **Open for 5 minutes**
and ask your dot to subscribe again. Your unsent draft stays in the task.
Previously queued requests can be picked up during renewal.

Use **Manage… › Disconnect** to stop automatic pickup, remove the saved key
and subscription and keep local pickup. In ChatGPT and Platform, remove unused plugins, tunnels and keys
separately. Turning **My dot** off also revokes the local token.

The Mac listener binds only to IPv4 loopback on port 45875 (45876 in Dev).
The private catalog contains only **list_handoffs**, **claim_handoff**,
**ask_handoff** and **return_handoff**. One verified subscription per
workspace receives opaque IDs. Webhooks use a public HTTPS address on
chatgpt.com or openai.com, signed callback verification, expiring leases,
bounded retries and stable event IDs. An acknowledgement means the receiver
accepted the event. **My dot is working** means the assignment was claimed.

## Boundaries

- **Sign-in.** Follow the [open-source registration flow](https://developers.openai.com/siwc/token-sharing-open-source/sign-in).
  Each installation has a random host ID. A new connection uses dynamic
  registration. Returning users reuse the issued client ID for their account
  and workspace. Only a temporary listener on IPv4 loopback accepts the
  redirect. Each attempt uses fresh state, nonce and PKCE. The app verifies
  the signed identity and checks the granted scopes separately.
- **Session.** Each bundle uses a device-only Keychain item for registrations,
  model preferences and rotating tokens. Sign-out clears tokens locally and
  attempts revocation. A failed Keychain write blocks access on relaunch until
  sign-out completes. The app never falls back to another account, an API key
  or a user's existing Codex login.
- **Input.** A suggestion uses the title and, if you entered one, the
  request. Automatic suggestions use the title alone. For a draft, Openlist
  sends the action, model, title, instructions, answers and any note you
  chose to include. A ChatGPT revision sends the original title and
  instructions, the current draft or selection and your requested changes.
  It omits the note field. The draft may itself contain details from the note.
  The task ID and destination list ID stay local. Model discovery sends
  no tasks. Only Research enables web search.
- **Execution.** The direct path streams the [Responses API](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference).
  The Mac also supports the [Codex app server](https://developers.openai.com/siwc/token-sharing-open-source/codex-app-server)
  from a supported OpenAI desktop installation. It verifies the executable's
  signing identity and runs a temporary read-only thread with an empty
  working directory and separate home. It has no project, shell, local MCP
  connection or permission to apply code. The provider uses the selected
  ChatGPT grant. Missing or unsupported capabilities produce a visible error.
- **Review.** Only a completed response is reviewable. Research needs a
  successful search and HTTP sources. Checklists need 1–12 titles. One
  handoff can run per task. Pending work is saved in an encrypted local journal.
  A direct request interrupted by quitting is never retried automatically.
  Mobile suspension can interrupt a request. Changes require explicit
  approval and use the existing Store and Undo paths. The target, shared
  fields and duplicates are checked again at save time.

## Check without an account

On an Apple silicon Mac, open the combined **Agents** preview.

~~~sh
./Tools/build-agents-preview.sh
open "build/agents-preview/Openlist Agents Lab.app"
~~~

The preview has its own in-memory library and scripted replies. It runs
in a sandbox without network access. It opens on **Find hotels in Auckland**.

1. Choose **Guests › Two of us**. In **Dates** pick an arrival and a departure.
2. Choose **Search the web**. This preview uses fictional stays and prices.
3. Try “Free cancellation” in **Ask for a change…**. Open **Compare**,
   bookmark a stay and save it to the note. Press **⌘Z** to return to review.

Choose **Simulate › Restart before sign-in** to try first use from
**More › Ask ChatGPT…**. The account and consent are simulated too.
Reset returns you to the sample agents.

Find other examples in **Agents**.

<img src="images/mac-agents-lab.png" width="820" alt="Offline Agents Lab with two questions, a draft and two tasks in progress">

- **Plan the team welcome** — message the working dot and answer its question.
- **Organise a team lunch** — choose a place and reply. Uncheck a step,
  add the rest to the task, then undo.
- **Write the release notes** — ask for a shorter draft or edit it yourself.
- **Find hotels in Auckland** — restart and switch to **My dot** before sending.
  Try “Only free cancellation” and “Cheapest” in review.

For a project, open **Add a filter for labels**, press **H**, type a
change, then use **Simulate › Return project result**. **Simulate › Pause dot**
lets you advance pickup and replies inside the handoff. The reset button
starts a fresh preview.

For automated checks, run the relevant suites.

```sh
./Tools/check.sh chatgpt handoff mcp mac-workflow ios-core
OPENLIST_IOS_TEST=HandoffUITests/testReviewAndUndoChecklist ./Tools/run-ios-checks.sh
```

The first suite starts a temporary loopback listener, creates a disposable
signing key and tests the grant, scope checks, refresh, models, sign-out,
stream handling, citation formatting and Codex messages with synthetic data.
The handoff suite checks task entry, questions, revisions and review in the Mac app.
The MCP suite checks private tool and event discovery over loopback and
stdio with a simulated callback. It downloads the pinned tunnel runtime
on first build and tests its lifecycle against local endpoints. The
standalone developer utility remains available via `./Tools/build-dot-setup.sh`
for testing an external client. The workflow suite uses disposable SwiftData
libraries, including failed saves and Undo. UI tests use an isolated Debug review session with
`OpenlistReviewHandoff=connected`. Other modes are `smart` (automatic suggestions),
`off`, `slow` and `limit`.
The tests never use live OpenAI accounts, open a browser or start Codex.

For a manual integration check, use a separate development library and
invented tasks. Open **More › Ask ChatGPT…** in a task. Approve sign-in in
the browser and check the account and model. Ask for a short checklist.
Choose some steps, add them and undo once. Research should show working source links.
A live request consumes the connected user's allowance. Keep tokens, callback
URLs, account names and real tasks out of logs, screenshots and issues.
