# Hand tasks to agents

On the Mac, you can hand a task to Claude Code, Codex or T3 Code. The agent does the
work, and the task comes back to you to check.

This is in beta. Turn on **Hand tasks to agents** in **Settings › Agents**. While it's
off, nothing about agents shows.

- [Hand off a task](#hand-off-a-task)
- [See how it's going](#see-how-its-going)
- [Check the result](#check-the-result)
- [Connect an agent](#connect-an-agent)
- [Get suggestions](#get-suggestions)
- [What an agent can do](#what-an-agent-can-do)
- [If something goes wrong](#if-something-goes-wrong)

## Hand off a task

Press **H** on a task, or select several first. It goes the way that list's last one did.

The first time, Openlist asks for the folder to work in. It remembers that for the list.
Tasks in the Inbox are asked about every time.

- **To change how it goes,** press **⇧H**, or choose **Change** in the message that
  appears. You get one sentence, such as "Claude Code works in lantern, leaves a branch,
  and I check it." Click an underlined word to change it.
- **To take it back,** choose Undo in that message. An agent in the background hasn't
  started yet. It starts when the message goes, or when you quit Openlist.
- **From a new task,** type `@claude`, `@codex` or `@t3`. This works only for words you
  type. In pasted text it stays a word.

**Hand to…** is also in a task's details, its menu, the **Task** menu and **⌘K**.

If a task came from a web page, the Share sheet, a meeting or an agent, Openlist shows you
what the agent will read first, because someone else may have written it. If those words
change before the agent starts, you see them again.

## See how it's going

A task an agent has leaves Today and waits under **Agents**, at the foot of the sidebar.
In its list it stays where it is, in grey.

| Its circle | Means |
| --- | --- |
| An arc going round | The agent is working. The line beside it says on what |
| Black | It's your turn. The task is back on Today |

Openlist never ticks a task off for an agent, unless you chose **it completes the task**.
Even then, a task that has changed since you handed it off comes back to you.

If you complete a task yourself, an agent working on it in the background stops.

Reminders and calendar times you set stay as they are. Today's count leaves out what
agents have.

## Check the result

Open the task to read what the agent did, with its pull request or branch.

- **Complete Task** (**⌘↵**) ticks it off and opens the next one that's back.
- **Ask for a change…** sends it back with your words. **H** puts the cursor there.
- **The number keys** answer a question it asks. Longer questions open in T3 Code.
- **+** adds a task it suggests to your list.
- **Stop**, or **Take Back**, gives you the task. The work so far stays where it is.

Writing to an agent and stopping it work for the ones Openlist started, in the
background. For one in its own window, use **Open Chat**.

## Connect an agent

You can hand tasks off without connecting anything. Openlist opens the agent with your task
filled in, and you press Return there. Connecting it once lets you follow it from Openlist.

| Agent | How | What you get |
| --- | --- | --- |
| Claude Code | Copy one command from Settings and run it in a terminal | Its steps, questions and result |
| Codex | **Open in Codex**, then **Install**. When Codex asks about Openlist's hooks, trust them | The same |
| T3 Code | **Connect**, then approve Openlist on its page and choose **Auto** | Agents in the background, for 30 days at a time |

With T3 Code connected, Openlist starts Claude Code and Codex in the background. In a Git
project each gets a copy of its own, on a new branch. Changes you haven't committed stay
behind. If the folder isn't in T3 Code yet, add it there first.

Needs Claude Code 2.1.335, Codex 0.180 or T3 Code 0.1.17, or later. For Claude's desktop
app, install the plugin with the `claude` command.

## Get suggestions

An agent can read your tasks ahead of time and mark the ones it could do. Choose which
agent under **Suggest tasks to hand off** in **Settings › Agents**. It needs T3 Code
connected.

- **A small arrow after a task's title** means an agent could do it. Click it to see the plan
  and how the work would be checked.
- **If something isn't clear,** H asks you first, one question at a time. The suggested answer
  is already chosen, so **Return** agrees. **1** to **4** pick another, or type your own. Going
  back keeps what you said, and the last question says where the task goes.
- **Several tasks at once** go without questions. The agent is told which ones you haven't
  decided, and what it suggested.
- **You always start it.** Nothing is handed off by itself, and suggestions never notify you.

It reads open tasks in lists that have a folder, up to 20 a day, on that agent's plan. It can't
change anything. It skips tasks that may be someone else's words. If T3 Code can't start the
agent you chose, it reads nothing: another one never takes its place.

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

To disconnect an agent, open its **Details** in Settings.
