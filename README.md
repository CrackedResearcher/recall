# Recall

**Never lose a screenshot again.** A simple screenshot manager for Mac.

![Pulling out Recall, searching for a boarding pass and dragging it into a chat](Resources/demo.gif)

## Features

- **Always one push away.** Move your cursor to the right edge of the screen, or press `⌥S`.
- **Drag and drop anywhere.** Slack, email, your browser, Finder.
- **Names itself.** `Screenshot 2027-01-14 at 09.05.02` becomes `Skylark Air boarding pass to Lisbon`.
- **Search anything.** Finds names, and even the text inside your screenshots.
- **Quick actions.** Preview, copy, copy text, pin, and delete with undo.
- **Private.** Everything stays on your Mac.

## Install

Needs macOS 26 on Apple silicon.

```sh
git clone https://github.com/CrackedResearcher/recall.git
cd recall
scripts/build-app.sh
cp -R dist/Recall.app /Applications/
open /Applications/Recall.app
```

On first launch, click **Download** in Settings to turn on automatic names.
