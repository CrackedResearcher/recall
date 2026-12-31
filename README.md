# Tuck

Your screenshots, tucked into the right edge of the screen. Pull them out, find the one you want, drag it anywhere.

A native macOS app with Apple's Liquid Glass. Needs macOS 26 or later on Apple silicon.

## Build and run

    scripts/build-app.sh
    open dist/Tuck.app

macOS asks once for access to the Desktop, where it saves screenshots. The app is signed for your Mac only, so it may ask again after a rebuild.

## Use it

| To do this | Do this |
| --- | --- |
| Open | Push the pointer into the small pill on the right edge, drag the pill out, or press Option + S |
| Use a screenshot | Drag it into any app. The shelf moves out of the way while you drag |
| Find one | Start typing. It searches names, the text inside the image, the app you were in, and days like "yesterday" or "january" |
| Take several | Command-click or Shift-click, then drag |
| See it large | Space |
| Copy the image | Return, or Command + C |
| Copy the text in it | Command + Shift + C |
| Keep it at the top | Command + P |
| Open it | Double-click, or Command + Return |
| Show in Finder | Command + R |
| Delete | Command + Delete, then Command + Z to undo |
| Rename, or restore the original file name | Right-click |

Dragging always gives the other app a copy. The original stays where it is.

## Smart names

Tuck reads the text in each screenshot with macOS's own text reader. A small AI model then gives it a name, and new screenshot files are renamed to match. Everything runs on your Mac.

- The model is a one-time 322 MB download, started from Settings.
- It runs only while there is something to name, then quits and frees its memory.
- Screenshots taken before you installed Tuck get names inside the app only. Settings has a button to rename those files too.
- A file you have already dragged or copied from Tuck is never renamed automatically, so its path keeps working.
- Files in extra folders are never renamed automatically. Their text is still searchable.

### Why this model

Four small models, same 12 real screenshots, on an M5 Pro. Time is per screenshot, without reading the text (about 0.2 s more).

| Model | Time | Memory | Names |
| --- | --- | --- | --- |
| **LFM2.5-VL-450M (Q4_0)** | **0.15 s** | **0.6 GB** | Specific: site plus topic |
| VisionPsy2-850M (Q4_K_M) | 0.27 s | 1.5 GB | Tidy but vague |
| Qwen3.5-0.8B (Q4_0) | 0.29 s | 1.5 GB | Often only the app name |
| LFM3-VL-2B (Q4_0) | 0.44 s | 1.6 GB | Tidy but vague |

The model has its own licence, the [LFM Open License](https://huggingface.co/LiquidAI/LFM2.5-VL-450M-GGUF), which limits commercial use by companies with $10M or more in yearly revenue. It is downloaded from Hugging Face, not included here. The runner is [llama.cpp](https://github.com/ggml-org/llama.cpp) (MIT).

## Code

- `TuckCore`: names, search and grouping. No interface code.
- `Library.swift`: the list, and the queue that reads and names one screenshot at a time.
- `Namer.swift`: downloads, starts and stops the model.
- `Controller.swift`: the edge pill, the sliding window and the keyboard.
- `Shelf.swift`: what you see, and dragging files out.

## Tests

    scripts/test.sh
    scripts/check.sh ~/Desktop/Screenshot*.png

The second one runs the real app through its main actions on copies of the images you give it.
