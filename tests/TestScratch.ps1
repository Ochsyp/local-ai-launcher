# -------------------------------------------------------
#                 LOCAL AI TEST SCRATCH GUARD
# -------------------------------------------------------
#
# Dot-sourced first by the BeforeAll of every tests\*.Tests.ps1 file, through tests\LocalAI.TestSetup.ps1
# or directly, and by tests\run-checks.ps1 before Pester starts. It throws, so that no test body runs,
# unless run-checks.ps1 has put the folders where the launcher and the programs it runs keep their files
# into a scratch folder: on Linux HOME, XDG_DATA_HOME, XDG_CONFIG_HOME, XDG_CACHE_HOME, XDG_RUNTIME_DIR, TMPDIR and
# LOCALAPPDATA, on Windows LOCALAPPDATA, APPDATA, TEMP and TMP. Without that, a default such as
# ComfyUI.Dir (~/ComfyUI) or the temp folder that holds the transcripts of status and uninstall would
# reach the real folders of the user who runs the tests. Pester runs only *.Tests.ps1 files, so not this
# one.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '',
    Justification = 'Dot-sourced: the functions stay for the file that sources it.')]
param()

# Return the home folder of the user this process runs as, from the account database, not from HOME, which a
# test run changes; on Windows the profile folder, which .NET reads from Windows and not from USERPROFILE.
function Get-TestRealHome {
    [CmdletBinding()]
    [OutputType([string])]
    param()
    if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) { return [Environment]::GetFolderPath('UserProfile') }
    $uid = ([string](& id -u)).Trim()
    $entry = [string](& getent passwd $uid 2>$null)
    if (-not $entry) { $entry = @([IO.File]::ReadAllLines('/etc/passwd') | Where-Object { $_.Split(':')[2] -ceq $uid })[0] }
    $fields = ([string]$entry).Split(':')
    if ($fields.Count -lt 6 -or -not $fields[5]) { throw "The account database names no home folder for user $uid." }
    return $fields[5]
}

# Throw unless the scratch folder that $Environment's LOCAL_AI_TEST_SCRATCH names holds the mark that run-checks.ps1
# writes, is neither $RealHome nor a folder that holds it, and holds every one of this platform's folder variables
# in $Environment and $TempPath. $Environment defaults to this process's variables, $RealHome to Get-TestRealHome
# and $TempPath to the temp folder .NET uses.
function Assert-LocalAITestScratch {
    [CmdletBinding()]
    param(
        [System.Collections.IDictionary]$Environment,
        [string]$RealHome,
        [string]$TempPath = [IO.Path]::GetTempPath(),
        [bool]$OnWindows = ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)
    )
    $names = if ($OnWindows) { @('LOCALAPPDATA', 'APPDATA', 'TEMP', 'TMP') } else { @('HOME', 'XDG_DATA_HOME', 'XDG_CONFIG_HOME', 'XDG_CACHE_HOME', 'XDG_RUNTIME_DIR', 'TMPDIR', 'LOCALAPPDATA') }
    if ($null -eq $Environment) {
        $Environment = @{}
        foreach ($name in @($names) + 'LOCAL_AI_TEST_SCRATCH') { $Environment[$name] = [Environment]::GetEnvironmentVariable($name) }
    }
    if (-not $RealHome) { $RealHome = Get-TestRealHome }
    $how = ("Run the tests through tests/run-checks.ps1 (-Filter picks some), which points $($names -join ', ') at a new scratch folder, " +
        'so that no test reaches the real folders of this user.')
    $separator = [IO.Path]::DirectorySeparatorChar
    $comparison = if ($OnWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    $full = { param([string]$Path) [IO.Path]::GetFullPath($Path).TrimEnd('\', '/') + $separator }
    $root = [string]$Environment['LOCAL_AI_TEST_SCRATCH']
    if (-not $root -or -not [IO.Path]::IsPathRooted($root) -or -not [IO.File]::Exists([IO.Path]::Combine($root, '.local-ai-test-scratch'))) {
        throw "The tests refuse to run: LOCAL_AI_TEST_SCRATCH names no scratch folder that run-checks.ps1 made. $how"
    }
    $root = & $full $root
    $realFull = & $full $RealHome
    if ($realFull.StartsWith($root, $comparison)) { throw "The tests refuse to run: the scratch folder $root is the real home folder $RealHome or holds it. $how" }
    $checked = [ordered]@{}
    foreach ($name in $names) { $checked[$name] = [string]$Environment[$name] }
    $checked['the temp folder'] = $TempPath
    foreach ($name in $checked.Keys) {
        $value = $checked[$name]
        if (-not $value -or -not [IO.Path]::IsPathRooted($value) -or -not (& $full $value).StartsWith($root, $comparison)) {
            throw "The tests refuse to run: $name is '$value', which is not inside the scratch folder $root. $how"
        }
    }
}

Assert-LocalAITestScratch
