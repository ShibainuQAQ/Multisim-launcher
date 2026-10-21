<#
.SYNOPSIS
    关闭启动时报「无法访问数据库」的 Multisim 实例。

.DESCRIPTION
    Multisim 启动时可能弹出「无法访问数据库」一类的报错窗口。本脚本由
    launch-multisim.cmd 在批量启动后调用，逐个检查本次启动的 multisim 进程
    的窗口标题和控件文字，命中关键词就关闭该实例（先温和关闭，关不掉再强制结束），
    最后打印关闭数量和剩余数量。

    检测使用 Win32 API：EnumWindows / GetWindowThreadProcessId 找进程的顶层窗口，
    GetWindowTextW 读窗口标题，EnumChildWindows + SendMessageTimeout(WM_GETTEXT)
    读控件文字（跨进程读取控件文字必须走 WM_GETTEXT）。

.PARAMETER ExePath
    multisim.exe 的完整路径。只使用文件名来匹配进程；默认 multisim。

.PARAMETER MarkerPath
    启动器写下的时间标记文件，用它的修改时间作为「本次启动」的起点；
    只处理启动时间晚于该时间（留 5 秒余量）的进程。

.PARAMETER WatchSeconds
    检测持续多少秒，默认 60。

.PARAMETER IntervalSeconds
    扫描间隔，默认 2 秒。

.PARAMETER Keywords
    额外追加的关键词（按字面匹配），会叠加在内置模式之上。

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
    [string[]]$Keywords = @(),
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

if ($IntervalSeconds -lt 1) { $IntervalSeconds = 1 }
if ($WatchSeconds -lt 1) { $WatchSeconds = 1 }

function Get-TargetProcesses {
    $list = @()
    $procs = @()
    try { $procs = @(Get-Process -Name $procName -ErrorAction Stop) } catch { $procs = @() }
    foreach ($proc in $procs) {
        try {
            if ($null -ne $since -and $proc.StartTime -lt $since) { continue }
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

function Get-MatchText($window) {
    $text = ''
    if ($window.Caption) { $text = $window.Caption }
    if ($window.ChildrenText) {
        if ($text) { $text = $text + ' / ' + $window.ChildrenText }
        else { $text = $window.ChildrenText }
    }
    $text = $text.Trim()
    if ($text.Length -gt 100) { $text = $text.Substring(0, 100) + '...' }
    return $text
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
        foreach ($window in @([MsimWindowScanner]::GetTopWindows([uint32]$proc.Id))) {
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
$targets = @(Get-TargetProcesses)
if ($targets.Count -eq 0) {
    Write-Host "[清理] 没有找到本次启动的 $procName 进程，跳过检测。"
    exit 0
}

Write-Host ("[清理] 检测 {0} 个 {1} 实例的数据库报错窗口，持续 {2} 秒..." -f $targets.Count, $procName, $WatchSeconds)
$deadline = (Get-Date).AddSeconds($WatchSeconds)
$closed = @{}
$closedCount = 0

while ((Get-Date) -lt $deadline) {
    $current = @(Get-TargetProcesses)
    if ($current.Count -eq 0) { break }
    foreach ($proc in $current) {
        if ($closed.ContainsKey($proc.Id)) { continue }
        try {
            $windows = @([MsimWindowScanner]::GetTopWindows([uint32]$proc.Id))
            $hit = $null
            foreach ($window in $windows) {
                if (Test-ErrorWindow $window) { $hit = $window; break }
            }
            if ($null -eq $hit) { continue }

            Write-Host ("[清理] PID {0} 出现报错窗口: {1}" -f $proc.Id, (Get-MatchText $hit))
            $closed[$proc.Id] = $true
            $closedCount++

            # Multisim 的数据库报错是模态对话框，通常不响应 WM_CLOSE，等 2 秒后强制结束。
            foreach ($window in $windows) { [void][MsimWindowScanner]::CloseWindow($window.Handle) }
            $waited = 0
            while ($waited -lt 20 -and (Get-Process -Id $proc.Id -ErrorAction SilentlyContinue)) {
                Start-Sleep -Milliseconds 100
                $waited++
            }
            if (Get-Process -Id $proc.Id -ErrorAction SilentlyContinue) {
                Write-Host ("[清理] PID {0} 未响应关闭请求，强制结束。" -f $proc.Id)
                Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
            }
            Write-Host ("[清理] 已关闭 PID {0}" -f $proc.Id)
        } catch { }
    }
    Start-Sleep -Seconds $IntervalSeconds
}

$survivors = @(Get-TargetProcesses).Count
Write-Host ("[清理] 结束：本次关闭 {0} 个报错实例，仍有 {1} 个 {2} 实例在运行。" -f $closedCount, $survivors, $procName)
exit 0
