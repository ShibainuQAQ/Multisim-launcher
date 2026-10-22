<#
.SYNOPSIS
    Automated tests for the Multisim launcher and its cleanup helper.

.DESCRIPTION
    Builds a fake multisim.exe (a small WinForms program) that shows either the
    real "cannot access database" dialog or a healthy main window, then verifies:

      * the cleanup helper detects and closes a failing instance;
      * a healthy instance is never closed and detection stops early;
      * the launch-time marker keeps older instances out of scope;
      * the launcher keeps launching replacements until one healthy instance
        is available (refill);
      * --no-clean, --clean-only and --debug-windows keep working;
      * the launcher writes a result summary and a log file.

    Run from the repository root:
        powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-cleanup.ps1

    The test only creates files under %TEMP% (or -WorkDir) and starts/closes
    its own fake multisim.exe processes; it never touches a real Multisim.
#>
[CmdletBinding()]
param(
    [string]$WorkDir = '',
    [switch]$KeepWorkDir
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$repo = Split-Path -Parent $PSScriptRoot
$helper = Join-Path $repo 'close-failed-multisims.ps1'
$launcher = Join-Path $repo 'launch-multisim.cmd'
if (-not (Test-Path -LiteralPath $helper)) { throw "cleanup helper not found: $helper" }
if (-not (Test-Path -LiteralPath $launcher)) { throw "launcher not found: $launcher" }

$work = if ($WorkDir) { $WorkDir } else { Join-Path $env:TEMP ('msim-launcher-tests-' + [guid]::NewGuid().ToString('N')) }
New-Item -ItemType Directory -Force -Path $work | Out-Null
$fake = Join-Path $work 'multisim.exe'
$counter = Join-Path $work 'counter.txt'
$result = Join-Path $work 'result.txt'
$marker = Join-Path $work 'launch.marker'
$launcherLog = Join-Path $work 'launcher-console.log'
$localAppData = Join-Path $work 'localappdata'
$total = 0
$failed = 0

function Assert-True {
    param([string]$Name, [bool]$Condition, [string]$Detail = '')
    $script:total++
    if ($Condition) {
        Write-Host ("PASS  {0}" -f $Name) -ForegroundColor Green
    } else {
        $script:failed++
        $suffix = ''
        if ($Detail) { $suffix = '  [' + $Detail + ']' }
        Write-Host ("FAIL  {0}{1}" -f $Name, $suffix) -ForegroundColor Red
    }
}

function Assert-Equal {
    param([string]$Name, $Expected, $Actual)
    Assert-True $Name ($Expected -eq $Actual) ("expected={0} actual={1}" -f $Expected, $Actual)
}

function Assert-Match {
    param([string]$Name, [string]$Pattern, [string]$Text)
    Assert-True $Name ([bool]($Text -match $Pattern)) ("pattern={0} text={1}" -f $Pattern, ($Text -replace "`r?`n", ' | '))
}

function Assert-NotMatch {
    param([string]$Name, [string]$Pattern, [string]$Text)
    Assert-True $Name (-not [bool]($Text -match $Pattern)) ("pattern={0} text={1}" -f $Pattern, ($Text -replace "`r?`n", ' | '))
}

function Get-FakeProcesses {
    $list = @()
    foreach ($proc in @(Get-Process -Name multisim -ErrorAction SilentlyContinue)) {
        try {
            if ($proc.Path -eq $fake) { $list += $proc }
        } catch { }
    }
    return $list
}

function Stop-Fakes {
    foreach ($proc in @(Get-FakeProcesses)) {
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Milliseconds 300
}

function Start-Fake {
    $before = @(Get-FakeProcesses | ForEach-Object { $_.Id })
    # Start-Process (ShellExecute) does not hand the caller's stdout pipe to
    # the GUI child, so nothing can stall this test run waiting for it.
    $started = Start-Process -FilePath $fake -PassThru
    for ($i = 0; $i -lt 100; $i++) {
        Start-Sleep -Milliseconds 200
        $new = @(Get-FakeProcesses | Where-Object { $before -notcontains $_.Id })
        if ($new.Count -gt 0) {
            Start-Sleep -Milliseconds 500
            return $new[0]
        }
        if (-not [bool](Get-Process -Id $started.Id -ErrorAction SilentlyContinue)) {
            throw 'fake multisim.exe exited right after start'
        }
    }
    throw 'fake multisim.exe did not start'
}

function Set-FakeCounter([int]$Value) {
    Set-Content -LiteralPath $counter -Value ([string]$Value) -Encoding ASCII -NoNewline
}

function Read-Result {
    $map = @{}
    if (Test-Path -LiteralPath $result) {
        foreach ($line in @(Get-Content -LiteralPath $result -ErrorAction SilentlyContinue)) {
            $parts = $line -split '=', 2
            if ($parts.Count -eq 2) { $map[$parts[0].Trim()] = $parts[1].Trim() }
        }
    }
    return $map
}

function Invoke-Helper {
    param([string[]]$HelperArgs)
    $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $helper @HelperArgs 2>&1 | Out-String
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $output }
}

function Invoke-Launcher {
    param([string[]]$LauncherArgs)
    Remove-Item -LiteralPath $launcherLog -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $result -Force -ErrorAction SilentlyContinue
    $cmdLine = '"' + $launcher + '"'
    if ($LauncherArgs.Count -gt 0) { $cmdLine += ' ' + ($LauncherArgs -join ' ') }
    $cmdLine += ' > "' + $launcherLog + '" 2>&1'
    cmd /c $cmdLine
    $code = $LASTEXITCODE
    $text = ''
    if (Test-Path -LiteralPath $launcherLog) {
        $text = Get-Content -LiteralPath $launcherLog -Raw -Encoding UTF8
    }
    return [pscustomobject]@{ ExitCode = $code; Output = $text }
}

# ------------------------------------------------------------------ fake exe
$csharp = @'
using System;
using System.IO;
using System.Text;
using System.Windows.Forms;
using System.Drawing;
using System.Threading;

public class FakeMultisim
{
    [STAThread]
    public static void Main()
    {
        int count = 0;
        string counter = @"__COUNTER__";
        for (int i = 0; i < 100; i++)
        {
            try
            {
                using (FileStream fs = new FileStream(counter, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None))
                {
                    if (fs.Length > 0)
                    {
                        byte[] buf = new byte[fs.Length];
                        fs.Read(buf, 0, buf.Length);
                        string c = Encoding.ASCII.GetString(buf).Trim();
                        if (c.Length > 0) { count = int.Parse(c); }
                    }
                    count++;
                    fs.SetLength(0);
                    fs.Position = 0;
                    byte[] outb = Encoding.ASCII.GetBytes(count.ToString());
                    fs.Write(outb, 0, outb.Length);
                    fs.Flush();
                }
                break;
            }
            catch { Thread.Sleep(100); }
        }

        Application.EnableVisualStyles();
        Form form = new Form();
        form.Width = 560;
        form.Height = 320;
        if ((count % 4) == 0)
        {
            form.Text = "设计1 - Multisim - [设计1]";
            Label ok = new Label();
            ok.Text = "simulation ready";
            ok.AutoSize = true;
            ok.Location = new Point(20, 30);
            form.Controls.Add(ok);
        }
        else
        {
            form.Text = "Multisim";
            Label label = new Label();
            label.Text = "访问数据库时发生错误。主数据库 无法访问。使用 主数据库 的功能将不可用。";
            label.AutoSize = true;
            label.Location = new Point(14, 18);
            form.Controls.Add(label);
            Button button = new Button();
            button.Text = "确认(&O)";
            button.Location = new Point(180, 130);
            form.Controls.Add(button);
        }
        System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer();
        timer.Interval = 60000;
        timer.Tick += delegate { form.Close(); };
        timer.Start();
        Application.Run(form);
    }
}
'@.Replace('__COUNTER__', $counter)

Remove-Item -LiteralPath $fake -Force -ErrorAction SilentlyContinue
Add-Type -TypeDefinition $csharp -OutputAssembly $fake -OutputType WindowsApplication -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing' -ErrorAction Stop
Write-Host ("fake multisim.exe built: {0}" -f $fake)

# ------------------------------------------------------------------ environment
$oldExe = $env:MULTISIM_EXE
$oldWait = $env:MULTISIM_CLEAN_WAIT
$oldLocalAppData = $env:LOCALAPPDATA
$env:MULTISIM_EXE = $fake
$env:MULTISIM_CLEAN_WAIT = '20'
$env:LOCALAPPDATA = $localAppData

try {
    Write-Host ''
    Write-Host '== Test 1: detect and close a failing instance =='
    Stop-Fakes
    Set-FakeCounter 0
    $proc = Start-Fake
    $response = Invoke-Helper @('-ExePath', $fake, '-All', '-WatchSeconds', '12', '-MinWatchSeconds', '2', '-SettleSeconds', '2', '-ResultPath', $result)
    Assert-Equal 'helper exit code' 0 $response.ExitCode
    Assert-Match 'helper reports a closed instance' '关闭' $response.Output
    $values = Read-Result
    Assert-Equal 'result CLOSED' '1' $values['CLOSED']
    Assert-Equal 'result HEALTHY' '0' $values['HEALTHY']
    Assert-True 'failing process is gone' (-not [bool](Get-Process -Id $proc.Id -ErrorAction SilentlyContinue))

    Write-Host ''
    Write-Host '== Test 2: healthy instance is kept, detection stops early =='
    Stop-Fakes
    Set-FakeCounter 3      # next launch becomes number 4 -> healthy window
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $proc = Start-Fake
    $response = Invoke-Helper @('-ExePath', $fake, '-All', '-WatchSeconds', '15', '-MinWatchSeconds', '2', '-SettleSeconds', '2', '-ResultPath', $result)
    $watch.Stop()
    Assert-Equal 'helper exit code' 0 $response.ExitCode
    $values = Read-Result
    Assert-Equal 'result CLOSED' '0' $values['CLOSED']
    Assert-Equal 'result HEALTHY' '1' $values['HEALTHY']
    Assert-Equal 'result SETTLED' '1' $values['SETTLED']
    Assert-True 'healthy process still alive' ([bool](Get-Process -Id $proc.Id -ErrorAction SilentlyContinue))
    Assert-True 'stopped before the watch limit' ($watch.Elapsed.TotalSeconds -lt 12) ("elapsed={0}s" -f [math]::Round($watch.Elapsed.TotalSeconds, 1))
    Stop-Fakes

    Write-Host ''
    Write-Host '== Test 3: marker keeps older instances out of scope =='
    Stop-Fakes
    Set-FakeCounter 0
    $proc = Start-Fake
    Start-Sleep -Seconds 6
    [System.IO.File]::WriteAllText($marker, 'x')
    $response = Invoke-Helper @('-ExePath', $fake, '-MarkerPath', $marker, '-WatchSeconds', '5', '-MinWatchSeconds', '2', '-SettleSeconds', '1', '-ResultPath', $result)
    $values = Read-Result
    Assert-Equal 'result CLOSED' '0' $values['CLOSED']
    Assert-True 'older instance is untouched' ([bool](Get-Process -Id $proc.Id -ErrorAction SilentlyContinue))
    Stop-Fakes

    Write-Host ''
    Write-Host '== Test 4: launcher refills until one healthy instance exists =='
    Stop-Fakes
    Remove-Item -LiteralPath $counter -Force -ErrorAction SilentlyContinue
    $response = Invoke-Launcher @('--no-min', '3', '1', '--target', '1', '--rounds', '2', '--wait', '20')
    Assert-Equal 'launcher exit code' 0 $response.ExitCode
    Assert-Match 'launcher logged a refill round' 'Not enough healthy' $response.Output
    Assert-Match 'launcher summary reports a healthy instance' 'Done: healthy=[1-9]' $response.Output
    $launcherLogFile = Join-Path $localAppData 'MultisimLauncher\launcher.log'
    Assert-True 'launcher log file was written' (Test-Path -LiteralPath $launcherLogFile)
    Stop-Fakes

    Write-Host ''
    Write-Host '== Test 5: --no-clean leaves everything alone =='
    Stop-Fakes
    Set-FakeCounter 0
    $response = Invoke-Launcher @('--no-min', '1', '1', '--no-clean')
    Assert-Equal 'launcher exit code' 0 $response.ExitCode
    Assert-NotMatch 'no cleanup ran' '\[清理\]' $response.Output
    Stop-Fakes

    Write-Host ''
    Write-Host '== Test 6: --clean-only closes an already failing instance =='
    Stop-Fakes
    Set-FakeCounter 0
    $proc = Start-Fake
    Start-Sleep -Seconds 2
    $response = Invoke-Launcher @('--clean-only')
    Assert-Match 'clean-only closed the instance' '已关闭' $response.Output
    Assert-True 'failing process is gone' (-not [bool](Get-Process -Id $proc.Id -ErrorAction SilentlyContinue))
    Stop-Fakes

    Write-Host ''
    Write-Host '== Test 7: --debug-windows dumps window texts without closing =='
    Stop-Fakes
    Set-FakeCounter 0
    $proc = Start-Fake
    Start-Sleep -Seconds 2
    $response = Invoke-Launcher @('--debug-windows')
    Assert-Match 'window dump contains the fake window' '窗口' $response.Output
    Assert-True 'instance left running' ([bool](Get-Process -Id $proc.Id -ErrorAction SilentlyContinue))
    Stop-Fakes
}
finally {
    Stop-Fakes
    if ($oldExe) { $env:MULTISIM_EXE = $oldExe } else { Remove-Item Env:MULTISIM_EXE -ErrorAction SilentlyContinue }
    if ($oldWait) { $env:MULTISIM_CLEAN_WAIT = $oldWait } else { Remove-Item Env:MULTISIM_CLEAN_WAIT -ErrorAction SilentlyContinue }
    if ($oldLocalAppData) { $env:LOCALAPPDATA = $oldLocalAppData } else { Remove-Item Env:LOCALAPPDATA -ErrorAction SilentlyContinue }
    if ($KeepWorkDir) {
        Write-Host ("work dir kept: {0}" -f $work)
    } else {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ''
Write-Host ("Result: {0} passed, {1} failed" -f ($total - $failed), $failed)
if ($failed -gt 0) { exit 1 }
exit 0
