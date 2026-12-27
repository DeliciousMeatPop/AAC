@echo off
setlocal DisableDelayedExpansion
set "AAC_FILE=%~f0"
ver >nul
rem Run the worker in its own window so this batch file can be replaced.
(
    start "AAC updater" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "$ErrorActionPreference='Stop'; $tmp=$null; try { $tmp=Join-Path ([IO.Path]::GetTempPath()) ('AAC-'+[guid]::NewGuid().ToString('N')+'.bat'); [IO.File]::Copy($env:AAC_FILE,$tmp); $code=[IO.File]::ReadAllText($tmp); & ([scriptblock]::Create($code.Substring($code.LastIndexOf('# PowerShell starts here')))) } catch { Write-Host $_.Exception.Message -ForegroundColor Red } finally { if ($tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }; [void](Read-Host 'Press Enter to close') }" || (
        echo Could not open Windows PowerShell.
        pause
        exit /b 1
    )
    exit /b 0
)
# PowerShell starts here
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = [IO.Path]::GetDirectoryName($env:AAC_FILE)
$parent = [IO.Directory]::GetParent($root)
$settings = @(
    'Resources\Tools\options.txt'
    'Resources\Tools\my_steam_ids.txt'
    'Resources\Tools\steam_webapi_key.txt'
    'Resources\Tools\.setup_done'
    'Resources\steam_ids_cache.txt'
    'Resources\steam_app_dict_cache.json'
    'Resources\.update_check'
)
function Check-Closed {
    foreach ($p in Get-Process -Name 'ARMGDDN.Main','ARMGDDN.Steam.Settings' -ErrorAction SilentlyContinue) {
        throw "Close $($p.Name) before updating."
    }
}
function Copy-Checked($source,$target) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
    [IO.File]::Copy($source,$target,$true)
    if ((Get-FileHash -LiteralPath $source).Hash -ne (Get-FileHash -LiteralPath $target).Hash) {
        throw "Copy verification failed for $target"
    }
}
function Check-Path($base,$relative) {
    $path = $base
    foreach ($part in $relative.Split('\')) {
        if ($part -in '','.','..' -or $part.Contains(':')) { throw "Invalid path $relative" }
        $path = [IO.Path]::Combine($path,$part)
        if (Test-Path -LiteralPath $path) {
            if ((Get-Item -Force -LiteralPath $path).Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "Linked path found at $path"
            }
        }
    }
}
$work = $null
$lock = $null
try {
    if (!$parent -or !(Test-Path -LiteralPath "$root\ARMGDDN.Main.exe" -PathType Leaf) -or
        !(Test-Path -LiteralPath "$root\Resources\Tools" -PathType Container)) {
        throw 'Put AAC-Update.bat beside ARMGDDN.Main.exe in an extracted AAC folder.'
    }
    if (Test-Path -LiteralPath "$root\.git") { throw 'Run this in an installed copy, outside your Git working tree.' }
    $deadline = (Get-Date).AddSeconds(30)
    while (Get-Process -Name 'ARMGDDN.Main' -ErrorAction SilentlyContinue) {
        if ((Get-Date) -ge $deadline) { throw 'Close Main and run AAC-Update.bat again.' }
        Start-Sleep -Milliseconds 400
    }
    Check-Closed
    Check-Path $root '.aac-updating'
    $lock = [IO.File]::Open("$root\.aac-updating",'OpenOrCreate','ReadWrite','None')
    Write-Host 'Checking the latest AAC release...'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $repo = 'DeliciousMeatPop/AAC'
    $headers = @{'User-Agent'='AAC-Updater'}
    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/latest" -Headers $headers -TimeoutSec 45
    $assets = @($release.assets | Where-Object { $_.name -match '^ARMGDDN[. _-]*Autocracker[. _-]*v?[0-9.]+\.7z$' })
    if ($assets.Count -ne 1) { throw 'Could not identify exactly one full AAC .7z package.' }
    $asset = $assets[0]
    if ($asset.digest -notmatch '^sha256:[a-f0-9]{64}$' -or
        $asset.browser_download_url -notlike "https://github.com/$repo/releases/download/*") {
        throw 'Missing SHA-256 or unexpected download location.'
    }
    $stamp = "$root\.aac-installed-sha256"
    Check-Path $root '.aac-installed-sha256'
    Check-Path $root 'update.bat'
    $legacy = "$root\update.bat"
    $retire = $false
    if ([IO.File]::Exists($legacy)) {
        $normalized = [IO.File]::ReadAllText($legacy).Replace(([string][char]13),'').Trim()
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($normalized))).Replace('-','')
        } finally { $sha.Dispose() }
        $retire = $hash -eq '6f299166aa69828034e987dc30df9695a9015f618e1fe206074c76717b7bbca1'
        if (!$retire) { Write-Warning 'Unrecognized update.bat left untouched.' }
    }
    if (!$retire -and [IO.File]::Exists($stamp) -and [IO.File]::ReadAllText($stamp) -eq $asset.digest) {
        Write-Host "Already installed release $($release.tag_name) using this updater."
        return
    }
    $seven = $null
    foreach ($dir in @($env:ProgramW6432,$env:ProgramFiles,${env:ProgramFiles(x86)})) {
        if ($dir -and [IO.File]::Exists("$dir\7-Zip\7z.exe")) { $seven = "$dir\7-Zip\7z.exe"; break }
    }
    $tar = "$env:SystemRoot\System32\tar.exe"
    if (!$seven -and ![IO.File]::Exists($tar)) { throw 'Install 7-Zip and try again.' }
    $id = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8)
    $work = [IO.Directory]::CreateDirectory((Join-Path $parent.FullName ".aac-temp-$id")).FullName
    $archive = "$work\release.7z"
    $stage = [IO.Directory]::CreateDirectory("$work\extracted").FullName
    Write-Host "Downloading $($asset.name) ($([math]::Round($asset.size/1MB)) MB)..."
    Invoke-WebRequest -UseBasicParsing -Uri $asset.browser_download_url -Headers $headers -OutFile $archive -TimeoutSec 1800
    if ((Get-Item -LiteralPath $archive).Length -ne $asset.size -or
        "sha256:$((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash)" -ne $asset.digest) {
        throw 'Archive size or SHA-256 mismatch. Installation unchanged.'
    }
    Write-Host 'Extracting verified archive...'
    if ($seven) { & $seven x $archive "-o$stage" -y -pNoPassword | Out-Null }
    else { & $tar -xf $archive -C $stage }
    if ($LASTEXITCODE -ne 0) { throw 'Extraction failed. Install 7-Zip in its default location and retry.' }
    $items = @(Get-ChildItem -LiteralPath $stage -Force -Recurse)
    if ($items | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }) { throw 'Archive contains links.' }
    $main = @($items | Where-Object { !$_.PSIsContainer -and $_.Name -eq 'ARMGDDN.Main.exe' -and $_.Length -gt 0 })
    if ($main.Count -ne 1) { throw 'Unexpected archive layout.' }
    $src = $main[0].DirectoryName
    if (!(Test-Path -LiteralPath "$src\Resources\Tools" -PathType Container)) { throw 'Incomplete package.' }
    $newUpdater = "$src\AAC-Update.bat"
    if (![IO.File]::Exists($newUpdater) -or (Get-Item -LiteralPath $newUpdater).Length -eq 0) {
        throw 'This release does not include AAC-Update.bat. No changes made.'
    }
    Check-Closed
    Check-Path $parent.FullName 'aacbackup'
    $backup = [IO.Directory]::CreateDirectory((Join-Path $parent.FullName "aacbackup\$id")).FullName
    Write-Host "Saving settings and rollback files in $backup"
    $saved = @()
    foreach ($name in $settings) {
        Check-Path $root $name
        if ([IO.File]::Exists("$root\$name")) {
            Copy-Checked "$root\$name" "$backup\$name"
            $saved += $name
        }
    }
    Write-Host "Saved $($saved.Count) settings files."
    if ($retire) { Copy-Checked $legacy "$backup\previous\update.bat" }
    $plan = @()
    foreach ($file in Get-ChildItem -LiteralPath $src -Recurse -Force -File) {
        $name = $file.FullName.Substring($src.Length+1)
        if ($name -in $saved -or $name -in @('update.bat','.aac-updating','.aac-installed-sha256')) { continue }
        Check-Path $root $name
        $dest = "$root\$name"
        if ([IO.Directory]::Exists($dest)) { throw "Directory blocking $dest" }
        if ([IO.File]::Exists($dest)) {
            if ((Get-FileHash -LiteralPath $dest).Hash -eq (Get-FileHash -LiteralPath $file.FullName).Hash) { continue }
            Copy-Checked $dest "$backup\previous\$name"
        }
        $plan += $name
    }
    if ($plan -contains 'AAC-Update.bat') {
        $plan = @($plan | Where-Object { $_ -ne 'AAC-Update.bat' }) + @('AAC-Update.bat')
    }
    Check-Closed
    Write-Host "Installing $($plan.Count) changed or new files..."
    $changed = New-Object 'System.Collections.Generic.Stack[string]'
    try {
        foreach ($name in $plan) {
            $changed.Push($name)
            Copy-Checked "$src\$name" "$root\$name"
        }
        foreach ($name in $saved) {
            if (![IO.File]::Exists("$root\$name") -or (Get-FileHash -LiteralPath "$backup\$name").Hash -ne (Get-FileHash -LiteralPath "$root\$name").Hash) {
                Copy-Checked "$backup\$name" "$root\$name"
            }
        }
        if ($retire) {
            if ((Get-FileHash -LiteralPath $legacy).Hash -ne (Get-FileHash -LiteralPath "$backup\previous\update.bat").Hash) {
                throw 'Legacy updater changed during installation.'
            }
            $changed.Push('update.bat')
            [IO.File]::Delete($legacy)
            Write-Host 'Moved the original update.bat to the rollback backup.'
        }
        Check-Path $root '.aac-installed-sha256' 
        [IO.File]::WriteAllText($stamp,$asset.digest)
    } catch {
        $problem = $_.Exception.Message
        Write-Warning 'Installation failed. Attempting rollback.'
        while ($changed.Count) {
            $name = $changed.Pop()
            try {
                if ([IO.File]::Exists("$backup\previous\$name")) { Copy-Checked "$backup\previous\$name" "$root\$name" }
                else { [IO.File]::Delete("$root\$name") }
            } catch { Write-Warning "Check $name manually. $($_.Exception.Message)" }
        }
        throw "$problem Backup location: $backup"
    }
    Write-Host "AAC $($release.tag_name) installed. Saved settings verified." -ForegroundColor Green
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    Write-Warning "Update did not complete."
} finally {
    if ($lock) { $lock.Dispose(); Remove-Item -LiteralPath "$root\.aac-updating" -Force -ErrorAction SilentlyContinue }
    if ($work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}
