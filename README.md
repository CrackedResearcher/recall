# Recall

**Never lose a screenshot again.** A simple screenshot manager for Mac.

![Pulling out Recall, searching for a boarding pass and dragging it into Slack](Resources/demo.webp)

## Features

- **Always one push away.** Move your cursor to the right edge of the screen, or press `⌥S`.
- **Drag and drop anywhere.** Slack, email, your browser, Finder.
- **Renames screenshots for you.** `Screenshot 2027-01-14 at 09.05.02` becomes `Skylark Air boarding pass to Lisbon`. A tiny AI model on your Mac ([LFM2.5-VL-450M](https://huggingface.co/LiquidAI/LFM2.5-VL-450M-GGUF)) looks at each one and names it.
- **Find it with a keyword.** Type any word you remember from the screenshot, like `lisbon` or `invoice`.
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

On first launch, click **Download** in Settings to get the AI model (322 MB). You only do this once. After that, every new screenshot is named automatically.

Turn on **Open Recall at login** there too, so it keeps working after a restart.
