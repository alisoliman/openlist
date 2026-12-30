# ChatGPT handoff

The beta is a local feature of the Mac, iPhone and iPad apps. It uses
[Sign in with ChatGPT for open-source apps](https://developers.openai.com/siwc/token-sharing-open-source).
Direct handoffs need no developer API key, Openlist backend or hosted callback. The user approves the connection in an OpenAI browser
session. Eligibility, available models and usage limits belong to that account.
See the [user instructions](../README.md#hand-off-a-task-beta) and
[privacy policy](PRIVACY.md#chatgpt-handoff-beta).

## Choose a harness on Mac

In **Settings › Agents**, turn on **ChatGPT** and choose **Continue with ChatGPT**.
Click your account to switch accounts, sign in again or sign out. You can
enable **Codex draft** with the same account if the local runner is installed,
or [connect your dot](#connect-a-dot-on-mac). **Codex project** has its
own switch and uses the account in the Codex app.

Pick a **Default harness** for new work. **Automatic** keeps the previous
project choice when possible, then looks for an enabled project agent or
uses ChatGPT. Turning off your default resets the menu to **Automatic**.
A temporary connection loss keeps your choice. Press **H** to start.
A task that already has questions or
a result opens that request. Saved project lists keep their choice. A
default never opts you into suggestions.

## From quick capture to a reviewed result

Turn on **Suggest handoffs on new tasks** to check
titles as you capture tasks on this device. It uses your allowance for each
check, including tasks with no useful suggestion. Web captures, shared and
imported tasks and tasks created by agents are skipped. Existing tasks stay local
until you choose **Hand off** and **Suggest a handoff**. You can always
choose **Research**, **Make a list**, **Write a note** or **Draft code** yourself.
Openlist waits for a choice before showing the send button.

On Mac, [coding agents](HANDOFFS.md) have a separate opt-in. If **Suggest
project work** is on, titles from linked project lists skip ChatGPT's automatic
checks. **Draft code** returns a snippet. **Work in a project** lets you choose
a coding agent and a folder to make changes. The two choices keep separate
permissions. Questions and answers for a ChatGPT draft stay out of the project
handoff.

For “Find hotels in Auckland”, Openlist can ask who's staying and when.
Choose a check-in date and three nights to fill in the check-out date,
or pick both dates to set the length of the stay. Open **Add details**
to add a budget, preferences or instructions. If the task has a note,
it stays private unless you turn on **Include task note**.

Click the pencil to edit the request. Open **…** to change the action,
dismiss the suggestion or check the model and plan usage. Select the
destination beside **Send** to change it for this request. You can close
the sheet and return to your answers. The examples below use fictional
stays. Nothing is booked.

<img src="images/mac-handoff.png" width="542" alt="An Auckland hotel search for a family, with linked dates and three nights">

Click **Agents** at the foot of the sidebar on Mac, open **Handoffs** on
iPad or use the paper plane on Today on iPhone. On Mac, a running request
leaves Today until it needs you or there's a result. A suggestion alone
leaves the task in place. Questions and results waiting for review come first.
Suggestions you can already send stay in **Suggestions** without a badge.
Open a running request to follow its progress or stop it. **Request
details** shows what you sent. A dot waiting for manual pickup offers
**Copy pickup request**. Closing this sheet leaves the handoff active.

<img src="images/mac-handoff-waiting.png" width="542" alt="Adding a coffee break while waiting for a dot to pick up a handoff">

If you turn on notifications, clicking one opens the relevant handoff.
The Lock Screen hides the task title and contents. On Mac, **H** returns
to the existing request. With only ChatGPT enabled, **H** on an
unassigned task opens the draft and research choices.

Edit a draft and uncheck anything you don't want. The queue previews
only the items still selected. Add a note, steps or separate tasks.
**Undo** reverses the addition and brings the draft back with your
selections intact. It never sends another request. If you clear the
recent list, sign out or reassign the task, Undo still reverses the
library edit but won't reopen that draft. Expand **History** to see
what you saved. On Mac it also shows recent project work.

The Mac task inspector stays tucked away while you use Agents.
Choose **Open task** from a handoff’s menu to return to its list.

If you asked for steps but wanted research, open the draft and choose
**More › New request**. Choose **Suggest a handoff** for a fresh look at
the title, or pick **Research**. Your current draft stays available until
you send the replacement. **More › Edit request** reopens the original
instructions and answers instead.

For a comparison, the queue lists the first few options. Open the result
to see each option's details and links to its sources. Copy, Edit and
Append use plain text with numbered references. If the task changed while
the agent worked, Openlist asks you to review it again before adding anything.

<img src="images/mac-handoff-review.png" width="542" alt="Comparing fictional hotel rates and cancellation policies with sources">

### On iPhone

Open **Handoffs** from Today to start a request or come back to a draft.
A short request opens over its task. Tap **Add details** for optional
preferences. Editing or reviewing a result gives you more room. At larger
text sizes, the actions scroll with the form.

<p>
  <img src="images/iphone-handoff-stay.png" width="250" alt="Two guests and three nights over New Year">
  <img src="images/iphone-handoff-preferences.png" width="250" alt="Choosing stay preferences before sending a request">
  <img src="images/iphone-handoff-comparison.png" width="250" alt="Reviewing fictional stays and their sources on iPhone">
</p>

## Connect a dot on Mac

In **Settings › Agents**, sign in to ChatGPT and turn on **My dot**.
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
2. If the dot asks a question, pick an answer and click **Reply**. With
   on-demand pickup, send the new pickup request to your dot.

<img src="images/mac-dot-reply.png" width="542" alt="A dot asks how the team will meet before finishing a checklist">

### Message your dot

Open a request in **Agents**, or press **H** in the task’s details. Type
“Add a coffee break” in **Message my dot** and press Return. **Request
details** shows your sent updates. When a question or draft arrives, the
history button opens those updates. The status changes when your dot picks
up the latest version. With on-demand pickup, copy and send the new
pickup request each time. Only the latest version can return a draft.

<img src="images/mac-dot-message.png" width="820" alt="Sending a message to a working dot from task details">

Use **Ask for a change** in review to send feedback. Your dot gets the
original assignment, your updates and its own draft. Edits you made in the
review stay private. **Keep draft** stops a revision and restores your
edits. After a new draft arrives, **More → Restore previous draft** brings
back the previous version. **New request** starts without the conversation.

### Automatic pickup

The Mac release includes [OpenAI’s tunnel runtime](https://github.com/openai/tunnel-client/releases/tag/v0.0.23).
No Terminal, additional app or local MCP configuration is needed. OpenAI
must allow you to use a [Secure MCP Tunnel](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels),
add a custom MCP server and use [MCP Events](https://developers.openai.com/plugins/build/mcp-events)
with your dot.

<img src="images/mac-dot-automatic.png" width="460" alt="Openlist's automatic pickup setup with links to create a tunnel and a restricted key">

1. In **Settings › Agents › My dot**, choose **Set up…** next to **Automatic pickup**.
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
Subscriptions last up to 24 hours. Settings shows the expiry. Choose **Renew…**
and **Open for 5 minutes** to let your dot subscribe again. Use **Manage… › Disconnect** to
stop automatic pickup, remove the saved key and subscription and keep local
pickup. In ChatGPT and Platform, remove unused plugins, tunnels and keys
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
- **Input.** The action, model and a single allowlisted payload go to the
  chosen agent. Only the task title, optional note, instructions and answers enter
  that payload. A suggestion check sends just the title with a fixed schema. The task ID and destination list ID stay local. Model
  discovery sends no tasks. Only Research enables web search.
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

The preview has a separate in-memory library and sample replies. It runs
in a sandbox without network access. The **Agents** page brings together
the five sample tasks.

<img src="images/mac-agents-lab.png" width="820" alt="Offline Agents Lab with two questions, a draft and two tasks in progress">

- **Plan the team welcome** — message the working dot and answer its question.
- **Organise a team lunch** — choose a place and review the steps.
- **Write the release notes** — ask for a shorter draft or edit it yourself.
- **Find hotels in Auckland** — pick guests and dates and compare fictional stays.
  Send to **My dot**, then try “Only free cancellation” and “Cheapest” in review.

For a project, open **Add a filter for labels**, press **H**, type a
change, then use **Return project result**. **Pause dot** lets you advance
pickup and replies manually, right inside the handoff. The reset button
starts a fresh preview.

For automated checks, run the relevant suites.

```sh
./Tools/check.sh chatgpt mcp mac-workflow ios-core
OPENLIST_IOS_TEST=HandoffUITests/testReviewAndUndoChecklist ./Tools/run-ios-checks.sh
```

The first suite starts a temporary loopback listener, creates a disposable
signing key and tests the grant, scope checks, refresh, models, sign-out,
stream handling, citation formatting and Codex messages with synthetic data.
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
invented tasks. Enable the toggle, approve sign-in in the browser, check which
account and model are active, then send a small checklist. Review selected
steps, save them and undo once. Research should show working source links.
A live request consumes the connected user's allowance. Keep tokens, callback
URLs, account names and real tasks out of logs, screenshots and issues.
