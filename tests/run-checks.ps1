# -------------------------------------------------------
#                     LOCAL AI CHECKS
# -------------------------------------------------------
#
# Runs PSScriptAnalyzer 1.25.0 over src, config, tests, ci and .github with
# PSScriptAnalyzerSettings.psd1, then Pester 6.2.0 over the *.Tests.ps1 files in tests, as CI
# does. Run it in Windows PowerShell 5.1 from the repository root:
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\run-checks.ps1
# On Linux, run it in PowerShell 7.5 or later with -SkipAnalyzer, as ci/system does:
#   pwsh -NoProfile -File tests/run-checks.ps1 -SkipAnalyzer
# Tests tagged Windows run on Windows only, those tagged Linux on Linux only, and the rest on both.
# -SkipAnalyzer or -SkipPester leaves that step out, and -Filter runs only the tests whose full
# name matches it, such as -Filter '*Invoke-Native*'. While it runs, LOCALAPPDATA, and on Windows
# APPDATA, TEMP and TMP, on Linux HOME, XDG_DATA_HOME, XDG_CONFIG_HOME, XDG_CACHE_HOME, XDG_RUNTIME_DIR and TMPDIR,
# are new empty folders inside one scratch folder below the temp folder, which LOCAL_AI_TEST_SCRATCH
# names, so no test reaches a real install or the user's own folders; tests\TestScratch.ps1 refuses
# a run without them. That folder is removed at the end and the variables set back. Exits 0 when the
# analyzer finds nothing and no test fails, else 1; also 1 when Pester runs no test at all.

param(
    [switch]$SkipAnalyzer,
    [switch]$SkipPester,
    [string]$Filter
)

$ErrorActionPreference = 'Stop'

# Import the module $Name at exactly $Version, after unloading any other version of it from this
# session. Throws naming the Install-Module command when that version is not installed.
function Import-PinnedModule {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][version]$Version
    )
    $installed = @(Get-Module -ListAvailable -Name $Name | Where-Object { $_.Version -eq $Version })
    if ($installed.Count -eq 0) {
        throw ("$Name $Version is not installed. Install it with: " +
            "Install-Module -Name $Name -RequiredVersion $Version -Repository PSGallery -Scope CurrentUser -Force -SkipPublisherCheck")
    }
    Get-Module -Name $Name | Where-Object { $_.Version -ne $Version } | Remove-Module -Force
    Import-Module -Name $Name -RequiredVersion $Version -Force
}

$repoRoot = Split-Path $PSScriptRoot -Parent
$onWindows = [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT
# The variables that name the folders the launcher, and the programs the tests run, write to, each with its folder
# inside the scratch folder; LOCAL_AI_TEST_SCRATCH names that folder for tests\TestScratch.ps1.
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('localai-checks-' + [guid]::NewGuid().ToString('N'))
$folders = if ($onWindows) {
    [ordered]@{ LOCALAPPDATA = 'LocalAppData'; APPDATA = 'AppData'; TEMP = 'Temp'; TMP = 'Temp' }
} else {
    [ordered]@{ LOCALAPPDATA = 'LocalAppData'; HOME = 'home'; XDG_DATA_HOME = 'share'; XDG_CONFIG_HOME = 'config'; XDG_CACHE_HOME = 'cache'; XDG_RUNTIME_DIR = 'runtime'; TMPDIR = 'tmp' }
}
$saved = @{}
foreach ($name in @($folders.Keys) + 'LOCAL_AI_TEST_SCRATCH') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
$exitCode = 1
Push-Location -LiteralPath $repoRoot
try {
    $null = New-Item -ItemType Directory -Path $scratch
    [IO.File]::WriteAllText((Join-Path $scratch '.local-ai-test-scratch'), "A scratch folder of tests/run-checks.ps1, removed at its end.`n")
    foreach ($name in $folders.Keys) {
        $folder = Join-Path $scratch $folders[$name]
        $null = New-Item -ItemType Directory -Force -Path $folder
        [Environment]::SetEnvironmentVariable($name, $folder)
    }
    $env:LOCAL_AI_TEST_SCRATCH = $scratch
    Write-Output "Scratch folder: $scratch"
    . (Join-Path $PSScriptRoot 'TestScratch.ps1')
    $failed = $false

    if (-not $SkipAnalyzer) {
        Import-PinnedModule -Name 'PSScriptAnalyzer' -Version '1.25.0'
        $settings = Join-Path $repoRoot 'PSScriptAnalyzerSettings.psd1'
        # PSScriptAnalyzer 1.25.0 takes one folder per -Path. ci holds the CI stages, .github the release scripts.
        $found = @('src', 'config', 'tests', 'ci', '.github' | ForEach-Object { Invoke-ScriptAnalyzer -Path (Join-Path $repoRoot $_) -Recurse -Settings $settings })
        Write-Output "Analyzer findings: $($found.Count)"
        if ($found.Count -gt 0) {
            $failed = $true
            $found | Format-Table -AutoSize -Wrap RuleName, Severity, ScriptName, Line, Message | Out-String -Width 220
        }
    }

    if (-not $SkipPester) {
        Import-PinnedModule -Name 'Pester' -Version '6.2.0'
        $config = New-PesterConfiguration
        # Pester runs only the *.Tests.ps1 files it finds there, so not this script.
        $config.Run.Path = Join-Path $repoRoot 'tests'
        $config.Run.PassThru = $true
        $config.Output.Verbosity = 'Normal'
        if ($Filter) { $config.Filter.FullName = $Filter }
        # The other platform's tests count as not run, which no check below mistakes for a skip.
        $config.Filter.ExcludeTag = if ($onWindows) { 'Linux' } else { 'Windows' }
        # Splatted, since the analyzer's 5.1 profile knows only the in-box Pester 3.4, whose Invoke-Pester has no -Configuration.
        $pesterArguments = @{ Configuration = $config }
        $result = Invoke-Pester @pesterArguments
        # With no test file at all, Pester writes an error and returns nothing.
        if ($null -eq $result) { throw 'Pester ran no test: it found no test file.' }
        Write-Output "Pester: Passed=$($result.PassedCount) Failed=$($result.FailedCount) Skipped=$($result.SkippedCount) NotRun=$($result.NotRunCount)"
        # A test file that does not load, or a BeforeAll that throws, fails no single test.
        $broken = $result.FailedBlocksCount + $result.FailedContainersCount
        if ($broken -gt 0) {
            Write-Output "Pester: FailedBlocks=$($result.FailedBlocksCount) FailedContainers=$($result.FailedContainersCount)"
        }
        # Pester passes a run in which no test ran, as when -Filter matches none or every test is skipped.
        $ran = $result.PassedCount + $result.FailedCount
        if ($ran -eq 0 -and $broken -eq 0) { Write-Output 'Pester ran no test: -Filter matches none, or every test was skipped.' }
        if ($result.FailedCount -gt 0 -or $broken -gt 0 -or $ran -eq 0) { $failed = $true }
    }

    if (-not $failed) { $exitCode = 0 }
} catch {
    Write-Host "The checks stopped: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace
} finally {
    foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
    Pop-Location
    try {
        if ([IO.Directory]::Exists($scratch)) {
            $leftover = @(Get-ChildItem -LiteralPath (Join-Path $scratch 'LocalAppData') -Force -ErrorAction SilentlyContinue)
            Write-Output "Temp LOCALAPPDATA entries after run: $($leftover.Count)"
            # Unlike Remove-Item in 5.1, Directory.Delete removes a junction left inside without entering it.
            [IO.Directory]::Delete($scratch, $true)
        }
    } catch {
        Write-Warning "Could not remove $scratch`: $($_.Exception.Message)"
    }
}
exit $exitCode
