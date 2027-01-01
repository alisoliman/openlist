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

Under **Task drafts** you can enable **Codex draft** with the same account
or [connect a dot](#connect-a-dot-on-mac) independently. Manage **Coding
agents** under **Other connections**. Signing in never enables another agent.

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

Send a task to **My dot** and review the answer in the task. Your dot needs
[access to this Mac](https://learn.chatgpt.com/docs/dots/computers-and-apps).
Keep Openlist and ChatGPT Desktop open. You can leave the ChatGPT plan
sign-in, title suggestions and library MCP server off in Openlist.

### Automatic pickup

1. Open **Settings › Agents › My dot · Beta › Connect…**. Choose
   **Continue in ChatGPT** and send the prepared request.
2. Approve your private Site, the local handoff connection and your dot’s
   draft-only subscription. If prompted, send the request on the Site to
   your dot. No keys need to go in chat.
3. Return to Openlist, check the Site name and choose **Connect**.
   **Details… › Check connection** confirms whether your dot is listening.
   Setup never sends a task.

This beta uses a private [ChatGPT Site](https://help.openai.com/en/articles/20001547-hosting-a-plugin-with-chatgpt-sites)
and [MCP Events](https://developers.openai.com/plugins/build/mcp-events).
It needs local tools in ChatGPT Desktop, private Sites and a dot that can
subscribe to events. Setup currently needs Node 22.13+ and Python 3.11+.
[On-demand pickup](#on-demand-pickup) works without a Site.

### Pick up a task

Try “Plan a welcome lunch.” Select it, press **H** and choose **My dot**
if you have several agents. Open **Write a note**, choose **Make a list**
and click **Send**. Only the task you send goes to your dot.

- **Sent to my dot** means ChatGPT accepted the notification.
- **My dot is working** means the dot picked up the task.
- If your dot asks a question, answer it in the task and choose **Reply**.
- When the checklist arrives, select the steps you want and choose **Add**.
  Leave the draft open if you want to change it first.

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

### If pickup stalls

Check that this Mac is awake, both apps are open and the local handoff
server is enabled in ChatGPT Desktop. Use **Restart** on that server if
needed. If the task returns to **Needs you**, choose **Try again** or
**Reconnect my dot…**. If it’s still waiting for pickup, choose
**Request details › Copy pickup request** and paste it into your dot’s
chat. This keeps the same assignment.

### On-demand pickup

1. In **My dot · Beta**, choose **… › Set up manual pickup**.
2. In [ChatGPT Desktop](https://learn.chatgpt.com/docs/extend/mcp), open
   **Settings › MCP servers › Add server**. Choose **STDIO**. Copy the name,
   command and both environment variables from Openlist, then save and
   choose **Restart**. Update the existing server if it is already listed.
3. Choose **… › Show local setup** to see these instructions again.
   Other clients can use **… › Copy local configuration**.

**Keep credentials out of chat.** Openlist clears unchanged configuration
clipboard entries after one minute. The library MCP server is separate.

Choose **Queue for pickup** on a task, then **Copy pickup request**. Paste
it into your dot’s chat. It includes instructions and a handoff ID, which
grants no access by itself. For questions, choose **Queue reply** and
send the new pickup request.

### Manage the connection

**… › Switch to manual pickup** keeps the local connection.
**… › Disconnect** also revokes its token. To remove the ChatGPT side,
ask your dot to stop listening and remove the private plugin and Site.

A Site carries only an opaque handoff ID. It cannot retrieve tasks. The
local server is **openlist-handoffs** on IPv4 loopback port 45875
(**openlist-handoffs-dev**, 45876 in Dev). It exposes only **list_handoffs**,
**claim_handoff**, **ask_handoff** and **return_handoff**. A new connection
doesn't send IDs that were already in the queue. ChatGPT can renew its
subscription at the Site without Openlist polling.

**Upgrading from a tunnel build** keeps the local queue and reviews. Old
automatic connections require a new setup. Revoke the old restricted key,
subscription and tunnel in OpenAI once you no longer use them. Openlist
cannot remove them from your account.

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
The MCP suite checks the four local tools through the real helper. The
Site tests exercise callback verification, renewal and delivery using
synthetic data in memory. Run `node --experimental-transform-types --test
Tools/OpenlistPickup/site/checks/pickup.test.mjs` with Node 22.13+.
The workflow suite uses disposable SwiftData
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
