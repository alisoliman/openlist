# ChatGPT handoff

The beta is a local feature of the Mac, iPhone and iPad apps. It uses
[Sign in with ChatGPT for open-source apps](https://developers.openai.com/siwc/token-sharing-open-source).
There is no developer API key, shared quota, Openlist backend or hosted
callback to configure. The user approves the connection in an OpenAI browser
session. Eligibility, available models and usage limits belong to that account.
See the [user instructions](../README.md#hand-off-a-task-beta) and
[privacy policy](PRIVACY.md#chatgpt-handoff-beta).

## From a task to a checklist

Choose **Hand off** on a task. Pick **Make a list**, add any constraints,
then send. The note stays private unless you turn on **Include task note**.

![Handing off a sample trip task in the Mac app](images/mac-handoff.png)

Return from the task or Today. Edit the suggestions, uncheck anything you
don't want and choose whether to add steps here or new tasks in the list.
One Undo reverses the whole change.

![Reviewing suggested steps before adding them to the task](images/mac-handoff-review.png)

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
  chosen agent. Only the task title, optional note and instructions enter
  that payload. The task ID and destination list ID stay local. Model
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
  handoff can run per task. Pending work stays in memory until discarded,
  saved, signed out, switched to another account or the process exits.
  Mobile suspension can interrupt a request. Changes require explicit
  approval and use the existing Store and Undo paths. The target, shared
  fields and duplicates are checked again at save time.

## Check without an account

```sh
./Tools/check.sh chatgpt mac-workflow ios-core
OPENLIST_IOS_TEST=HandoffUITests/testReviewAndUndoChecklist ./Tools/run-ios-checks.sh
```

The first suite starts a temporary loopback listener, creates a disposable
signing key and tests the grant, scope checks, refresh, models, sign-out,
stream handling, citation formatting and Codex messages with synthetic data.
The workflow suite uses a disposable SwiftData library, including a failed
save and Undo. UI tests use an isolated Debug review session with
`OpenlistReviewHandoff=connected`. Other modes are `off`, `slow` and `limit`.
They never contact OpenAI, open a browser, start Codex or read a real account.

For a manual integration check, use a separate development library and
invented tasks. Enable the toggle, approve sign-in in the browser, check which
account and model are active, then send a small checklist. Review selected
steps, save them and undo once. Research should show working source links.
A live request consumes the connected user's allowance. Keep tokens, callback
URLs, account names and real tasks out of logs, screenshots and issues.
