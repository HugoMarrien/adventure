# Runs before every game start (Prism Launcher's pre-launch command), in the game folder.
# 1. Mods whose authors only allow downloads from their own page: opens the pages and picks the files up from Downloads.
# 2. packwiz-installer does everything else: downloads what changed, checks it, removes what was removed.
# Exit code 0 starts the game, anything else stops the launch.
param([string]$Downloads, [switch]$NoGui)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
$game = $PSScriptRoot
Set-Location -LiteralPath $game
$source = [IO.File]::ReadAllText("$game\pack-address.txt").Trim()
$java = if ($env:INST_JAVA) { $env:INST_JAVA } else { 'java' }
$fr = (Get-UICulture).TwoLetterISOLanguageName -eq 'fr'
function T($en, $french) { if ($fr) { $french } else { $en } }

function Test-Mod($path, $m) {
    try {
        if ((Get-Item -LiteralPath $path -ErrorAction Stop).Length -ne $m.size) { return $false }
        (Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash -eq $m.sha256
    } catch { $false }                       # missing, or the browser is still writing it
}

$manual = $null
try {
    $wc = New-Object Net.WebClient; $wc.Encoding = [Text.Encoding]::UTF8; $wc.Headers['User-Agent'] = 'modpack-updater/1.0'
    $manual = @($wc.DownloadString("$source/manual.json") | ConvertFrom-Json | ForEach-Object { $_ })
} catch { Write-Output "Could not read the list of manual mods: $($_.Exception.Message)" }   # offline: packwiz asks what to do

$missing = New-Object Collections.ArrayList
foreach ($m in $manual) { if (-not (Test-Mod "$game\mods\$($m.file)" $m)) { [void]$missing.Add($m) } }

if ($missing.Count) {
    if (-not $Downloads) {
        $Downloads = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders').'{374DE290-123F-4565-9164-39C4925E467B}'
        if (-not $Downloads) { $Downloads = "$env:USERPROFILE\Downloads" }
    }
    [void][IO.Directory]::CreateDirectory("$game\mods")
    $seen = @{}
    function Find-Downloads {
        # copies finished downloads into the game, recognised by content, whatever their name
        foreach ($f in @(Get-ChildItem -LiteralPath $Downloads -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.jar', '.zip' })) {
            $key = "$($f.FullName)|$($f.Length)|$($f.LastWriteTimeUtc.Ticks)"
            if ($seen[$key]) { continue }
            $maybe = @($missing | Where-Object { $_.size -eq $f.Length })
            foreach ($m in $maybe) {
                if (Test-Mod $f.FullName $m) { Copy-Item -LiteralPath $f.FullName "$game\mods\$($m.file)" -Force; $missing.Remove($m) }
            }
            if (-not $maybe) { $seen[$key] = $true }
        }
    }
    Find-Downloads
    if ($missing.Count -and $NoGui) { $missing | ForEach-Object { Write-Output "Missing: $($_.name) $($_.page)" }; exit 1 }
    if ($missing.Count) {
        Add-Type -AssemblyName System.Windows.Forms, System.Drawing
        [Windows.Forms.Application]::EnableVisualStyles()
        $w = New-Object Windows.Forms.Form -Property @{ Text = 'Aventure & technologie'; ClientSize = '520,420'; StartPosition = 'CenterScreen'; FormBorderStyle = 'FixedDialog'; MaximizeBox = $false; TopMost = $true; Font = (New-Object Drawing.Font('Segoe UI', 10)) }
        $label = New-Object Windows.Forms.Label -Property @{ Location = '16,12'; Size = '488,88' }
        $label.Text = T "The authors of these mods only allow downloads from their own page.`nClick the button: the page opens and the download starts by itself after a few seconds. Keep the file in your Downloads folder. Repeat until the list is empty." "Les auteurs de ces mods n'autorisent le t$([char]233)l$([char]233)chargement que depuis leur page.`nCliquez sur le bouton : la page s'ouvre et le t$([char]233)l$([char]233)chargement d$([char]233)marre tout seul. Laissez le fichier dans T$([char]233)l$([char]233)chargements. Recommencez jusqu'$([char]224) ce que la liste soit vide."
        $list = New-Object Windows.Forms.ListBox -Property @{ Location = '16,104'; Size = '488,240'; IntegralHeight = $false }
        $button = New-Object Windows.Forms.Button -Property @{ Location = '16,360'; Size = '488,44' }
        $w.Controls.AddRange(@($label, $list, $button))
        $script:next = 0
        $show = {
            $list.Items.Clear(); foreach ($m in $missing) { [void]$list.Items.Add($m.name) }
            $button.Text = (T 'Open the next page' 'Ouvrir la page suivante') + " ($($missing.Count))"
        }
        $button.Add_Click({
                if (-not $missing.Count) { return }
                $i = if ($list.SelectedIndex -ge 0) { $list.SelectedIndex } else { $script:next % $missing.Count }
                $script:next = $i + 1
                $page = [Uri]$missing[$i].page
                # only ever open CurseForge pages
                if ($page.Scheme -eq 'https' -and $page.Host -eq 'www.curseforge.com') { Start-Process $page.AbsoluteUri }
            })
        $timer = New-Object Windows.Forms.Timer -Property @{ Interval = 1000 }
        $timer.Add_Tick({
                $before = $missing.Count
                Find-Downloads
                if ($missing.Count -lt $before) { $script:next = [Math]::Max(0, $script:next - ($before - $missing.Count)); & $show }
                if (-not $missing.Count) { $timer.Stop(); $w.Close() }
            })
        & $show; $timer.Start()
        [void]$w.ShowDialog(); $timer.Stop()
        if ($missing.Count) { Write-Output 'Stopped: some mods are still missing.'; exit 1 }
    }
}

$opts = @('-jar', 'packwiz-installer-bootstrap.jar', '--bootstrap-no-update', '--bootstrap-main-jar', 'packwiz-installer.jar', '--title', 'Aventure et technologie')
if ($NoGui) { $opts += '-g' }
$ErrorActionPreference = 'Continue'
& $java @opts "$source/pack.toml"
$code = $LASTEXITCODE

# 3. The pack's standard keys. A key is only set when the standard for it changed since the last time,
#    so what a player changed stays. keybinds\applied-* remembers what was given.
function Read-Keys($path) {
    $r = New-Object 'Collections.Generic.Dictionary[string,string]'
    if (Test-Path -LiteralPath $path) { foreach ($l in [IO.File]::ReadAllLines($path)) { if ($l -match '^(key_.+?):((?:key|scancode)\..*)$') { $r[$Matches[1]] = $Matches[2] } } }
    , $r
}
if ($code -eq 0) {
    try {
        $utf8 = New-Object Text.UTF8Encoding($false); $k = "$game\keybinds"
        if ((Test-Path -LiteralPath "$k\keybinds.txt") -and (Test-Path -LiteralPath "$game\options.txt")) {
            $want = Read-Keys "$k\keybinds.txt"; $given = Read-Keys "$k\applied-keybinds.txt"
            $set = New-Object 'Collections.Generic.Dictionary[string,string]'
            foreach ($n in $want.Keys) { if (-not $given.ContainsKey($n) -or $given[$n] -cne $want[$n]) { $set[$n] = $want[$n] } }
            if ($set.Count) {
                $out = New-Object Collections.Generic.List[string]
                foreach ($l in [IO.File]::ReadAllLines("$game\options.txt")) {
                    if ($l -match '^(key_.+?):(?:key|scancode)\.' -and $set.ContainsKey($Matches[1])) { $n = $Matches[1]; $l = "${n}:$($set[$n])"; [void]$set.Remove($n) }
                    $out.Add($l)
                }
                foreach ($n in $set.Keys) { $out.Add("${n}:$($set[$n])") }
                [IO.File]::WriteAllText("$game\options.txt.new", ($out -join "`n") + "`n", $utf8)
                Move-Item -LiteralPath "$game\options.txt.new" "$game\options.txt" -Force -ErrorAction Stop
            }
            Copy-Item -LiteralPath "$k\keybinds.txt" "$k\applied-keybinds.txt" -Force -ErrorAction Stop
        }
        if (Test-Path -LiteralPath "$k\keywheel.json") {
            $wheel = [IO.File]::ReadAllText("$k\keywheel.json")
            if (-not (Test-Path -LiteralPath "$k\applied-keywheel.json") -or [IO.File]::ReadAllText("$k\applied-keywheel.json") -cne $wheel) {
                [void][IO.Directory]::CreateDirectory("$game\config")
                Copy-Item -LiteralPath "$k\keywheel.json" "$game\config\keywheel.json" -Force -ErrorAction Stop
                Copy-Item -LiteralPath "$k\keywheel.json" "$k\applied-keywheel.json" -Force -ErrorAction Stop
            }
        }
    } catch { Write-Output "Could not set the standard keys: $($_.Exception.Message)" }     # never a reason to stop the game
}
# 3b. The resource packs that are on by default. Given again only when that list changes, so a pack the player turned off
#     stays off. The player's own packs stay, above the others. look\applied-resourcepacks.txt remembers what was given.
function Read-Packs($path, $key) {
    $r = @()
    if (Test-Path -LiteralPath $path) { foreach ($l in [IO.File]::ReadAllLines($path)) { if ($l.StartsWith("${key}:")) { $r = @(($l.Substring($key.Length + 1) | ConvertFrom-Json) | ForEach-Object { $_ }) } } }
    , @($r | Where-Object { $_ })
}
if ($code -eq 0 -and (Test-Path -LiteralPath "$game\look\resourcepacks.txt") -and (Test-Path -LiteralPath "$game\options.txt")) {
    try {
        $utf8 = New-Object Text.UTF8Encoding($false); $std = "$game\look\resourcepacks.txt"; $app = "$game\look\applied-resourcepacks.txt"
        $first = -not (Test-Path -LiteralPath $app)
        if ($first -or [IO.File]::ReadAllText($app) -cne [IO.File]::ReadAllText($std)) {
            $lines = New-Object Collections.Generic.List[string]
            foreach ($key in 'resourcePacks', 'incompatibleResourcePacks') {
                $want = Read-Packs $std $key; $given = Read-Packs $app $key; $have = Read-Packs "$game\options.txt" $key
                # what was given before and is off now was turned off by the player
                $want = @($want | Where-Object { $have -ccontains $_ -or $given -cnotcontains $_ })
                # full paths come from mods, which add them again by themselves
                $own = @($have | Where-Object { $want -cnotcontains $_ -and $given -cnotcontains $_ -and $_ -notmatch '^([A-Za-z]:)?[\\/]' })
                $lines.Add("${key}:[" + ((@($want + $own) | ForEach-Object { '"' + $_.Replace('\', '\\').Replace('"', '\"') + '"' }) -join ',') + ']')
            }
            foreach ($l in [IO.File]::ReadAllLines("$game\options.txt")) { if ($l -notmatch '^(resourcePacks|incompatibleResourcePacks):') { $lines.Add($l) } }
            [IO.File]::WriteAllText("$game\options.txt.new", ($lines -join "`n") + "`n", $utf8)
            Move-Item -LiteralPath "$game\options.txt.new" "$game\options.txt" -Force -ErrorAction Stop
            Copy-Item -LiteralPath $std $app -Force -ErrorAction Stop
        }
    } catch { Write-Output "Could not turn on the resource packs: $($_.Exception.Message)" }     # never a reason to stop the game
}
# 4. The pack's server, added once at the top of the player's own server list (servers.dat).
#    server-applied.txt remembers the address, so a player who removes the server does not get it back.
if ($code -eq 0 -and (Test-Path -LiteralPath "$game\server.txt")) {
    try {
        $utf8 = New-Object Text.UTF8Encoding($false); $latin = [Text.Encoding]::GetEncoding(28591); $dat = "$game\servers.dat"
        $name, $ip = [IO.File]::ReadAllLines("$game\server.txt")
        $done = if (Test-Path -LiteralPath "$game\server-applied.txt") { [IO.File]::ReadAllText("$game\server-applied.txt").Trim() } else { '' }
        if ($ip -and $done -ne $ip) {
            $old = if (Test-Path -LiteralPath $dat) { [IO.File]::ReadAllBytes($dat) } else { [byte[]](@(10, 0, 0, 9, 0, 7) + $utf8.GetBytes('servers') + @(10, 0, 0, 0, 0, 0)) }
            $text = $latin.GetString($old); $known = $true
            if (-not $text.Contains($ip)) {
                # the file is one list named "servers": 13 bytes, the kind of its items, their number (4 bytes), the items
                $known = $old.Length -ge 19 -and $text.StartsWith("$([char]10)$([char]0)$([char]0)$([char]9)$([char]0)$([char]7)servers") -and $old[13] -in 0, 10
                if ($known) {
                    $n = ([int]$old[14] -shl 24) + ([int]$old[15] -shl 16) + ([int]$old[16] -shl 8) + $old[17] + 1
                    $out = New-Object IO.MemoryStream
                    $add = { param([byte[]]$b) $out.Write($b, 0, $b.Length) }
                    & $add $old[0..12]
                    & $add (10, ($n -shr 24), (($n -shr 16) -band 255), (($n -shr 8) -band 255), ($n -band 255))
                    foreach ($p in @('name', $name), @('ip', $ip)) {
                        $v = $utf8.GetBytes($p[1])
                        & $add (8, 0, $p[0].Length); & $add $utf8.GetBytes($p[0]); & $add (($v.Length -shr 8), ($v.Length -band 255)); & $add $v
                    }
                    & $add 0
                    & $add $old[18..($old.Length - 1)]
                    [IO.File]::WriteAllBytes("$dat.new", $out.ToArray())
                    Move-Item -LiteralPath "$dat.new" $dat -Force -ErrorAction Stop
                } else { Write-Output 'The server list has an unknown form and was left as it is.' }
            }
            if ($known) { [IO.File]::WriteAllText("$game\server-applied.txt", $ip, $utf8) }
        }
    } catch { Write-Output "Could not add the server to the list: $($_.Exception.Message)" }     # never a reason to stop the game
}
exit $code
