# Changelog

本项目的版本记录，格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)。

## [1.1.0] - 2026-10-23

### Added

- **自动补开（refill）**：清理完报错实例后，如果可用实例不足 `--target`（默认 1 个），自动再启动一批，最多 `--rounds` 轮（默认 3），直到拿到可用实例或用完轮次。
- **提前结束**：所有实例进入「已出主窗口 / 已关闭」状态并稳定 8 秒后提前收工，不再固定等满观察窗口（实测 10 个实例约 43 秒完成，旧版固定约 90 秒）。
- **更温和的关闭方式**：先点掉报错对话框的「确认」按钮，再发正常关闭请求，4 秒内未退出才强制结束。
- **日志与结果文件**：`%LOCALAPPDATA%\MultisimLauncher\launcher.log` 记录每轮细节；结果文件供启动器决定是否补开。
- **退出码**：`0` 有可用实例、`3` 全部轮次后仍无可用实例、`1` 环境错误。
- **命名参数**：`--target`、`--rounds`、`--wait`、`--no-refill`，与原有位置参数兼容。
- **自动化测试**：`tests/test-cleanup.ps1`，用假 `multisim.exe` 覆盖报错识别、健康实例保留、时间标记过滤、自动补开、`--no-clean`、`--clean-only`、`--debug-windows` 等场景。

### Changed

- 检测只枚举**可见**窗口，避免隐藏窗口文字导致的误判，也减少窗口数量带来的开销。
- 进程过滤增加 **Windows 会话** 检查，不会碰同机其他会话里的 Multisim。
- 清理脚本新增 `-ResultPath`、`-LogPath`、`-SettleSeconds`、`-MinWatchSeconds`、`-ReadyClassPattern` 等参数。

### Fixed

- 修正了 `%~dp0` 在脚本执行 `shift` 之后失效的问题（启动器改用启动时捕获的脚本目录），避免找不到清理脚本。
- 日志目录不可写时不再向控制台输出错误，而是静默降级。

## [1.0.0] - 2026-10-21

### Added

- 一键多开 Multisim（默认 10 个，间隔 3 秒，自动定位 `multisim.exe`）。
- 启动后自动检测并关闭弹「访问数据库时发生错误 / 主数据库 无法访问」的实例。
- `--no-clean`、`--clean-only`、`--debug-windows`、`--detect`、`--no-min` 参数。
- 只处理本次启动的实例（时间标记过滤）。
