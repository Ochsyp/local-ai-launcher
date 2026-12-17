# Pester 6 tests of tests\run-checks.ps1: how it ends when Pester runs no test. Each runs the script
# in a child process of the same PowerShell, with -SkipAnalyzer, so the run here is not changed.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '',
    Justification = 'Pester shares BeforeAll variables with the It blocks.')]
param()

BeforeAll {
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
