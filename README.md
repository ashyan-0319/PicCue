<p align="center"><img src="AshSnap.svg" width="98" alt="拾图 AI"></p>
<h1 align="center">拾图 AI · AshSnap</h1>
<p align="center">在 Mac 上圈出要改的地方，贴上参考图，把修改意见和图片一起交给同事或 AI。</p>
<p align="center">macOS 14+ · Apple 芯片与 Intel · Swift / AppKit / SwiftUI / WebKit · MIT</p>

![一处批注关联两张参考图，分别指定颜色和构图](Design/Previews/two.webp)

## 试一次设计评审

1. 按 **⌃⇧S** 框选当前界面，在底部工具栏画框、画箭头或写字。
2. 按 **G** 进入批注，框出需要修改的按钮。按 **⌘V** 粘贴参考图，或从文件中选择。可为同一处添加多张图，逐张指定尺寸、颜色、风格和构图。
3. 按 **⌘↩** 复制合成图，粘贴到对话里。拾图在本机处理截图和批注，发送给谁由你决定。

## 修改前后对比

框选后按 **C** 留下修改前的界面。改好再截第二张，或将桌面贴图拖进对比窗口。用 **1 / 2 / 3** 切换并排、滑动和差异视图。

![拖动分隔线查看按钮变化](Design/Previews/slide.webp)

## 从历史剪贴板贴到屏幕

右击菜单栏图标选择「历史剪贴板」。开启后最多记录 50 条文字与图片。可在设置中启用灵动岛，鼠标移到刘海或屏幕顶边中央，稍停即可展开。

![历史卡片右下角的复制和贴图按钮](Design/Previews/history.webp)

- 点卡片或右下角的双页图标重新复制。点旁边的图钉把图片、短文字或色值贴到桌面，当前剪贴板保持原样。
- 从菜单打开后，可用左右键选择，按 **F** 贴图，按回车复制。鼠标悬停在贴图上可滚轮缩放，触控板支持捏合。
- 历史默认关闭，记录只保留在内存里，停用或退出即清空。未标记的敏感文字也可能进入记录。分享合成图前请检查是否勾选了本地文件路径。

## 从源码运行

需要 Mac、macOS 14 或更高版本，以及能构建 macOS 14 应用的 Xcode 和命令行工具。首个公开版本提供源码，运行应用无需 Apple 开发者证书、API 密钥或 Node.js。

```sh
git clone https://github.com/ashyan-0319/AshSnap.git
cd AshSnap
./build.command
open "output/拾图 AI 验证版.app"
```

构建脚本生成本机临时签名的通用应用。首次截图时按系统提示授予屏幕录制权限。重新构建后 macOS 可能要求重新授权。若已运行其他拾图版本，请先保存批注和贴图并退出旧版，避免快捷键冲突。

[常用快捷键](Docs/Shortcuts.md) · [隐私与数据](Docs/Privacy.md) · [参与开发](CONTRIBUTING.md) · [版本发布](https://github.com/ashyan-0319/AshSnap/releases)

## 作者与反馈

作者 [ash.yan](https://github.com/ashyan-0319) · [提交问题或建议](https://github.com/ashyan-0319/AshSnap/issues)

在「设置 → 关于拾图」中点击 GitHub 地址即可打开作者主页。

## 许可与致谢

本项目原创代码采用 [MIT 许可证](LICENSE)。第三方部分保留各自许可，详见 [Notices](Notices/)。

感谢 [HotKey](Notices/HotKey.txt)、[Lucide](Notices/Lucide.txt)、[DynamicNotchKit](Notices/DynamicNotchKit-MIT.txt)、[Capso](Notices/Capso.txt) 和 [Cherrypick](Notices/Cherrypick-MIT.txt)。湖畔场景为 AI 生成的虚构示例，演示窗口使用内置样图。
