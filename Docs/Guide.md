# Using PicCue

[Back to installation and first capture](../README.md) · [中文快捷键](Shortcuts.md) · [中文隐私说明](Privacy.md)

These are the default shortcuts. To change them, open **全局快捷键…** (Global Shortcuts) from the menu bar icon.

## Capture and mark up a screenshot

Press **Control + Shift + S** and drag to select an area. For a menu or hover state, use **Control + Shift + D** for a three-second delay.

| After selecting an area | Press |
| --- | --- |
| Draw a rectangle or arrow | **R** or **A** |
| Add text or a numbered marker | **T** or **N** |
| Cover private details with a solid block | **B** |
| Recognize and copy text | **X** |
| Add notes and reference images | **G** |
| Copy the marked screenshot | **Return** |
| Save a PNG | **Command + S** |
| Pin the screenshot above other windows | **F** |

To start directly in the notes window, use **Control + Shift + G** and select an area. Click a point or draw a box, then type your feedback. Paste a reference with **Command + V** or choose a file with **Command + O**. For each reference, select the details that matter.

| 尺寸 | 颜色 | 风格 | 构图 |
| --- | --- | --- | --- |
| Size | Color | Style | Composition |

Press **Command + Return** to copy the annotated image. You can paste it into a chat, an issue, or a design review.

## Pin a reference

Copy an image, short text, or a hex color code, then press **Control + Shift + P**. The pin floats above your other windows. Scroll over it to zoom, hold **Option** while scrolling to adjust opacity, or double-click to close it. **Control + Shift + H** hides or shows all pins.

## Compare two versions

1. Capture the original with **Control + Shift + S**, then press **C** after selecting the area.
2. Minimize the comparison window with **Command + M**. After making the change, capture the same area and press **C** again.
3. Press **1** for side by side, **2** for a draggable divider, or **3** to highlight differences. Use **Command + C** to copy the current view.

![A divider reveals the original and revised booking button](../Design/Previews/slide.webp)

## Reuse clipboard items

Clipboard history is off by default. Right-click the menu bar icon and choose **历史剪贴板** (Clipboard History) to enable it for this session. Click a card to copy the item again, or click its pin to keep it visible without replacing your current clipboard.

![Clipboard cards with separate controls for copying and pinning](../Design/Previews/history.webp)

To open history by hovering, choose **菜单栏和灵动岛** (Menu Bar and Notch) in the clipboard history settings. Pause over the notch or the top center of the main display.

## Privacy

- PicCue captures the screen, recognizes text, and processes annotations and comparisons on your Mac. It has no built-in cloud AI service. You choose where to paste or send the result.
- Check screenshots for private details before sharing. Local file paths are excluded by default. Including them can reveal account or project names.
- When enabled, clipboard history keeps up to 50 entries or 96 MiB in memory, whichever limit comes first. Unmarked passwords and private text can enter history. Disabling history or quitting clears the list. Saved files and the system clipboard are separate.
- Save any annotations or pins you need before quitting. Rebuilding the app may require granting Screen Recording permission again.
