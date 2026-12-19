# Pester 6 tests of tests\run-checks.ps1: how it ends when Pester runs no test. Each runs the script
# in a child process of the same PowerShell, with -SkipAnalyzer, so the run here is not changed.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '',
    Justification = 'Pester shares BeforeAll variables with the It blocks.')]
param()

BeforeAll {
    # Refuses the run unless run-checks.ps1 gave it scratch folders.
    . (Join-Path $PSScriptRoot 'TestScratch.ps1')
    $script = Join-Path $PSScriptRoot 'run-checks.ps1'
    # The same PowerShell as this run: Windows PowerShell 5.1, as CI runs it, or PowerShell 7.
    $shell = if ($PSVersionTable.PSEdition -ceq 'Core') { Join-Path $PSHOME 'pwsh' } else { Join-Path $PSHOME 'powershell.exe' }
}

Describe 'run-checks.ps1' {
    It 'ends with 1 and says so when its filter matches no test, as when Pester runs none' {
        # Windows PowerShell 5.1 turns each line on stderr into an error record, which must not stop this test.
        $ErrorActionPreference = 'Continue'
        $output = @(& $shell -NoProfile -ExecutionPolicy Bypass -File $script -SkipAnalyzer -Filter '*no test has this name*' 2>&1 | ForEach-Object { "$_" }) -join "`n"
        $LASTEXITCODE | Should -Be 1
        $output | Should -BeLike '*Pester ran no test*'
    }
}

Describe 'The scratch folder guard (TestScratch.ps1)' {
    BeforeEach {
        # A scratch folder as run-checks.ps1 makes it, with this platform's variables inside it.
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $root
        [IO.File]::WriteAllText((Join-Path $root '.local-ai-test-scratch'), 'mark')
        $realHome = Join-Path $TestDrive 'real-home'
        $linux = @{ LOCAL_AI_TEST_SCRATCH = $root; HOME = "$root/home"; XDG_DATA_HOME = "$root/share"; XDG_CONFIG_HOME = "$root/config"
            XDG_CACHE_HOME = "$root/cache"; XDG_RUNTIME_DIR = "$root/runtime"; TMPDIR = "$root/tmp"; LOCALAPPDATA = "$root/LocalAppData" }
        $assert = {
            param([hashtable]$Environment, [string]$Temp = "$root/tmp/", [string]$RealHome = $realHome)
            Assert-LocalAITestScratch -Environment $Environment -RealHome $RealHome -TempPath $Temp -OnWindows $false
        }
    }

    It 'lets a run go on whose folders all lie in the scratch folder that run-checks.ps1 made' {
        { & $assert $linux } | Should -Not -Throw
    }

    It 'refuses a run with the real <Name>, or without it' -ForEach @(
        @{ Name = 'HOME' }, @{ Name = 'XDG_DATA_HOME' }, @{ Name = 'XDG_CONFIG_HOME' }, @{ Name = 'XDG_CACHE_HOME' }, @{ Name = 'XDG_RUNTIME_DIR' }, @{ Name = 'TMPDIR' }, @{ Name = 'LOCALAPPDATA' }
    ) {
        $linux[$Name] = $realHome
        { & $assert $linux } | Should -Throw -ExpectedMessage "The tests refuse to run: $Name is '$realHome', which is not inside the scratch folder*run-checks.ps1*"
        $linux.Remove($Name)
        { & $assert $linux } | Should -Throw -ExpectedMessage "The tests refuse to run: $Name is '', *"
    }

    It 'refuses a run whose temp folder lies elsewhere, as when TMPDIR is set after .NET read it' {
        { & $assert $linux -Temp "$realHome/tmp/" } | Should -Throw -ExpectedMessage "The tests refuse to run: the temp folder is '$realHome/tmp/'*"
    }

    It 'refuses a run without a scratch folder, or with one that run-checks.ps1 did not mark' {
        $linux.Remove('LOCAL_AI_TEST_SCRATCH')
        { & $assert $linux } | Should -Throw -ExpectedMessage '*LOCAL_AI_TEST_SCRATCH names no scratch folder that run-checks.ps1 made*'
        $linux['LOCAL_AI_TEST_SCRATCH'] = $root
        [IO.File]::Delete((Join-Path $root '.local-ai-test-scratch'))
        { & $assert $linux } | Should -Throw -ExpectedMessage '*LOCAL_AI_TEST_SCRATCH names no scratch folder that run-checks.ps1 made*'
    }

    It 'refuses a scratch folder that is the real home folder or holds it' {
        { & $assert $linux -RealHome $root } | Should -Throw -ExpectedMessage "*the scratch folder * is the real home folder $root or holds it*"
        { & $assert $linux -RealHome (Join-Path $root 'home') } | Should -Throw -ExpectedMessage '*is the real home folder*or holds it*'
    }

    It 'checks LOCALAPPDATA, APPDATA, TEMP and TMP on Windows' {
        $windows = @{ LOCAL_AI_TEST_SCRATCH = $root; LOCALAPPDATA = "$root/LocalAppData"; APPDATA = "$root/AppData"; TEMP = "$root/Temp"; TMP = "$root/Temp" }
        { Assert-LocalAITestScratch -Environment $windows -RealHome $realHome -TempPath "$root/Temp/" -OnWindows $true } | Should -Not -Throw
        $windows['APPDATA'] = $realHome
        { Assert-LocalAITestScratch -Environment $windows -RealHome $realHome -TempPath "$root/Temp/" -OnWindows $true } |
            Should -Throw -ExpectedMessage "The tests refuse to run: APPDATA is '$realHome'*"
    }

    It 'finds the home folder in the account database, not in HOME, which this run changed' -Tag 'Linux' {
        $realHome = Get-TestRealHome
        $realHome | Should -Not -BeNullOrEmpty
        $realHome | Should -Not -Be $env:HOME
        [IO.Directory]::Exists($realHome) | Should -BeTrue
    }

    It 'has every test file load it first, before any test body runs' {
        foreach ($file in @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.Tests.ps1')) {
            $ast = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
            $first = @($ast.EndBlock.Statements | Where-Object {
                    $_ -is [Management.Automation.Language.PipelineAst] -and $_.PipelineElements[0].GetCommandName() -eq 'BeforeAll'
                })[0]
            $first | Should -Not -BeNullOrEmpty -Because "$($file.Name) needs a BeforeAll that loads the guard"
            $block = $first.PipelineElements[0].CommandElements[1].ScriptBlock.EndBlock.Statements[0].Extent.Text
            $block | Should -Match "^\. \(Join-Path \`$PSScriptRoot '(TestScratch|LocalAI\.TestSetup)\.ps1'\)$" -Because $file.Name
        }
        $setup = [Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'LocalAI.TestSetup.ps1'), [ref]$null, [ref]$null)
        $setup.EndBlock.Statements[0].Extent.Text | Should -BeExactly ". (Join-Path `$PSScriptRoot 'TestScratch.ps1')"
    }

    It 'refuses a Pester run with the real HOME before any test body runs' -Tag 'Linux' {
        # A test file whose one test leaves a mark; Pester runs it in a child pwsh whose HOME is the real one. Its other folders stay
        # in this scratch folder, so the child writes nothing to the real home.
        $mark = Join-Path $TestDrive 'test-body-ran'
        $file = Join-Path $TestDrive 'Guarded.Tests.ps1'
        [IO.File]::WriteAllText($file, ("BeforeAll { . '$(Join-Path $PSScriptRoot 'TestScratch.ps1')' }`n" +
                "Describe 'guarded' { It 'leaves a mark' { [IO.File]::WriteAllText('$mark', 'ran') } }`n"))
        $info = New-Object Diagnostics.ProcessStartInfo -ArgumentList (Join-Path $PSHOME 'pwsh')
        foreach ($argument in '-NoProfile', '-NonInteractive', '-Command', ("`$r = Invoke-Pester -Path '$file' -PassThru -Output None; " +
                "'failed containers: ' + `$r.FailedContainersCount; 'passed: ' + `$r.PassedCount; `$r.Containers[0].ErrorRecord[0].Exception.Message")) {
            $info.ArgumentList.Add($argument)
        }
        $info.Environment['HOME'] = Get-TestRealHome
        $info.UseShellExecute = $false
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        $process = [Diagnostics.Process]::Start($info)
        $out = $process.StandardOutput.ReadToEndAsync()
        $err = $process.StandardError.ReadToEndAsync()
        $process.WaitForExit()
        $lines = @(($out.Result + $err.Result) -split "`n" | ForEach-Object { $_.TrimEnd() } | Where-Object { $_ })
        $lines | Should -Contain 'failed containers: 1'
        $lines | Should -Contain 'passed: 0'
        ($lines -join "`n") | Should -BeLike "*The tests refuse to run: HOME is '$(Get-TestRealHome)', which is not inside the scratch folder*"
        Test-Path -LiteralPath $mark | Should -BeFalse
    }
}
