<img src="PicCue.svg" width="52" alt="" align="left">

# 拾图 AI · PicCue

PicCue 是一款 Mac 菜单栏截图工具。圈出要改的位置，写下批注，附上参考图，再把它们合成一张图，发给同事或 AI。

你还可以把截图贴在其他窗口上方，对比修改前后的设计。截图和批注都在本机处理，由你决定分享给谁。

[English](README.md) · [安装](#从源码运行) · [使用方法](#试一次设计评审)

## 从源码运行

拾图目前提供源码，支持搭载 Apple 芯片或 Intel 处理器的 Mac。请准备 **macOS 14 或更高版本**、**Xcode** 和命令行工具。

如果已打开拾图，先保存批注和贴图并退出应用。然后在「终端」中执行以下命令。

```sh
git clone https://github.com/ashyan-0319/PicCue.git
cd PicCue
./build.command
open "output/拾图 AI 验证版.app"
```

启动后在 Mac 菜单栏找到拾图图标。首次截图时，按系统提示给「拾图 AI 验证版」授予屏幕录制权限。重新构建后 macOS 可能要求重新授权。

[常用快捷键](Docs/Shortcuts.md) · [隐私与数据](Docs/Privacy.md) · [参与开发](CONTRIBUTING.md) · [版本发布](https://github.com/ashyan-0319/PicCue/releases)

## 试一次设计评审

以只改按钮颜色、保留文案和位置为例。

1. 按 **Control + Shift + S**，框选要评审的界面。
2. 按 **G** 打开批注，框出按钮，写下「保留按钮文案和位置，颜色改成参考图中的蓝色」。
3. 按 **Command + O** 选择参考图，勾选「颜色」。也可以按 **Command + V** 粘贴图片。每张参考图都能单独指定要参考的尺寸、颜色、风格或构图。
4. 按 **Command + 回车**，把截图、批注和参考图合成一张图复制，再粘贴到对话里。

![一处批注关联两张参考图，分别指定颜色和构图](Design/Previews/two.webp)

## 修改前后对比

框选后按 **C** 留下修改前的界面。改好再截第二张，或将桌面贴图拖进对比窗口。用 **1 / 2 / 3** 切换并排、滑动和差异视图。

![拖动分隔线查看按钮变化](Design/Previews/slide.webp)

## 从历史剪贴板贴到屏幕

右击菜单栏图标选择「历史剪贴板」。开启后最多记录 50 条文字与图片。可在设置中启用灵动岛，鼠标移到刘海或屏幕顶边中央，稍停即可展开。

![历史卡片右下角的复制和贴图按钮](Design/Previews/history.webp)

- 点卡片或右下角的双页图标重新复制。点旁边的图钉把图片、短文字或色值贴到桌面，当前剪贴板保持原样。
- 从菜单打开后，可用左右键选择，按 **F** 贴图，按回车复制。鼠标悬停在贴图上可滚轮缩放，触控板支持捏合。
- 历史默认关闭，记录只保留在内存里，停用或退出即清空。未标记的敏感文字也可能进入记录。分享合成图前请检查是否勾选了本地文件路径。

## 作者与反馈

作者 [ash.yan](https://github.com/ashyan-0319) · [提交问题或建议](https://github.com/ashyan-0319/PicCue/issues)

在「设置 → 关于拾图」中点击 GitHub 地址即可打开作者主页。

## 许可与致谢

本项目原创代码采用 [MIT 许可证](LICENSE)。第三方部分保留各自许可，详见 [Notices](Notices/)。

感谢 [HotKey](Notices/HotKey.txt)、[Lucide](Notices/Lucide.txt)、[DynamicNotchKit](Notices/DynamicNotchKit-MIT.txt)、[Capso](Notices/Capso.txt) 和 [Cherrypick](Notices/Cherrypick-MIT.txt)。湖畔场景为 AI 生成的虚构示例，演示窗口使用内置样图。
