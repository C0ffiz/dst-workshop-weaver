# Workshop Weaver companion for Windows: installs, updates and uninstalls the part that runs outside the game.
#   iwr -useb https://raw.githubusercontent.com/C0ffiz/dst-workshop-weaver/main/install.ps1 | iex
# The mod itself comes from the Steam Workshop. This puts the companion in %LOCALAPPDATA%\Workshop Weaver, with its own copy of
# Node.js if this PC has none, and then workspace\setup.mjs asks the rest: an old copy in the mods folder, opening with the game, AI tools.
# Where it is already installed, it asks whether to update or to uninstall.
# Your data (the state folder) is never touched, not even when uninstalling.
#   install.ps1 [-Folder "C:\another\place"] [-Uninstall] [-Quiet] [-From "https://.../another.zip" or a zip on this PC]
# Exit code: 0 done, 1 gave up, 2 error.
param([string]$Folder = '', [switch]$Uninstall, [switch]$Quiet, [string]$From = 'https://github.com/C0ffiz/dst-workshop-weaver/archive/refs/heads/main.zip')
# Everything runs inside this block: from the terminal, nothing is left in the person's session and the window stays open.
$weaver = {
    param($result) # the answer goes here: capturing the output would hide the questions of setup.mjs
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue' # the progress bar makes the download many times slower
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $dir = if ($Folder) { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Folder) } else { Join-Path $env:LOCALAPPDATA 'Workshop Weaver' }
    $setup = Join-Path $dir 'workspace\setup.mjs'
    $own = Join-Path $dir 'workspace\bin\node.exe'
    $tmp = Join-Path ([IO.Path]::GetTempPath()) "workshop-weaver-$PID"
    # what the companion does not need: the in-game part comes from the Workshop
    $skip = 'oficina', 'tests', 'images', 'state', 'modmain.lua', 'modicon.tex', 'modicon.xml', 'Links.txt', '.gitattributes', '.gitignore'

    function FindNode {
        if (Test-Path -LiteralPath $own) { return $own }
        $n = Get-Command node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($n -and ((& $n.Source --version) -match '^v(\d+)') -and [int]$Matches[1] -ge 18) { return $n.Source }
        return $null
    }

    try {
        $had = Test-Path -LiteralPath $setup
        if ($had -and -not $Quiet -and -not $Uninstall) {
            Write-Host "The companion is already installed in $dir`n`n  1  Update`n  2  Uninstall`n  3  Cancel`n"
            do { $a = "$(Read-Host '1, 2 or 3 (Enter = 1)')".Trim() } while ($a -notin '', '1', '2', '3')
            if ($a -eq '3') { $result.code = 1; return }
            $Uninstall = $a -eq '2'
        }
        $node = FindNode
        if ($Uninstall) {
            if (-not $had) { Write-Host 'The companion is not installed here.'; $result.code = 1; return }
            $keep = @('state', 'old-copy')
            if ($node) {
                & $node $setup close
                & $node $setup uninstall --all $(if ($Quiet) { '--quiet' })
                if ($LASTEXITCODE -eq 3) { $keep += 'Workshop Weaver.exe' } # Steam still starts the game through it
            }
            Get-ChildItem -LiteralPath $dir -Force | Where-Object { $_.Name -notin $keep } | Remove-Item -Recurse -Force
            Write-Host "`nUninstalled. The mod keeps working in the game without it. Your data stays in $dir\state"
            return
        }

        New-Item -ItemType Directory -Force $tmp | Out-Null
        $zip = Join-Path $tmp 'weaver.zip'
        if ($From -match '^https?://') { Write-Host 'Downloading the companion...'; Invoke-WebRequest -UseBasicParsing $From -OutFile $zip } else { Copy-Item -LiteralPath $From $zip }
        Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $tmp 'x')
        $new = Get-ChildItem -LiteralPath (Join-Path $tmp 'x') -Recurse -Filter setup.mjs | Where-Object { $_.Directory.Name -eq 'workspace' } | Select-Object -First 1
        if (-not $new) { throw 'The download does not have the companion in it.' }
        $new = $new.Directory.Parent.FullName

        if (-not $node) {
            if (-not $Quiet) {
                $a = Read-Host 'The companion needs Node.js 18 or newer, and this PC does not have it. Download it from nodejs.org, only for the companion (about 80 MB)? [Y/n]'
                if ($a.Trim() -match '^[nN]') { Write-Host 'Nothing was installed.'; $result.code = 1; return }
            }
            $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'win-arm64' } else { 'win-x64' }
            $base = 'https://nodejs.org/dist/latest-v22.x'
            $sums = [string](Invoke-WebRequest -UseBasicParsing "$base/SHASUMS256.txt").Content
            if ($sums -notmatch "(?m)^([0-9a-f]{64})\s+$arch/node\.exe\s*$") { throw 'nodejs.org did not say what to expect. Install Node.js from https://nodejs.org and run this again.' }
            $expected = $Matches[1]
            Write-Host 'Downloading Node.js...'
            Invoke-WebRequest -UseBasicParsing "$base/$arch/node.exe" -OutFile (Join-Path $tmp 'node.exe')
            if ((Get-FileHash -LiteralPath (Join-Path $tmp 'node.exe') -Algorithm SHA256).Hash -ne $expected) { throw 'The Node.js download arrived damaged. Run this again.' }
        }

        if ($had -and $node) { & $node $setup close | Out-Null }
        New-Item -ItemType Directory -Force $dir | Out-Null
        foreach ($i in Get-ChildItem -LiteralPath $new -Force | Where-Object { $_.Name -notin $skip }) {
            $to = Join-Path $dir $i.Name
            if ($i.Name -eq 'workspace') {
                New-Item -ItemType Directory -Force $to | Out-Null
                Get-ChildItem -LiteralPath $to -Force | Where-Object { $_.Name -ne 'bin' } | Remove-Item -Recurse -Force
                Get-ChildItem -LiteralPath $i.FullName -Force | Where-Object { $_.Name -ne 'bin' } | Copy-Item -Destination $to -Recurse -Force
            } else {
                if (Test-Path -LiteralPath $to) { Remove-Item -LiteralPath $to -Recurse -Force }
                Copy-Item -LiteralPath $i.FullName -Destination $to -Recurse -Force
            }
        }
        if (-not (Test-Path -LiteralPath (Join-Path $dir 'state'))) { Copy-Item -LiteralPath (Join-Path $new 'state') -Destination $dir -Recurse -Force }
        if (-not $node) {
            New-Item -ItemType Directory -Force (Split-Path $own) | Out-Null
            Move-Item -LiteralPath (Join-Path $tmp 'node.exe') $own -Force
            $node = $own
        }
        $mode = if ($had) { 'updated' } else { 'first' }
        $more = if ($Quiet) { '--quiet' }
        & $node $setup $mode $more
        $result.code = $LASTEXITCODE
    } catch {
        Write-Host "`nIt did not work, and the mod in the game is as it was.`n$($_.Exception.Message)" -ForegroundColor Yellow
        $result.code = 2
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
$result = @{ code = 0 }
& $weaver $result
if ($PSCommandPath) { exit $result.code }
