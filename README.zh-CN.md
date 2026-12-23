# Codex + DeepSeek 额度浮窗

[English](README.md)

浮窗显示在 VS Code 窗口右下角，展示 Codex 5 小时/本周额度、重置卡数量与到期提醒，以及 Deepseek 峰谷倒计时；VS Code 不在前台时浮窗最小化，切回 VS Code 后重新显示。

![截图示例](assets/preview.png)

*示例数值仅用于展示。*

## 使用

1. 安装 Node.js 和 .NET Framework 4.x，并登录 VS Code 的 OpenAI Codex 扩展（优先使用其内置引擎）或官方 Codex CLI（后备）。
2. 将 `Codex额度与DS峰谷浮窗-Windows.zip` 解压到固定目录。
3. 运行 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\install.ps1"`。
4. 打开 VS Code；右键浮窗可退出。
