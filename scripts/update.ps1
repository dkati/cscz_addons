<#
  CS:CZ Greek Mod - updater (OTA)

  Checks GitHub for the newest version of the mod (latest commit on the main branch of
  https://github.com/dkati/cscz_addons), and if the game doesn't have it yet: downloads that
  version as a zip, unpacks it to a temp folder and runs that version's installer
  (scripts\cscz-mod.ps1 -Action Install). Afterwards the installed commit is saved in
  Half-Life\_cscz_mod_backup\commit.txt, so the next run knows whether there is anything new.

  Works on a PC without the mod too: then it simply installs it.
  update.bat downloads the newest copy of this script from GitHub every time, so changes to the
  updater reach everyone automatically.

    -GameDir <path>   Half-Life folder (default: the normal Steam folder)
    -Force            reinstall even if already up to date (also on a never-started game, or when the
                      installed version is newer than the one on GitHub)
    -ZipFile <path>   (testing) install from a local zip instead of downloading
    -Commit <text>    (testing) commit name to record for -ZipFile
#>
param(
    [string]$GameDir = 'C:\Program Files (x86)\Steam\steamapps\common\Half-Life',
    [switch]$Force,
    [switch]$NoPause,
    [string]$ZipFile = '',
    [string]$Commit = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'          # Invoke-WebRequest is very slow with the progress bar
$Repo = 'dkati/cscz_addons'
$Branch = 'main'
$StateDirName = '_cscz_mod_backup'

function Write-Info($msg) { Write-Host $msg }
function Write-Good($msg) { Write-Host $msg -ForegroundColor Green }
function Write-Bad($msg)  { Write-Host $msg -ForegroundColor Red }

function Test-CanWrite {
    $probe = Join-Path $GameDir ('.cscz_write_test_' + [guid]::NewGuid().ToString('N'))
    try { [IO.File]::WriteAllText($probe, 'x'); [IO.File]::Delete($probe); return $true }
    catch [UnauthorizedAccessException] { return $false }
}

# Newest version in a CHANGELOG.md text (its first "## <version>" heading), or $null.
function Get-NewestVersion([string]$changelog) {
    if ($changelog -match '(?m)^##\s+v?(\d+(\.\d+){1,3})\s*$') { return [version]$Matches[1] }
    return $null
}

# Unpacks without the zip's own top folder (cscz_addons-<40 characters>): with it, the longest paths
# pass Windows' 260 character limit for players with a longer user name.
function Expand-ModZip([string]$zipPath, [string]$dest) {
    $archive = [IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        $root = [IO.Path]::GetFullPath($dest).TrimEnd('\') + '\'
        foreach ($entry in $archive.Entries) {
            $rel = $entry.FullName -replace '^[^/]+/', ''
            if (-not $rel -or $rel.EndsWith('/')) { continue }
            $path = [IO.Path]::GetFullPath($root + $rel.Replace('/', '\'))
            if (-not $path.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { throw "Bad path in the zip: $rel" }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $path, $true)
        }
    }
    finally { $archive.Dispose() }
}

# In the try block below, stop early with "exit $exitCode", not "return": return would lose the code.
$exitCode = 0
$tmp = $null
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

    if (-not [IO.File]::Exists((Join-Path $GameDir 'hl.exe'))) {
        if ($NoPause) { throw "Half-Life folder not found: $GameDir (use -GameDir)" }
        Write-Bad "Half-Life not found at: $GameDir"
        $GameDir = (Read-Host 'Paste the path of your Half-Life folder (the one containing hl.exe)').Trim('" ')
        if (-not [IO.File]::Exists((Join-Path $GameDir 'hl.exe'))) { throw "hl.exe not found in: $GameDir" }
    }
    $GameDir = [IO.Path]::GetFullPath($GameDir).TrimEnd('\')
    Write-Info "Game folder: $GameDir"

    if (Get-Process -Name 'hl' -ErrorAction SilentlyContinue) {
        Write-Bad 'Counter-Strike is running. Close the game first and try again.'
        $exitCode = 1
        exit $exitCode
    }

    # Same check as the installer's, but before downloading 100 MB for nothing.
    if (-not $Force -and -not [IO.File]::Exists((Join-Path $GameDir 'czero\config.cfg'))) {
        Write-Bad 'Condition Zero has never been started on this PC.'
        Write-Info 'Please: start Condition Zero once, wait for the main menu, quit, then run update.bat again.'
        $exitCode = 2
        exit $exitCode
    }

    # Ask for admin rights up front if needed (the installer runs inside this process).
    if (-not (Test-CanWrite)) {
        Write-Info 'Administrator rights are needed to write to the game folder. Asking Windows...'
        $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-GameDir', "`"$GameDir`"")
        if ($Force) { $argList += '-Force' }
        if ($ZipFile) { $argList += @('-ZipFile', "`"$ZipFile`"", '-Commit', "`"$Commit`"") }
        Start-Process powershell.exe -Verb RunAs -ArgumentList $argList
        $NoPause = $true
        exit $exitCode
    }

    # --- which version is newest, which one is installed
    if ($ZipFile) {
        $sha = if ($Commit) { $Commit } else { 'local' }
        $label = "$sha (local zip)"
    } else {
        Write-Info 'Checking GitHub for the newest version...'
        $r = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/commits/$Branch" `
                               -Headers @{ 'User-Agent' = 'cscz-mod-updater' }
        $sha = $r.sha
        $title = ($r.commit.message -split "`n")[0].Trim()
        $date = ([datetime]$r.commit.committer.date).ToString('yyyy-MM-dd')
        $label = "$($sha.Substring(0, 7)) $date $title"
    }
    $commitFile = Join-Path (Join-Path $GameDir $StateDirName) 'commit.txt'
    $installed = if ([IO.File]::Exists($commitFile)) { [IO.File]::ReadAllText($commitFile).Trim() } else { '' }
    $installedSha = ($installed -split ' ')[0]
    Write-Info ("Newest version:    " + $label)
    Write-Info ("Installed version: " + $(if ($installed) { $installed } else { '(none / unknown)' }))

    if (-not $Force -and $installedSha -and $sha.StartsWith($installedSha)) {
        Write-Good 'The mod is already up to date. Nothing to do.'
        exit $exitCode
    }

    # Never replace a newer version (e.g. one installed with install.bat and not pushed yet).
    $versionFile = Join-Path (Join-Path $GameDir $StateDirName) 'version.txt'
    if (-not $Force -and [IO.File]::Exists($versionFile)) {
        $have = [IO.File]::ReadAllText($versionFile).Trim() -as [version]
        if ($ZipFile) {
            $archive = [IO.Compression.ZipFile]::OpenRead($ZipFile)
            try {
                $entry = $archive.Entries | Where-Object { $_.FullName -match '^[^/]+/CHANGELOG\.md$' } | Select-Object -First 1
                $text = if ($entry) { (New-Object IO.StreamReader($entry.Open())).ReadToEnd() } else { '' }
            } finally { $archive.Dispose() }
        } else {
            $text = [string](Invoke-RestMethod -Uri "https://raw.githubusercontent.com/$Repo/$sha/CHANGELOG.md")
        }
        $newest = Get-NewestVersion $text
        if ($have -and $newest -and $have -gt $newest) {
            Write-Good "You already have a newer version ($have) than the one on GitHub ($newest). Nothing to do."
            Write-Info '(To install the GitHub version anyway: update.bat -Force)'
            exit $exitCode
        }
    }

    # --- download + unpack
    $tmp = Join-Path $env:TEMP ('cscz_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    [void][IO.Directory]::CreateDirectory($tmp)
    $zip = Join-Path $tmp 'mod.zip'
    if ($ZipFile) {
        Copy-Item -LiteralPath $ZipFile -Destination $zip
    } else {
        Write-Info 'Downloading the new version (about 100 MB, this can take a while)...'
        Invoke-WebRequest -UseBasicParsing -Uri "https://codeload.github.com/$Repo/zip/$sha" -OutFile $zip
    }
    Write-Info ('Downloaded {0:N0} MB. Unpacking...' -f ((Get-Item -LiteralPath $zip).Length / 1MB))
    $root = Join-Path $tmp 'm'
    Expand-ModZip $zip $root
    $installer = Join-Path $root 'scripts\cscz-mod.ps1'
    if (-not [IO.File]::Exists($installer)) { throw "The download has no installer (scripts\cscz-mod.ps1)." }

    # --- install with that version's own installer
    Write-Info ''
    $installArgs = @{ Action = 'Install'; GameDir = $GameDir; NoPause = $true }
    if ($Force) { $installArgs['Force'] = $true }
    & $installer @installArgs
    $code = $LASTEXITCODE
    if ($code -ne 0) {
        Write-Bad "The install did not complete (installer exit code $code). The old version is still recorded."
        $exitCode = $code
        exit $exitCode
    }
    [IO.File]::WriteAllText($commitFile, $label)
    Write-Good "Updated to: $label"
}
catch {
    Write-Bad "ERROR: $($_.Exception.Message)"
    $exitCode = 1
}
finally {
    if ($tmp -and [IO.Directory]::Exists($tmp)) {
        try { [IO.Directory]::Delete($tmp, $true) } catch { }
    }
    if (-not $NoPause) { [void](Read-Host 'Press Enter to close') }
}
exit $exitCode
