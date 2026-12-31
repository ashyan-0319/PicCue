<img src="PicCue.svg" width="52" alt="" align="left">

# PicCue

PicCue is a Mac menu bar app for **capturing and annotating screenshots**. Mark what you want to change, attach reference images, and copy everything as one image for a teammate or an AI assistant.

Pin a screenshot above other windows while you work, then compare the original and revised designs. PicCue processes images locally on your Mac.

[Install](#install-on-macos) · [How to use it](#how-to-use-it) · [简体中文](README.zh-CN.md)

## Install on macOS

PicCue is available as source code. You’ll need **macOS 14 or later** on Apple silicon or Intel, plus **Xcode** and its command line tools. The app interface is in Simplified Chinese.

Save any open annotations and quit PicCue if it’s running. In Terminal, run the following commands.

```sh
git clone https://github.com/ashyan-0319/PicCue.git
cd PicCue
./build.command
open "output/拾图 AI 验证版.app"
```

Look for PicCue in the **menu bar**. On your first capture, allow **Screen Recording** when macOS prompts you. The app appears as **拾图 AI 验证版** in System Settings.

## How to use it

Suppose you want to change a button’s color while keeping its label and position.

1. **Capture the screen.** Press **Control + Shift + S** and drag around the part of the page you want to review.
2. **Mark the button.** Press **G**, draw a box around the button, and type “Keep the label and position. Match the blue in the reference.”
3. **Attach a reference.** Press **Command + O** to choose an image. Select **颜色** (Color) to show which detail to copy.
4. **Share one image.** Press **Command + Return** to copy the screenshot, notes, and references together. Paste the result into a message or an AI chat.

<img src="Design/Previews/two.webp" width="720" alt="A booking button marked with a blue rectangle. The first reference supplies the color and the second shows the style and composition.">

[More ways to use PicCue](Docs/Guide.md) · [Privacy](Docs/Guide.md#privacy) · [Report an issue](https://github.com/ashyan-0319/PicCue/issues) · [MIT License](LICENSE) · [Third-party notices](Notices/)
