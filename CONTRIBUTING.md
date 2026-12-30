# 参与开发

提交问题时请写明 macOS 版本、芯片、复现步骤和预期结果。请用内置样图或脱敏截图复现，避免公开剪贴板、文件路径、账号或工作资料。

## 目录

- `main.swift` 和 `Controls.swift` 管理应用生命周期、偏好和设置窗口。
- `QuickView.swift`、`QuickWindows.swift` 管理原屏编辑和贴图。历史卡片在 `QuickClipCards.swift`，顶边交互在 `QuickIsland.swift`。
- `Web/` 包含本地设置、批注与对比界面。图标和其他第三方依赖的授权见 `Notices/`。
- `Design/Previews/` 存放内置样图生成的演示截图。

## 检查改动

在有桌面会话的 Mac 上运行以下命令。原生检查使用验证版自己的窗口、示例图和独立测试剪贴板。

```sh
./build.command
./Scripts/test-cpu.sh
```

在支持 Rosetta 的 Apple 芯片 Mac 上，另用 `./Scripts/test-cpu.sh x86_64` 检查 Intel 路径。窗口快照需要 macOS 14.4 及以上。

## 离线界面与图解

使用 Node.js 22 或更高版本、Playwright 和本机 Chrome。可以用环境变量 `CHROME_PATH` 指定浏览器程序路径。

```sh
npm install --no-save --no-package-lock playwright
./Scripts/check-logic.sh
```

检查会生成 `qa/Workflow.html` 和 `qa/Notch.html`，两份图解都能离线打开。请勿提交 `qa/`、编译产物、证书或本机配置。

提交变更时请简述使用场景和测试范围，界面调整请附深浅色预览。涉及剪贴板的测试应使用 `NSPasteboard.withUniqueName()`。
