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
        ($output -join "`n") | Should -BeLike "*Kept $($busy): sleep (PID $($running.Id)) runs from it. Run local-ai stop, and the next install removes it.*"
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
                    '    Launcher  = @{ CheckForUpdates = $false }'
                    '}'
                ) -join "`n"))
        # The stand-ins where install would put Ollama and where uv would put Open WebUI.
        $ollama = Join-Path $paths.Tools 'ollama-0.40.23/bin/ollama'
        $webUI = Join-Path $root 'uv-bin/open-webui'
        foreach ($pair in @(@($ollama, 'ollama'), @($webUI, 'open-webui'))) {
            $null = New-Item -ItemType Directory -Force -Path (Split-Path $pair[0] -Parent)
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot "fakes/$($pair[1])") -Destination $pair[0]
            & chmod +x $pair[0]
        }
        Write-LocalAIState -Path $paths.InstallStamp -State @{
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

    It 'leaves out the images and file tools that the settings turn on, with a warning each' {
        $text = [IO.File]::ReadAllText($paths.Settings).TrimEnd().TrimEnd('}')
        [IO.File]::WriteAllText($paths.Settings, $text + "    Images = @{ Enabled = `$true }`n    Files = @{ Root = '$root' }`n}")
        $output = Invoke-LocalAI -Verb start -NoBrowser -Root $root -LockName $lockName 3>&1 6>&1
        ($output -join "`n") | Should -BeLike '*Images are off for this start: they do not run on Linux yet.*'
        ($output -join "`n") | Should -BeLike '*The file tools are off for this start: they do not run on Linux yet.*'
        $output[-1] | Should -Be 2
        $null = Invoke-LocalAI -Verb stop -Root $root -LockName $lockName 6>$null
    }

    It 'installs the pinned tools before it starts ollama serve' {
        $calls = New-Object System.Collections.Generic.List[string]
        Mock Install-LocalAITool -ModuleName LocalAI -MockWith {
            $calls.Add($Name)
            if ($Name -eq 'Ollama') { Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'fakes/ollama') -Destination $ollama; & chmod +x $ollama }
            @{}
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
}
