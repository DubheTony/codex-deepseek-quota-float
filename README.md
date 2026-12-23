# Codex + DeepSeek Quota Float

[简体中文](README.zh-CN.md)

A Windows floating widget shown at the bottom-right of the VS Code window. It displays Codex 5-hour and weekly usage, reset-card count and expiry reminders, plus a DeepSeek peak/off-peak countdown. It is minimized while VS Code is not the foreground window, and reappears when you return.

![Screenshot preview](assets/preview.png)

*Example values are illustrative.*

## Usage

1. Install Node.js and .NET Framework 4.x. Sign in to the OpenAI Codex VS Code extension (preferred; its bundled engine is used first) or the official Codex CLI (fallback).
2. Extract `Codex额度与DS峰谷浮窗-Windows.zip` to a permanent folder.
3. Run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\install.ps1"`.
4. Open VS Code. Right-click the widget to exit.
