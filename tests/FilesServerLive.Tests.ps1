# Pester 6 tests of ci\files-server-live.ps1 and of how ci\test.ps1 calls it. CI's live run itself shows that the
# check passes, restarts and cleans up on a sound files server. These tests keep what that run cannot show: that the
# check fails, with the right advice, when the server or start's restart is wrong. A stand-in for mcpo serves
# made-up answers on a free loopback port, so they download and install nothing.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '',
    Justification = 'Pester shares BeforeAll variables with the It blocks.')]
param()

BeforeDiscovery {
    # Pester builds -ForEach data here, before BeforeAll runs.
    $discoveredTools = @((Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot '..\config\defaults.psd1')).Files.AllowedTools)
    # The same list as $readOnlyTools below.
    $discoveredReadOnly = @($discoveredTools) + @('read_file', 'read_multiple_files', 'read_media_file', 'directory_tree', 'list_directory_with_sizes')
}

BeforeAll {
    # Refuses the run unless run-checks.ps1 gave it scratch folders.
    . (Join-Path $PSScriptRoot 'TestScratch.ps1')
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $liveScript = Join-Path $repoRoot 'ci\files-server-live.ps1'
    Import-Module (Join-Path $repoRoot 'src\LocalAI.psm1') -Force
    . $liveScript

    $defaults = Get-LocalAISettings -DefaultsPath (Join-Path $repoRoot 'config\defaults.psd1')
    $allowedTools = @($defaults.Files.AllowedTools)
    $serverVersion = $defaults.Files.ServerVersion
    # What server-filesystem offers with --read-only alone: the allowed tools and the five read tools DisabledTools hides.
    $readOnlyTools = @($allowedTools) + @('read_file', 'read_multiple_files', 'read_media_file', 'directory_tree', 'list_directory_with_sizes')
}

Describe 'Get-LiveNodePath' {
    BeforeEach {
        $cache = Join-Path $TestDrive ('cache-' + [guid]::NewGuid().ToString('N'))
        function Add-CachedNode([string]$Version, [switch]$NoNpm) {
            $folder = Join-Path $cache "node\$Version\x64"
            $null = New-Item -ItemType Directory -Path (Join-Path $folder 'node_modules\npm\bin') -Force
            Set-Content -LiteralPath (Join-Path $folder 'node.exe') -Value ''
            if (-not $NoNpm) { Set-Content -LiteralPath (Join-Path $folder 'node_modules\npm\bin\npm-cli.js') -Value '' }
        }
    }

    It 'takes the newest Node.js of at least 24, comparing versions as numbers' {
        '22.11.0', '24.9.0', '24.22.3' | ForEach-Object { Add-CachedNode $_ }
        Get-LiveNodePath -ToolCache $cache | Should -Be (Join-Path $cache 'node\24.22.3\x64\node.exe')
    }

    It 'skips a version that has no npm beside it' {
        Add-CachedNode '24.9.0'
        Add-CachedNode '24.22.3' -NoNpm
        Get-LiveNodePath -ToolCache $cache | Should -Be (Join-Path $cache 'node\24.9.0\x64\node.exe')
    }

    It 'fails naming what it found when no version is new enough' {
        Add-CachedNode '22.11.0'
        { Get-LiveNodePath -ToolCache $cache } | Should -Throw -ExpectedMessage '*22.11.0*'
    }

    It 'fails when the tool cache holds no Node.js' {
        { Get-LiveNodePath -ToolCache $cache } | Should -Throw -ExpectedMessage '*none*'
    }
}

Describe 'Get-LiveFailureText' {
    It 'tells a failed download to re-run the job' {
        Get-LiveFailureText -Kind 'Download' -Message 'uv failed.' | Should -Match 'Re-run the failed job'
    }

    It 'names the pins as the next place to look when a re-run fails the same way' {
        Get-LiveFailureText -Kind 'Download' -Message 'uv failed.' | Should -Match 'if it fails the same way, look at the pins'
    }

    It 'sends a real difference to the upgrade, not to a re-run' {
        $text = Get-LiveFailureText -Kind 'Difference' -Message 'mcpo serves write_file.'
        $text | Should -Match 'write_file'
        $text | Should -Match 'version change'
        $text | Should -Not -Match 'Re-run'
    }

    It 'sends a failed restart to the start and stop code' {
        $text = Get-LiveFailureText -Kind 'Restart' -Message 'start did not restart mcpo.'
        $text | Should -Match '^LIVE CHECK: the restart after a settings change failed\. start did not restart mcpo\.'
        $text | Should -Match 'start and stop code'
    }

    It 'sends a stop that fails during the check to the stop code, or to a re-run' {
        $text = Get-LiveFailureText -Kind 'Stop' -Message 'mcpo could not be stopped.'
        $text | Should -Match 'mcpo could not be stopped\.'
        $text | Should -Match 'stop code'
        $text | Should -Match 're-run'
    }

    It 'sends a read-only flag that withholds too much or too little to the version change and the expected list' {
        $text = Get-LiveFailureText -Kind 'ReadOnly' -Message 'mcpo serves /write_file.'
        $text | Should -Match '/write_file'
        $text | Should -Match 'version change'
        $text | Should -Match 'Get-LiveReadOnlyTool'
    }

    It 'does not call a failed setup step a difference in the files server' {
        $text = Get-LiveFailureText -Kind 'Setup' -Message 'Drive C: has 0.1 GB free.'
        $text | Should -Match 'Drive C:'
        $text | Should -Not -Match 'differs'
        $text | Should -Not -Match 'version change'
    }
}

Describe 'Invoke-LiveDownload' {
    It 'tries a failed download again and then names it' {
        $script:tries = 0
        $failure = { Invoke-LiveDownload -What 'Installing mcpo' -DelaySeconds 0 -Action { $script:tries++; throw "'uv tool install mcpo' failed with exit code 2." } } |
            Should -Throw -ExpectedMessage 'Installing mcpo failed 3 times*' -PassThru
        $failure.Exception.Data['LiveKind'] | Should -Be 'Download'
        $script:tries | Should -Be 3
    }

    It 'stops at once when tar cannot unpack an archive' {
        $script:tries = 0
        $failure = { Invoke-LiveDownload -What 'Downloading Node.js' -DelaySeconds 0 -Action { $script:tries++; throw "'tar -x -f node.tar.gz -C staging' failed with exit code 2." } } |
            Should -Throw -ExpectedMessage "'tar -x*" -PassThru
        $failure.Exception.Data['LiveKind'] | Should -Be 'Setup'
        $script:tries | Should -Be 1
    }
}

Describe 'Invoke-LiveCheck against a stand-in for mcpo' -Tag 'Windows' {
    BeforeAll {
        # A compiled stand-in, since a PowerShell one costs seconds per start on a CI runner. It answers with
        # spec.json from its folder, or spec-open.json when mcpo.json hides no tool, and follows mode.txt. It adds
        # its port and PID to started.txt.
        # Like the real server, it lists the folder that the mcpo.json named by --config gives, then those in
        # extra.txt; in mode KeepFolder it lists the folder of its first start instead, as an mcpo that kept its old
        # settings would.
        $standInDir = Join-Path $TestDrive 'stand-in'
        $null = New-Item -ItemType Directory -Path $standInDir
        $standIn = Join-Path $standInDir 'mcpo.exe'
        Add-Type -OutputType ConsoleApplication -OutputAssembly $standIn -ReferencedAssemblies 'System.Web.Extensions' -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Web.Script.Serialization;

public static class McpoStandIn {
    public static int Main(string[] args) {
        int port = 0;
        string config = null;
        for (int i = 0; i + 1 < args.Length; i++) {
            if (args[i] == "--port") { port = int.Parse(args[i + 1]); }
            if (args[i] == "--config") { config = args[i + 1]; }
        }
        string folder = AppDomain.CurrentDomain.BaseDirectory;
        string started = Path.Combine(folder, "started.txt");
        File.AppendAllText(started, port + " " + System.Diagnostics.Process.GetCurrentProcess().Id + Environment.NewLine);
        string mode = File.ReadAllText(Path.Combine(folder, "mode.txt")).Trim();
        JavaScriptSerializer json = new JavaScriptSerializer();
        Dictionary<string, object> servers = (Dictionary<string, object>)((Dictionary<string, object>)json.DeserializeObject(File.ReadAllText(config)))["mcpServers"];
        Dictionary<string, object> files = (Dictionary<string, object>)servers["files"];
        object[] serverArgs = (object[])files["args"];
        string root = (string)serverArgs[serverArgs.Length - 1];
        int hidden = files.ContainsKey("disabledTools") ? ((object[])files["disabledTools"]).Length : 0;
        string roots = Path.Combine(folder, "folders.txt");
        File.AppendAllText(roots, root + Environment.NewLine);
        if (mode == "KeepFolder") { root = File.ReadAllLines(roots)[0]; }
        List<string> lines = new List<string>();
        lines.Add("Allowed directories:");
        lines.Add(root);
        foreach (string extra in File.ReadAllLines(Path.Combine(folder, "extra.txt"))) { if (extra.Trim().Length > 0) { lines.Add(extra); } }
        byte[] spec = File.ReadAllBytes(Path.Combine(folder, hidden == 0 ? "spec-open.json" : "spec.json"));
        byte[] listed = Encoding.UTF8.GetBytes(json.Serialize(string.Join("\n", lines.ToArray())));
        TcpListener listener = new TcpListener(IPAddress.Loopback, port);
        listener.Start();
        while (true) {
            using (TcpClient client = listener.AcceptTcpClient()) {
                try { Answer(client.GetStream(), spec, listed); } catch (IOException) { }
            }
        }
    }

    static void Answer(NetworkStream stream, byte[] spec, byte[] listed) {
        StreamReader reader = new StreamReader(stream, Encoding.ASCII);
        string first = reader.ReadLine();
        int length = 0;
        bool expect = false;
        string line;
        while (!string.IsNullOrEmpty(line = reader.ReadLine())) {
            if (line.StartsWith("Content-Length:", StringComparison.OrdinalIgnoreCase)) { length = int.Parse(line.Substring(15).Trim()); }
            if (line.StartsWith("Expect:", StringComparison.OrdinalIgnoreCase)) { expect = true; }
        }
        if (expect) {
            byte[] go = Encoding.ASCII.GetBytes("HTTP/1.1 100 Continue\r\n\r\n");
            stream.Write(go, 0, go.Length);
        }
        char[] body = new char[length];
        for (int read = 0, got = 1; read < length && got > 0; read += got) { got = reader.Read(body, read, length - read); }
        byte[] answer = first.Contains("openapi.json") ? spec : listed;
        byte[] head = Encoding.ASCII.GetBytes("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: " + answer.Length + "\r\nConnection: close\r\n\r\n");
        stream.Write(head, 0, head.Length);
        stream.Write(answer, 0, answer.Length);
        stream.Flush();
    }
}
'@

        # Run the live check against the stand-in with the answer $Change makes from the correct one.
        # Returns @{ Code; Said; Last; Work; Started (one 'port PID' line per start) }.
        function Invoke-StandInCheck {
            param([hashtable]$Change = @{})
            $answer = @{ Version = $serverVersion; Tools = $allowedTools; OpenTools = $readOnlyTools; ExtraFolders = @(); Mode = 'Serve' }
            foreach ($key in $Change.Keys) { $answer[$key] = $Change[$key] }
            $work = Join-Path $TestDrive ('work-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
            foreach ($file in @{ 'spec.json' = $answer.Tools; 'spec-open.json' = $answer.OpenTools }.GetEnumerator()) {
                $routes = @{}
                foreach ($tool in $file.Value) { $routes["/$tool"] = @{ post = @{ operationId = $tool } } }
                $spec = ConvertTo-Json -Depth 6 -InputObject @{ openapi = '3.1.0'; info = @{ title = 'secure-filesystem-server'; version = $answer.Version }; paths = $routes }
                [IO.File]::WriteAllText((Join-Path $standInDir $file.Key), $spec)
            }
            [IO.File]::WriteAllText((Join-Path $standInDir 'extra.txt'), (@($answer.ExtraFolders) -join "`r`n"))
            [IO.File]::WriteAllText((Join-Path $standInDir 'mode.txt'), $answer.Mode)
            $startedFile = Join-Path $standInDir 'started.txt'
            Remove-Item -LiteralPath $startedFile, (Join-Path $standInDir 'folders.txt') -Force -ErrorAction SilentlyContinue
            $script:said = New-Object System.Collections.Generic.List[string]
            Mock Write-Host { $script:said.Add([string]$Object) }
            $code = Invoke-LiveCheck -RepoRoot $repoRoot -WorkRoot $work -ToolCache 'unused' -StartTimeoutSeconds 30 -StopTimeoutSeconds 10
            return @{
                Code    = $code
                Said    = ($script:said -join "`n")
                Last    = $script:said[$script:said.Count - 1]
                Work    = $work
                Started = @(if (Test-Path -LiteralPath $startedFile) { Get-Content -LiteralPath $startedFile })
            }
        }

        # $true when no stand-in of the 'port PID' lines $Started still runs within 5 s: one that taskkill just ended can still be exiting,
        # which Get-Process sees but the check's own process listing no longer does. A PID Windows gave to another program counts as gone.
        function Test-StandInGone([string[]]$Started) {
            foreach ($line in $Started) {
                $running = Get-Process -Id ([int]($line -split ' ')[1]) -ErrorAction SilentlyContinue
                if ($running -and $running.Path -eq $standIn -and -not $running.WaitForExit(5000)) { return $false }
            }
            return $true
        }
    }

    BeforeEach {
        Mock Install-LiveUv { $TestDrive }
        Mock Get-LiveNodePath { 'X:\node\node.exe' }
        Mock Install-Mcpo { @{ Version = '0.0.20'; Path = $standIn; Python = '3.12.0'; ToolDir = 'X:\tools' } }
        Mock Install-FilesServerPackage { @{ Script = 'X:\server\dist\index.js'; LockSha256 = 'ab'; Node = '24.22.3' } }
    }

    AfterEach {
        # A failed test must not leave a stand-in that holds the test drive.
        Get-Process -Name 'mcpo' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $standIn } | Stop-Process -Force -ErrorAction SilentlyContinue
    }

    It 'fails naming <Name>, and cleans up' -Tag 'Windows' -ForEach @(
        @{ Name = 'an extra tool'; Change = @{ Tools = @($discoveredTools) + 'write_file' }; Expected = "/search_files, /write_file', not '" }
        @{ Name = 'a missing tool'; Change = @{ Tools = @($discoveredTools | Where-Object { $_ -ne 'search_files' }) }; Expected = "routes '[^']*/read_text_file', not '.*/search_files" }
        @{ Name = 'a second folder'; Change = @{ ExtraFolders = @('D:\Second-Folder') }; Expected = 'Second-Folder' }
        @{ Name = 'a wrong version'; Change = @{ Version = '9.9.9' }; Expected = '9\.9\.9' }
    ) {
        $run = Invoke-StandInCheck -Change $Change
        $run.Code | Should -Be 1
        $run.Said | Should -Match $Expected
        $run.Said | Should -Match 'version change'
        $run.Started.Count | Should -Be 1 -Because 'a failed check is not tried again'
        Test-StandInGone $run.Started | Should -BeTrue
        Test-Path -LiteralPath $run.Work | Should -BeFalse
    }

    Context 'the restart after a settings change' {
        It 'fails naming the restart when start reuses mcpo, as it does when the second mcpo.json is the first' -Tag 'Windows' {
            $script:configs = 0
            Mock New-McpoConfig {
                $script:configs++
                if ($script:configs -eq 1) {
                    $given = @{ Settings = $Settings; Path = $Path; NodePath = $NodePath; ServerScript = $ServerScript }
                    $script:firstEntry = & (Get-Module LocalAI) { param($Given) New-McpoConfig @Given } $given
                }
                $script:firstEntry
            }
            $run = Invoke-StandInCheck
            $run.Code | Should -Be 1
            $run.Last | Should -Match '^LIVE CHECK: the restart after a settings change failed\.'
            $run.Last | Should -Match 'did not restart mcpo'
            $run.Started.Count | Should -Be 1
            Test-StandInGone $run.Started | Should -BeTrue
            Test-Path -LiteralPath $run.Work | Should -BeFalse
        }

        It 'fails naming only the missing restart when start reuses mcpo for unchanged settings' -Tag 'Windows' {
            # As Get-LiveSetting, but the restart's second folder becomes the first again.
            Mock Get-LiveSetting {
                $null = [IO.Directory]::CreateDirectory($Paths.Root)
                $first = ($Root -replace 'root2$', 'root') -replace "'", "''"
                [IO.File]::WriteAllText($Paths.Settings, "@{ Files = @{ Root = '$first' }; Ports = @{ Files = $Port } }")
                Get-LocalAISettings -DefaultsPath (Join-Path $repoRoot 'config\defaults.psd1') -UserPath $Paths.Settings
            }
            $run = Invoke-StandInCheck
            $run.Code | Should -Be 1
            $run.Last | Should -BeExactly ("LIVE CHECK: the restart after a settings change failed. start did not restart mcpo, although Files.Root changed; it " +
                'reused the running one. Look at the start and stop code in this pull request.')
            $run.Started.Count | Should -Be 1
            Test-StandInGone $run.Started | Should -BeTrue
            Test-Path -LiteralPath $run.Work | Should -BeFalse
        }

        It 'fails naming the restart when the old mcpo does not stop' -Tag 'Windows' {
            Mock -ModuleName LocalAI Stop-LocalAIService { 'failed' }
            $run = Invoke-StandInCheck
            $run.Code | Should -Be 1
            $run.Last | Should -Match '^LIVE CHECK: the restart after a settings change failed\.'
            $run.Last | Should -Match 'mcpo did not stop for its restart'
            $run.Started.Count | Should -Be 1
            Test-StandInGone $run.Started | Should -BeTrue
            Test-Path -LiteralPath $run.Work | Should -BeFalse
        }

        It 'fails when the stop for the restart says in red that it failed, although a second try worked' -Tag 'Windows' {
            $script:moduleStops = 0
            Mock -ModuleName LocalAI Stop-LocalAIService {
                $script:moduleStops++
                if ($script:moduleStops -gt 1) { return 'stale' }
                $null = & taskkill.exe /PID $Record.Pid /T /F 2>&1
                Wait-Process -Id $Record.Pid -Timeout 5 -ErrorAction SilentlyContinue
                # In the module, where this test's own stand-in for Write-Host does not reach, as for the real stop.
                & (Get-Module LocalAI) { Write-Host 'Files (PID 1) still runs, or port 1 is still held, 10 s after taskkill.' -ForegroundColor Red }
                'failed'
            }
            $run = Invoke-StandInCheck
            $run.Code | Should -Be 1
            $run.Last | Should -Match '^LIVE CHECK: the restart after a settings change failed\.'
            $run.Last | Should -Match 'said in red: Files \(PID 1\) still runs'
            Test-StandInGone $run.Started | Should -BeTrue
            Test-Path -LiteralPath $run.Work | Should -BeFalse
        }

        It 'fails when the new mcpo still lists the old folder' -Tag 'Windows' {
            $run = Invoke-StandInCheck -Change @{ Mode = 'KeepFolder' }
            $run.Code | Should -Be 1
            $run.Last | Should -Match '^LIVE CHECK: the restart after a settings change failed\.'
            $run.Last | Should -Match "folders '[^']*\\root', not Files\.Root [^ ]*\\root2 alone"
            $run.Started.Count | Should -Be 2
            Test-StandInGone $run.Started | Should -BeTrue
            Test-Path -LiteralPath $run.Work | Should -BeFalse
        }

        It 'fails when the old mcpo still runs after a restart that start reported' -Tag 'Windows' {
            Mock Test-RecordedProcess { $true }
            $run = Invoke-StandInCheck
            $run.Code | Should -Be 1
            $run.Last | Should -Match '^LIVE CHECK: the restart after a settings change failed\.'
            $run.Last | Should -Match 'The old mcpo \(PID \d+\) still runs'
            Test-StandInGone $run.Started | Should -BeTrue
            Test-Path -LiteralPath $run.Work | Should -BeFalse
        }
    }

    Context 'the read-only flag alone' {
        It 'fails naming <Name>, and cleans up' -Tag 'Windows' -ForEach @(
            @{ Name = 'a write tool'; Change = @{ OpenTools = @($discoveredReadOnly) + 'write_file' }; Expected = '/write_file' }
            @{ Name = 'a tool it does not know'; Change = @{ OpenTools = @($discoveredReadOnly) + 'zip_files' }; Expected = '/zip_files' }
            @{ Name = 'a missing read tool'; Change = @{ OpenTools = @($discoveredReadOnly | Where-Object { $_ -ne 'directory_tree' }) }; Expected = "not '/directory_tree" }
        ) {
            $run = Invoke-StandInCheck -Change $Change
            $run.Code | Should -Be 1
            $run.Last | Should -Match '^LIVE CHECK: with --read-only alone and no hidden tools'
            $run.Last | Should -Match $Expected
            $run.Started.Count | Should -Be 3
            Test-StandInGone $run.Started | Should -BeTrue
            Test-Path -LiteralPath $run.Work | Should -BeFalse
        }
    }
}

Describe 'files-server-live.ps1 outside CI' {
    It 'exits 2 and installs nothing' {
        $saved = $env:GITHUB_ACTIONS
        try {
            $env:GITHUB_ACTIONS = $null
            $shell = if ($IsLinux) { Join-Path $PSHOME 'pwsh' } else { 'powershell.exe' }
            $null = & $shell -NoProfile -ExecutionPolicy Bypass -File $liveScript 2>&1
            $LASTEXITCODE | Should -Be 2
        } finally {
            $env:GITHUB_ACTIONS = $saved
        }
    }
}

Describe 'Invoke-LiveCheck on Linux against the stand-ins for mcpo and node' -Tag 'Linux' {
    BeforeEach {
        # The stand-ins of tests/fakes, where the launcher's downloads would put them, and the files server's script, whose package.json
        # names the pinned version as the real one does.
        $standIns = Join-Path $TestDrive ('stand-ins-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        $server = Join-Path $standIns 'server'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $server 'dist'), (Join-Path $standIns 'uv-bin')
        [IO.File]::WriteAllText((Join-Path $server 'package.json'), "{ `"version`": `"$serverVersion`" }")
        [IO.File]::WriteAllText((Join-Path $server 'dist/index.js'), "// The files server's stand-in.`n")
        foreach ($name in 'mcpo', 'node') {
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot "fakes/$name") -Destination (Join-Path $standIns $name)
            & chmod +x (Join-Path $standIns $name)
        }
        Mock Install-LiveTool { if ($Name -eq 'Node') { @{ Program = (Join-Path $standIns 'node') } } else { @{ Bin = (Join-Path $standIns 'uv-bin') } } }
        Mock Install-Mcpo { @{ Version = '0.0.20'; Path = (Join-Path $standIns 'mcpo'); Python = '3.12.0'; ToolDir = (Join-Path $standIns 'uv-tools') } }
        Mock Install-FilesServerPackage { @{ Script = (Join-Path $server 'dist/index.js'); LockSha256 = 'ab'; Node = '24.24.0' } }
        $script:said = New-Object System.Collections.Generic.List[string]
        Mock Write-Host { $script:said.Add([string]$Object) }
    }

    It 'passes, restarts mcpo for a new folder, and leaves no process and no folder behind' {
        $work = Join-Path $TestDrive ('work-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        $pathBefore = $env:PATH
        $code = Invoke-LiveCheck -RepoRoot $repoRoot -WorkRoot $work -StartTimeoutSeconds 30 -StopTimeoutSeconds 10
        $script:said[$script:said.Count - 1] | Should -BeLike 'LIVE CHECK: passed. mcpo serves server-filesystem*start restarted it for a new folder*'
        $code | Should -Be 0
        Should -Invoke Install-LiveTool -Times 2 -Exactly
        Test-Path -LiteralPath $work | Should -BeFalse
        $env:PATH | Should -BeExactly $pathBefore
        @(Get-Process | Where-Object { "$($_.Path) $($_.CommandLine)".Contains($standIns) }) | Should -BeNullOrEmpty
    }
}

Describe 'ci\test.ps1' {
    BeforeAll {
        # A copy of ci\test.ps1 with cmd stand-ins for powershell and python, which start in milliseconds. Each
        # writes what it was asked to run to calls.txt and exits with the code in its STAND_IN_ variable.
        $stage = Join-Path $TestDrive 'stage'
        $bin = Join-Path $TestDrive 'stage-bin'
        $calls = Join-Path $TestDrive 'stage-calls.txt'
        foreach ($folder in (Join-Path $stage 'ci'), (Join-Path $stage 'tests'), $bin) { $null = New-Item -ItemType Directory -Path $folder }
        Copy-Item -LiteralPath (Join-Path $repoRoot 'ci\test.ps1') -Destination (Join-Path $stage 'ci\test.ps1')
        Set-Content -LiteralPath (Join-Path $stage 'tests\requirements.txt') -Value ''
        Set-Content -LiteralPath (Join-Path $bin 'powershell.cmd') -Encoding Ascii -Value @"
@echo %~n5>>"$calls"
@if "%~n5"=="run-checks" exit /b %STAND_IN_PESTER%
@exit /b %STAND_IN_LIVE%
"@
        Set-Content -LiteralPath (Join-Path $bin 'python.cmd') -Encoding Ascii -Value @"
@echo python>>"$calls"
@if "%2"=="pip" exit /b 0
@exit /b %STAND_IN_UNITTEST%
"@

        # Run the copy with GITHUB_ACTIONS set to $Actions. Returns @{ Code; Calls }.
        function Invoke-TestStage {
            param([string]$Actions, [int]$Pester = 0, [int]$Unittest = 0, [int]$Live = 0)
            $savedActions = $env:GITHUB_ACTIONS
            $savedPath = $env:Path
            Remove-Item -LiteralPath $calls -Force -ErrorAction SilentlyContinue
            try {
                $env:GITHUB_ACTIONS = $Actions
                $env:STAND_IN_PESTER = $Pester
                $env:STAND_IN_UNITTEST = $Unittest
                $env:STAND_IN_LIVE = $Live
                $real = Join-Path $PSHOME 'powershell.exe'
                $env:Path = "$bin;$env:Path"
                $null = & $real -NoProfile -ExecutionPolicy Bypass -File (Join-Path $stage 'ci\test.ps1') 2>&1
                $code = $LASTEXITCODE
            } finally {
                $env:GITHUB_ACTIONS = $savedActions
                $env:Path = $savedPath
                $env:STAND_IN_PESTER = $null
                $env:STAND_IN_UNITTEST = $null
                $env:STAND_IN_LIVE = $null
            }
            return @{ Code = $code; Calls = @(if (Test-Path -LiteralPath $calls) { Get-Content -LiteralPath $calls }) }
        }
    }

    It 'does not run the live check on a PC' -Tag 'Windows' {
        $run = Invoke-TestStage -Actions ''
        $run.Code | Should -Be 0
        $run.Calls | Should -Contain 'run-checks'
        $run.Calls | Should -Not -Contain 'files-server-live'
    }

    It 'runs it last on a CI runner and exits with its code' -Tag 'Windows' {
        $run = Invoke-TestStage -Actions 'true' -Live 5
        $run.Code | Should -Be 5
        $run.Calls[-1] | Should -Be 'files-server-live'
    }

    It 'does not run it after a failed Pester run' -Tag 'Windows' {
        $run = Invoke-TestStage -Actions 'true' -Pester 1
        $run.Code | Should -Be 1
        $run.Calls | Should -Not -Contain 'files-server-live'
    }

    It 'does not run it after failed image gate tests' -Tag 'Windows' {
        $run = Invoke-TestStage -Actions 'true' -Unittest 4
        $run.Code | Should -Be 4
        $run.Calls | Should -Not -Contain 'files-server-live'
    }
}

Describe 'tests\requirements-live.txt' {
    It 'pins uv alone, to one exact version with a SHA-256 hash' {
        $text = [IO.File]::ReadAllText((Join-Path $repoRoot 'tests\requirements-live.txt'))
        # Dependabot may write further hashes on continuation lines.
        $joined = $text -replace '\\\r?\n', ' '
        $lines = @($joined -split '\r?\n' | Where-Object { $_.Trim() -and -not $_.TrimStart().StartsWith('#') })
        $lines.Count | Should -Be 1
        $lines[0] | Should -Match '^uv==\d+\.\d+\.\d+\s+--hash=sha256:[0-9a-f]{64}(\s+--hash=sha256:[0-9a-f]{64})*\s*$'
    }
}
