# -------------------------------------------------------
#                 LOCAL AI MODULE TESTS: LINUX
# -------------------------------------------------------
#
# Pester 6 tests for src\LocalAI.psm1 on Linux: the /proc readers that stand in for CIM and
# Get-NetTCPConnection, services started with setsid and stopped by process group, the uv and Ollama
# downloads, and install, start, status and stop through the verbs. The real processes are python3
# and the stand-ins in tests\fakes, which answer as Ollama and Open WebUI do and download nothing;
# every file goes to TestDrive:. The parsers, the texts, Invoke-Native and a service's environment
# run on Windows too. tests\LocalAI.TestSetup.ps1 imports the module and holds the shared helpers.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '',
    Justification = 'Pester shares BeforeAll and BeforeEach variables with the It blocks.')]
param()

BeforeAll {
    . (Join-Path $PSScriptRoot 'LocalAI.TestSetup.ps1')

    # Remove the symlink $Path itself, never what it leads to, when it is there: Pester's cleanup of TestDrive would follow it.
    function Invoke-TestLinkRemoval([string]$Path) {
        $link = New-Object IO.FileInfo -ArgumentList $Path
        if ($link.LinkTarget) { $link.Delete() }
    }

    # Return a TCP port on 127.0.0.1 that nothing listens on right now.
    function Get-FreeTestPort {
        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
        $listener.Start()
        try { return ([Net.IPEndPoint]$listener.LocalEndpoint).Port } finally { $listener.Stop() }
    }

    # Return a service table for Start-LocalAIService that runs python3 with $Arguments in a folder of TestDrive:.
    function Get-PythonServiceTable([string]$Name, [string[]]$Arguments, [int]$Port = 0) {
        $folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        return @{
            Name = $Name; FilePath = (Get-Command -Name 'python3' -CommandType Application)[0].Source; ArgumentList = $Arguments
            WorkingDirectory = Join-Path $folder 'work'; Environment = @{ LOCAL_AI_TEST = 'set' }; Port = $Port
            OutLog = Join-Path $folder 'logs/out.log'; ErrLog = Join-Path $folder 'logs/err.log'
        }
    }

    # End every process, other than this one, that runs in a folder below $Under or names a path below it in its command line, as a
    # stand-in a test started does, and return each one's PID and command line. A test that leaves one running fails on what this returns.
    function Invoke-TestProcessSweep([string]$Under) {
        $prefix = $Under.TrimEnd('/') + '/'
        foreach ($folder in [IO.Directory]::GetDirectories('/proc')) {
            $name = [IO.Path]::GetFileName($folder)
            if ($name -notmatch '^\d+\z' -or [int]$name -eq $PID) { continue }
            $cwd = $null
            try { $cwd = [IO.FileInfo]::new("$folder/cwd").LinkTarget } catch { $cwd = $null }
            $arguments = @()
            try { $arguments = @([IO.File]::ReadAllText("$folder/cmdline").Split([char]0, [StringSplitOptions]::RemoveEmptyEntries)) } catch { continue }
            $inside = ($cwd -and ("$cwd/".StartsWith($prefix, [StringComparison]::Ordinal))) -or
                @($arguments | Where-Object { $_.StartsWith($prefix, [StringComparison]::Ordinal) }).Count -gt 0
            if (-not $inside) { continue }
            try { [Diagnostics.Process]::GetProcessById([int]$name).Kill($true) } catch { $null = $_ }
            "PID $name`: $($arguments -join ' ')"
        }
    }

    # Wait up to 10 s for $Port on 127.0.0.1 to take connections; throws when it does not.
    function Wait-TestPort([int]$Port) {
        $timer = [Diagnostics.Stopwatch]::StartNew()
        while ($timer.Elapsed.TotalSeconds -lt 10) {
            $client = [Net.Sockets.TcpClient]::new()
            try {
                $client.Connect('127.0.0.1', $Port)
                return
            } catch {
                Start-Sleep -Milliseconds 100
            } finally {
                $client.Dispose()
            }
        }
        throw "Nothing listens on port $Port after 10 s."
    }
}

Describe 'The /proc/net/tcp readers' {
    It 'reads <Text> as <Address> port <Port>' -ForEach @(
        @{ Text = '0100007F:1F90'; Address = '127.0.0.1'; Port = 8080 }
        @{ Text = '00000000:2CA2'; Address = '0.0.0.0'; Port = 11426 }
        @{ Text = '00000000000000000000000001000000:1F90'; Address = '::1'; Port = 8080 }
        @{ Text = '0000000000000000FFFF00000100007F:0050'; Address = '::ffff:127.0.0.1'; Port = 80 }
    ) {
        $read = Invoke-ModuleFunction 'ConvertFrom-LinuxSocketAddress' @{ Text = $Text }
        $read.Address | Should -BeExactly $Address
        $read.Port | Should -Be $Port
    }

    It 'reads each socket of a table with its state and inode, skipping the heading' {
        $lines = @(
            '  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode'
            '   0: 0100007F:2CA2 00000000:0000 0A 00000000:00000000 00:00000000 00000000  1000        0 41234 1 0000000000000000 100 0 0 10 0'
            '   1: 0100007F:B5A6 0100007F:2CA2 01 00000000:00000000 00:00000000 00000000  1000        0 41299 1 0000000000000000 20 4 30 10 -1'
            '   2: 0100007F:B5A8 0100007F:2CA2 06 00000000:00000000 03:00000F2C 00000000     0        0 0 3 0000000000000000'
        )
        $sockets = @(Invoke-ModuleFunction 'ConvertFrom-LinuxTcpTable' @{ Lines = $lines })
        $sockets.Count | Should -Be 3
        $sockets[0].State | Should -Be 'Listen'
        $sockets[0].LocalPort | Should -Be 11426
        $sockets[0].Inode | Should -Be 41234
        $sockets[1].State | Should -Be 'Established'
        $sockets[1].RemoteAddress | Should -BeExactly '127.0.0.1'
        $sockets[1].RemotePort | Should -Be 11426
        $sockets[2].State | Should -Be 'Other'
    }
}

Describe 'Linux processes, sockets and services' -Tag 'Linux' {
    AfterAll {
        # Every service these tests start runs below TestDrive:, and each test stops its own.
        @(Invoke-TestProcessSweep -Under $TestDrive) | Should -BeNullOrEmpty -Because 'no test may leave a process running'
    }

    It 'finds the socket this process listens on, with this process as its owner' {
        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
        $listener.Start()
        try {
            $port = ([Net.IPEndPoint]$listener.LocalEndpoint).Port
            $found = @(Invoke-ModuleFunction 'Get-TcpListener' @{ Port = $port })
            $found.Count | Should -Be 1
            $found[0].LocalAddress | Should -BeExactly '127.0.0.1'
            $found[0].OwningProcess | Should -Be $PID
            $owner = Invoke-ModuleFunction 'Get-PortOwner' @{ Port = $port }
            $owner.Id | Should -Be $PID
            # A listener record keeps the kernel's start time, as a service record does.
            $owner.LinuxStart | Should -BeExactly (Invoke-ModuleFunction 'Get-LinuxProcessInfo' @{ Id = $PID }).Start
            Invoke-ModuleFunction 'Test-LoopbackListener' @{ Port = $port; Name = 'Test' } 6>$null | Should -BeTrue
            # Without the owner scan the socket is the same, with no owner named.
            $bare = @(Invoke-ModuleFunction 'Get-LinuxTcpConnection' @{ State = 'Listen'; LocalPort = $port; NoOwner = $true })
            $bare.Count | Should -Be 1
            $bare[0].LocalAddress | Should -BeExactly '127.0.0.1'
            $bare[0].OwningProcess | Should -BeNullOrEmpty
            Invoke-ModuleFunction 'Get-ListenerAddress' @{ Port = $port } | Should -BeExactly '127.0.0.1'
        } finally {
            $listener.Stop()
        }
        @(Invoke-ModuleFunction 'Get-TcpListener' @{ Port = $port }).Count | Should -Be 0
    }

    It 'returns no address when nothing listens, also when the socket reader hands back $null' {
        # Windows PowerShell 5.1 makes an empty result $null; a $null must not come out as an empty address.
        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
        $listener.Start()
        $port = ([Net.IPEndPoint]$listener.LocalEndpoint).Port
        $listener.Stop()
        @(Invoke-ModuleFunction 'Get-ListenerAddress' @{ Port = $port }).Count | Should -Be 0
        Mock Get-LinuxTcpConnection -ModuleName LocalAI -MockWith { $null }
        @(Invoke-ModuleFunction 'Get-ListenerAddress' @{ Port = $port }).Count | Should -Be 0
    }

    It 'starts a service in a session of its own with its variables, recognises it, sees its clients and stops it' {
        $port = Get-FreeTestPort
        $service = Get-PythonServiceTable -Name 'Probe' -Arguments @('-m', 'http.server', '--bind', '127.0.0.1', [string]$port) -Port $port
        $record = Invoke-ModuleFunction 'Start-LocalAIService' @{ Service = $service }
        try {
            Wait-TestPort -Port $port
            $record.Path | Should -BeExactly $service.FilePath
            Invoke-ModuleFunction 'Get-RecordedProcessState' @{ Record = $record } | Should -Be 'match'
            $info = Invoke-ModuleFunction 'Get-LinuxProcessInfo' @{ Id = $record.Pid }
            $info.Group | Should -Be $record.Pid
            $info.Arguments | Should -Contain 'http.server'
            ([IO.File]::ReadAllText("/proc/$($record.Pid)/environ") -split "`0") | Should -Contain 'LOCAL_AI_TEST=set'
            (Invoke-ModuleFunction 'Get-PortOwner' @{ Port = $port }).Id | Should -Be $record.Pid
            $client = [Net.Sockets.TcpClient]::new('127.0.0.1', $port)
            try {
                @(Invoke-ModuleFunction 'Get-LoopbackClient' @{ Port = $port }).Id | Should -Contain $PID
            } finally {
                $client.Dispose()
            }
            # The wall clock may move after the start, which moves StartTicks but not the kernel's start time.
            $record.LinuxStart | Should -Match '\A[0-9a-f-]{36}/\d+\z'
            $moved = $record.Clone()
            $moved.StartTicks = $record.StartTicks - [TimeSpan]::TicksPerMinute
            Invoke-ModuleFunction 'Get-RecordedProcessState' @{ Record = $moved } | Should -Be 'match'
            # A reused PID starts at another moment; a record without LinuxStart compares StartTicks instead.
            $reused = $record.Clone()
            $reused.LinuxStart = $record.LinuxStart -replace '/\d+\z', '/1'
            Invoke-ModuleFunction 'Get-RecordedProcessState' @{ Record = $reused } | Should -Be 'other'
            $moved.Remove('LinuxStart')
            Invoke-ModuleFunction 'Get-RecordedProcessState' @{ Record = $moved } | Should -Be 'other'
            $other = $record.Clone()
            $other.Path = '/usr/bin/other-program'
            Invoke-ModuleFunction 'Get-RecordedProcessState' @{ Record = $other } | Should -Be 'other'
        } finally {
            $result = Invoke-ModuleFunction 'Stop-LocalAIService' @{ Name = 'Probe'; Record = $record } 6>$null
        }
        $result | Should -Be 'stopped'
        Invoke-ModuleFunction 'Get-RecordedProcessState' @{ Record = $record } | Should -Be 'other'
        $record.Process.HasExited | Should -BeTrue
    }

    It 'sends SIGKILL to the whole group when SIGTERM does not end it' {
        $script = 'import signal, subprocess, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); ' +
            "subprocess.Popen(['sleep', '300']); time.sleep(300)"
        $record = Invoke-ModuleFunction 'Start-LocalAIService' @{ Service = (Get-PythonServiceTable -Name 'Stubborn' -Arguments @('-c', $script)) }
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $members = @()
        while ($members.Count -lt 2 -and $timer.Elapsed.TotalSeconds -lt 10) {
            Start-Sleep -Milliseconds 100
            $members = @(foreach ($folder in [IO.Directory]::GetDirectories('/proc')) {
                    $name = [IO.Path]::GetFileName($folder)
                    if ($name -match '^\d+\z') {
                        $info = Invoke-ModuleFunction 'Get-LinuxProcessInfo' @{ Id = [int]$name }
                        if ($info -and $info.Group -eq $record.Pid) { $info.Id }
                    }
                })
        }
        $members.Count | Should -Be 2
        $output = Invoke-ModuleFunction 'Stop-LocalAIService' @{ Name = 'Stubborn'; Record = $record; TimeoutSeconds = 1 } 6>&1
        $output[-1] | Should -Be 'stopped'
        ($output -join "`n") | Should -BeLike '*did not end within 1 s of SIGTERM, so stop sends SIGKILL*'
        Start-Sleep -Milliseconds 300
        foreach ($id in $members) { Test-Path -LiteralPath "/proc/$id" | Should -BeFalse }
    }

    It 'says in Linux terms that it cannot inspect a recorded process' {
        Mock Get-LiveRecord -ModuleName LocalAI -MockWith { @{ Match = @(); Unreadable = @(@{ Pid = 42 }) } }
        $output = Invoke-ModuleFunction 'Stop-LocalAIService' @{ Name = 'Probe'; Record = @{ Pid = 42; StartTicks = 1; Path = '/test-home/bin/probe'; Port = 0 } } 6>&1
        $output[-1] | Should -Be 'failed'
        ($output -join "`n") | Should -BeLike "*Probe (PID 42) still runs, but /proc does not show which program it is*as the user who started it.*"
    }

    It 'tells a child of a process from a process that started on its own' {
        $record = Invoke-ModuleFunction 'Start-LocalAIService' @{ Service = (Get-PythonServiceTable -Name 'Child' -Arguments @('-c', 'import time; time.sleep(300)')) }
        try {
            Invoke-ModuleFunction 'Test-ProcessDescendant' @{ ProcessId = $record.Pid; AncestorId = $PID } | Should -BeTrue
            Invoke-ModuleFunction 'Test-ProcessDescendant' @{ ProcessId = $PID; AncestorId = $record.Pid } | Should -BeFalse
        } finally {
            $null = Invoke-ModuleFunction 'Stop-LocalAIService' @{ Name = 'Child'; Record = $record } 6>$null
        }
    }

    It 'names the file system when it has too little free space, and passes when it has enough' {
        $path = Join-Path $TestDrive 'not/there/yet'
        { Invoke-ModuleFunction 'Test-FreeSpace' @{ Path = $path; RequiredBytes = 1PB } } |
            Should -Throw -ExpectedMessage "The file system at * has * GB free, but '$path' needs *"
        { Invoke-ModuleFunction 'Test-FreeSpace' @{ Path = $path; RequiredBytes = 1KB } } | Should -Not -Throw
    }

    It 'checks the file system a symlinked folder leads to' {
        # /proc is a file system of its own with no free space, so the check fails there and passes on TestDrive.
        # Pester's cleanup of TestDrive follows links, so the test removes its link itself.
        $link = Join-Path $TestDrive 'linked'
        $null = New-Item -ItemType SymbolicLink -Path $link -Target '/proc'
        try {
            $path = "$link/local-ai/tools"
            { Invoke-ModuleFunction 'Test-FreeSpace' @{ Path = $path; RequiredBytes = 1KB } } |
                Should -Throw -ExpectedMessage "The file system at /proc has 0.0 GB free, but '$path' needs *"
        } finally {
            Invoke-TestLinkRemoval -Path $link
        }
    }

    It 'follows each symlink in a path, relative, absolute and chained, and keeps the part that does not exist yet' {
        $real = Join-Path $TestDrive 'real'
        $null = New-Item -ItemType Directory -Path (Join-Path $real 'x'), (Join-Path $TestDrive 'a')
        $links = [ordered]@{
            (Join-Path $TestDrive 'a/relative') = '../real'
            (Join-Path $TestDrive 'absolute')   = Join-Path $TestDrive 'a/relative'
            (Join-Path $TestDrive 'loop1')      = Join-Path $TestDrive 'loop2'
            (Join-Path $TestDrive 'loop2')      = Join-Path $TestDrive 'loop1'
        }
        try {
            foreach ($link in $links.Keys) { $null = New-Item -ItemType SymbolicLink -Path $link -Target $links[$link] }
            $drive = Invoke-ModuleFunction 'Resolve-LinuxRealPath' @{ Path = "$TestDrive" }
            Invoke-ModuleFunction 'Resolve-LinuxRealPath' @{ Path = "$TestDrive/a/relative/x/new/deeper" } | Should -BeExactly "$drive/real/x/new/deeper"
            Invoke-ModuleFunction 'Resolve-LinuxRealPath' @{ Path = "$TestDrive/absolute/x" } | Should -BeExactly "$drive/real/x"
            Invoke-ModuleFunction 'Resolve-LinuxRealPath' @{ Path = "$TestDrive/a/relative/../a" } | Should -BeExactly "$drive/a"
            Invoke-ModuleFunction 'Resolve-LinuxRealPath' @{ Path = '/' } | Should -BeExactly '/'
            Invoke-ModuleFunction 'Resolve-LinuxRealPath' @{ Path = '/no/such/folder' } | Should -BeExactly '/no/such/folder'
            Invoke-ModuleFunction 'Resolve-LinuxRealPath' @{ Path = '\\server\share' } | Should -BeExactly '\\server\share'
            # A loop ends after 40 links and keeps the rest unresolved.
            Invoke-ModuleFunction 'Resolve-LinuxRealPath' @{ Path = "$TestDrive/loop1/x" } | Should -BeLike '*/loop?/x'
        } finally {
            foreach ($link in $links.Keys) { Invoke-TestLinkRemoval -Path $link }
        }
    }

    It 'counts loopback names and its own addresses as this computer, and a documentation address as another' {
        foreach ($name in 'localhost', '127.0.0.1', '::1', '[::1]') { Invoke-ModuleFunction 'Test-LocalHostName' @{ HostName = $name } | Should -BeTrue }
        Invoke-ModuleFunction 'Test-LocalHostName' @{ HostName = '192.0.2.1' } | Should -BeFalse
    }

    It 'passes arguments with quotes and spaces to a program as they are' {
        $lines = New-Object System.Collections.Generic.List[string]
        $null = Invoke-ModuleFunction 'Invoke-Native' @{ FilePath = 'python3'; ArgumentList = @('-c', 'import sys; print(sys.argv[1:])', 'a "b" c', ''); Capture = $lines }
        $lines[0] | Should -BeExactly "['a `"b`" c', '']"
    }
}

Describe 'The texts and addresses that Linux adds' {
    It 'names a port holder as <Expected>' -ForEach @(
        @{ Owner = [pscustomobject]@{ Id = 42; Name = 'python3'; Path = '/usr/bin/python3' }; Expected = 'python3 (PID 42, /usr/bin/python3)' }
        @{ Owner = [pscustomobject]@{ Id = 42; Name = 'python3'; Path = $null }; Expected = 'python3 (PID 42)' }
        @{ Owner = [pscustomobject]@{ Id = 42; Name = $null; Path = $null }; Expected = 'a program (PID 42)' }
        @{ Owner = [pscustomobject]@{ Id = 0; Name = $null; Path = $null }; Expected = "another user's program" }
    ) {
        Invoke-ModuleFunction 'Format-PortOwner' @{ Owner = $Owner } | Should -BeExactly $Expected
    }

    It 'binds ollama serve to the loopback address of <Url>' -ForEach @(
        @{ Url = 'http://127.0.0.1:11434'; Bind = '127.0.0.1:11434' }
        @{ Url = 'http://localhost:11500'; Bind = '127.0.0.1:11500' }
        @{ Url = 'http://[::1]:11434'; Bind = '[::1]:11434' }
        @{ Url = 'http://127.0.0.2:11434'; Bind = '127.0.0.2:11434' }
    ) {
        Mock Get-Command -ModuleName LocalAI -ParameterFilter { $Name -eq 'ollama' } -MockWith { [pscustomobject]@{ Source = '/test-home/bin/ollama' } }
        Mock Start-LocalAIService -ModuleName LocalAI -MockWith { @{ Pid = 7; StartTicks = 1; Path = $Service.FilePath; Process = $null; Service = $Service } }
        $paths = Get-LocalAIPaths -Root (Join-Path $TestDrive 'bind')
        $null = Invoke-ModuleFunction 'Start-OllamaServe' @{ Url = $Url; Paths = $paths }
        Should -Invoke Start-LocalAIService -ModuleName LocalAI -Times 1 -Exactly -ParameterFilter { $Service.Environment.OLLAMA_HOST -eq $Bind }
    }
}

Describe "A service's environment on every system" {
    It 'leaves out a variable the service table sets to an empty value, also when this process has it' {
        # A real child reports what it got. $IsLinux does not exist in Windows PowerShell 5.1, where 'python' is the interpreter.
        $python = (Get-Command -Name $(if ($IsLinux) { 'python3' } else { 'python' }) -CommandType Application)[0].Source
        $folder = Join-Path $TestDrive 'environment'
        $saved = [Environment]::GetEnvironmentVariable('LOCAL_AI_UNSET', 'Process')
        [Environment]::SetEnvironmentVariable('LOCAL_AI_UNSET', 'from this process', 'Process')
        try {
            $service = @{
                Name = 'Probe'; FilePath = $python; Port = 0; WorkingDirectory = Join-Path $folder 'work'
                ArgumentList = @('-c', "import os; print(repr(os.environ.get('LOCAL_AI_UNSET', 'absent'))); print(os.environ.get('LOCAL_AI_SET'))")
                Environment = @{ LOCAL_AI_UNSET = ''; LOCAL_AI_SET = 'set' }
                OutLog = Join-Path $folder 'out.log'; ErrLog = Join-Path $folder 'err.log'
            }
            $started = Invoke-ModuleFunction 'Start-LocalAIService' @{ Service = $service }
            $started.Process.WaitForExit(20000) | Should -BeTrue
        } finally {
            [Environment]::SetEnvironmentVariable('LOCAL_AI_UNSET', $saved, 'Process')
        }
        @(Get-Content -LiteralPath $service.OutLog) | Should -Be @("'absent'", 'set')
    }

    It 'takes a name in the table in any case for the variable this process has, as Windows does' {
        # Linux tells DATABASE_URL from database_url; the launcher's tables do not. The child lists every spelling it got.
        $python = (Get-Command -Name $(if ($IsLinux) { 'python3' } else { 'python' }) -CommandType Application)[0].Source
        $folder = Join-Path $TestDrive 'case'
        $names = @('LOCAL_AI_CASE_UNSET', 'LOCAL_AI_CASE_SET')
        $saved = @{}
        foreach ($name in $names) {
            $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
            [Environment]::SetEnvironmentVariable($name, 'from this process', 'Process')
        }
        try {
            $list = "import os; print(sorted(set(k.upper() + '=' + v for k, v in os.environ.items() if k.upper().startswith('LOCAL_AI_CASE_'))))"
            $service = @{
                Name = 'Probe'; FilePath = $python; Port = 0; WorkingDirectory = Join-Path $folder 'work'
                ArgumentList = @('-c', $list)
                Environment = @{ local_ai_case_unset = ''; local_ai_case_set = 'from the table' }
                OutLog = Join-Path $folder 'out.log'; ErrLog = Join-Path $folder 'err.log'
            }
            $started = Invoke-ModuleFunction 'Start-LocalAIService' @{ Service = $service }
            $started.Process.WaitForExit(20000) | Should -BeTrue
        } finally {
            foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process') }
        }
        # Every spelling has the table's value, and none of the unset one is left; the next test names the spellings.
        Get-Content -LiteralPath $service.OutLog | Should -Be "['LOCAL_AI_CASE_SET=from the table']"
    }

    It 'gives the variable under the spelling the table names when this process has another' -Tag 'Linux' {
        # The program reads the launcher's spelling; the inherited one gets the same value, as on Windows they are one variable.
        $python = (Get-Command -Name 'python3' -CommandType Application)[0].Source
        $folder = Join-Path $TestDrive 'spelling'
        $saved = [Environment]::GetEnvironmentVariable('local_ai_spelling', 'Process')
        [Environment]::SetEnvironmentVariable('local_ai_spelling', 'from this process', 'Process')
        try {
            $service = @{
                Name = 'Probe'; FilePath = $python; Port = 0; WorkingDirectory = Join-Path $folder 'work'
                ArgumentList = @('-c', "import os; print(sorted(k + '=' + v for k, v in os.environ.items() if k.upper() == 'LOCAL_AI_SPELLING'))")
                Environment = @{ LOCAL_AI_SPELLING = 'from the table' }
                OutLog = Join-Path $folder 'out.log'; ErrLog = Join-Path $folder 'err.log'
            }
            $started = Invoke-ModuleFunction 'Start-LocalAIService' @{ Service = $service }
            $started.Process.WaitForExit(20000) | Should -BeTrue
        } finally {
            [Environment]::SetEnvironmentVariable('local_ai_spelling', $saved, 'Process')
        }
        Get-Content -LiteralPath $service.OutLog | Should -Be "['LOCAL_AI_SPELLING=from the table', 'local_ai_spelling=from the table']"
    }
}

Describe 'Invoke-Native with a single argument' {
    It 'passes it whole, on Windows and on Linux' {
        # $IsLinux does not exist in Windows PowerShell 5.1, so there it reads as $false.
        $call = if ($IsLinux) { @{ FilePath = 'uname'; ArgumentList = @('-s'); Expected = 'Linux' } } else { @{ FilePath = 'where.exe'; ArgumentList = @('cmd'); Expected = '*\cmd.exe' } }
        $lines = New-Object System.Collections.Generic.List[string]
        Invoke-ModuleFunction 'Invoke-Native' @{ FilePath = $call.FilePath; ArgumentList = $call.ArgumentList; Capture = $lines } | Should -Be 0
        $lines[0] | Should -BeLike $call.Expected
    }
}

Describe 'The file tools folder check on Linux' -Tag 'Linux' {
    BeforeEach {
        $base = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $homeDir = Join-Path $base 'home'
        $files = Join-Path $homeDir 'AI-Files'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $files 'sub'), (Join-Path $base 'other')
        [IO.File]::WriteAllText((Join-Path $files 'notes.txt'), "notes`n")
        $paths = Get-LocalAIPaths -Root (Join-Path $base 'data')
        # The checks of Test-FilesRoot, with Files.Root $Root and no other folder of the launcher.
        $check = {
            param([string]$Root, [hashtable]$More = @{}, [string]$UserProfile = $homeDir)
            $settings = @{ Files = @{ Root = $Root; DenyPatterns = @('*.key', '.ssh') }; OpenWebUI = @{ DataDir = '' }; ComfyUI = @{ Dir = '' } }
            foreach ($key in $More.Keys) { $settings[$key] = $More[$key] }
            $said = @(Invoke-ModuleFunction 'Test-FilesRoot' @{ Settings = $settings; Paths = $paths; UserProfile = $UserProfile } 3>&1 6>&1)
            @{ Served = @($said | Where-Object { $_ -is [bool] }) -contains $true; Text = (@($said | Where-Object { $_ -isnot [bool] }) -join "`n") }
        }
        Mock Get-LinuxMountPoint -ModuleName LocalAI -MockWith { '/', '/tmp' }
    }

    It 'serves a plain folder below the home folder' {
        (& $check $files).Served | Should -BeTrue
    }

    It 'refuses <Name>' -ForEach @(
        @{ Name = 'a relative path'; Root = 'AI-Files'; Text = "*it is not a full path, which starts with '/'.*" }
        @{ Name = 'the root folder'; Root = '/'; Text = '*it is the root folder /.*' }
        @{ Name = 'the home folder'; Root = '<home>'; Text = '*it is your home folder or a folder above it.*' }
        @{ Name = 'a folder above the home folder'; Root = '<base>'; Text = '*it is your home folder or a folder above it.*' }
        @{ Name = 'a folder that does not exist'; Root = '<home>/missing'; Text = '*it is not an existing folder.*' }
    ) {
        $result = & $check $Root.Replace('<home>', $homeDir).Replace('<base>', $base)
        $result.Served | Should -BeFalse
        $result.Text | Should -BeLike $Text
    }

    It 'compares with where a link leads when the home folder is reached through one' {
        # The home folder as written lies below the link; on disk it is $homeDir.
        $linked = Join-Path $TestDrive ('linked-' + (Split-Path $base -Leaf))
        & ln -s $base $linked
        foreach ($root in $base, $homeDir) {
            $result = & $check $root -UserProfile (Join-Path $linked 'home')
            $result.Served | Should -BeFalse
            $result.Text | Should -BeLike '*it is your home folder or a folder above it.*'
        }
        (& $check $files -UserProfile (Join-Path $linked 'home')).Served | Should -BeTrue
    }

    It 'compares with where a link leads when a folder of the launcher is reached through one' {
        $data = Join-Path $base 'other/webui'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $data 'sub')
        $linked = Join-Path $TestDrive ('via-' + (Split-Path $base -Leaf))
        & ln -s (Join-Path $base 'other') $linked
        $more = @{ OpenWebUI = @{ DataDir = (Join-Path $linked 'webui') } }
        foreach ($root in (Join-Path $base 'other'), (Join-Path $data 'sub')) {
            $result = & $check $root -More $more
            $result.Served | Should -BeFalse
            $result.Text | Should -BeLike "*it is inside or holds OpenWebUI.DataDir, $data.*"
        }
    }

    It 'refuses a folder that is a symbolic link, or has one on its path' {
        $link = Join-Path $homeDir 'link'
        & ln -s $files $link
        try {
            (& $check $link).Text | Should -BeLike '*it is a link (a symbolic link). Set it to the folder the link leads to.*'
            (& $check (Join-Path $link 'sub')).Text | Should -BeLike "*the folder $link on its path is a link (a symbolic link).*"
        } finally {
            Remove-Item -LiteralPath $link -Force
        }
    }

    It 'refuses a folder that holds a mount point, and only one below it' {
        Mock Get-LinuxMountPoint -ModuleName LocalAI -MockWith { '/', $files, "$files/sub" }
        $result = & $check $files
        $result.Served | Should -BeFalse
        $result.Text | Should -BeLike "*it holds 1 mount point(s), where the file tools would read another file system or a folder mounted in from elsewhere: $files/sub.*"
        (& $check "$files/sub").Served | Should -BeTrue
    }

    It 'refuses a hard link to a file with a name outside the folder, and serves one whose names are all inside' {
        $outside = Join-Path $base 'other/secret.txt'
        [IO.File]::WriteAllText($outside, "secret`n")
        & ln $outside (Join-Path $files 'sub/copy.txt')
        (& $check $files).Text | Should -BeLike '*it holds 1 hard link(s) to files that also have a name outside it, which the file tools would read: sub/copy.txt.*'
        Remove-Item -LiteralPath $outside
        & ln (Join-Path $files 'sub/copy.txt') (Join-Path $files 'second.txt')
        # A name with a backslash, which PowerShell would read as a separator.
        [IO.File]::WriteAllText([IO.Path]::Combine($files, 'old\notes.txt'), "old`n")
        (& $check $files).Served | Should -BeTrue
        & ln ([IO.Path]::Combine($files, 'old\notes.txt')) (Join-Path $base 'other/old.txt')
        (& $check $files).Text | Should -BeLike '*hard link(s) to files that also have a name outside it*old\notes.txt*'
        $counts = Invoke-ModuleFunction 'Get-OutsideLinkCount' @{ Path = @((Join-Path $files 'sub/copy.txt'), (Join-Path $files 'missing.txt')) }
        @($counts) | Should -Be @(1, -1)
    }

    It 'names a link inside the folder, which it does not follow, and a deny pattern in any case' {
        & ln -s (Join-Path $base 'other') (Join-Path $files 'out')
        $result = & $check $files
        $result.Served | Should -BeTrue
        $result.Text | Should -BeLike '*Files.Root holds 1 link(s), which the deny check does not follow*: out.*'
        $null = New-Item -ItemType Directory -Path (Join-Path $files 'sub/.SSH')
        (& $check $files).Text | Should -BeLike '*whose names match Files.DenyPatterns: sub/.SSH.*'
    }

    It 'compares the launcher''s folders with case' {
        $more = @{ OpenWebUI = @{ DataDir = (Join-Path $homeDir 'ai-files') } }
        (& $check $files $more).Served | Should -BeTrue
        $more = @{ OpenWebUI = @{ DataDir = (Join-Path $files 'webui') } }
        (& $check $files $more).Text | Should -BeLike "*it is inside or holds OpenWebUI.DataDir, $files/webui.*"
    }

    It 'makes the mcpo key file readable by its owner alone' {
        $key = Invoke-ModuleFunction 'Get-FilesKey' @{ Path = (Join-Path $base 'data/files.key'); Create = $true }
        $key | Should -Match '^[0-9a-f]{64}$'
        (Get-Item -LiteralPath (Join-Path $base 'data/files.key')).UnixFileMode | Should -Be ([IO.UnixFileMode]'UserRead, UserWrite')
        Invoke-ModuleFunction 'Get-FilesKey' @{ Path = (Join-Path $base 'data/files.key') } | Should -BeExactly $key
    }
}

Describe 'Folders for this user alone on Linux' -Tag 'Linux' {
    BeforeAll {
        $private = [IO.UnixFileMode]'UserRead, UserWrite, UserExecute'
    }

    It 'creates a missing folder with mode 0700, and its missing parent, and leaves the mode of one that exists' {
        $parent = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $folder = Join-Path $parent 'local-ai'
        Invoke-ModuleFunction 'New-LocalAIPrivateFolder' @{ Path = $folder }
        (Get-Item -LiteralPath $folder).UnixFileMode | Should -Be $private
        Test-Path -LiteralPath $parent -PathType Container | Should -BeTrue
        $open = [IO.UnixFileMode]'UserRead, UserWrite, UserExecute, GroupRead, GroupExecute, OtherRead, OtherExecute'
        [IO.File]::SetUnixFileMode($folder, $open)
        Invoke-ModuleFunction 'New-LocalAIPrivateFolder' @{ Path = $folder }
        (Get-Item -LiteralPath $folder).UnixFileMode | Should -Be $open
    }

    It "creates the backups folder of Open WebUI's database and key with mode 0700" {
        $data = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $data
        [IO.File]::WriteAllText((Join-Path $data 'webui.db'), 'db')
        [IO.File]::WriteAllText((Join-Path $data '.webui_secret_key'), 'key')
        $backups = Join-Path -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))) -ChildPath 'backups'
        $target = Invoke-ModuleFunction 'Backup-OpenWebUIData' @{ DataDir = $data; BackupRoot = $backups }
        (Get-Item -LiteralPath $backups).UnixFileMode | Should -Be $private
        Test-Path -LiteralPath (Join-Path $target '.webui_secret_key') | Should -BeTrue
    }
}

Describe 'The Linux mount table' {
    It 'reads the mount table with its escapes undone' {
        $table = Join-Path $TestDrive 'mountinfo'
        [IO.File]::WriteAllText($table, "22 1 0:21 / / rw - ext4 /dev/root rw`n35 22 0:31 / /media/My\040Disk\134x rw - vfat /dev/sdb1 rw`n")
        @(Invoke-ModuleFunction 'Get-LinuxMountPoint' @{ Path = $table }) | Should -Be @('/', '/media/My Disk\x')
    }
}

Describe 'What uninstall -RemoveData may delete on Linux' -Tag 'Linux' {
    BeforeAll {
        $savedHome = $HOME
        $savedVariables = @($env:HOME, $env:XDG_DATA_HOME, $env:XDG_CONFIG_HOME)
    }

    BeforeEach {
        $base = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $base 'home/.local/share'), (Join-Path $base 'repo/config'), (Join-Path $base 'elsewhere')
        $env:HOME = Join-Path $base 'home'
        Set-Variable -Name HOME -Value $env:HOME -Scope Global -Force
        $env:XDG_DATA_HOME = Join-Path $base 'home/.local/share'
        $env:XDG_CONFIG_HOME = Join-Path $base 'home/.config'
        $repo = Join-Path $base 'repo'
    }

    AfterAll {
        $env:HOME, $env:XDG_DATA_HOME, $env:XDG_CONFIG_HOME = $savedVariables
        Set-Variable -Name HOME -Value $savedHome -Scope Global -Force
    }

    It 'refuses <Case>' -ForEach @(
        @{ Case = 'a path that is not full'; Path = { 'data' }; Expected = 'it is not a full path' }
        @{ Case = 'the root folder'; Path = { '/' }; Expected = 'it is the root folder /' }
        @{ Case = 'a folder directly in /'; Path = { '/srv/' }; Expected = 'it lies directly in /' }
        @{ Case = 'the home folder'; Path = { $env:HOME }; Expected = 'it is or holds $HOME, *' }
        @{ Case = 'a folder that holds the home folder'; Path = { $base }; Expected = 'it is or holds $HOME, *' }
        @{ Case = '~/.local'; Path = { Join-Path $env:HOME '.local' }; Expected = 'it is or holds *' }
        @{ Case = '~/.ollama, where the models are'; Path = { Join-Path $env:HOME '.ollama' }; Expected = 'it is or holds ~/.ollama, *' }
        @{ Case = 'a folder in the repository'; Path = { Join-Path $repo 'config' }; Expected = 'it lies in the launcher repository *' }
    ) {
        Invoke-ModuleFunction 'Get-LinuxRemovalProblem' @{ Path = (& $Path); RepoRoot = $repo } | Should -BeLike $Expected
    }

    It 'refuses a folder reached through a symbolic link, and one that holds a folder it must keep' {
        $link = Join-Path $base 'home/.local/share/linked'
        $null = New-Item -ItemType SymbolicLink -Path $link -Target (Join-Path $base 'elsewhere')
        try {
            Invoke-ModuleFunction 'Get-LinuxRemovalProblem' @{ Path = $link; RepoRoot = $repo } |
                Should -BeExactly "a symbolic link on its path leads to $(Join-Path $base 'elsewhere'), so it may lead elsewhere"
        } finally {
            Invoke-TestLinkRemoval -Path $link
        }
        Invoke-ModuleFunction 'Get-LinuxRemovalProblem' @{ Path = (Join-Path $base 'elsewhere'); RepoRoot = $repo; Keep = @{ 'Files.Root' = (Join-Path $base 'elsewhere/files') } } |
            Should -BeExactly "it is or holds Files.Root, $(Join-Path $base 'elsewhere/files')"
    }

    It 'lets it delete the data folder, the settings folder and the launcher folder below XDG_DATA_HOME' {
        $data = Join-Path $env:XDG_DATA_HOME 'open-webui'
        $paths = Get-LocalAIPaths -Root (Join-Path $env:XDG_DATA_HOME 'local-ai') -ConfigRoot (Join-Path $env:XDG_CONFIG_HOME 'local-ai')
        $null = New-Item -ItemType Directory -Force -Path $data, $paths.Root, (Split-Path $paths.Settings -Parent)
        $settings = @{ OpenWebUI = @{ DataDir = $data }; Files = @{ Root = '' }; ComfyUI = @{ Dir = '' } }
        $plan = Invoke-ModuleFunction 'Get-LocalAIDataPlan' @{ Settings = $settings; Paths = $paths; Stamp = @{ OpenWebUI = @{ DataDir = "$data/" } }; RepoRoot = $repo }
        @($plan.Items | ForEach-Object { $_.Path }) | Should -Be @($data, (Split-Path $paths.Settings -Parent), $paths.Root)
        @($plan.Items | Where-Object { $_.Problem }).Count | Should -Be 0
        $plan.Items[1].Text | Should -BeLike "the launcher's settings: settings.psd1*"
        $plan.Items[2].Text | Should -Not -BeLike '*settings.psd1*'
        @($plan.Items | Where-Object { $_.Root }).Count | Should -Be 1
    }

    It 'deletes a folder with a link inside as a link, and keeps what the link leads to' {
        $doomed = Join-Path $base 'home/.local/share/local-ai'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $doomed 'logs')
        [IO.File]::WriteAllText((Join-Path $base 'elsewhere/keep.txt'), 'kept')
        $null = New-Item -ItemType SymbolicLink -Path (Join-Path $doomed 'logs/linked') -Target (Join-Path $base 'elsewhere')
        Invoke-ModuleFunction 'Remove-LocalAIFolder' @{ Path = $doomed }
        Test-Path -LiteralPath $doomed | Should -BeFalse
        @(Get-ChildItem -LiteralPath (Split-Path $doomed -Parent) -Force).Count | Should -Be 0
        Get-Content -LiteralPath (Join-Path $base 'elsewhere/keep.txt') | Should -Be 'kept'
    }

    It 'gives a Linux path back whole for the long-path form, and drops a trailing slash from a folder' {
        Invoke-ModuleFunction 'ConvertTo-LocalAILongPath' @{ Path = '/test-home/data/../data/x' } | Should -BeExactly '/test-home/data/x'
        Invoke-ModuleFunction 'Resolve-FolderPath' @{ Path = '/test-home/data/' } | Should -BeExactly '/test-home/data'
        Invoke-ModuleFunction 'Resolve-FolderPath' @{ Path = '/' } | Should -BeExactly '/'
    }
}

Describe 'The uv and Ollama downloads on Linux' -Tag 'Linux' {
    BeforeAll {
        # An archive laid out as Ollama's: bin/ollama and a library beside it.
        $source = Join-Path $TestDrive 'source'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $source 'bin'), (Join-Path $source 'lib/ollama')
        [IO.File]::WriteAllText((Join-Path $source 'bin/ollama'), "#!/bin/sh`necho fake`n")
        & chmod +x (Join-Path $source 'bin/ollama')
        [IO.File]::WriteAllText((Join-Path $source 'lib/ollama/libtest.so'), 'library')
        $archive = Join-Path $TestDrive 'ollama-linux-amd64.tar.gz'
        & tar -czf $archive -C $source bin lib
        $hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
    }

    BeforeEach {
        $paths = Get-LocalAIPaths -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))
        $settings = @{ Tools = @{ Ollama = @{ Version = '0.40.23'; Url = 'https://example.test/v0.40.23/ollama-linux-amd64.tar.gz'; Sha256 = $hash
                    Bytes = 1000; UnpackedBytes = 1000; Bin = 'bin' } } }
        Mock Invoke-WebRequest -ModuleName LocalAI -MockWith { Copy-Item -LiteralPath $archive -Destination $OutFile }
    }

    It 'downloads, checks and unpacks the pinned version once, and records it' {
        $where = Invoke-ModuleFunction 'Install-LocalAITool' @{ Settings = $settings; Paths = $paths; Name = 'Ollama' } 6>$null
        $where.Program | Should -BeExactly (Join-Path $paths.Tools 'ollama-0.40.23/bin/ollama')
        Test-Path -LiteralPath $where.Program -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $where.Folder 'lib/ollama/libtest.so') -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $where.Folder 'ollama-linux-amd64.tar.gz') | Should -BeFalse
        (Read-LocalAIState -Path (Join-Path $where.Folder 'local-ai-tool.json')).Sha256 | Should -BeExactly $hash
        $output = Invoke-ModuleFunction 'Install-LocalAITool' @{ Settings = $settings; Paths = $paths; Name = 'Ollama' } 6>&1
        ($output -join "`n") | Should -BeLike '*Ollama 0.40.23 is installed in*'
        Should -Invoke Invoke-WebRequest -ModuleName LocalAI -Times 1 -Exactly
    }

    It 'downloads the pinned version again when its local-ai-tool.json does not read' {
        $where = Invoke-ModuleFunction 'Install-LocalAITool' @{ Settings = $settings; Paths = $paths; Name = 'Ollama' } 6>$null
        [IO.File]::WriteAllText((Join-Path $where.Folder 'local-ai-tool.json'), '{ broken')
        $output = Invoke-ModuleFunction 'Install-LocalAITool' @{ Settings = $settings; Paths = $paths; Name = 'Ollama' } 6>&1
        ($output -join "`n") | Should -BeLike '*is not valid JSON*So Ollama 0.40.23 is downloaded again.*Installed Ollama 0.40.23 in*'
        (Read-LocalAIState -Path (Join-Path $where.Folder 'local-ai-tool.json')).Sha256 | Should -BeExactly $hash
        Should -Invoke Invoke-WebRequest -ModuleName LocalAI -Times 2 -Exactly
    }

    It 'keeps an earlier folder whose local-ai-tool.json does not read, with a warning, and finds the current one by name' {
        $broken = Join-Path $paths.Tools 'ollama-0.40.11'
        $null = New-Item -ItemType Directory -Force -Path $broken
        [IO.File]::WriteAllText((Join-Path $broken 'local-ai-tool.json'), '{ broken')
        $null = Invoke-ModuleFunction 'Install-LocalAITool' @{ Settings = $settings; Paths = $paths; Name = 'Ollama' } 6>$null
        # A trailing and a doubled slash in the tools folder must not make the current folder look like an earlier one.
        $spelled = $paths.Clone()
        $spelled.Tools = $paths.Tools.Replace('/tools', '//tools/')
        $left = @(Invoke-ModuleFunction 'Remove-LocalAIOldTool' @{ Settings = $settings; Paths = $spelled; Name = 'Ollama' } 6>$null 3>$null)
        @(Get-ChildItem -LiteralPath $paths.Tools -Force | ForEach-Object { $_.Name } | Sort-Object) | Should -Be @('ollama-0.40.11', 'ollama-0.40.23')
        $left.Count | Should -Be 1
        $left[0] | Should -BeLike "*ollama-0.40.11: *is not valid JSON* So it is not clear that install made it*"
    }

    It 'runs the version install-stamp.json records, else the pinned one, and no other folder' {
        $settings.Tools.Uv = @{ Version = '0.13.17'; Bin = 'uv-x86_64-unknown-linux-gnu'; Sha256 = 'uvpin' }
        foreach ($version in '0.40.9', '0.40.11', '0.40.23') {
            $bin = Join-Path $paths.Tools "ollama-$version/bin"
            $null = New-Item -ItemType Directory -Force -Path $bin
            [IO.File]::WriteAllText((Join-Path $bin 'ollama'), 'fake')
            $sha = if ($version -eq '0.40.23') { $hash } else { "sha-$version" }
            Write-LocalAIState -Path (Join-Path $paths.Tools "ollama-$version/local-ai-tool.json") -State @{ Name = 'Ollama'; Version = $version; Sha256 = $sha
                Bin = 'bin' }
        }
        # Not whole: another tool's marker, and a version whose program is missing.
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $paths.Tools 'ollama-0.50.0'), (Join-Path $paths.Tools 'ollama-0.60.0/bin')
        Write-LocalAIState -Path (Join-Path $paths.Tools 'ollama-0.50.0/local-ai-tool.json') -State @{ Name = 'Uv'; Version = '0.50.0' }
        Write-LocalAIState -Path (Join-Path $paths.Tools 'ollama-0.60.0/local-ai-tool.json') -State @{ Name = 'Ollama'; Version = '0.60.0' }
        $find = { param($Stamp) Invoke-ModuleFunction 'Get-LocalAIInstalledTool' @{ Settings = $settings; Paths = $paths; Name = 'Ollama'; Stamp = $Stamp } }

        $recorded = & $find @{ Tools = @{ Ollama = @{ Version = '0.40.11'; Sha256 = 'sha-0.40.11' } } }
        $recorded.Version | Should -Be '0.40.11'
        $recorded.Pinned | Should -BeFalse
        $recorded.Program | Should -BeExactly (Join-Path $paths.Tools 'ollama-0.40.11/bin/ollama')
        # A record whose hash differs from the folder's marker does not count.
        (& $find @{ Tools = @{ Ollama = @{ Version = '0.40.11'; Sha256 = 'other' } } }).Version | Should -Be '0.40.23'
        $pinned = & $find @{}
        $pinned.Version | Should -Be '0.40.23'
        $pinned.Pinned | Should -BeTrue
        # A marker from before 1.3.0 names no Bin folder; the pin's counts.
        Write-LocalAIState -Path (Join-Path $paths.Tools 'ollama-0.40.23/local-ai-tool.json') -State @{ Name = 'Ollama'; Version = '0.40.23'; Sha256 = $hash }
        $settings.Tools.Ollama.Bin = 'bin'
        (& $find @{}).Program | Should -BeExactly (Join-Path $paths.Tools 'ollama-0.40.23/bin/ollama')
        # Without the recorded and the pinned folder, the newest other one does not run.
        Remove-Item -LiteralPath (Join-Path $paths.Tools 'ollama-0.40.23') -Recurse -Force
        & $find $null | Should -BeNullOrEmpty
        (& $find @{ Tools = @{ Ollama = @{ Version = '0.40.11'; Sha256 = 'sha-0.40.11' } } }).Version | Should -Be '0.40.11'
        Invoke-ModuleFunction 'Get-LocalAIInstalledTool' @{ Settings = $settings; Paths = $paths; Name = 'Uv'; Stamp = @{} } | Should -BeNullOrEmpty
    }

    It 'plans the pinned version, and refuses a download of the version that runs with another SHA-256, which would replace its folder' {
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $paths.Tools 'ollama-0.40.11/bin'), (Join-Path $paths.Tools 'ollama-0.40.23/bin')
        foreach ($version in '0.40.11', '0.40.23') {
            [IO.File]::WriteAllText((Join-Path $paths.Tools "ollama-$version/bin/ollama"), 'fake')
            Write-LocalAIState -Path (Join-Path $paths.Tools "ollama-$version/local-ai-tool.json") -State @{ Name = 'Ollama'; Version = $version; Sha256 = "sha-$version"; Bin = 'bin' }
        }
        $plan = Invoke-ModuleFunction 'Get-LocalAIToolUpdatePlan' @{ Settings = $settings; Paths = $paths; Name = 'Ollama'
            Stamp = @{ Tools = @{ Ollama = @{ Version = '0.40.11'; Sha256 = 'sha-0.40.11' } } } }
        $plan.Changes | Should -Be @('0.40.11 -> 0.40.23')
        $plan.Problem | Should -BeNullOrEmpty
        $plan = Invoke-ModuleFunction 'Get-LocalAIToolUpdatePlan' @{ Settings = $settings; Paths = $paths; Name = 'Ollama'
            Stamp = @{ Tools = @{ Ollama = @{ Version = '0.40.23'; Sha256 = 'sha-0.40.23' } } } }
        @($plan.Changes).Count | Should -Be 0
        $plan.Problem | Should -BeLike "Ollama 0.40.23 runs from another download than Tools.Ollama.Sha256 pins*Run 'local-ai stop', then 'local-ai install'*"
    }

    It 'puts the recorded version on PATH and takes the other versions of the tools off it' {
        $saved = $env:PATH
        try {
            $settings.Tools.Uv = @{ Version = '0.13.17'; Bin = 'uv-x86_64-unknown-linux-gnu' }
            foreach ($version in '0.40.11', '0.40.23') {
                $null = New-Item -ItemType Directory -Force -Path (Join-Path $paths.Tools "ollama-$version/bin")
                [IO.File]::WriteAllText((Join-Path $paths.Tools "ollama-$version/bin/ollama"), 'fake')
                Write-LocalAIState -Path (Join-Path $paths.Tools "ollama-$version/local-ai-tool.json") -State @{ Name = 'Ollama'; Version = $version; Sha256 = "sha-$version"; Bin = 'bin' }
            }
            Write-LocalAIState -Path $paths.InstallStamp -State @{ Tools = @{ Ollama = @{ Version = '0.40.11'; Sha256 = 'sha-0.40.11' } } }
            $old = Join-Path $paths.Tools 'ollama-0.40.11/bin'
            $new = Join-Path $paths.Tools 'ollama-0.40.23/bin'
            $uv = Join-Path $paths.Tools 'uv-0.13.17/uv-x86_64-unknown-linux-gnu'
            $env:PATH = "$new`:/usr/bin"
            Invoke-ModuleFunction 'Add-LocalAIToolPath' @{ Settings = $settings; Paths = $paths }
            $env:PATH | Should -BeExactly "$old`:$uv`:/usr/bin"
            Invoke-ModuleFunction 'Add-LocalAIToolPath' @{ Settings = $settings; Paths = $paths; Pinned = $true }
            $env:PATH | Should -BeExactly "$new`:$uv`:/usr/bin"
        } finally {
            $env:PATH = $saved
        }
    }

    It 'removes the earlier versions it installed, but no folder of its own name it did not make, nothing a link leads to, and no folder in use' {
        $old = Join-Path $paths.Tools 'ollama-0.40.11'
        $busy = Join-Path $paths.Tools 'ollama-0.40.12'
        $outside = Join-Path $TestDrive 'outside'
        foreach ($folder in "$old/lib", "$busy/bin", (Join-Path $paths.Tools 'ollama-0.40.22.partial'), (Join-Path $paths.Tools 'ollama-mine'), (Join-Path $paths.Tools 'uv-0.13.1'), $outside) {
            $null = New-Item -ItemType Directory -Force -Path $folder
        }
        foreach ($folder in $old, $busy) { Write-LocalAIState -Path (Join-Path $folder 'local-ai-tool.json') -State @{ Name = 'Ollama'; Version = (Split-Path -Leaf $folder).Substring(7) } }
        Write-LocalAIState -Path (Join-Path $paths.Tools 'uv-0.13.1/local-ai-tool.json') -State @{ Name = 'Uv'; Version = '0.13.1' }
        [IO.File]::WriteAllText((Join-Path $outside 'keep.txt'), 'not the launcher''s')
        $null = New-Item -ItemType SymbolicLink -Path "$old/lib/outside" -Target $outside
        # A program that runs from a folder keeps it.
        $program = Join-Path $busy 'bin/sleep'
        Copy-Item -LiteralPath (Get-Command -Name 'sleep' -CommandType Application)[0].Source -Destination $program
        $running = [Diagnostics.Process]::Start($program, '60')
        try {
            $null = Invoke-ModuleFunction 'Install-LocalAITool' @{ Settings = $settings; Paths = $paths; Name = 'Ollama' } 6>$null
            $output = Invoke-ModuleFunction 'Remove-LocalAIOldTool' @{ Settings = $settings; Paths = $paths; Name = 'Ollama' } 6>&1
        } finally {
            $running.Kill()
            $null = $running.WaitForExit(5000)
        }
        @(Get-ChildItem -LiteralPath $paths.Tools -Force | ForEach-Object { $_.Name } | Sort-Object) |
            Should -Be @('ollama-0.40.12', 'ollama-0.40.23', 'ollama-mine', 'uv-0.13.1')
        Get-Content -LiteralPath (Join-Path $outside 'keep.txt') | Should -Be 'not the launcher''s'
        ($output -join "`n") | Should -BeLike "*Removed Ollama 0.40.11 from $old.*"
        ($output -join "`n") | Should -BeLike "*Kept $($busy): sleep (PID $($running.Id)) runs from it. Once that has stopped, the next install, update or uninstall removes it.*"
    }

    It 'keeps a folder in use when the tools folder is reached through a symlink' {
        # /proc names the program by its real path, which the folder as the launcher spells it does not start with.
        $real = Join-Path $TestDrive 'real-tools'
        $busy = Join-Path $real 'ollama-0.40.12'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $busy 'bin')
        Write-LocalAIState -Path (Join-Path $busy 'local-ai-tool.json') -State @{ Name = 'Ollama'; Version = '0.40.12' }
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $paths.Tools)
        $null = New-Item -ItemType SymbolicLink -Path $paths.Tools -Target $real
        $program = Join-Path $busy 'bin/sleep'
        Copy-Item -LiteralPath (Get-Command -Name 'sleep' -CommandType Application)[0].Source -Destination $program
        $running = [Diagnostics.Process]::Start($program, '60')
        try {
            $output = Invoke-ModuleFunction 'Remove-LocalAIOldTool' @{ Settings = $settings; Paths = $paths; Name = 'Ollama' } 6>&1
        } finally {
            $running.Kill()
            $null = $running.WaitForExit(5000)
            Invoke-TestLinkRemoval -Path $paths.Tools
        }
        Test-Path -LiteralPath $program -PathType Leaf | Should -BeTrue
        ($output -join "`n") | Should -BeLike "*Kept *ollama-0.40.12: sleep (PID $($running.Id)) runs from it.*"
    }

    It 'deletes a download whose SHA-256 differs from the pin, and leaves no tool folder' {
        $settings.Tools.Ollama.Sha256 = '0' * 64
        { Invoke-ModuleFunction 'Install-LocalAITool' @{ Settings = $settings; Paths = $paths; Name = 'Ollama' } 6>$null } |
            Should -Throw -ExpectedMessage "*has SHA-256 $hash, but Tools.Ollama.Sha256 pins $('0' * 64); it was deleted.*"
        @(Get-ChildItem -LiteralPath $paths.Tools -Force).Count | Should -Be 0
    }

    It 'refuses an archive that holds no program in its Bin folder' {
        $settings.Tools.Ollama.Bin = 'usr/bin'
        { Invoke-ModuleFunction 'Install-LocalAITool' @{ Settings = $settings; Paths = $paths; Name = 'Ollama' } 6>$null } |
            Should -Throw -ExpectedMessage '*holds no usr/bin/ollama; check Tools.Ollama.Bin.*'
        @(Get-ChildItem -LiteralPath $paths.Tools -Force).Count | Should -Be 0
    }

    It 'finds the program in a Bin folder that was on PATH before install created it' {
        $saved = $env:PATH
        try {
            $settings.Tools.Uv = @{ Version = '0.13.17'; Bin = 'uv-x86_64-unknown-linux-gnu' }
            $env:PATH = '/usr/bin:/bin'
            Invoke-ModuleFunction 'Add-LocalAIToolPath' @{ Settings = $settings; Paths = $paths }
            $program = Join-Path $paths.Tools 'ollama-0.40.23/bin/ollama'
            @(Get-Command -Name 'ollama' -CommandType Application -ErrorAction SilentlyContinue).Source | Should -Not -Contain $program
            $where = Invoke-ModuleFunction 'Install-LocalAITool' @{ Settings = $settings; Paths = $paths; Name = 'Ollama' } 6>$null
            $where.Program | Should -BeExactly $program
            @(Get-Command -Name 'ollama' -CommandType Application -ErrorAction SilentlyContinue)[0].Source | Should -BeExactly $program
        } finally {
            $env:PATH = $saved
        }
    }

    It 'puts the Bin folders of the pinned tools first on PATH, once' {
        $saved = $env:PATH
        try {
            $settings.Tools.Uv = @{ Version = '0.13.17'; Bin = 'uv-x86_64-unknown-linux-gnu' }
            $bin = Join-Path $paths.Tools 'ollama-0.40.23/bin'
            $env:PATH = "/usr/bin:$bin"
            Invoke-ModuleFunction 'Add-LocalAIToolPath' @{ Settings = $settings; Paths = $paths }
            Invoke-ModuleFunction 'Add-LocalAIToolPath' @{ Settings = $settings; Paths = $paths }
            $env:PATH | Should -BeExactly "$bin`:$(Join-Path $paths.Tools 'uv-0.13.17/uv-x86_64-unknown-linux-gnu'):/usr/bin"
        } finally {
            $env:PATH = $saved
        }
    }
}

Describe 'install, start, status and stop on Linux' -Tag 'Linux' {
    BeforeAll {
        $defaults = Invoke-ModuleFunction 'Import-LocalAIDataFile' @{ Path = (Join-Path $PSScriptRoot '../config/defaults.psd1') }
        $savedPath = $env:PATH
        $savedVariables = @($env:FAKE_OLLAMA_BASE, $env:FAKE_OLLAMA_PROJECTOR, $env:OLLAMA_HOST)
        $env:FAKE_OLLAMA_BASE = $defaults.Model.Sha256
        $env:FAKE_OLLAMA_PROJECTOR = $defaults.Model.ProjectorSha256
        # status asks nvidia-smi, which here finds no GPU.
        $fakeBin = Join-Path $TestDrive 'fake-bin'
        $null = New-Item -ItemType Directory -Force -Path $fakeBin
        [IO.File]::WriteAllText((Join-Path $fakeBin 'nvidia-smi'), "#!/bin/sh`necho 'no GPU in this test' >&2`nexit 9`n")
        & chmod +x (Join-Path $fakeBin 'nvidia-smi')
        $env:PATH = "$fakeBin$([IO.Path]::PathSeparator)$env:PATH"
    }

    AfterAll {
        $env:PATH = $savedPath
        $env:FAKE_OLLAMA_BASE, $env:FAKE_OLLAMA_PROJECTOR, $env:OLLAMA_HOST = $savedVariables
    }

    BeforeEach {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $paths = Get-LocalAIPaths -Root $root
        $lockName = "Local\LocalAITest-$([guid]::NewGuid().ToString('N'))"
        $ollamaPort = Get-FreeTestPort
        do { $webPort = Get-FreeTestPort } while ($webPort -eq $ollamaPort)
        # The ollama program, which install and start run, reads the server from OLLAMA_HOST only.
        $env:OLLAMA_HOST = "127.0.0.1:$ollamaPort"
        $null = New-Item -ItemType Directory -Force -Path $root
        [IO.File]::WriteAllText($paths.Settings, (@(
                    '@{'
                    "    Ports     = @{ OpenWebUI = $webPort }"
                    "    OpenWebUI = @{ DataDir = '$(Join-Path $root 'open-webui')' }"
                    # Chat only; the Context images turns them on.
                    '    Images    = @{ Enabled = $false }'
                    '    Launcher  = @{ CheckForUpdates = $false }'
                    '}'
                ) -join "`n"))
        # The stand-ins where install would put Ollama and uv, with the markers it writes, and where uv would put Open WebUI.
        $pins = $defaults.Tools
        $ollama = Join-Path $paths.Tools "ollama-$($pins.Ollama.Version)/bin/ollama"
        $uv = Join-Path $paths.Tools "uv-$($pins.Uv.Version)/$($pins.Uv.Bin)/uv"
        $webUI = Join-Path $root 'uv-bin/open-webui'
        foreach ($pair in @(@($ollama, 'ollama'), @($uv, 'uv'), @($webUI, 'open-webui'))) {
            $null = New-Item -ItemType Directory -Force -Path (Split-Path $pair[0] -Parent)
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot "fakes/$($pair[1])") -Destination $pair[0]
            & chmod +x $pair[0]
        }
        foreach ($name in 'Ollama', 'Uv') {
            Write-LocalAIState -Path (Join-Path $paths.Tools "$($name.ToLowerInvariant())-$($pins[$name].Version)/local-ai-tool.json") -State @{
                Name = $name; Version = $pins[$name].Version; Sha256 = $pins[$name].Sha256; Bin = $pins[$name].Bin }
        }
        Write-LocalAIState -Path $paths.InstallStamp -State @{
            Tools     = @{ Ollama = @{ Version = $pins.Ollama.Version; Sha256 = $pins.Ollama.Sha256 }; Uv = @{ Version = $pins.Uv.Version; Sha256 = $pins.Uv.Sha256 } }
            Ollama    = @{ Version = '0.40.23' }
            Model     = @{ Alias = 'local-chat'; BaseDigest = $defaults.Model.Sha256; ProjectorDigest = $defaults.Model.ProjectorSha256
                ModelfileSha256 = (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot '../config/local-chat.Modelfile') -Algorithm SHA256).Hash.ToLowerInvariant() }
            OpenWebUI = @{ Version = '0.12.4'; Path = $webUI; Python = '3.12.10'; ToolDir = (Join-Path $root 'uv-tools'); DataDir = (Join-Path $root 'open-webui')
                ExcludeNewer = $defaults.OpenWebUI.ExcludeNewer }
        }
    }

    AfterEach {
        # Whatever a failed test left running.
        $state = Read-LocalAIState -Path $paths.State
        $records = @(@($state.Services.Values) + @($state.Ollama.App) | Where-Object { $_ -is [hashtable] })
        foreach ($record in $records) { $null = Invoke-ModuleFunction 'Stop-LocalAIService' @{ Name = 'Left'; Record = $record; TimeoutSeconds = 2 } 6>$null }
        # A process that state.json does not record, which stop would leave running, fails the test.
        @(Invoke-TestProcessSweep -Under $root) | Should -BeNullOrEmpty -Because 'stop must end every process the verbs started'
    }

    AfterAll {
        @(Invoke-TestProcessSweep -Under $TestDrive) | Should -BeNullOrEmpty -Because 'no test may leave a process running'
    }

    It 'starts ollama serve and Open WebUI, reports them, and stops both' {
        $output = Invoke-LocalAI -Verb start -NoBrowser -Root $root -LockName $lockName 6>&1
        ($output -join "`n") | Should -BeLike "*Started the Ollama server (PID *); local-ai stop stops it again.*Web UI:*http://127.0.0.1:$webPort*"
        $output[-1] | Should -Be 0
        $state = Read-LocalAIState -Path $paths.State
        $state.Ollama.App.Path | Should -BeExactly $ollama
        $state.Ollama.App.Port | Should -Be $ollamaPort
        $state.Services.OpenWebUI.Path | Should -BeExactly $webUI
        $state.Ollama.App.LinuxStart | Should -Not -BeNullOrEmpty
        $state.Services.OpenWebUI.LinuxStart | Should -Not -BeNullOrEmpty
        Invoke-ModuleFunction 'Get-RecordedProcessState' @{ Record = $state.Ollama.App } | Should -Be 'match'
        @(Invoke-ModuleFunction 'Get-ListenerAddress' @{ Port = $ollamaPort }) | Should -Be @('127.0.0.1')

        $status = Invoke-LocalAI -Verb status -Json -Root $root -LockName $lockName 6>&1
        $report = ConvertFrom-Json -InputObject ([string]$status[0])
        $report.ollama.startedByLauncher | Should -BeTrue
        ($report.ollama.lines.text -join "`n") | Should -BeLike "*Started by local-ai ('ollama serve', PID $($state.Ollama.App.Pid)); local-ai stop stops it.*"
        @($report.services.services | Where-Object { $_.name -eq 'OpenWebUI' })[0].state | Should -Be 'running'
        # Only the GPU, which this test has none of, is degraded.
        $flagged = @(foreach ($section in $report.PSObject.Properties.Value) {
                foreach ($line in @($section.lines)) { if ($line -and @('fact', 'info') -notcontains $line.level) { $line.text } }
            })
        $flagged | Should -BeLike 'nvidia-smi cannot report the GPU*'

        $output = Invoke-LocalAI -Verb stop -Root $root -LockName $lockName 6>&1
        ($output -join "`n") | Should -BeLike '*Unloaded local-chat.*Stopped the Ollama server local-ai started (PID *), with the models it held.*'
        $output[-1] | Should -Be 0
        foreach ($record in $state.Ollama.App, $state.Services.OpenWebUI) {
            Invoke-ModuleFunction 'Get-RecordedProcessState' @{ Record = $record } | Should -Be 'other'
        }
        $after = Read-LocalAIState -Path $paths.State
        $after.Ollama.App | Should -BeNullOrEmpty
        @($after.Services.Keys).Count | Should -Be 0
    }

    It 'runs an install whose tool markers name no Bin, as builds before 1.3.0 wrote them: status, start and update find uv and Ollama and download nothing' {
        foreach ($name in 'Ollama', 'Uv') {
            Write-LocalAIState -Path (Join-Path $paths.Tools "$($name.ToLowerInvariant())-$($pins[$name].Version)/local-ai-tool.json") -State @{
                Name = $name; Version = $pins[$name].Version; Sha256 = $pins[$name].Sha256; Url = $pins[$name].Url }
        }
        Mock Install-LocalAITool -ModuleName LocalAI -MockWith { throw "This test downloads nothing, but $Name was to be downloaded." }
        Mock Confirm-LocalAIAction -ModuleName LocalAI -MockWith { $true }
        Mock Get-UvTool -ModuleName LocalAI -MockWith { @{ Version = '0.12.4'; Python = '3.12.10'; Path = $webUI } }

        $output = Invoke-LocalAI -Verb start -NoBrowser -Root $root -LockName $lockName 6>&1
        $output[-1] | Should -Be 0
        (Read-LocalAIState -Path $paths.State).Ollama.App.Path | Should -BeExactly $ollama
        $status = Invoke-LocalAI -Verb status -Json -Root $root -LockName $lockName 6>&1
        $report = ConvertFrom-Json -InputObject ([string]$status[0])
        $flagged = @(foreach ($section in $report.PSObject.Properties.Value) {
                foreach ($line in @($section.lines)) { if ($line -and @('fact', 'info') -notcontains $line.level) { $line.text } }
            })
        $flagged | Should -BeLike 'nvidia-smi cannot report the GPU*'
        $null = Invoke-LocalAI -Verb stop -Root $root -LockName $lockName 6>$null

        $output = Invoke-LocalAI -Verb update -Root $root -LockName $lockName 3>&1 6>&1
        ($output -join "`n") | Should -Not -BeLike '*holds no*'
        $output[-1] | Should -Be 0
        Should -Invoke Install-LocalAITool -ModuleName LocalAI -Times 0 -Exactly
        $null = Invoke-LocalAI -Verb stop -Root $root -LockName $lockName 6>$null
    }

    It 'leaves out the file tools and images that install did not set up, with a warning each' {
        $text = [IO.File]::ReadAllText($paths.Settings).Replace('Images    = @{ Enabled = $false }', 'Images    = @{ Enabled = $true }').TrimEnd().TrimEnd('}')
        [IO.File]::WriteAllText($paths.Settings, $text + "    Files = @{ Root = '$root' }`n}")
        $output = Invoke-LocalAI -Verb start -NoBrowser -Root $root -LockName $lockName 3>&1 6>&1
        ($output -join "`n") | Should -BeLike "*Images are off for this start, and ComfyUI does not start: install-stamp.json names no ComfyUI python that exists ('').*"
        ($output -join "`n") | Should -BeLike "*The file tools are off for this start: install-stamp.json does not record them. Run 'local-ai install' to set them up.*"
        $output[-1] | Should -Be 2
        $null = Invoke-LocalAI -Verb stop -Root $root -LockName $lockName 6>$null
    }

    It 'installs the pinned tools before it starts ollama serve' {
        $calls = New-Object System.Collections.Generic.List[string]
        Mock Install-LocalAITool -ModuleName LocalAI -MockWith {
            $calls.Add($Name)
            if ($Name -eq 'Ollama') { Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'fakes/ollama') -Destination $ollama; & chmod +x $ollama }
            @{ Version = $pins[$Name].Version; Sha256 = $pins[$Name].Sha256 }
        }
        # The pull would need the space; the stand-in holds no model.
        Mock Test-ChatModelSpace -ModuleName LocalAI -MockWith { }
        Mock Install-ChatModel -ModuleName LocalAI -MockWith { $State.Model = @{ Alias = 'local-chat' }; $State }
        Mock Install-OpenWebUI -ModuleName LocalAI -MockWith { @{ Version = '0.12.4'; Path = $webUI; Python = '3.12.10'; ToolDir = (Join-Path $root 'uv-tools') } }
        Mock Install-WingetPackage -ModuleName LocalAI -MockWith { throw 'winget is not on Linux' }
        Remove-Item -LiteralPath $ollama
        $output = Invoke-LocalAI -Verb install -Root $root -LockName $lockName 6>&1
        $output[-1] | Should -Be 0
        @($calls) | Should -Be @('Ollama', 'Uv')
        Should -Invoke Install-WingetPackage -ModuleName LocalAI -Times 0 -Exactly
        (Read-LocalAIState -Path $paths.InstallStamp).Tools.Ollama.Version | Should -Be $pins.Ollama.Version
        $output = Invoke-LocalAI -Verb stop -Root $root -LockName $lockName 6>&1
        $output[-1] | Should -Be 0
    }

    It 'asks an Ollama it did not install for the model before it checks the space for the pull' {
        # A system service may already serve the model; without the launcher's own ollama program, install asks the server.
        $held = @([pscustomobject]@{ Digest = 'weights'; Path = '/srv/ollama/blobs/sha256-weights' })
        Mock Get-OllamaServerModelBlob -ModuleName LocalAI -MockWith { $held }
        Mock Get-OllamaModelBlob -ModuleName LocalAI -MockWith { throw 'the ollama program is not installed yet' }
        Mock Test-ChatModelSpace -ModuleName LocalAI -MockWith { throw 'checked' }
        Remove-Item -LiteralPath $ollama
        $output = Invoke-LocalAI -Verb install -Root $root -LockName $lockName 6>&1 2>&1
        $output[-1] | Should -Be 1
        Should -Invoke Get-OllamaServerModelBlob -ModuleName LocalAI -Times 1 -Exactly -ParameterFilter {
            $Url -eq "http://127.0.0.1:$ollamaPort" -and $Name -eq 'hf.co/HauhauCS/Qwen3.5-9B-Uncensored-HauhauCS-Aggressive:Q6_K'
        }
        Should -Invoke Test-ChatModelSpace -ModuleName LocalAI -Times 1 -Exactly -ParameterFilter { @($Blobs).Count -eq 1 -and $Blobs[0].Digest -eq 'weights' }
    }

    Context 'update and uninstall' {
        BeforeEach {
            # The Ollama that ran before the pin moved on: its own folder, recorded in install-stamp.json.
            $oldFolder = Join-Path $paths.Tools 'ollama-0.40.11'
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $oldFolder 'bin')
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'fakes/ollama') -Destination (Join-Path $oldFolder 'bin/ollama')
            & chmod +x (Join-Path $oldFolder 'bin/ollama')
            Write-LocalAIState -Path (Join-Path $oldFolder 'local-ai-tool.json') -State @{ Name = 'Ollama'; Version = '0.40.11'; Sha256 = 'sha-old'; Bin = 'bin' }
            $newFolder = Split-Path (Split-Path $ollama -Parent) -Parent
            Remove-Item -LiteralPath $newFolder -Recurse -Force
            $stamp = Read-LocalAIState -Path $paths.InstallStamp
            $stamp.Tools.Ollama = @{ Version = '0.40.11'; Sha256 = 'sha-old' }
            Write-LocalAIState -Path $paths.InstallStamp -State $stamp
            # The download of the pinned Ollama, with the program $newProgram names.
            $newProgram = Join-Path $PSScriptRoot 'fakes/ollama'
            Mock Install-LocalAITool -ModuleName LocalAI -ParameterFilter { $Name -eq 'Ollama' } -MockWith {
                $null = New-Item -ItemType Directory -Force -Path (Join-Path $newFolder 'bin')
                Copy-Item -LiteralPath $newProgram -Destination $ollama
                & chmod +x $ollama
                Write-LocalAIState -Path (Join-Path $newFolder 'local-ai-tool.json') -State @{ Name = 'Ollama'; Version = $pins.Ollama.Version; Sha256 = $pins.Ollama.Sha256; Bin = 'bin' }
                @{ Folder = $newFolder; Bin = (Split-Path $ollama -Parent); Program = $ollama; Version = $pins.Ollama.Version; Sha256 = $pins.Ollama.Sha256 }
            }
            Mock Confirm-LocalAIAction -ModuleName LocalAI -MockWith { $true }
            Mock Get-UvTool -ModuleName LocalAI -MockWith { @{ Version = '0.12.4'; Python = '3.12.10'; Path = $webUI } }
        }

        It 'brings Ollama to its pin: stops the old ollama serve, starts the new one, checks the stack and then removes the old folder' {
            $output = Invoke-LocalAI -Verb update -Root $root -LockName $lockName 6>&1
            $text = $output -join "`n"
            $text | Should -BeLike "*Update plan:*Ollama: 0.40.11 -> $($pins.Ollama.Version)*The new Ollama goes into $($paths.Tools) beside what runs now*"
            $text | Should -BeLike "*Stopped the Ollama server local-ai started*Started the Ollama server (PID *)*passes the check*Removed Ollama 0.40.11 from $oldFolder.*"
            $output[-1] | Should -Be 0
            Test-Path -LiteralPath $oldFolder | Should -BeFalse
            (Read-LocalAIState -Path $paths.InstallStamp).Tools.Ollama.Version | Should -Be $pins.Ollama.Version
            # The stack did not run before, so update stops it again.
            (Read-LocalAIState -Path $paths.State).Ollama.App | Should -BeNullOrEmpty
        }

        It 'goes back to the Ollama that ran before when the new one does not answer, and keeps both folders' {
            # A program that ends at once, as a download that cannot run on this computer would.
            $newProgram = Join-Path $TestDrive 'broken-ollama'
            [IO.File]::WriteAllText($newProgram, "#!/bin/sh`nexit 3`n")
            $output = Invoke-LocalAI -Verb update -Root $root -LockName $lockName 6>&1
            $text = $output -join "`n"
            $text | Should -BeLike "*Ollama $($pins.Ollama.Version) does not answer:*Going back to 0.40.11...*"
            $text | Should -BeLike "*Update failed: Ollama $($pins.Ollama.Version) did not answer after the update:*Update went back to Ollama 0.40.11, which answers again.*"
            $output[-1] | Should -Be 1
            Test-Path -LiteralPath $oldFolder, $newFolder | Should -Be @($true, $true)
            (Read-LocalAIState -Path $paths.InstallStamp).Tools.Ollama.Version | Should -Be '0.40.11'
        }

        It 'refuses -Tools, which only winget uses' {
            $output = Invoke-LocalAI -Verb update -Tools -Root $root -LockName $lockName 6>&1
            $output[-1] | Should -Be 1
            ($output -join "`n") | Should -BeLike '*-Tools upgrades winget packages, which Linux does not use*Nothing was changed.*'
            Should -Invoke Install-LocalAITool -ModuleName LocalAI -Times 0 -Exactly
        }

        It 'reports the Ollama that runs against its pin in status' {
            $settings = Invoke-ModuleFunction 'Import-LocalAIDefault' @{ Path = (Join-Path $PSScriptRoot '../config/defaults.psd1') }
            $section = Invoke-ModuleFunction 'Get-StatusPinSection' @{ Settings = $settings; Paths = $paths; Stamp = (Read-LocalAIState -Path $paths.InstallStamp)
                RepoRoot = (Join-Path $PSScriptRoot '..') }
            @($section.Lines | ForEach-Object { $_.text }) | Should -Contain "Ollama 0.40.11 runs, but Tools.Ollama.Version pins $($pins.Ollama.Version). Run 'local-ai update'."
            $section.Data.drift[0].setting | Should -Be 'Tools.Ollama.Version'
        }

        It 'removes the uv tool, the alias, and the uv and Ollama it downloaded, and keeps the models and the data' {
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $root 'uv-tools/open-webui'), (Join-Path $root 'open-webui')
            $output = Invoke-LocalAI -Verb uninstall -Root $root -LockName $lockName 6>&1
            $text = $output -join "`n"
            $text | Should -BeLike "*Uninstall removes:*the uv tool open-webui*the Ollama model local-chat*uv $($pins.Uv.Version) in *Ollama 0.40.11 in $oldFolder, which install downloaded*"
            $text | Should -BeLike "*Removed the uv tool open-webui*Removed local-chat from Ollama.*Stopped the Ollama server local-ai started*Removed uv $($pins.Uv.Version) from*Removed Ollama 0.40.11 from $oldFolder.*"
            $text | Should -BeLike "*stay in Ollama's store*uv's cache and the Pythons it downloaded stay in /test-home/.cache/uv and /test-home/.local/share/uv/python*Uninstall finished.*"
            $output[-1] | Should -Be 0
            @(Get-ChildItem -LiteralPath $paths.Tools -Force).Count | Should -Be 0
            $stamp = Read-LocalAIState -Path $paths.InstallStamp
            @($stamp.Keys | Sort-Object) | Should -Be @()
            Test-Path -LiteralPath (Join-Path $root 'open-webui'), $paths.Settings | Should -Be @($true, $true)
        }

        It 'leaves a tool folder whose marker does not read, and says so, but removes the others' {
            [IO.File]::WriteAllText((Join-Path $oldFolder 'local-ai-tool.json'), '{ broken')
            # The recorded Ollama does not count any more, so the pinned one runs; it needs a whole folder.
            $null = Invoke-ModuleFunction 'Install-LocalAITool' @{ Settings = @{ Tools = $pins }; Paths = $paths; Name = 'Ollama' }
            $output = Invoke-LocalAI -Verb uninstall -Root $root -LockName $lockName 6>&1 3>&1
            $text = $output -join "`n"
            $text | Should -BeLike "*It leaves:*$($oldFolder): its local-ai-tool.json does not read, so it is not clear that install made it. Delete it yourself.*"
            $text | Should -Not -BeLike "*Ollama 0.40.11 in $oldFolder*"
            $output[-1] | Should -Be 0
            @(Get-ChildItem -LiteralPath $paths.Tools -Force | ForEach-Object { $_.Name }) | Should -Be @('ollama-0.40.11')
        }

        It 'keeps uv and Ollama when the alias could not be removed, since the next run needs them' {
            Mock Remove-OllamaModel -ModuleName LocalAI -MockWith { throw 'ollama rm failed' }
            $output = Invoke-LocalAI -Verb uninstall -Root $root -LockName $lockName 6>&1
            $text = $output -join "`n"
            $text | Should -BeLike "*Kept uv and Ollama in $($paths.Tools), since the next uninstall run needs them to remove what stays above.*"
            $text | Should -BeLike '*Uninstall finished, but these stay:*ollama rm failed*'
            $output[-1] | Should -Be 1
            Test-Path -LiteralPath $oldFolder | Should -BeTrue
            (Read-LocalAIState -Path $paths.InstallStamp).Tools.Ollama.Version | Should -Be '0.40.11'
        }
    }

    Context 'file tools' {
        BeforeEach {
            # The launcher's Node.js as install unpacks it, with npm beside it, and mcpo where uv would put it.
            $nodeFolder = Join-Path $paths.Tools "node-$($pins.Node.Version)"
            $node = Join-Path $nodeFolder "$($pins.Node.Bin)/node"
            $npm = Join-Path (Split-Path (Split-Path $node -Parent) -Parent) 'lib/node_modules/npm/bin/npm-cli.js'
            $mcpo = Join-Path $root 'uv-bin/mcpo'
            $null = New-Item -ItemType Directory -Force -Path (Split-Path $node -Parent), (Split-Path $npm -Parent)
            [IO.File]::WriteAllText($npm, "// npm's stand-in; the node stand-in reads only its arguments.`n")
            foreach ($pair in @(@($node, 'node'), @($mcpo, 'mcpo'))) {
                Copy-Item -LiteralPath (Join-Path $PSScriptRoot "fakes/$($pair[1])") -Destination $pair[0]
                & chmod +x $pair[0]
            }
            Write-LocalAIState -Path (Join-Path $nodeFolder 'local-ai-tool.json') -State @{ Name = 'Node'; Version = $pins.Node.Version; Sha256 = $pins.Node.Sha256
                Bin = $pins.Node.Bin }
            # The folder the tools serve, outside the launcher's own.
            $served = Join-Path $TestDrive "files-$([guid]::NewGuid().ToString('N'))"
            $null = New-Item -ItemType Directory -Force -Path $served
            [IO.File]::WriteAllText((Join-Path $served 'notes.txt'), "A file the model may read.`n")
            do { $filesPort = Get-FreeTestPort } while (@($ollamaPort, $webPort) -contains $filesPort)
            $text = [IO.File]::ReadAllText($paths.Settings).Replace("Ports     = @{ OpenWebUI = $webPort }", "Ports     = @{ OpenWebUI = $webPort; Files = $filesPort }")
            [IO.File]::WriteAllText($paths.Settings, $text.TrimEnd().TrimEnd('}') + "    Files     = @{ Root = '$served' }`n}")
            # install's other steps, which need downloads.
            Mock Test-ChatModelSpace -ModuleName LocalAI -MockWith { }
            Mock Install-ChatModel -ModuleName LocalAI -MockWith { $State.Model = @{ Alias = 'local-chat' }; $State }
            Mock Install-OpenWebUI -ModuleName LocalAI -MockWith { @{ Version = '0.12.4'; Path = $webUI; Python = '3.12.10'; ToolDir = (Join-Path $root 'uv-tools') } }
            Mock Install-Mcpo -ModuleName LocalAI -MockWith { @{ Version = '0.0.20'; Path = $mcpo; Python = '3.12.10'; ToolDir = (Join-Path $root 'uv-tools') } }
            Mock Install-WingetPackage -ModuleName LocalAI -MockWith { throw 'winget is not on Linux' }
            Mock Get-UvTool -ModuleName LocalAI -ParameterFilter { $Name -eq 'mcpo' } -MockWith { @{ Version = '0.0.20'; Python = '3.12.10'; Path = $mcpo } }
        }

        It 'installs them on the launcher''s Node.js, starts mcpo with the files server, reports it, and stops both' {
            $output = Invoke-LocalAI -Verb install -Root $root -LockName $lockName 3>&1 6>&1
            ($output -join "`n") | Should -BeLike "*Installing the files server $($defaults.Files.ServerVersion) into $($paths.FilesServer) with npm ci...*"
            $output[-1] | Should -Be 0
            Should -Invoke Install-WingetPackage -ModuleName LocalAI -Times 0 -Exactly
            $stamp = Read-LocalAIState -Path $paths.InstallStamp
            $stamp.Files.Node.Path | Should -BeExactly $node
            $stamp.Files.Node.Version | Should -Be '24.24.0'
            $stamp.Tools.Node.Version | Should -Be $pins.Node.Version
            $stamp.Files.Script | Should -BeExactly (Join-Path $paths.FilesServer 'node_modules/@modelcontextprotocol/server-filesystem/dist/index.js')
            (Get-Item -LiteralPath $paths.FilesKey).UnixFileMode | Should -Be ([IO.UnixFileMode]'UserRead, UserWrite')

            $output = Invoke-LocalAI -Verb start -NoBrowser -Root $root -LockName $lockName 3>&1 6>&1
            $output[-1] | Should -Be 0
            $state = Read-LocalAIState -Path $paths.State
            $state.Services.Files.Path | Should -BeExactly $mcpo
            $state.Services.Files.Port | Should -Be $filesPort
            Invoke-ModuleFunction 'Get-RecordedProcessState' @{ Record = $state.Services.Files } | Should -Be 'match'
            $config = Read-LocalAIState -Path $paths.McpoConfig
            $config.mcpServers.files.command | Should -BeExactly $node
            @($config.mcpServers.files.args) | Should -Be @($stamp.Files.Script, '--read-only', $served)
            # The node server runs as mcpo's child, with what mcpo hands it of this window's variables.
            $child = @(Get-Process | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($stamp.Files.Script) })
            $child.Count | Should -Be 1

            $status = Invoke-LocalAI -Verb status -Json -Root $root -LockName $lockName 6>&1
            $report = ConvertFrom-Json -InputObject ([string]$status[0])
            @($report.services.services | Where-Object { $_.name -eq 'Files' })[0].state | Should -Be 'running'
            $report.files.served | Should -BeTrue
            # The model's pins differ, as install's stand-in records no digests.
            @($report.pins.drift | ForEach-Object { $_.setting } | Where-Object { $_ -notlike 'Model.*' }) | Should -Be @()

            $output = Invoke-LocalAI -Verb stop -Root $root -LockName $lockName 6>&1
            $output[-1] | Should -Be 0
            @((Read-LocalAIState -Path $paths.State).Services.Keys).Count | Should -Be 0
            $child[0].WaitForExit(5000) | Should -BeTrue
        }

        It 'does not start mcpo for a folder that holds a hard link to a file outside it, and starts chat' {
            $null = Invoke-LocalAI -Verb install -Root $root -LockName $lockName 3>$null 6>$null
            $outside = Join-Path $TestDrive "outside-$([guid]::NewGuid().ToString('N')).txt"
            [IO.File]::WriteAllText($outside, "Not for the model.`n")
            & ln $outside (Join-Path $served 'linked.txt')
            $output = Invoke-LocalAI -Verb start -NoBrowser -Root $root -LockName $lockName 3>&1 6>&1
            ($output -join "`n") | Should -BeLike "*Files.Root '$served' is not served, so the file tools are off: it holds 1 hard link(s) to files that also have a name outside it*linked.txt*"
            $output[-1] | Should -Be 2
            $state = Read-LocalAIState -Path $paths.State
            $state.Services.Keys | Should -Not -Contain 'Files'
            $state.Services.Keys | Should -Contain 'OpenWebUI'
            $null = Invoke-LocalAI -Verb stop -Root $root -LockName $lockName 6>$null
        }

        It 'brings Node.js to its pin with update, and removes the old one once the check has passed' {
            $null = Invoke-LocalAI -Verb install -Root $root -LockName $lockName 3>$null 6>$null
            # The Node.js of an earlier pin, recorded as the one that runs.
            $oldNode = Join-Path $paths.Tools 'node-24.9.0'
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $oldNode 'bin')
            Copy-Item -LiteralPath $node -Destination (Join-Path $oldNode 'bin/node')
            Write-LocalAIState -Path (Join-Path $oldNode 'local-ai-tool.json') -State @{ Name = 'Node'; Version = '24.9.0'; Sha256 = 'sha-old'; Bin = 'bin' }
            $stamp = Read-LocalAIState -Path $paths.InstallStamp
            $stamp.Tools.Node = @{ Version = '24.9.0'; Sha256 = 'sha-old' }
            Write-LocalAIState -Path $paths.InstallStamp -State $stamp
            Mock Confirm-LocalAIAction -ModuleName LocalAI -MockWith { $true }
            Mock Get-UvTool -ModuleName LocalAI -ParameterFilter { $Name -ne 'mcpo' } -MockWith { @{ Version = '0.12.4'; Python = '3.12.10'; Path = $webUI } }
            $section = Invoke-ModuleFunction 'Get-StatusPinSection' @{ Settings = (Get-LocalAISettings -DefaultsPath (Join-Path $PSScriptRoot '../config/defaults.psd1') `
                        -UserPath $paths.Settings); Paths = $paths; Stamp = $stamp; RepoRoot = (Join-Path $PSScriptRoot '..') }
            @($section.Lines | ForEach-Object { $_.text }) | Should -Contain "Node.js 24.9.0 runs, but Tools.Node.Version pins $($pins.Node.Version). Run 'local-ai update'."

            $output = Invoke-LocalAI -Verb update -Root $root -LockName $lockName 3>&1 6>&1
            $text = $output -join "`n"
            $text | Should -BeLike "*Update plan:*File tools: Node.js 24.9.0 -> $($pins.Node.Version)*Removed Node.js 24.9.0 from $oldNode.*"
            $output[-1] | Should -Be 0
            Test-Path -LiteralPath $oldNode | Should -BeFalse
            (Read-LocalAIState -Path $paths.InstallStamp).Tools.Node.Version | Should -Be $pins.Node.Version
        }

        It 'removes the Node.js it downloaded with uninstall' {
            $null = Invoke-LocalAI -Verb install -Root $root -LockName $lockName 3>$null 6>$null
            Mock Confirm-LocalAIAction -ModuleName LocalAI -MockWith { $true }
            Mock Get-UvTool -ModuleName LocalAI -ParameterFilter { $Name -ne 'mcpo' } -MockWith { @{ Version = '0.12.4'; Python = '3.12.10'; Path = $webUI } }
            $output = Invoke-LocalAI -Verb uninstall -Root $root -LockName $lockName 6>&1
            $text = $output -join "`n"
            $text | Should -BeLike "*Uninstall removes:*Node.js $($pins.Node.Version) in $nodeFolder, which install downloaded*Removed Node.js $($pins.Node.Version) from $nodeFolder.*"
            $output[-1] | Should -Be 0
            Test-Path -LiteralPath $nodeFolder | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $served 'notes.txt') | Should -BeTrue
        }
    }

    Context 'images' {
        BeforeAll {
            $savedImageVariables = @($env:FAKE_VENV_PYTHON, $env:FAKE_HF_CONTENT)
            $env:FAKE_VENV_PYTHON = Join-Path $PSScriptRoot 'fakes/comfyui-python'
        }

        AfterAll {
            $env:FAKE_VENV_PYTHON, $env:FAKE_HF_CONTENT = $savedImageVariables
        }

        BeforeEach {
            # nvidia-smi reports the driver $driver, and as before no GPU for status.
            $driver = '590.10.01'
            $driverBin = Join-Path $root 'driver-bin'
            $null = New-Item -ItemType Directory -Force -Path $driverBin
            [IO.File]::WriteAllText((Join-Path $driverBin 'nvidia-smi'),
                "#!/bin/sh`ncase `"`$*`" in *driver_version*) cat '$(Join-Path $driverBin 'version')' ;; *) echo 'no GPU in this test' >&2; exit 9 ;; esac`n")
            & chmod +x (Join-Path $driverBin 'nvidia-smi')
            [IO.File]::WriteAllText((Join-Path $driverBin 'version'), "$driver`n")
            $pathBefore = $env:PATH
            $env:PATH = "$driverBin$([IO.Path]::PathSeparator)$env:PATH"
            # uvx comes beside uv.
            Copy-Item -LiteralPath $uv -Destination (Join-Path (Split-Path $uv -Parent) 'uvx')
            # A ComfyUI repository with the pinned tag, in place of GitHub's.
            $origin = Join-Path $root 'comfyui-origin'
            $null = New-Item -ItemType Directory -Force -Path $origin
            [IO.File]::WriteAllText((Join-Path $origin 'requirements.txt'), "torch`ntorchvision`naiohttp`n")
            [IO.File]::WriteAllText((Join-Path $origin 'main.py'), "# ComfyUI's entry point; the venv's stand-in python serves in its place.`n")
            foreach ($step in @(@('init', '-q'), @('add', '.'), @('-c', 'user.name=Test', '-c', 'user.email=test@example.test', 'commit', '-q', '-m', 'ComfyUI'),
                    @('tag', 'v0.42.5'))) {
                & git -C $origin @step
                if ($LASTEXITCODE -ne 0) { throw "git $($step -join ' ') failed" }
            }
            $commit = (& git -C $origin rev-parse HEAD).Trim()
            # A small file in place of the checkpoint, which uvx's stand-in writes.
            $env:FAKE_HF_CONTENT = 'not a checkpoint'
            $checkpointSha = (Get-FileHash -InputStream ([IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($env:FAKE_HF_CONTENT))) -Algorithm SHA256).Hash.ToLowerInvariant()
            $comfyDir = Join-Path $root 'ComfyUI'
            do { $comfyPort = Get-FreeTestPort } while (@($ollamaPort, $webPort) -contains $comfyPort)
            do { $gatePort = Get-FreeTestPort } while (@($ollamaPort, $webPort, $comfyPort) -contains $gatePort)
            [IO.File]::WriteAllText($paths.Settings, (@(
                        '@{'
                        "    Ports     = @{ OpenWebUI = $webPort; ComfyUI = $comfyPort; ImageGate = $gatePort }"
                        "    OpenWebUI = @{ DataDir = '$(Join-Path $root 'open-webui')' }"
                        "    Images    = @{ Enabled = `$true; Size = $($env:FAKE_HF_CONTENT.Length); Sha256 = '$checkpointSha' }"
                        "    ComfyUI   = @{ Dir = '$comfyDir/'; Repo = '$origin'; Ref = 'v0.42.5'; Commit = '$commit'; InstallBytes = 1; HealthTimeoutSeconds = 30 }"
                        '    Launcher  = @{ CheckForUpdates = $false }'
                        '}'
                    ) -join "`n"))
            # install's other steps, which need downloads.
            Mock Test-ChatModelSpace -ModuleName LocalAI -MockWith { }
            Mock Install-ChatModel -ModuleName LocalAI -MockWith { $State.Model = @{ Alias = 'local-chat' }; $State }
            Mock Install-OpenWebUI -ModuleName LocalAI -MockWith { @{ Version = '0.12.4'; Path = $webUI; Python = '3.12.10'; ToolDir = (Join-Path $root 'uv-tools') } }
            Mock Install-WingetPackage -ModuleName LocalAI -MockWith { throw 'winget is not on Linux' }
        }

        AfterEach {
            $env:PATH = $pathBefore
        }

        It 'installs ComfyUI, its venv and the checkpoint, starts ComfyUI and the image gate, reports them, and stops both' {
            $output = Invoke-LocalAI -Verb install -Root $root -LockName $lockName 3>&1 6>&1
            $text = $output -join "`n"
            $text | Should -BeLike "*Cloning ComfyUI v0.42.5 into $comfyDir...*The NVIDIA driver $driver is new enough for cu130.*"
            $text | Should -BeLike "*ComfyUI's venv has torch 2.14.1+cu130 with CUDA 13.0 on Test GPU.*Downloaded $comfyDir/models/checkpoints/DreamShaperXL_Lightning.safetensors.*"
            $output[-1] | Should -Be 0
            Should -Invoke Install-WingetPackage -ModuleName LocalAI -Times 0 -Exactly
            $stamp = Read-LocalAIState -Path $paths.InstallStamp
            $stamp.ComfyUI.Dir | Should -BeExactly $comfyDir
            $stamp.ComfyUI.Python | Should -BeExactly "$comfyDir/.venv/bin/python"
            $stamp.ComfyUI.Commit | Should -Be $commit
            $stamp.ComfyUI.Cloned | Should -BeTrue
            Test-Path -LiteralPath "$comfyDir/.git/local-ai-clone.json", "$comfyDir/.venv/local-ai-install.json" -PathType Leaf | Should -Be @($true, $true)
            Test-Path -LiteralPath "$comfyDir/models/.local-ai-download" | Should -BeFalse

            $output = Invoke-LocalAI -Verb start -NoBrowser -Root $root -LockName $lockName 3>&1 6>&1
            $text = $output -join "`n"
            $text | Should -BeLike "*Images:*http://127.0.0.1:$comfyPort*through http://127.0.0.1:$gatePort, which unloads local-chat from Ollama before each image*"
            $output[-1] | Should -Be 0
            $state = Read-LocalAIState -Path $paths.State
            $state.Services.ComfyUI.Path | Should -BeExactly "$comfyDir/.venv/bin/python"
            $state.Services.ImageGate.Port | Should -Be $gatePort
            foreach ($name in 'ComfyUI', 'ImageGate') {
                $state.Services[$name].LinuxStart | Should -Not -BeNullOrEmpty
                Invoke-ModuleFunction 'Get-RecordedProcessState' @{ Record = $state.Services[$name] } | Should -Be 'match'
            }

            $status = Invoke-LocalAI -Verb status -Json -Root $root -LockName $lockName 6>&1
            $report = ConvertFrom-Json -InputObject ([string]$status[0])
            foreach ($name in 'ComfyUI', 'ImageGate') { @($report.services.services | Where-Object { $_.name -eq $name })[0].state | Should -Be 'running' }

            $output = Invoke-LocalAI -Verb stop -Root $root -LockName $lockName 6>&1
            $output[-1] | Should -Be 0
            @((Read-LocalAIState -Path $paths.State).Services.Keys).Count | Should -Be 0

            # uninstall removes the venv it made and keeps the checkout with the checkpoint.
            Mock Confirm-LocalAIAction -ModuleName LocalAI -MockWith { $true }
            Mock Get-UvTool -ModuleName LocalAI -MockWith { @{ Version = '0.12.4'; Python = '3.12.10'; Path = $webUI } }
            $output = Invoke-LocalAI -Verb uninstall -Root $root -LockName $lockName 6>&1
            $text = $output -join "`n"
            $text | Should -BeLike "*ComfyUI's venv $comfyDir/.venv, which install created*"
            $text | Should -BeLike "*Your data stays:*ComfyUI with its models in $comfyDir[, ]*"
            Test-Path -LiteralPath "$comfyDir/.venv" | Should -BeFalse
            Test-Path -LiteralPath "$comfyDir/models/checkpoints/DreamShaperXL_Lightning.safetensors" -PathType Leaf | Should -BeTrue
        }

        It 'moves ComfyUI to a new pin with update, and its venv with it' {
            $output = Invoke-LocalAI -Verb install -Root $root -LockName $lockName 3>&1 6>&1
            $output[-1] | Should -Be 0
            # The next ComfyUI release.
            [IO.File]::WriteAllText((Join-Path $origin 'requirements.txt'), "torch`ntorchvision`naiohttp`npillow`n")
            foreach ($step in @(@('-c', 'user.name=Test', '-c', 'user.email=test@example.test', 'commit', '-q', '-a', '-m', 'Next'), @('tag', 'v0.42.6'))) {
                & git -C $origin @step
                if ($LASTEXITCODE -ne 0) { throw "git $($step -join ' ') failed" }
            }
            $next = (& git -C $origin rev-parse HEAD).Trim()
            $text = [IO.File]::ReadAllText($paths.Settings).Replace("Ref = 'v0.42.5'; Commit = '$commit'", "Ref = 'v0.42.6'; Commit = '$next'")
            [IO.File]::WriteAllText($paths.Settings, $text)
            Mock Confirm-LocalAIAction -ModuleName LocalAI -MockWith { $true }
            Mock Get-UvTool -ModuleName LocalAI -MockWith { @{ Version = '0.12.4'; Python = '3.12.10'; Path = $webUI } }

            $output = Invoke-LocalAI -Verb update -Root $root -LockName $lockName 3>&1 6>&1
            $text = $output -join "`n"
            $text | Should -BeLike "*Update plan:*ComfyUI:*-> v0.42.6*Moving ComfyUI in $comfyDir from $commit to v0.42.6...*"
            $output[-1] | Should -Be 0
            (& git -C $comfyDir rev-parse HEAD).Trim() | Should -Be $next
            $stamp = Read-LocalAIState -Path $paths.InstallStamp
            $stamp.ComfyUI.Commit | Should -Be $next
            $stamp.ComfyUI.Ref | Should -Be 'v0.42.6'
            # update stops the stack it started for the check, as none ran before.
            @((Read-LocalAIState -Path $paths.State).Services.Keys).Count | Should -Be 0
        }

        It 'leaves images out with a warning when the NVIDIA driver is too old for the CUDA of the pinned torch' {
            [IO.File]::WriteAllText((Join-Path $driverBin 'version'), "570.10`n")
            $output = Invoke-LocalAI -Verb install -Root $root -LockName $lockName 3>&1 6>&1
            ($output -join "`n") | Should -BeLike ('*Images are not set up: The NVIDIA driver 570.10 is too old for the CUDA 13.0 of ComfyUI.TorchBackend cu130, ' +
                'which needs 580.65.06 or newer. Update the driver from your distribution*')
            $output[-1] | Should -Be 2
            # The venv is made, but nothing is installed into it.
            (Read-LocalAIState -Path "$comfyDir/.venv/local-ai-install.json").Keys | Should -Be @('CreatedVenv')
        }

        It 'names the venv python and ComfyUI.Dir as Linux spells them' {
            Invoke-ModuleFunction 'Get-LocalAIVenvPython' @{ Venv = '/test-home/ComfyUI/.venv' } | Should -BeExactly '/test-home/ComfyUI/.venv/bin/python'
            Invoke-ModuleFunction 'Get-ComfyUIDir' @{ Settings = @{ ComfyUI = @{ Dir = '/test-home/ComfyUI/' } } } | Should -BeExactly '/test-home/ComfyUI'
            Invoke-ModuleFunction 'Get-ComfyUIDir' @{ Settings = @{ ComfyUI = @{ Dir = '/' } } } | Should -BeExactly '/'
        }
    }
}

Describe 'Menu entries, keep-awake and doctor checks on Linux' -Tag 'Linux' {
    BeforeAll {
        $repoRoot = Split-Path $PSScriptRoot -Parent

        # Read the Exec value of a desktop entry as a menu does: first the escapes of a string value, then the quoted arguments, then %% as %.
        function ConvertFrom-TestDesktopExec([string]$Value) {
            $text = [regex]::Replace($Value, '\\(.)', { param($m) $m.Groups[1].Value })
            $arguments = New-Object System.Collections.Generic.List[string]
            $current = $null
            $quoted = $false
            for ($i = 0; $i -lt $text.Length; $i++) {
                $c = $text[$i]
                if ($quoted) {
                    if ($c -eq '\') { $i++; $current += $text[$i] } elseif ($c -eq '"') { $quoted = $false } else { $current += $c }
                } elseif ($c -eq '"') {
                    $quoted = $true
                    if ($null -eq $current) { $current = '' }
                } elseif ($c -eq ' ') {
                    if ($null -ne $current) { $arguments.Add($current); $current = $null }
                } else {
                    $current += $c
                }
            }
            if ($null -ne $current) { $arguments.Add($current) }
            return @($arguments | ForEach-Object { $_.Replace('%%', '%') })
        }

        # Run the Exec line of the entry text $Text with $Answer as its input, and return @{ Code; Out }.
        function Invoke-TestDesktopExec([string]$Text, [string]$Answer = "`n") {
            $exec = @(($Text -split "`n") | Where-Object { $_.StartsWith('Exec=') })[0].Substring(5)
            $words = ConvertFrom-TestDesktopExec $exec
            $info = New-Object Diagnostics.ProcessStartInfo -ArgumentList $words[0]
            foreach ($word in $words[1..($words.Count - 1)]) { $info.ArgumentList.Add($word) }
            $info.UseShellExecute = $false
            $info.RedirectStandardInput = $true
            $info.RedirectStandardOutput = $true
            $info.RedirectStandardError = $true
            $process = [Diagnostics.Process]::Start($info)
            # An entry that does not wait may have ended before it reads, which closes its input.
            try { $process.StandardInput.Write($Answer); $process.StandardInput.Close() } catch [IO.IOException] { Write-Verbose 'The entry read no answer.' }
            $out = $process.StandardOutput.ReadToEndAsync()
            $err = $process.StandardError.ReadToEndAsync()
            if (-not $process.WaitForExit(20000)) { $process.Kill($true); throw 'The entry did not end.' }
            return @{ Code = $process.ExitCode; Out = $out.Result + $err.Result }
        }
    }

    Context 'menu entries' {
        BeforeEach {
            $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            $paths = Get-LocalAIPaths -Root $root
            $settings = Get-LocalAISettings -DefaultsPath (Join-Path $repoRoot 'config/defaults.psd1')
            $folder = Join-Path $root 'applications/local-ai'
            $settings.Shortcuts.Folder = $folder
            $settings.ComfyUI.Dir = Join-Path $root 'ComfyUI'
            $settings.Ollama.Url = 'http://127.0.0.1:11434'
            # Not the launcher's install folder of this PC.
            $installRoot = Join-Path $root 'local-ai-launcher'
            $context = @{ Verb = 'shortcuts'; Paths = $paths; Settings = $settings; RepoRoot = $repoRoot; InstallRoot = $installRoot; Remove = $false }
        }

        It 'names the four entries by verb, each with its title, and leaves out the Ollama app' {
            $specs = @(Invoke-ModuleFunction 'Get-LocalAIShortcutSpec' @{ Settings = $settings; Paths = $paths })
            @($specs | ForEach-Object { $_.Name }) | Should -Be @('local-ai-start.desktop', 'local-ai-stop.desktop', 'local-ai-status.desktop', 'local-ai-update.desktop')
            @($specs | ForEach-Object { $_.Title }) | Should -Be @('Start Local AI', 'Stop Local AI', 'Status Local AI', 'Update Local AI')
            $specs[1].Description | Should -Not -BeLike '*Ollama app*'
        }

        It 'quotes an Exec argument as the Desktop Entry Specification asks' {
            Invoke-ModuleFunction 'ConvertTo-DesktopExecArgument' @{ Text = 'a "b" `c` $d \e 5%' } | Should -BeExactly '"a \\"b\\" \\`c\\` \\$d \\\\e 5%%"'
            ConvertFrom-TestDesktopExec (Invoke-ModuleFunction 'ConvertTo-DesktopExecArgument' @{ Text = 'a "b" `c` $d \e 5%' }) | Should -BeExactly 'a "b" `c` $d \e 5%'
        }

        It 'runs local-ai with the verb through a path of quotes, dollars and backslashes, and waits for Enter after <Verb> only when <Why>' -ForEach @(
            @{ Verb = 'start'; Exit = 0; Waits = $false; Why = 'it fails' }
            @{ Verb = 'start'; Exit = 4; Waits = $true; Why = 'it fails' }
            @{ Verb = 'status'; Exit = 0; Waits = $true; Why = 'always' }
            @{ Verb = 'update'; Exit = 0; Waits = $true; Why = 'always' }
        ) {
            $work = Join-Path $TestDrive "odd `"name`" `$HOME \x 100% $([guid]::NewGuid().ToString('N'))"
            $null = New-Item -ItemType Directory -Force -Path $work
            $target = Join-Path $work 'local-ai'
            # No execute bit: the entry runs it through sh.
            [IO.File]::WriteAllText($target, "echo `"ran `$1 in `$(pwd)`"`nexit $Exit`n")
            $text = Invoke-ModuleFunction 'Get-LocalAIDesktopEntryText' @{ Title = 'Start Local AI'; Description = 'Start it'; Target = $target; Verb = $Verb
                WorkFolder = $work }
            $run = Invoke-TestDesktopExec -Text $text
            $run.Code | Should -Be $Exit
            $run.Out | Should -BeLike "ran $Verb in *"
            if ($Waits) { $run.Out | Should -BeLike '*Press Enter to close this window.*' } else { $run.Out | Should -Not -BeLike '*Press Enter*' }
            $text | Should -BeLike "*`nTerminal=true`n*"
            Invoke-ModuleFunction 'Get-LocalAIDesktopEntryTarget' @{ Path = (Write-TestFile 'entry.desktop' $text) } | Should -BeExactly $target
        }

        It 'refuses a text with a line break, which would end the entry' {
            { Invoke-ModuleFunction 'Get-LocalAIDesktopEntryText' @{ Title = "a`nExec=rm"; Description = 'd'; Target = '/x/local-ai'; Verb = 'start'; WorkFolder = '/x' } } |
                Should -Throw -ExpectedMessage '*cannot hold the line break*'
        }

        It 'writes the entries for a git checkout, leaves them alone the next time, and -Remove deletes them with the folder' {
            $run = Invoke-ShortcutVerb -Context $context
            $run.Code | Should -Be @(0)
            foreach ($verb in 'start', 'stop', 'status', 'update') {
                $path = Join-Path $folder "local-ai-$verb.desktop"
                $text = [IO.File]::ReadAllText($path)
                $text | Should -BeLike "*`nExec=sh -c *`"$(Join-Path $repoRoot 'local-ai')`" $verb`n*"
                $text | Should -BeLike "*`nPath=$repoRoot`n*"
                Invoke-ModuleFunction 'Get-LocalAIDesktopEntryTarget' @{ Path = $path } | Should -BeExactly (Join-Path $repoRoot 'local-ai')
            }
            $run.Printed | Should -BeLike "*Created $(Join-Path $folder 'local-ai-start.desktop').*The menu folder $folder holds Start, Stop, Status and Update Local AI.*"
            $again = Invoke-ShortcutVerb -Context $context
            $again.Printed | Should -BeLike "*$(Join-Path $folder 'local-ai-update.desktop') is up to date.*"
            [IO.File]::WriteAllText((Join-Path $folder 'other.desktop'), 'other')
            $context.Remove = $true
            $removed = Invoke-ShortcutVerb -Context $context
            $removed.Printed | Should -BeLike "*Removed $(Join-Path $folder 'local-ai-start.desktop').*Kept $folder, which holds other files.*"
            Remove-Item -LiteralPath (Join-Path $folder 'other.desktop')
            $null = Invoke-ShortcutVerb -Context $context
            Test-Path -LiteralPath $folder | Should -BeFalse
        }

        It 'points the entries of a release install at the shim in the install folder, and replaces those of a git checkout' {
            $null = Invoke-ShortcutVerb -Context $context
            $null = Write-TestReleaseFolder -Path (Join-Path $installRoot 'versions/v1.3.0') -Tag 'v1.3.0'
            [IO.File]::WriteAllText((Join-Path $installRoot 'local-ai'), 'shim')
            $context.RepoRoot = Join-Path $installRoot 'versions/v1.3.0'
            $run = Invoke-ShortcutVerb -Context $context
            $shim = Join-Path $installRoot 'local-ai'
            $run.Printed | Should -BeLike "*Replaced $(Join-Path $folder 'local-ai-start.desktop'), which ran $(Join-Path $repoRoot 'local-ai').*"
            $text = [IO.File]::ReadAllText((Join-Path $folder 'local-ai-status.desktop'))
            $text | Should -BeLike "*`"$shim`" status`n*"
            $text | Should -BeLike "*`nPath=$installRoot`n*"
        }

        It 'throws when local-ai is not in the folder the entries would run' {
            $context.RepoRoot = Join-Path $root 'empty'
            $null = New-Item -ItemType Directory -Force -Path $context.RepoRoot
            { Invoke-ModuleFunction 'Set-LocalAIShortcut' @{ Context = $context } 6>$null } | Should -Throw -ExpectedMessage "Cannot find $(Join-Path $context.RepoRoot 'local-ai'), which the menu entries run."
            Test-Path -LiteralPath $folder | Should -BeFalse
        }

        It 'brings the entries of this release install up to date, and leaves those of a git checkout alone' {
            $null = Write-TestReleaseFolder -Path (Join-Path $installRoot 'versions/v1.3.0') -Tag 'v1.3.0'
            [IO.File]::WriteAllText((Join-Path $installRoot 'local-ai'), 'shim')
            $update = @{ Settings = $settings; Paths = $paths; RepoRoot = (Join-Path $installRoot 'versions/v1.3.0'); InstallRoot = $installRoot }
            # None yet: none come.
            Invoke-ModuleFunction 'Update-LocalAIShortcut' @{ Context = $update } 6>$null | Should -BeNullOrEmpty
            Test-Path -LiteralPath $folder | Should -BeFalse
            # The git checkout's: they stay.
            $null = Invoke-ShortcutVerb -Context $context
            $null = Invoke-ModuleFunction 'Update-LocalAIShortcut' @{ Context = $update } 6>$null
            Invoke-ModuleFunction 'Get-LocalAIDesktopEntryTarget' @{ Path = (Join-Path $folder 'local-ai-start.desktop') } | Should -BeExactly (Join-Path $repoRoot 'local-ai')
            # This install's, without Update Local AI: it comes.
            $context.RepoRoot = $update.RepoRoot
            $null = Invoke-ShortcutVerb -Context $context
            Remove-Item -LiteralPath (Join-Path $folder 'local-ai-update.desktop')
            $printed = @(Invoke-ModuleFunction 'Update-LocalAIShortcut' @{ Context = $update } 6>&1 | ForEach-Object { "$_" })
            $printed | Should -Contain "Bringing the launcher's menu entries up to date..."
            Invoke-ModuleFunction 'Get-LocalAIDesktopEntryTarget' @{ Path = (Join-Path $folder 'local-ai-update.desktop') } | Should -BeExactly (Join-Path $installRoot 'local-ai')
        }

        It 'has uninstall list the entries there are, and say why it keeps them when the folder is not a full path' {
            $null = Invoke-ShortcutVerb -Context $context
            Remove-Item -LiteralPath (Join-Path $folder 'local-ai-stop.desktop')
            $plan = Invoke-ModuleFunction 'Get-LocalAIUninstallPlan' @{ Settings = $settings; Paths = $paths; Stamp = @{}; State = @{} }
            $item = @($plan.Items | Where-Object { $_.Kind -eq 'Shortcuts' })
            $item.Count | Should -Be 1
            $item[0].Text | Should -BeExactly "the menu entries local-ai-start.desktop, local-ai-status.desktop, local-ai-update.desktop in $folder"
            $settings.Shortcuts.Folder = 'applications/local-ai'
            $plan = Invoke-ModuleFunction 'Get-LocalAIUninstallPlan' @{ Settings = $settings; Paths = $paths; Stamp = @{}; State = @{} }
            @($plan.Items | Where-Object { $_.Kind -eq 'Shortcuts' }).Count | Should -Be 0
            $plan.Kept | Should -Contain "the shortcuts: Shortcuts.Folder 'applications/local-ai' is not a full path."
        }
    }

    Context 'keep-awake' {
        BeforeEach {
            # A stand-in under a name of its own, so that the real systemd-inhibit never keeps this PC awake: it writes its arguments, then runs the
            # program it was given, as systemd-inhibit does.
            $fakeBin = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            $null = New-Item -ItemType Directory -Force -Path $fakeBin
            $log = Join-Path $fakeBin 'arguments.txt'
            [IO.File]::WriteAllText((Join-Path $fakeBin 'local-ai-test-inhibit'), (
                    "#!/bin/sh`nprintf '%s\n' `"`$@`" >>'$log'`nwhile [ `$# -gt 0 ]; do case `"`$1`" in --*) shift ;; *) break ;; esac; done`nexec `"`$@`"`n"))
            & chmod +x (Join-Path $fakeBin 'local-ai-test-inhibit')
            $savedPath = $env:PATH
            $env:PATH = "$fakeBin$([IO.Path]::PathSeparator)$env:PATH"
            & (Get-Module LocalAI) { $script:LocalAIKeepAwakeCommand = 'local-ai-test-inhibit' }
        }

        AfterEach {
            Set-LocalAIKeepAwake -Enabled $false
            & (Get-Module LocalAI) { $script:LocalAIKeepAwakeCommand = 'local-ai-test-no-keep-awake' }
            $env:PATH = $savedPath
        }

        It 'holds an idle and sleep block for as long as this process runs, starts it once, and ends it on -Enabled $false' {
            Set-LocalAIKeepAwake -Enabled $true
            Set-LocalAIKeepAwake -Enabled $true
            $process = & (Get-Module LocalAI) { $script:LocalAIKeepAwake }
            $process | Should -Not -BeNullOrEmpty
            $deadline = [DateTime]::UtcNow.AddSeconds(10)
            while (-not (Test-Path -LiteralPath $log) -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 50 }
            $lines = @([IO.File]::ReadAllLines($log))
            $lines[0..3] | Should -Be @('--what=idle:sleep', '--who=Local AI launcher', '--why=local-ai install or update is running', '--mode=block')
            $lines[-1] | Should -BeExactly ([string]$PID)
            @($lines | Where-Object { $_ -eq '--mode=block' }).Count | Should -Be 1
            $process.HasExited | Should -BeFalse
            $processId = $process.Id
            Set-LocalAIKeepAwake -Enabled $false
            & (Get-Module LocalAI) { $script:LocalAIKeepAwake } | Should -BeNullOrEmpty
            # Gone, and with it the loop it ran, which names this process.
            Test-Path -LiteralPath "/proc/$processId" | Should -BeFalse
            $loops = @(Get-ChildItem -LiteralPath '/proc' -Directory | Where-Object { $_.Name -match '^\d+$' } | Where-Object {
                    try { [IO.File]::ReadAllText("/proc/$($_.Name)/cmdline").Contains("kill -0") -and [IO.File]::ReadAllText("/proc/$($_.Name)/cmdline").EndsWith("`0$PID`0") } catch { $false }
                })
            $loops.Count | Should -Be 0
        }

        It 'does nothing without the program on PATH, and -WhatIf starts nothing' {
            & (Get-Module LocalAI) { $script:LocalAIKeepAwakeCommand = 'local-ai-test-no-keep-awake' }
            Set-LocalAIKeepAwake -Enabled $true
            & (Get-Module LocalAI) { $script:LocalAIKeepAwake } | Should -BeNullOrEmpty
            & (Get-Module LocalAI) { $script:LocalAIKeepAwakeCommand = 'local-ai-test-inhibit' }
            Set-LocalAIKeepAwake -Enabled $true -WhatIf
            & (Get-Module LocalAI) { $script:LocalAIKeepAwake } | Should -BeNullOrEmpty
            Test-Path -LiteralPath $log | Should -BeFalse
        }
    }

    Context 'doctor checks' {
        BeforeEach {
            $settings = Get-LocalAISettings -DefaultsPath (Join-Path $repoRoot 'config/defaults.psd1')
            $settings.Images.Enabled = $true
            $settings.Images.UnloadChat = $true
            $meminfo = Write-TestFile "proc-$([guid]::NewGuid().ToString('N'))/meminfo" ("MemTotal:       32768000 kB`nMemFree:         1000 kB`n" +
                "SwapTotal:       8388608 kB`nCommitLimit:    16777216 kB`n")
            $overcommitFile = Write-TestFile "proc-$([guid]::NewGuid().ToString('N'))/overcommit_memory" "2`n"
        }

        It 'reads memory, swap, the commit limit and the overcommit mode' {
            $memory = Invoke-ModuleFunction 'Get-LinuxMemoryStatus' @{ MeminfoPath = $meminfo; OvercommitPath = $overcommitFile }
            $memory.TotalBytes | Should -Be (32768000L * 1024)
            $memory.SwapBytes | Should -Be 8GB
            $memory.CommitLimitBytes | Should -Be 16GB
            $memory.Overcommit | Should -Be 2
            [IO.File]::WriteAllText($meminfo, "MemTotal: 1 kB`n")
            { Invoke-ModuleFunction 'Get-LinuxMemoryStatus' @{ MeminfoPath = $meminfo; OvercommitPath = $overcommitFile } } | Should -Throw -ExpectedMessage '*names no SwapTotal*'
        }

        It 'gives advice when strict overcommit leaves less than 20 GB for the reload of Images.UnloadChat, and none <Case>' -ForEach @(
            @{ Case = 'by default'; Overcommit = 0; Limit = 16GB; Unload = $true; Advice = $false }
            @{ Case = 'with a larger commit limit'; Overcommit = 2; Limit = 24GB; Unload = $true; Advice = $false }
            @{ Case = 'without UnloadChat'; Overcommit = 2; Limit = 16GB; Unload = $false; Advice = $false }
            @{ Case = 'unless it is strict and small'; Overcommit = 2; Limit = 16GB; Unload = $true; Advice = $true }
        ) {
            $settings.Images.UnloadChat = $Unload
            Mock Get-LinuxMemoryStatus -ModuleName LocalAI -MockWith { @{ TotalBytes = 32GB; SwapBytes = 0; CommitLimitBytes = $Limit; Overcommit = $Overcommit } }.GetNewClosure()
            $section = Invoke-ModuleFunction 'Get-StatusDoctorSection' @{ Settings = $settings; RepoRoot = $repoRoot }
            $section.Data.memory.overcommit | Should -Be $Overcommit
            @($section.Lines | Where-Object { $_.text -like 'Memory 32.0 GB, swap 0 KB; vm.overcommit_memory*' }).Count | Should -Be 1
            @($section.Lines | Where-Object { $_.level -eq 'advice' -and $_.text -like '*vm.overcommit_memory 2*' }).Count | Should -Be ([int]$Advice)
        }

        It 'names the local-ai that runs by its name and where its link leads, and the program that keeps the PC awake' {
            $bin = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            $null = New-Item -ItemType Directory -Force -Path $bin
            $null = [IO.File]::CreateSymbolicLink((Join-Path $bin 'local-ai'), (Join-Path $repoRoot 'local-ai'))
            [IO.File]::WriteAllText((Join-Path $bin 'local-ai-test-inhibit'), "#!/bin/sh`n")
            & chmod +x (Join-Path $bin 'local-ai-test-inhibit')
            $savedPath = $env:PATH
            try {
                $env:PATH = $bin
                & (Get-Module LocalAI) { $script:LocalAIKeepAwakeCommand = 'local-ai-test-inhibit' }
                $section = Invoke-ModuleFunction 'Get-StatusDoctorSection' @{ Settings = $settings; RepoRoot = $repoRoot }
                $env:PATH = Join-Path $TestDrive 'nothing-here'
                & (Get-Module LocalAI) { $script:LocalAIKeepAwakeCommand = 'local-ai-test-no-keep-awake' }
                $bare = Invoke-ModuleFunction 'Get-StatusDoctorSection' @{ Settings = $settings; RepoRoot = $repoRoot }
            } finally {
                $env:PATH = $savedPath
                & (Get-Module LocalAI) { $script:LocalAIKeepAwakeCommand = 'local-ai-test-no-keep-awake' }
                Invoke-TestLinkRemoval (Join-Path $bin 'local-ai')
            }
            $section.Data.localAiCommand.target | Should -BeExactly (Join-Path $repoRoot 'local-ai')
            @($section.Lines.text) | Should -Contain "local-ai runs $(Join-Path $bin 'local-ai') by its name, which leads to $(Join-Path $repoRoot 'local-ai')."
            @($section.Lines.text) | Should -Contain "install and update keep this PC from going idle or to sleep through $(Join-Path $bin 'local-ai-test-inhibit')."
            $bare.Data.localAiCommand | Should -BeNullOrEmpty
            $bare.Data.keepAwake | Should -BeNullOrEmpty
            @($bare.Lines | Where-Object { $_.text -like 'No local-ai is on PATH*' }).Count | Should -Be 1
            @($bare.Lines | Where-Object { $_.text -like 'systemd-inhibit is not on PATH*' }).Count | Should -Be 1
        }
    }
}

Describe 'One launcher run at a time across Linux sessions' -Tag 'Linux' {
    # Each terminal window is a session of its own on Linux. A holder takes the launcher's lock in one new session (setsid), and local-ai.ps1
    # runs in another. settings.psd1 does not parse, so a verb that gets past the lock stops there and changes nothing.
    BeforeAll {
        $base = Join-Path $TestDrive 'sessions'
        $data = Join-Path $base 'data'
        $config = Join-Path $base 'config'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $config 'local-ai'), $data
        [IO.File]::WriteAllText((Join-Path $config 'local-ai/settings.psd1'), '@{ Model = ')
        $release = Join-Path $base 'release'
        $ready = Join-Path $base 'ready'
        $launcher = Join-Path $PSScriptRoot '../src/local-ai.ps1'
        $module = Join-Path $PSScriptRoot '../src/LocalAI.psm1'

        # Start pwsh with $Arguments in a session of its own, with the data and settings folders of this test and no input, and return
        # @{ Process; Log }: its output goes to the file Log, which Get-TestSessionOutput reads while it runs.
        function Invoke-TestSessionProcess([string[]]$Arguments) {
            $log = Join-Path $base "$([guid]::NewGuid().ToString('N')).log"
            $info = New-Object Diagnostics.ProcessStartInfo -ArgumentList '/bin/sh'
            foreach ($argument in @('-c', 'out=$1; shift; exec setsid --wait "$@" < /dev/null > "$out" 2>&1', 'sh', $log, (Join-Path $PSHOME 'pwsh'),
                    '-NoProfile', '-NonInteractive') + $Arguments) { $info.ArgumentList.Add($argument) }
            $info.Environment['XDG_DATA_HOME'] = $data
            $info.Environment['XDG_CONFIG_HOME'] = $config
            $info.UseShellExecute = $false
            return @{ Process = [Diagnostics.Process]::Start($info); Log = $log }
        }

        # Return what the process from Invoke-TestSessionProcess has printed so far.
        function Get-TestSessionOutput([hashtable]$Run) {
            if (-not (Test-Path -LiteralPath $Run.Log)) { return '' }
            return [IO.File]::ReadAllText($Run.Log)
        }

        # Return the session id of the process $ProcessId from /proc.
        function Get-TestSessionId([int]$ProcessId) {
            $stat = [IO.File]::ReadAllText("/proc/$ProcessId/stat")
            return [int](($stat.Substring($stat.LastIndexOf(')') + 2) -split ' ')[3])
        }
    }

    BeforeEach {
        Remove-Item -LiteralPath $release, $ready -Force -ErrorAction SilentlyContinue
        # The holder takes the lock as a launcher run does, writes its session id and holds the lock until the file $release appears.
        $holder = Invoke-TestSessionProcess @('-Command', ("Import-Module '$module'; `$lock = Enter-LocalAILock -TimeoutSeconds 0; if (-not `$lock) { exit 3 }; " +
                "`$stat = [IO.File]::ReadAllText('/proc/self/stat'); [IO.File]::WriteAllText('$ready', (`$stat.Substring(`$stat.LastIndexOf(')') + 2) -split ' ')[3]); " +
                "`$until = (Get-Date).AddSeconds(60); while (-not (Test-Path -LiteralPath '$release') -and (Get-Date) -lt `$until) { Start-Sleep -Milliseconds 100 }; " +
                'Exit-LocalAILock $lock'))
        $timer = [Diagnostics.Stopwatch]::StartNew()
        while (-not (Test-Path -LiteralPath $ready) -and -not $holder.Process.HasExited -and $timer.Elapsed.TotalSeconds -lt 30) { Start-Sleep -Milliseconds 100 }
        if (-not (Test-Path -LiteralPath $ready)) { throw "The holder did not take the lock: $(Get-TestSessionOutput -Run $holder)" }
    }

    AfterEach {
        [IO.File]::WriteAllText($release, 'go')
        if (-not $holder.Process.WaitForExit(30000)) { $holder.Process.Kill($true) }
    }

    It 'holds the lock in a session of its own' {
        [int](Get-Content -LiteralPath $ready) | Should -Not -Be (Get-TestSessionId -ProcessId $PID)
    }

    It 'stops a start in another session at once with exit code 1' {
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $run = Invoke-TestSessionProcess @('-File', $launcher, 'start', '-NoBrowser')
        $run.Process.WaitForExit(60000) | Should -BeTrue
        $run.Process.WaitForExit()
        $timer.Elapsed.TotalSeconds | Should -BeLessThan 30
        $run.Process.ExitCode | Should -Be 1
        (Get-TestSessionOutput -Run $run) | Should -BeLike '*Another launcher run is active. Wait for it to finish, then try again.*'
        $holder.Process.HasExited | Should -BeFalse
    }

    It 'makes install in another session wait until the run before it has finished' {
        $run = Invoke-TestSessionProcess @('-File', $launcher, 'install')
        $timer = [Diagnostics.Stopwatch]::StartNew()
        while (-not $run.Process.HasExited -and $timer.Elapsed.TotalSeconds -lt 30 -and -not ((Get-TestSessionOutput -Run $run) -like '*waiting up to 300 s*')) { Start-Sleep -Milliseconds 100 }
        (Get-TestSessionOutput -Run $run) | Should -BeLike '*Another launcher run is active; waiting up to 300 s for it to finish...*'
        Start-Sleep -Seconds 2
        $run.Process.HasExited | Should -BeFalse
        [IO.File]::WriteAllText($release, 'go')
        $run.Process.WaitForExit(60000) | Should -BeTrue
        $run.Process.WaitForExit()
        # Past the lock, install reads settings.psd1, which does not parse.
        $run.Process.ExitCode | Should -Be 1
        (Get-TestSessionOutput -Run $run) | Should -BeLike '*settings.psd1*'
    }
}
