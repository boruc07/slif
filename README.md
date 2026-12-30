# Slif

A tiny macOS menu bar app that fixes or rewrites the text you are typing, in place.
Select, press a shortcut, done. You bring your own Claude API key.

![A message before and after Fix, next to the Slif menu](docs/screenshot.png)

- **Fast:** one shortcut, and the text is replaced where you typed it
- **Keeps your formatting:** bold, italics, links, lists, mentions and code stay as they were.
  Lists can be changed too, for example from numbered to bulleted
- **Safe:** if the answer would lose any formatting, your text is left untouched
- **Yours:** edit the writing habits and instructions, or add your own types of edit

| Shortcut | What it does |
|---|---|
| ⌃⌥F | Fix typos and errors |
| ⌃⌥B | Better flow |
| ⌃⌥E | Panel: extra instruction, Concise, settings |

An extra instruction typed in the panel always runs as Better flow.
| ⌘Z | Undo (the app you're in does this) |

Select text first, or leave nothing selected to fix the whole field (not in Notion).
Shortcuts can be changed in Settings → General.

## See it in action

**Fix** (⌃⌥F) corrects the errors and leaves your wording alone:

![Fix correcting an email in Gmail](docs/fix.gif)

**Better flow** (⌃⌥B) rewrites for readability:

![Better flow rewriting a Slack message](docs/better-flow.gif)

**Concise**, then an extra instruction ("Friendlier"), both from the panel (⌃⌥E):

![A Slack message shortened and then made friendlier](docs/concise.gif)

## Install

There is no download: you build the app on your own Mac, which takes a few minutes.

**You need**
- A Mac with macOS 14 or later (so far tested only on macOS 26)
- [Xcode](https://apps.apple.com/app/xcode/id497799835), free from the App Store
- A [Claude API key](https://platform.claude.com/settings/keys). API use is billed separately from a
  claude.ai subscription. The default model, Claude Haiku 5.5, is the cheapest one

**Steps**

1. Open Xcode once and let it finish installing. Accept the licence if it asks.
2. Open Terminal and download the code:

   ```bash
   git clone https://github.com/boruc07/slif.git
   ```

3. Go into the folder:

   ```bash
   cd slif
   ```

4. Build, install and start the app:

   ```bash
   ./scripts/build-app.sh
   ```

Slif is now in `~/Applications` and in your menu bar (the handwriting loops icon). A setup guide opens and
walks you through the Accessibility permission, your API key and a first try.

**Update** with `git pull`, then run the build script again.

**Uninstall:** quit Slif, delete `~/Applications/Slif.app`, and remove it from System Settings →
Privacy & Security → Accessibility. To remove your key, delete the `dev.slif.app` item in Keychain Access.

## Make it yours

Settings → Types has switches for writing habits and lets you edit each type of edit or add your
own: name, instructions and colour (shortcuts are under General). The quick menu holds up to three of them. A box at
the bottom lets you try a change before relying on it. Settings → AI picks the model and how much effort it puts in.

## Known limits

- **Notion:** select text within a single line. A selection across lines is pasted below the original.
- **Slack:** formatting is kept using Slack's own clipboard format, which isn't documented,
  so a Slack update could break it.
- **Tested on** macOS 26 with Slack, Gmail in Chrome and Notion. Other apps and older macOS
  versions may work, but haven't been tried.
- There is no history. Undo (⌘Z) right after an edit.

## Troubleshooting

| Problem | Fix |
|---|---|
| Shortcuts do nothing, or Slif asks for Accessibility again | Remove Slif from the Accessibility list and add it again |
| Slif asks to use your Keychain after an update | That is it reading your own API key: enter your Mac password and choose Always Allow |
| That happens after every update | Create a free certificate: Xcode → Settings → Accounts, add your Apple ID, then Manage Certificates → Apple Development. Build again |
| "xcodebuild" or licence errors while building | Open Xcode once, or run `sudo xcodebuild -license` |
| A shortcut is taken by another app | Change it in Settings → General |
| Text is pasted below the original in Notion | Select text within a single line |

## How it works (if you're new to Mac apps)

- `Package.swift` lists what gets built. There is no Xcode project file.
- `Sources/Slif` is the app: menu bar icon, shortcuts, windows. It copies your selection (⌘C),
  asks Claude, pastes the result (⌘V) and puts your old clipboard back.
- `Sources/SlifCore` is the logic with no UI: your prompt, the Claude call, and `RichText`, which
  swaps formatting for numbered markers so the AI can't damage links, bold text or mentions.
  `Slack.swift` does the same for Slack, which uses its own format instead of HTML.
- `swift run SlifChecks` runs the tests.
- `swift run ClipDump` shows what an app puts on the clipboard. Use it with test messages only.
- `design/mockup.html` is the approved design.
- `docs/screenshot.png` is drawn by the app itself (see `Snapshot.swift`), so it can be remade after a change.

## Privacy

Only the text you run it on (and your prompt settings) is sent to Anthropic. No history is kept.
The API key is in your Keychain.

To find out why an edit fails, `defaults write dev.slif.app debug -bool true` makes Slif keep the last
message and answer in `~/Library/Application Support/Slif/last-exchange.txt`. It is off by default;
turn it off with `defaults delete dev.slif.app debug` and delete that file when you're done.

## Licence

[MIT](LICENSE)
