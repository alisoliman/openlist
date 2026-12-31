# Hand tasks to agents

On the Mac, you can hand a task to Claude Code, Codex or T3 Code. The agent does the
work, and the task comes back to you to check.

In **Settings › Agents**, open **Coding agents** and enable the ones you want.
Each starts off and works independently of [ChatGPT and Dots](CHATGPT.md).
The library MCP server can stay off. **Default agent** sets your first
choice for new tasks. **Automatic** reuses the last available project agent.

- [Hand off a task](#hand-off-a-task)
- [See how it's going](#see-how-its-going)
- [Steer a task](#steer-a-task)
- [Check the result](#check-the-result)
- [Connect an agent](#connect-an-agent)
- [Get suggestions](#get-suggestions)
- [What an agent can do](#what-an-agent-can-do)
- [If something goes wrong](#if-something-goes-wrong)

## Hand off a task

Press **H** on a task, or select several first. Openlist uses the list's last
choice. On a single task with an existing handoff, **H** takes you back to
that work. It also opens any questions ChatGPT has prepared for the task.
Press **⇧H** to choose a project instead before sending.

The first time, Openlist asks for the folder to work in. It remembers that for the list.
Tasks in the Inbox are asked about every time.

- **To change how it goes,** press **⇧H**, or choose **Change** in the message that
  appears. You get one sentence, such as "Claude Code works in lantern, leaves a branch,
  and I check it." Click an underlined word to change it.
- **To take it back,** choose Undo in that message. An agent in the background hasn't
  started yet. It starts when the message goes, or when you quit Openlist.
- **From a new task,** type `@claude`, `@codex` or `@t3`. This works only for words you
  type. In pasted text it stays a word.

The **Task** menu and **⌘K** also have handoff commands. If **Hand off**
opens a request in the task, choose **Actions › Work in a project** to
select a coding agent and folder. **Codex draft** returns text for review and leaves
your project files alone.

If you turn off the agent saved for a list, Openlist asks you to confirm
a different one. The new agent needs separate permission to complete
tasks or open pull requests.

If a task came from a web page, the Share sheet, a meeting or an agent, Openlist shows you
what the agent will read first, because someone else may have written it. If those words
change before the agent starts, you see them again.

## See how it's going

A task an agent has leaves Today and waits under **Agents**, at the foot of the sidebar.
In its list it stays where it is, in grey. Click the **Agents** heading to see all
active work, questions, results and recent activity. Click a project row to see
the task, its progress and any branch or pull request.

![Today with two coding tasks and a queued dot request in the Mac sidebar](images/mac-agents-sidebar.png)

| Its circle | Means |
| --- | --- |
| An arc going round | The agent is working. The line beside it says on what |
| Open | Waiting for pickup |
| Black | It's your turn to answer or review |

For a private alert when you're in another app, turn on **Notify me about
coding agents** in **Settings › Agents › Coding agents**. Questions come through right away.
Results that arrive together share an alert. Click to open the task, or
**Agents** for a group. Task titles, replies and commands stay inside Openlist.
ChatGPT and dot alerts have their own switch.

Openlist never ticks a task off for an agent, unless you chose **it completes the task**.
Even then, a task that has changed since you handed it off comes back to you.

If you complete a task yourself, an agent working on it in the background stops.

Reminders and calendar times you set stay as they are. Today's count leaves out what
agents have.

## Steer a task

Open a running project in **Agents**. For work running through T3 Code,
press **H** or click the message field at the bottom of the task. Type
“Include empty columns” and press **Return** or click the send arrow.

The instruction goes to the same chat. The agent can act on it while it
works. If it's busy, Openlist shows **Message queued for the next turn**.
If delivery is unclear, your text stays in the field. Check the chat before
sending it again.

![Sending an instruction from an active task](images/mac-handoff-steering.png)

**Open chat** takes you to the full thread in the agent's app. Use it
for projects you started in a separate window and for permissions.
You can also [message your dot](CHATGPT.md#message-your-dot) while it
works or ask for a change from review. Your dot picks up the updated
request. ChatGPT and Codex drafts are single requests.

## Check the result

Open the task to read what the agent did, with its pull request or branch.

- **Complete Task** (**⌘↵**) ticks it off and opens the next one that's back.
- **Ask for a change…** sends it back with your words. **H** puts the cursor there.
- **The number keys** answer a question it asks. Longer questions open in T3 Code.
- **+** adds a task it suggests to your list.
- **Stop**, or **Take Back**, gives you the task. The work so far stays where it is.

## Connect an agent

For Claude Code and Codex, choose **Sign in** to open the provider app.
For terminal-only Claude Code, Settings shows the sign-in command.
The provider manages your account. Openlist opens a task there only when
you hand it off. Press Return in that app to submit it.

Choose **Updates** to follow progress through the Openlist plugin.
A live connection means the plugin has reported back. It does not verify
your account.

| Agent | How | What you get |
| --- | --- | --- |
| Claude Code | Copy one command from Settings and run it in a terminal | Its steps, questions and result |
| Codex | **Open in Codex**, then **Install**. When Codex asks about Openlist's hooks, trust them | The same |
| T3 Code | **Connect**, then approve Openlist on its page and choose **Auto** | Agents in the background, for 30 days at a time |

With T3 Code connected, Openlist can start enabled project agents in the background. In a Git
project each gets a copy of its own, on a new branch. Changes you haven't committed stay
behind. If the folder isn't in T3 Code yet, add it there first.

When T3 supports [MCP Events](https://github.com/pingdotgg/t3code/blob/main/docs/user/outside-agents.md),
Openlist listens for questions, approval decisions and finished turns. Activity
updates arrive with those changes. On older versions, Openlist waits for updates
only during an active run. After answering a question or approving a command
in an older T3, bring Openlist to the front to catch up.

Needs Claude Code 2.1.335, Codex 0.180 or T3 Code 0.1.17, or later. For Claude's desktop
app, install the plugin with the `claude` command.

## Get suggestions

A coding agent can read tasks ahead of time and mark the ones it could do.
Connect T3 Code, then open **Settings › Agents › Coding agents** and
choose an agent under **Suggest project work**.

- **A small arrow after a task's title** means an agent could do it. Click it to see the plan
  and how the work would be checked.
- **If something isn't clear,** H asks you first, one question at a time. The suggested answer
  is already chosen, so **Return** agrees. **1** to **4** pick another, or type your own. Going
  back keeps what you said, and the last question says where the task goes.
- **Several tasks at once** go without questions. The agent is told which ones you haven't
  decided, and what it suggested.
- **You always start it.** Openlist waits for your handoff. Project suggestions stay quiet.

It reads titles, notes and subtasks in lists with a folder, up to 20 open tasks a day,
on that agent's plan. ChatGPT's automatic title checks skip those lists while this
setting is on. You can still ask ChatGPT about an unassigned task yourself. A project
suggestion can't change anything. It skips tasks that may be someone else's words. If T3 Code can't start the
agent you chose, it skips the check.

To drop a suggestion, choose **✕** beside the plan. That task isn't suggested again.

## What an agent can do

- **From Openlist,** it gets the task you handed off: its title, note, subtasks, link and
  files. For a subtask, it also gets the title of the task it's part of. It can't see or change
  anything else in your library.
- **On your Mac,** it runs as you, in the folder you chose, with its own rules about what it
  may do. Openlist asks background agents to use their automatic mode, never full access,
  and to leave their work on a branch unless you chose a pull request.
- **What it sends back** is shown as plain text. Links open only if they start with `https`.

What agents are doing, their results and the folders are kept on this Mac. They don't sync and
aren't in backups yet, so other devices show the task as any other.

## If something goes wrong

- **"Opened in Claude Code" and nothing more:** the agent isn't connected, so it can't say how
  it's going. Complete the task or take it back yourself.
- **The link opens nothing:** send Claude Code one message in a terminal first. That's when it
  starts to open links.
- **"No word since 14:20":** it's been quiet for an hour. Openlist doesn't guess why. Open the
  chat to see.
- **"Its plan is used up":** try again later, or hand the task to another agent.
- **"Connect T3 Code again":** the 30 days are over. Agents that were working carry on.

To stop new assignments, turn off that harness in Settings. Existing
work stays with its agent. To remove the connection, choose **Updates**
for the project plugin or **Disconnect** for T3 Code.
