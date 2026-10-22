# Multisim 多开启动器（v1.1）

双击 `launch-multisim.cmd`，自动多开 Multisim、自动关掉报「无法访问数据库」的实例，**不够就继续补开，直到手里至少有一个能用的**。

> **第一次使用**：直接看下面的「用法」，双击 `launch-multisim.cmd` 就行，其余章节按需再读。

## 用法

最简单：**双击 `launch-multisim.cmd`**（默认开 10 个、间隔 3 秒，自动清理报错实例并补开，直到至少 1 个可用）。

也可以带参数运行：

```bat
launch-multisim.cmd                      :: 默认：开 10 个，清理 + 补开，至少拿到 1 个可用
launch-multisim.cmd 5                    :: 开 5 个
launch-multisim.cmd 10 5                 :: 开 10 个，间隔 5 秒
launch-multisim.cmd --target 3           :: 补开到 3 个可用实例为止
launch-multisim.cmd --rounds 5           :: 最多补开 5 轮（默认 3）
launch-multisim.cmd --wait 90            :: 每轮最多观察 90 秒（默认 60）
launch-multisim.cmd --no-refill          :: 只开一批、只清理，不补开
launch-multisim.cmd --no-clean           :: 只开一批，不清理也不补开
launch-multisim.cmd --clean-only         :: 不启动，只清理当前已报错的实例
launch-multisim.cmd --debug-windows      :: 导出所有 Multisim 窗口文字（排查用，不关闭）
launch-multisim.cmd --detect             :: 只打印检测到的 multisim.exe 路径
launch-multisim.cmd --no-min             :: 在当前控制台运行，方便看输出
```

| 参数 | 含义 | 默认 |
| --- | --- | --- |
| 第 1 个参数 | 首批启动实例数（1–50） | 10 |
| 第 2 个参数 | 实例之间的间隔秒数（1–60） | 3 |
| `--target N` | 期望保留的可用实例数（1–50） | 1 |
| `--rounds N` | 最多补开几轮（0–10） | 3 |
| `--wait N` | 每轮最长观察秒数（10–600） | 60 |
| `--no-refill` | 等价于 `--rounds 0` | — |
| `--no-clean` | 不检测、不关闭、不补开 | — |
| `--clean-only` | 不启动，只清理当前报错实例 | — |
| `--debug-windows` | 打印窗口标题和控件文字 | — |

位置参数和命名参数可以混用，例如 `launch-multisim.cmd 12 4 --target 2`。

## 为什么写这个项目

Multisim 有一个很玄学的通病：**只开一个的时候，经常报“无法访问数据库”**。

表现大家都熟悉：库加载不出来、元件库列表空白、放元件时报错，甚至直接卡在启动画面。关掉重开也不一定好，可能连着开好几次都失败，非常耽误事。实际抓到的报错窗口长这样：标题是 `Multisim`，内容是「访问数据库时发生错误。主数据库 无法访问。使用主数据库 的功能将不可用。」

但奇怪的是，**打开的个数够多的时候，总会有那么几个能正常访问数据库**。也就是说，这不是数据库本身坏了，而是单实例启动时访问数据库这件事本身就带“概率性失败”；多开等于多试几次，试到能用的为止。

所以这个项目的思路就一句话：

> 既然开一个要靠运气，那就一次开够数量——总有一个能用。

具体来说：

- 双击一次，直接拉起 10 个 Multisim（数量可调），把“能正常访问数据库”的概率拉满；
- 启动后自动扫描，把弹「无法访问数据库」的实例识别并关掉；
- 如果这一批全报错、一个能用的都没有，**自动再补开一批**（默认最多 3 轮），直到拿到可用实例；
- 顺带省掉一次次点图标、反复等启动画面转圈、手动关报错窗口的时间。

## 自动清理与自动补开

**第一步：关掉报错的。** 每轮启动完成后，脚本检查本次启动的实例：

1. 只枚举**可见**窗口，读标题和控件文字（隐藏窗口里的「数据库：」等字样不会误判）；
2. 文字里出现「访问数据库时发生错误」「主数据库 无法访问」「无法访问数据库」以及繁体、英文写法时，判定该实例报错；
3. 关闭该实例：先点掉报错对话框的「确认」，再发正常关闭请求；4 秒内没退出才强制结束；
4. 只处理**本次启动**的实例（启动前写时间标记），之前就开着的 Multisim 不会被误关；也只处理当前 Windows 会话里的进程。

**第二步：不够就补开。** 一轮结束后统计可用实例数：

- 可用数 ≥ `--target`（默认 1）→ 结束；
- 否则补开一批（数量为缺口的 3 倍，最少 2 个、最多 `首批数量`），重复清理，直到达标或用完 `--rounds` 轮。

提前结束：错误窗口一般 10–20 秒内出现、正常窗口 30 秒左右加载完；脚本在「所有实例都已出主窗口或已关闭」再稳定 8 秒后就提前收工，不必等满 `--wait`（实测 10 个实例约 43 秒完成，旧版固定要 90 秒）。

输出示例：

```
Round 0: launching 10 instance(s) of Multisim...
[清理] 第 0 轮：检测 10 个 multisim 实例的数据库报错窗口（最短 15 秒 / 稳定 8 秒 / 上限 60 秒）...
[清理] PID 8152 出现报错窗口: Multisim / 确认(&O) | 访问数据库时发生错误。 主数据库 无法访问。...
[清理] 已关闭 PID 8152（确认按钮 + WM_CLOSE）
[清理] 第 0 轮结束：关闭 10 个报错实例，可用 0 个，存活 0 个。
Not enough healthy instances yet - launching 3 more...
...
Done: healthy=1, launched=13, closed=12
```

## 日志与退出码

- 日志：`%LOCALAPPDATA%\MultisimLauncher\launcher.log`（追加写，超过 1MB 轮转到 `.1`），记录轮次、启动数、命中文字、关闭方式、可用数。
- 结果文件：`%TEMP%\multisim-launcher-result.txt`，供启动器判断是否补开（`HEALTHY` / `ALIVE` / `CLOSED` / `SETTLED`）。
- 退出码：`0` 至少有一个可用实例；`3` 跑完全部轮次仍没有可用实例；`1` 环境错误（找不到 multisim.exe、清理脚本缺失等）。

## 工作原理

1. **自动定位** `multisim.exe`：优先读注册表 `HKLM\SOFTWARE\WOW6432Node\National Instruments\Circuit Design Suite\<版本>\MSI Parts\Core\Path`；读不到就扫描 `Program Files (x86)` / `Program Files` 下的 `Circuit Design Suite*` 目录；还找不到可用环境变量 `MULTISIM_EXE` 指定。
2. **多开多试**：按间隔逐个启动 Multisim，每个实例独立去访问数据库，只要其中有成功的就能用。
3. **检测**：`close-failed-multisims.ps1` 用 Win32 API（`EnumWindows`、`IsWindowVisible`、`GetWindowTextW`、`EnumChildWindows` + `SendMessageTimeout(WM_GETTEXT)`）读取可见窗口的标题和控件文字，命中关键词即判定报错；不注入 Multisim、不改它的文件。
4. **补开**：启动器读取清理脚本写的结果文件，按缺口决定是否再开一批。

## 环境变量

```bat
set MULTISIM_EXE=D:\NI\Circuit Design Suite 14.3\multisim.exe   :: 指定 multisim.exe 路径
set MULTISIM_CLEAN_WAIT=120                                     :: 每轮最长观察秒数（默认 60）
```

也可以把它们加到系统环境变量里，之后双击即可。

## 自动化测试

```bat
powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-cleanup.ps1
```

测试会编译一个假的 `multisim.exe`（WinForms 小程序），模拟「报错对话框 / 正常主窗口」，覆盖：报错识别与关闭、健康实例不被误关、提前结束、时间标记过滤、启动器自动补开、`--no-clean`、`--clean-only`、`--debug-windows`、日志写入。全程只操作系统临时目录和测试进程，不会碰真正的 Multisim。

## 常见问题

**Q：这一批全报错，会被关光吗？**

默认会自动补开，最多 3 轮；补到至少 1 个可用实例就停。如果全部轮次都失败，退出码是 `3`，再双击一次或加大 `--rounds` / `--target` 即可。

**Q：自动清理没有关掉报错窗口？**

可能是 Multisim 的报错文案和内置关键词不一致。运行 `launch-multisim.cmd --debug-windows` 导出窗口文字，把报错窗口那几行发到 issue；也可以直接在 `close-failed-multisims.ps1` 顶部的 `$patterns` 数组里加关键词。

**Q：清理会不会误关没报错的窗口？**

不会——只检查可见窗口，且只有窗口文字命中数据库报错关键词的实例才会被关闭；健康实例（有主窗口、无报错文字）一律保留。

**Q：那能直接修好“无法访问数据库”本身吗？**

这个项目不是去修数据库，而是用“多开多试 + 自动清理 + 自动补开”绕开单实例的概率性失败。如果你找到了稳定的根因和修复方法，欢迎提 PR / issue。

**Q：双击后好像没反应？**

双击时脚本会先把自己最小化，然后逐个启动；首批 10 个约 30 秒，清理/补开阶段每轮最多 60 秒（通常会提前结束），耐心等一下。想看过程用 `launch-multisim.cmd --no-min`，或看日志文件。

**Q：怎么确认脚本找到的是正确的 Multisim？**

运行 `launch-multisim.cmd --detect`，它会打印检测到的 `multisim.exe` 完整路径。

## 实测环境

- Windows 11（10.0.26100）
- NI Circuit Design Suite 14.3（multisim.exe 14.3.1482.0）

实测结果：

- 开 10 个、全部正常：约 43 秒完成（启动 27 秒 + 提前结束 16 秒），10 个全部保留。
- 开 6 个、5 个报「访问数据库时发生错误 / 主数据库 无法访问」：准确关闭 5 个、保留 1 个正常实例，无误关。
- 模拟环境（假 multisim）：首轮 3 个全报错 → 自动补开 3 个 → 拿到 1 个可用实例，退出码 0。
- `tests\test-cleanup.ps1`：23 项断言全部通过。

## 注意事项

- 同机多开需要许可证允许（同一台电脑上的多个 Multisim 实例）；如果许可证限制并发，开多了可能会提示授权问题。
- 内存吃紧的机器可以少开几个或加大间隔，例如 `launch-multisim.cmd 5 5`；补开时只保留可用实例，关掉的报错实例会释放内存。
- 自动清理关闭的是整个 Multisim 实例（本次打开的都是空白设计，不会丢工作）；不要在有未保存设计的老实例上运行 `--clean-only`。
- 手动连点图标也能多开，但用脚本省事、数量固定、失败还能自动补开。
- 脚本只做“启动”和“关闭报错实例”，不会修改 Multisim 的任何配置或文件。

## 文件说明

| 文件 | 作用 |
| --- | --- |
| `launch-multisim.cmd` | 双击入口：参数解析、多开、补开循环、结果汇总 |
| `close-failed-multisims.ps1` | 检测并关闭报「无法访问数据库」的实例，输出结果文件与日志 |
| `tests/test-cleanup.ps1` | 自动化测试（假 multisim 模拟报错/健康窗口） |
| `CHANGELOG.md` | 版本变更记录 |

前两个文件需要放在同一个目录下（清理脚本缺失时启动器只会提示跳过，不影响多开功能）。
