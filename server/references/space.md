# Spaces

A space is a display that belongs to you. It isn't a virtual machine: the same apps, files and sign-ins are there, and so is the clipboard.

Commands are `~/.mecua/bin/mecua space ...`. The first one builds the program, which needs the Xcode Command Line Tools and takes a few seconds.

| Command | Does | Exit code |
| --- | --- | --- |
| `start NAME --by AGENT` | Opens a space and its preview. Prints `open`, or `already open` if there was one by that name | 0 |
| `open APP [FILE or URL] --in NAME` | Opens an app there without taking focus. APP is a name, bundle ID or path | 0, or 2 if the app is already open somewhere else |
| `ask "MESSAGE" --in NAME` | Shows the message on the preview and waits. Prints `done`, `not now` or `cancelled` | 0 done, 3 not now, 1 cancelled |
| `status` | Every open space, as JSON | 0, or 1 if none is open |
| `stop NAME` | Closes the space. Windows still in it go to the user's screen, so quit the apps you opened first | 0 |

Everything but `start` exits with 1 and says `No space is open` when there is none. Any other failure is also 1, with the reason in the output.

## Several spaces

Up to six can be open, each with its own label, apps and preview. Use one per task, so the user can see at a glance who is doing what. Usually that is one for you. Open a second only when you have two separate tasks going, and close each when its task ends.

Other agents can work at the same moment as you, each in its own space with its own app. Opening or closing a space doesn't move the others.

The first space makes the whole Mac busy for a second or two while macOS sets up its display. Closing one and opening the next is quick.

Without a name, every command means a space called `Space`. That is fine for a quick try. For real work, name it.

## Opening apps

Open the app with `space open` first, and only then with `cua.getApp`. `getApp` alone starts it on the user's screen.

- **Exit code 2** means the app is open on the user's screen or in another space, and the output says which. In another space, another agent is using it: use a different app or wait. On the user's screen, leave it. Use another app, work on their screen with their agreement, or ask whether you may move it. Only after a yes from the user: add `--take`.
- **"Open with no window yet"** is normal for apps that start empty. Open one yourself, usually with `await app.pressKey("super+n")`. It goes to the space.
- New windows of an app you opened there go to the space too. Some show on the user's screen for a moment first.
- An app there that comes to the front is sent back, so the user keeps their keyboard. The preview shows them which app it was, in case it was a link or a file they opened.
- An app may open with something left in it, like an old sum or an unsaved draft. Read it first. Clear it only if it is clearly nothing the user needs, otherwise start a new document.

## Browsers

A browser belongs to the user more than most apps do. While you have it, a link they click in any other app opens in your space, and so do sign-in pages their apps ask for. The preview comes out and tells them, but they still have to go and get it.

- Use a browser the user isn't using. If they have only one, tell them before you open it, and give it back as soon as you are done.
- Open the page you need with `space open Safari "https://example.com" --in NAME`. The browser may also bring back tabs from last time.
- The tab in front can change at any moment. Look at the window's name in every state you get back. Keep groups of steps short, and before you send anything, read the whole state with `{ disableDiffing: true }` and act in a call of its own.
- Pop-ups, new tabs, alerts and file pickers open in the space too. Stay out of full screen: the page goes blank and says "Click to Exit Full Screen". Click it to get back.

**A page or tab you didn't open is the user's.** Reading the state shows you what is in front, so you may see it once. Don't use or repeat what it says, and don't click or close it. Then:

1. If it is a sign-in, or looks like they are waiting for it, stop there. If you are a few steps from done, click your own tab, check what you had filled in, and finish first.
2. Close your own tabs with `await app.performSecondaryAction(12, "close tab")`, and leave the browser running.
3. Run `stop NAME`. The window moves to their screen, page and all. Tell them it is there, and what you left undone.

## Handing over

`ask` waits as long as the user needs. Run it in the background, or with the longest timeout you have: if the command is cut off, the message disappears.

Write the message for someone who hasn't been watching. Name the one thing to do and how it ends, in under 45 characters if you can:

- Good: `Sign in to GitHub, then press Done`
- Too vague: `Need help`
- Not a hand-over: `Can I send this?` Ask that in chat, or have them press Send themselves in the space.

Then:

| Answer | Do |
| --- | --- |
| `done` | Read the state. If the step should have changed something, check that it did |
| `not now` | Don't ask again. Do what you can without it, and say what is left. If you only wanted to show a result, give it in chat and clean up. If your work isn't saved yet, save it where the task said, or ask in chat |
| `cancelled` | The space or your command was closed. Find out before you go on |

## While the user is inside

They can step in at any time. Your space in `status` then shows `"userInside": true`. Don't act until it is `false`: you would both be using the same window. Check it before you continue after a pause, and read the state again, because they may have changed something.

`status` prints `{"spaces": [...]}`. Find yours by `name`. It also has `apps` (what lives there), `asking` (the message showing, or `null`) and `preview` (`shown`, `tucked` or `hidden`).

## What the user can do

- Hover over the preview for its icons. **Step in** moves their pointer inside. Pushing past an edge or pressing Control-Option-Escape brings it back.
- They can drag the preview anywhere, or over a side edge to tuck it away. The menu bar icon hides it and brings it back.
- Several previews start as one stack. Scrolling flips through it, and the button in its corner fans it out. Drag a preview out to put it on its own, or onto another to stack them. The menu bar icon also lines them all up. An `ask` brings yours to the front.

## Limits

- The clipboard is shared. Use `app.paste`, which puts back what was there.
- An app is in one space at a time, so two agents can't use the same app at once.
- It relies on a private macOS feature. If `start` fails, work on the user's screen instead and tell them.
