<#
.SYNOPSIS
    关闭启动时报「无法访问数据库」的 Multisim 实例，实例进入稳定状态后提前结束。

.DESCRIPTION
    Multisim 启动时可能弹出「无法访问数据库」一类的报错窗口。本脚本由
    launch-multisim.cmd 在每一轮启动后调用，逐个检查本次启动的 multisim 进程：
    发现可见窗口文字命中数据库报错关键词就关闭该实例（先点掉对话框的确认按钮、
    再正常关闭窗口，关不掉才强制结束），并把「可用实例数 / 存活数 / 关闭数」
    写入结果文件供启动器决定是否补开。

    检测使用 Win32 API：EnumWindows / GetWindowThreadProcessId 找进程的顶层窗口，
    IsWindowVisible 过滤隐藏窗口，GetWindowTextW 读窗口标题，EnumChildWindows +
    SendMessageTimeout(WM_GETTEXT) 读控件文字（跨进程读取控件文字必须走 WM_GETTEXT）。

    早停规则：所有目标进程都进入「可用（出现主窗口且无报错）」或「已关闭」状态，
    再稳定 SettleSeconds 秒没有新变化，就提前结束；否则最多观察到 WatchSeconds。

.PARAMETER ExePath
    multisim.exe 的完整路径。只使用文件名来匹配进程；默认 multisim。

.PARAMETER MarkerPath
    启动器写下的时间标记文件，用它的修改时间作为「本次启动」的起点；
    只处理启动时间晚于该时间（留 5 秒余量）的进程。

.PARAMETER WatchSeconds
    单轮检测上限，默认 60 秒。

.PARAMETER IntervalSeconds
    扫描间隔，默认 2 秒。

.PARAMETER MinWatchSeconds
    单轮最短观察时间，避免启动瞬间误判稳定，默认 15 秒。

.PARAMETER SettleSeconds
    所有实例稳定后额外等待的秒数，默认 8 秒。

.PARAMETER Keywords
    额外追加的关键词（按字面匹配），会叠加在内置模式之上。

.PARAMETER ResultPath
    结果文件路径，写入 HEALTHY / ALIVE / CLOSED / SETTLED 四个键值。

.PARAMETER LogPath
    日志文件路径（追加写，超过 1MB 轮转到 .1）。

.PARAMETER Round
    当前轮次，仅用于日志。

.PARAMETER Target
    目标可用实例数，仅用于日志。

.PARAMETER ReadyClassPattern
    自定义「主窗口」类名通配符；默认按标题含「- Multisim」或类名以 Multisim 开头判定。

.PARAMETER DryRun
    只报告命中的实例，不关闭任何窗口。

.PARAMETER DebugWindows
    导出目标进程的所有窗口标题和控件文字后退出，用于抓取真实报错文案。

.PARAMETER All
    忽略时间标记，检查当前所有正在运行的实例（供 --clean-only 使用）。
#>
[CmdletBinding()]
param(
    [string]$ExePath = '',
    [string]$MarkerPath = '',
    [int]$WatchSeconds = 60,
    [int]$IntervalSeconds = 2,
    [int]$MinWatchSeconds = 15,
    [int]$SettleSeconds = 8,
    [string[]]$Keywords = @(),
    [string]$ResultPath = '',
    [string]$LogPath = '',
    [int]$Round = 0,
    [int]$Target = 1,
    [string]$ReadyClassPattern = '',
    [switch]$DryRun,
    [switch]$DebugWindows,
    [switch]$All
)

$ErrorActionPreference = 'Continue'

$patterns = @(
    '无法访问数据库',
    '无法打开数据库',
    '无法连接数据库',
    '无法读取数据库',
    '无法存取数据库',
    '無法存取資料庫',
    '無法開啟資料庫',
    '访问数据库时发生错误',
    '(主|用户|客户|企业|公司)数据库[\s\S]{0,20}(无法|不能|不可)',
    '(无法|不能|不可)[\s\S]{0,20}(访问|打开|连接|读取)[\s\S]{0,20}数据库',
    '(unable|cannot|can''t|failed)\s+to\s+(access|open|connect\s+to)\s+(the\s+)?database',
    'database\s+(access|connection)\s+(error|failed)'
)
foreach ($keyword in $Keywords) {
    if ($keyword) { $patterns += [regex]::Escape($keyword) }
}
$pattern = '(?i)(?:' + ($patterns -join '|') + ')'

if (-not ('MsimWindowScanner' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public class MsimWinInfo
{
    public IntPtr Handle;
    public uint Pid;
    public string ClassName;
    public string Caption;
    public string ChildrenText;
    public bool Visible;
}

public static class MsimWindowScanner
{
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool EnumWindows(EnumProc cb, IntPtr lParam);
    [DllImport("user32.dll")]
    public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int max);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetClassName(IntPtr hWnd, StringBuilder text, int max);
    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint msg, IntPtr wParam, StringBuilder lParam, uint flags, uint timeout, out IntPtr result);
    [DllImport("user32.dll")]
    public static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);

    public static string GetCaption(IntPtr hWnd)
    {
        StringBuilder sb = new StringBuilder(512);
        GetWindowText(hWnd, sb, sb.Capacity);
        return sb.ToString();
    }

    public static string GetClassNameOf(IntPtr hWnd)
    {
        StringBuilder sb = new StringBuilder(256);
        GetClassName(hWnd, sb, sb.Capacity);
        return sb.ToString();
    }

    public static string GetControlText(IntPtr hWnd)
    {
        StringBuilder sb = new StringBuilder(2048);
        IntPtr result;
        IntPtr ok = SendMessageTimeout(hWnd, 0x000D, (IntPtr)sb.Capacity, sb, 0x0002, 200, out result);
        if (ok == IntPtr.Zero) { return ""; }
        return sb.ToString();
    }

    public static string GetChildrenText(IntPtr parent)
    {
        StringBuilder sb = new StringBuilder();
        EnumChildWindows(parent, delegate(IntPtr hWnd, IntPtr lParam)
        {
            string text = GetControlText(hWnd);
            if (text.Length > 0)
            {
                if (sb.Length > 0) { sb.Append(" | "); }
                sb.Append(text);
            }
            return true;
        }, IntPtr.Zero);
        return sb.ToString();
    }

    public static List<MsimWinInfo> GetTopWindows(uint pid)
    {
        List<MsimWinInfo> list = new List<MsimWinInfo>();
        EnumWindows(delegate(IntPtr hWnd, IntPtr lParam)
        {
            uint windowPid;
            GetWindowThreadProcessId(hWnd, out windowPid);
            if (windowPid == pid)
            {
                MsimWinInfo info = new MsimWinInfo();
                info.Handle = hWnd;
                info.Pid = windowPid;
                info.ClassName = GetClassNameOf(hWnd);
                info.Caption = GetCaption(hWnd);
                info.ChildrenText = GetChildrenText(hWnd);
                info.Visible = IsWindowVisible(hWnd);
                list.Add(info);
            }
            return true;
        }, IntPtr.Zero);
        return list;
    }

    public static List<MsimWinInfo> GetVisibleTopWindows(uint pid)
    {
        List<MsimWinInfo> list = new List<MsimWinInfo>();
        EnumWindows(delegate(IntPtr hWnd, IntPtr lParam)
        {
            uint windowPid;
            GetWindowThreadProcessId(hWnd, out windowPid);
            if (windowPid == pid && IsWindowVisible(hWnd))
            {
                MsimWinInfo info = new MsimWinInfo();
                info.Handle = hWnd;
                info.Pid = windowPid;
                info.ClassName = GetClassNameOf(hWnd);
                info.Caption = GetCaption(hWnd);
                info.ChildrenText = GetChildrenText(hWnd);
                info.Visible = true;
                list.Add(info);
            }
            return true;
        }, IntPtr.Zero);
        return list;
    }

    public static bool ClickButtonByCaption(IntPtr root, string[] captions)
    {
        bool clicked = false;
        EnumChildWindows(root, delegate(IntPtr hWnd, IntPtr lParam)
        {
            string cls = GetClassNameOf(hWnd);
            if (cls == "Button")
            {
                string text = GetControlText(hWnd);
                foreach (string caption in captions)
                {
                    if (text.IndexOf(caption, StringComparison.OrdinalIgnoreCase) >= 0)
                    {
                        PostMessage(hWnd, 0x00F5, IntPtr.Zero, IntPtr.Zero);
                        clicked = true;
                        return false;
                    }
                }
            }
            return true;
        }, IntPtr.Zero);
        return clicked;
    }

    public static bool CloseWindow(IntPtr hWnd)
    {
        return PostMessage(hWnd, 0x0010, IntPtr.Zero, IntPtr.Zero);
    }
}
'@
}

$procName = 'multisim'
if ($ExePath -and $ExePath.Trim()) {
    $procName = [System.IO.Path]::GetFileNameWithoutExtension($ExePath.Trim())
}

$since = $null
if (-not $All) {
    if ($MarkerPath -and (Test-Path -LiteralPath $MarkerPath)) {
        $since = (Get-Item -LiteralPath $MarkerPath).LastWriteTime.AddSeconds(-5)
    } else {
        $since = (Get-Date).AddSeconds(-600)
    }
}

$currentSession = -1
try { $currentSession = [System.Diagnostics.Process]::GetCurrentProcess().SessionId } catch { }

if ($IntervalSeconds -lt 1) { $IntervalSeconds = 1 }
if ($WatchSeconds -lt 1) { $WatchSeconds = 1 }
if ($MinWatchSeconds -lt 0) { $MinWatchSeconds = 0 }
if ($SettleSeconds -lt 0) { $SettleSeconds = 0 }

function Write-LogLine([string]$text) {
    if (-not $script:LogPath) { return }
    try {
        $directory = Split-Path -Parent $script:LogPath
        if ($directory -and -not (Test-Path -LiteralPath $directory)) {
            New-Item -ItemType Directory -Force -Path $directory -ErrorAction SilentlyContinue | Out-Null
        }
        if (Test-Path -LiteralPath $script:LogPath) {
            $length = (Get-Item -LiteralPath $script:LogPath -ErrorAction SilentlyContinue).Length
            if ($length -gt 1MB) {
                Move-Item -LiteralPath $script:LogPath -Destination ($script:LogPath + '.1') -Force -ErrorAction SilentlyContinue
            }
        }
        Add-Content -LiteralPath $script:LogPath -Value ("{0} {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $text) -Encoding UTF8 -ErrorAction SilentlyContinue
    } catch { }
}

function Write-ResultFile($healthy, $alive, $closed, $settled) {
    if (-not $script:ResultPath) { return }
    try {
        $lines = @(
            "HEALTHY=$healthy",
            "ALIVE=$alive",
            "CLOSED=$closed",
            "SETTLED=$settled"
        )
        Set-Content -LiteralPath $script:ResultPath -Value $lines -Encoding ASCII -Force
    } catch { }
}

function Get-TargetProcesses {
    $list = @()
    $procs = @()
    try { $procs = @(Get-Process -Name $procName -ErrorAction Stop) } catch { $procs = @() }
    foreach ($proc in $procs) {
        try {
            if ($null -ne $since -and $proc.StartTime -lt $since) { continue }
        } catch { }
        try {
            if ($currentSession -ge 0 -and $proc.SessionId -ne $currentSession) { continue }
        } catch { }
        if ($ExePath -and (Test-Path -LiteralPath $ExePath)) {
            try {
                $actual = $proc.Path
                if ($actual -and $actual -ne $ExePath) { continue }
            } catch { }
        }
        $list += $proc
    }
    return $list
}

function Test-ErrorWindow($window) {
    if ($window.Caption -and ($window.Caption -match $pattern)) { return $true }
    if ($window.ChildrenText -and ($window.ChildrenText -match $pattern)) { return $true }
    return $false
}

function Test-ReadyWindow($window) {
    if (-not $window.Visible) { return $false }
    if (-not $window.Caption) { return $false }
    if ($window.Caption -match $pattern) { return $false }
    if ($window.ClassName -match '^(#|tooltips_class32|IME|MSCTFIME UI|ComboLBox|GDI\+)') { return $false }
    if ($ReadyClassPattern) { return ($window.ClassName -like $ReadyClassPattern) }
    if ($window.ClassName -like 'Multisim*') { return $true }
    if ($window.Caption -match '- Multisim') { return $true }
    return $false
}

function Get-MatchText($window) {
    $text = ''
    if ($window.Caption) { $text = $window.Caption }
    if ($window.ChildrenText) {
        if ($text) { $text = $text + ' / ' + $window.ChildrenText }
        else { $text = $window.ChildrenText }
    }
    $text = $text.Trim()
    if ($text.Length -gt 120) { $text = $text.Substring(0, 120) + '...' }
    return $text
}

function Close-FailedInstance($proc, $visibleWindows, $errorWindow) {
    $method = 'WM_CLOSE'

    # 先尝试点掉报错对话框上的确认按钮，让 Multisim 走正常退出流程
    $clicked = $false
    $candidates = @()
    if ($errorWindow) { $candidates += $errorWindow }
    foreach ($window in $visibleWindows) {
        if ($window.ClassName -eq '#32770' -and ($candidates -notcontains $window)) { $candidates += $window }
    }
    foreach ($window in $candidates) {
        if ([MsimWindowScanner]::ClickButtonByCaption($window.Handle, @('确认', '確定', '确定', 'OK'))) {
            $clicked = $true
            break
        }
    }
    if ($clicked) {
        $method = '确认按钮 + WM_CLOSE'
        Start-Sleep -Milliseconds 500
    }

    foreach ($window in $visibleWindows) {
        [void][MsimWindowScanner]::CloseWindow($window.Handle)
    }
    $waited = 0
    while ($waited -lt 40 -and (Get-Process -Id $proc.Id -ErrorAction SilentlyContinue)) {
        Start-Sleep -Milliseconds 100
        $waited++
    }
    if (Get-Process -Id $proc.Id -ErrorAction SilentlyContinue) {
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        $method = $method + ' + 强制结束'
    }
    return $method
}

# ---------------------------------------------------------------- 调试导出
if ($DebugWindows) {
    $targets = @(Get-TargetProcesses)
    if ($targets.Count -eq 0) {
        Write-Host "[清理] 没有找到正在运行的 $procName 进程。"
        exit 0
    }
    Write-Host ("[清理] 共 {0} 个 {1} 进程，导出窗口文字（只导出，不关闭）：" -f $targets.Count, $procName)
    foreach ($proc in $targets) {
        $started = ''
        try { $started = $proc.StartTime.ToString('HH:mm:ss') } catch { }
        $path = ''
        try { $path = $proc.Path } catch { }
        Write-Host ("[进程] PID {0} 启动 {1} 路径 {2}" -f $proc.Id, $started, $path)
        foreach ($window in @([MsimWindowScanner]::GetTopWindows([uint32]$proc.Id))) {
            Write-Host ("    窗口 {0} 类名 {1} 可见 {2}" -f $window.Handle, $window.ClassName, $window.Visible)
            if ($window.Caption) { Write-Host ("      标题: {0}" -f $window.Caption) }
            if ($window.ChildrenText) { Write-Host ("      控件: {0}" -f $window.ChildrenText.Trim()) }
        }
    }
    exit 0
}

# ---------------------------------------------------------------- 试运行
if ($DryRun) {
    $targets = @(Get-TargetProcesses)
    if ($targets.Count -eq 0) {
        Write-Host "[清理] 没有找到正在运行的 $procName 进程。"
        exit 0
    }
    $found = 0
    foreach ($proc in $targets) {
        $hit = $null
        foreach ($window in @([MsimWindowScanner]::GetVisibleTopWindows([uint32]$proc.Id))) {
            if (Test-ErrorWindow $window) { $hit = $window; break }
        }
        if ($hit) {
            $found++
            Write-Host ("[清理] PID {0} 命中报错窗口: {1}" -f $proc.Id, (Get-MatchText $hit))
        }
    }
    Write-Host ("[清理] 试运行：{0} 个进程中 {1} 个出现数据库报错窗口。" -f $targets.Count, $found)
    exit 0
}

# ---------------------------------------------------------------- 正式检测
$initial = @(Get-TargetProcesses)
if ($initial.Count -eq 0) {
    Write-Host "[清理] 没有找到本次启动的 $procName 进程，跳过检测。"
    Write-LogLine ("round={0} no target processes" -f $Round)
    Write-ResultFile 0 0 0 0
    exit 0
}

Write-Host ("[清理] 第 {0} 轮：检测 {1} 个 {2} 实例的数据库报错窗口（最短 {3} 秒 / 稳定 {4} 秒 / 上限 {5} 秒）..." -f $Round, $initial.Count, $procName, $MinWatchSeconds, $SettleSeconds, $WatchSeconds)
Write-LogLine ("round={0} start targets={1} targetHealthy={2} watch={3} minWatch={4} settle={5} exe={6}" -f $Round, $initial.Count, $Target, $WatchSeconds, $MinWatchSeconds, $SettleSeconds, $ExePath)

$startedAt = Get-Date
$deadline = $startedAt.AddSeconds($WatchSeconds)
$minDeadline = $startedAt.AddSeconds($MinWatchSeconds)
$states = @{}
$closedCount = 0
$lastChange = $startedAt
$pendingCount = 0

while ($true) {
    $targets = @(Get-TargetProcesses)
    foreach ($proc in $targets) {
        $processId = [int]$proc.Id
        if ($states.ContainsKey($processId) -and $states[$processId] -eq 'closed') { continue }
        try {
            $windows = @([MsimWindowScanner]::GetVisibleTopWindows([uint32]$processId))
            $hit = $null
            foreach ($window in $windows) {
                if (Test-ErrorWindow $window) { $hit = $window; break }
            }
            if ($hit) {
                $text = Get-MatchText $hit
                Write-Host ("[清理] PID {0} 出现报错窗口: {1}" -f $processId, $text)
                $method = Close-FailedInstance $proc $windows $hit
                Write-Host ("[清理] 已关闭 PID {0}（{1}）" -f $processId, $method)
                Write-LogLine ("round={0} pid={1} error detected: {2}" -f $Round, $processId, $text)
                Write-LogLine ("round={0} pid={1} closed method={2}" -f $Round, $processId, $method)
                $states[$processId] = 'closed'
                $closedCount++
                $lastChange = Get-Date
                continue
            }

            $ready = $false
            foreach ($window in $windows) {
                if (Test-ReadyWindow $window) { $ready = $true; break }
            }
            if ($ready) {
                if (-not $states.ContainsKey($processId) -or $states[$processId] -ne 'ready') {
                    $states[$processId] = 'ready'
                    $lastChange = Get-Date
                }
            } elseif (-not $states.ContainsKey($processId)) {
                $states[$processId] = 'pending'
            }
        } catch { }
    }

    $pendingCount = 0
    foreach ($proc in $targets) {
        $processId = [int]$proc.Id
        if ($states.ContainsKey($processId) -and ($states[$processId] -eq 'ready' -or $states[$processId] -eq 'closed')) { continue }
        $pendingCount++
    }

    $now = Get-Date
    if ($now -ge $deadline) { break }
    if ($now -ge $minDeadline -and $pendingCount -eq 0) {
        if (($now - $lastChange).TotalSeconds -ge $SettleSeconds) { break }
    }
    Start-Sleep -Seconds $IntervalSeconds
}

$finalTargets = @(Get-TargetProcesses)
$alive = $finalTargets.Count
$healthy = 0
foreach ($proc in $finalTargets) {
    $processId = [int]$proc.Id
    if ($states.ContainsKey($processId) -and $states[$processId] -eq 'ready') { $healthy++ }
}
$settled = 0
if ($pendingCount -eq 0 -and $alive -gt 0) { $settled = 1 }

Write-Host ("[清理] 第 {0} 轮结束：关闭 {1} 个报错实例，可用 {2} 个，存活 {3} 个。" -f $Round, $closedCount, $healthy, $alive)
Write-LogLine ("round={0} done healthy={1} alive={2} closed={3} settled={4}" -f $Round, $healthy, $alive, $closedCount, $settled)
Write-ResultFile $healthy $alive $closedCount $settled
exit 0
