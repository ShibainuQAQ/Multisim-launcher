# Multisim 多开启动器

双击 `launch-multisim.cmd`，一次性打开 **10 个 Multisim** 窗口。

适用于需要同时开多个电路文件 / 多个设计窗口的场景，省去重复点图标、等启动的时间。

## 用法

最简单：**双击 `launch-multisim.cmd`**（默认打开 10 个，每个间隔 3 秒）。

也可以在命令提示符里带参数运行：

```bat
launch-multisim.cmd             :: 打开 10 个，间隔 3 秒
launch-multisim.cmd 5           :: 打开 5 个
launch-multisim.cmd 10 5        :: 打开 10 个，间隔 5 秒
launch-multisim.cmd --detect    :: 只打印检测到的 multisim.exe 路径，不启动
launch-multisim.cmd --no-min    :: 在当前控制台运行，方便看输出
```

| 参数 | 含义 | 默认 |
| --- | --- | --- |
| 第 1 个参数 | 启动实例数（1–50） | 10 |
| 第 2 个参数 | 每个实例之间的间隔秒数（1–60） | 3 |

## 工作原理

1. **自动定位** `multisim.exe`：
   - 优先读注册表 `HKLM\SOFTWARE\WOW6432Node\National Instruments\Circuit Design Suite\<版本>\MSI Parts\Core\Path`；
   - 读不到就扫描 `Program Files (x86)` / `Program Files` 下的 `National Instruments\Circuit Design Suite*` 目录。
2. 按设定的间隔逐个启动 Multisim，避免 10 个实例同时初始化造成卡顿或互相抢配置。
3. 启动完成后统计当前 `multisim.exe` 进程数并打印在窗口里，随后自动关闭窗口（双击运行时窗口是最小化的，不会挡屏）。

## 环境变量

如果自动检测不生效（比如装在了非标准路径），可以先设置：

```bat
set MULTISIM_EXE=D:\NI\Circuit Design Suite 14.3\multisim.exe
launch-multisim.cmd
```

也可以把它加到系统环境变量里，之后双击即可。

## 实测环境

- Windows 11（10.0.26100）
- NI Circuit Design Suite 14.3（multisim.exe 14.3.1482.0）

实测结果：10 个实例全部启动成功，90 秒后 10 个进程仍全部存活；空白设计每个约占用 130 MB 内存，10 个合计约 1.3 GB。

## 注意事项

- 同机多开需要许可证允许（同一台电脑上的多个 Multisim 实例）；如果许可证限制并发，开多了可能会提示授权问题。
- 内存吃紧的机器可以少开几个或加大间隔，例如 `launch-multisim.cmd 5 5`。
- 双击后如果没反应，先在 `cmd` 里运行 `launch-multisim.cmd --detect` 看是否找到了 `multisim.exe`。
- 脚本只做“启动”，不会修改 Multisim 的任何配置或文件。
