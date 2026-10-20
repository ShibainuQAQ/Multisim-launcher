# Multisim 多开启动器

双击 `launch-multisim.cmd`，一次性打开 **10 个 Multisim** 窗口，并且用「错峰启动」的方式避开 Multisim 那个让人头疼的老毛病——**无法访问数据库**。

## 为什么写这个项目

Multisim 有一个通病：**启动时经常报“无法访问数据库”**。

只要开软件时手快一点，或者同时点好几个 Multisim 图标、同时打开多个电路文件，就很容易遇到这个报错：元器件库加载不出来、库列表空白、新建/放置元件时报错，甚至直接卡在启动画面。关掉重开有时能好，有时要反复折腾好几次，非常影响效率。

原因并不玄学：Multisim 启动时要读取一个体积很大的共享元件数据库（本机 14.3 的 `MSComp_S.prd` 有 240 MB 左右），数据库是带锁文件（`.ldb`）的。多个实例**同时**启动时，会同时争抢同一个数据库和锁文件，先拿到的那个还没初始化完，后面的就撞上锁，于是报“无法访问数据库”。

所以这个项目的思路很简单：

- 不要让你手动连点 10 次图标，而是由脚本**按固定间隔一个一个启动**；
- 每个实例都等前一个把数据库读取、界面初始化做完，再启动下一个，从源头上避免多个实例同时抢数据库；
- 顺带省掉重复点图标、每次都要等启动画面转圈的时间，真正实现“双击一次，10 个 Multisim 就绪”。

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

如果电脑比较慢、或者装的 Multisim 版本启动特别久，可以加间隔，比如 `launch-multisim.cmd 10 8`。

## 工作原理

1. **自动定位** `multisim.exe`：
   - 优先读注册表 `HKLM\SOFTWARE\WOW6432Node\National Instruments\Circuit Design Suite\<版本>\MSI Parts\Core\Path`；
   - 读不到就扫描 `Program Files (x86)` / `Program Files` 下的 `National Instruments\Circuit Design Suite*` 目录；
   - 还找不到可用环境变量 `MULTISIM_EXE` 直接指定。
2. **错峰启动**：按设定的间隔逐个启动 Multisim，等上一个实例完成数据库读取和界面初始化，再启动下一个。这是避免“无法访问数据库”的关键——10 个实例同时抢库和锁文件，正是报错的根源。
3. 启动完成后统计当前 `multisim.exe` 进程数并打印在窗口里，随后自动关闭窗口（双击运行时窗口是最小化的，不会挡屏）。

脚本只调用 Multisim 本身，不改动它的配置文件，也不碰元件数据库。

## 环境变量

如果自动检测不生效（比如装在了非标准路径），可以先设置：

```bat
set MULTISIM_EXE=D:\NI\Circuit Design Suite 14.3\multisim.exe
launch-multisim.cmd
```

也可以把它加到系统环境变量里，之后双击即可。

## 常见问题

**Q：还是会报“无法访问数据库”怎么办？**

1. 先把已经开着的 Multisim 全部关掉（任务管理器里确认没有残留的 `multisim.exe`）；
2. 重新双击 `launch-multisim.cmd`，用脚本错峰启动，而不是手动连点图标；
3. 如果机器很慢，把间隔调大一些：`launch-multisim.cmd 10 8`；
4. 仍然频繁报错的话，通常是数据库文件或锁文件残留问题，可以重启电脑后再用脚本启动。

**Q：双击后好像没反应？**

双击时脚本会先把自己最小化，然后逐个启动，10 个全部打开大约需要 30 秒（10 个 × 3 秒间隔），耐心等一下就好。想看过程可以在 `cmd` 里运行 `launch-multisim.cmd --no-min`。

**Q：怎么确认脚本找到的是正确的 Multisim？**

运行 `launch-multisim.cmd --detect`，它会打印检测到的 `multisim.exe` 完整路径。

## 实测环境

- Windows 11（10.0.26100）
- NI Circuit Design Suite 14.3（multisim.exe 14.3.1482.0）

实测结果：10 个实例全部启动成功，90 秒后 10 个进程仍全部存活；空白设计每个约占用 130 MB 内存，10 个合计约 1.3 GB。按 3 秒间隔启动时，没有再出现多个实例同时抢数据库导致的报错。

## 注意事项

- 同机多开需要许可证允许（同一台电脑上的多个 Multisim 实例）；如果许可证限制并发，开多了可能会提示授权问题。
- 内存吃紧的机器可以少开几个或加大间隔，例如 `launch-multisim.cmd 5 5`。
- 手动双击多个 Multisim 图标同样会触发“无法访问数据库”，建议统一用本脚本启动。
- 脚本只做“启动”，不会修改 Multisim 的任何配置或文件。
