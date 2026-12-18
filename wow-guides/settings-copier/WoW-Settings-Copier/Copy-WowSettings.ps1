<#
.SYNOPSIS
    Copies World of Warcraft addons and settings from one game folder or character to another.

.DESCRIPTION
    WoW Settings Copier does the file steps of the "copy settings" method on Windows, for example
    from live to a PTR, or from one character to another. Method described at:
    https://metron-metron.github.io/wow-guides/copy-settings/

    It copies addons, account and character addon settings (SavedVariables), keybindings, macros,
    chat windows and character options, and gives each copied character its addon profiles under
    its new realm or character name. It always backs up the target first, and the Undo choice
    (or -Restore) puts that backup back.

    Close the game first, and log in once on the target with every character you copy to.

    Written by Headbusta. 1.1.0: fixes by Metron (copying to another character of the same
    account keeps that character's own addon data; multi-line strings; realm spelling per file).

    Easiest use: double-click "Copy WoW Settings.bat" and answer the questions.

.PARAMETER WowPath
    World of Warcraft folder(s) (the folder that holds _retail_, _classic_ and so on), if the
    script does not find yours on its own.
.PARAMETER From
    The game folder to copy from: its name (for example _anniversary_) or its full path.
.PARAMETER To
    The game folder to copy to. It may be the same as -From, to copy between characters.
.PARAMETER FromAccount
    Account folder name under WTF\Account to copy from (for example 123456789#1).
.PARAMETER ToAccount
    Account folder name under WTF\Account to copy to.
.PARAMETER Characters
    The characters to copy, each as 'Realm/Name>Realm/Name' (source > target). Give the same
    source more than once to copy it to several characters.
.PARAMETER RealmNames
    Realm names as the game shows them, for realm folders that are only a number: '93=Realm Name'.
.PARAMETER Skip
    Addons to leave out. Their modules (for example TradeSkillMaster_AppHelper) are left out too,
    and they are turned off for the copied characters.
.PARAMETER CopyAddOns
    Yes, No or Ask (default). Copies the Interface\AddOns folders between two game folders.
.PARAMETER CopyGraphics
    Yes, No or Ask (default). Also copies graphics, sound and UI scale from Config.wtf.
.PARAMETER DryRun
    Shows everything the copy would do, and changes nothing.
.PARAMETER Yes
    Asks nothing: every choice must be given as an option. For use from other scripts.
.PARAMETER Restore
    Undo: puts back a backup that an earlier copy made.
.PARAMETER BackupName
    With -Restore: the backup folder name to put back (default: the newest).

.EXAMPLE
    .\Copy-WowSettings.ps1
    Asks step by step.
.EXAMPLE
    .\Copy-WowSettings.ps1 -From _anniversary_ -To _classic_era_ptr_ -FromAccount 123456789#1 -ToAccount 123456789#2 -Characters 'Thunderstrike/Mychar>Some PTR Realm/Mychar','Thunderstrike/Mychar>Some PTR Realm/Mychars' -Skip TradeSkillMaster -CopyAddOns Yes -CopyGraphics No -DryRun -Yes
#>
[CmdletBinding()]
param(
    [string[]]$WowPath,
    [string]$From,
    [string]$To,
    [string]$FromAccount,
    [string]$ToAccount,
    [string[]]$Characters,
    [string[]]$RealmNames,
    [string[]]$Skip,
    [ValidateSet('Ask', 'Yes', 'No')][string]$CopyAddOns = 'Ask',
    [ValidateSet('Ask', 'Yes', 'No')][string]$CopyGraphics = 'Ask',
    [switch]$DryRun,
    [switch]$Yes,
    [switch]$Restore,
    [string]$BackupName
)

Set-StrictMode -Version 1
$ErrorActionPreference = 'Stop'

# ------------------------------------------------------------------ constants

$ToolName    = 'WoW Settings Copier'
$ToolVersion = '1.1.0'
$GuideUrl    = 'https://metron-metron.github.io/wow-guides/copy-settings/'
$ToolUrl     = 'https://metron-metron.github.io/wow-guides/settings-copier/'
$BackupRoot  = 'SettingsCopier-Backups'

# Files the game also keeps on Blizzard's server, with their record number in cache.md5.
# cache.md5 holds one 24-byte record per file: MD5 (16 bytes), Unix time (4, little endian), padding (4).
# $null = copied, but its record is left alone: no real cache.md5 has shown which record it uses.
$AccountFiles = [ordered]@{
    'config-cache.wtf'            = 0
    'bindings-cache.wtf'          = 1
    'macros-cache.txt'            = 2
    'edit-mode-cache-account.txt' = 5
}
$CharacterFiles = [ordered]@{
    'config-cache.wtf'              = 0
    'bindings-cache.wtf'            = $null
    'macros-cache.txt'              = 2
    'layout-local.txt'              = 3
    'chat-cache.txt'                = 4
    'click-bindings-cache.txt'      = $null
    'edit-mode-cache-character.txt' = 8
}
# Config.wtf settings that stop the server from replacing the copied files at login.
$SyncSettings = @('synchronizeSettings', 'synchronizeConfig', 'synchronizeBindings', 'synchronizeMacros', 'synchronizeChatFrames')
# Config.wtf settings copied by "graphics, sound and UI scale".
$GraphicsPattern = '^(graphics|raidGraphics|RAID|gx|Sound_|uiScale|useUiScale|RenderScale|ResampleQuality|vsync|Brightness|Gamma|Contrast|LowLatencyMode|MSAA|ffx|SSAO|shadow|sunShafts|particle|projectedTextures|groundEffect|waterDetail|rippleDetail|weatherDensity|farclip|horizon|terrainLod|wmoLod|lodObject|doodadLod|worldBaseMip|spellClutter|reflectionMode|refraction|maxFPS|targetFPS|giQuality|pbrLiquidDetail|OutlineEngineMode|entityShadowFadeScale|textureFilteringMode)'

$GameNames = @{
    'wow' = 'Retail'; 'wowt' = 'Retail PTR'; 'wowxptr' = 'Retail Experimental PTR'; 'wow_beta' = 'Retail Beta'
    'wow_classic' = 'Classic'; 'wow_classic_ptr' = 'Classic PTR'; 'wow_classic_beta' = 'Classic Beta'
    'wow_classic_era' = 'Classic Era'; 'wow_classic_era_ptr' = 'Classic Era / Anniversary PTR'
    'wow_anniversary' = 'Classic Anniversary'
}
$FolderCodes = @{
    '_retail_' = 'wow'; '_ptr_' = 'wowt'; '_xptr_' = 'wowxptr'; '_beta_' = 'wow_beta'
    '_classic_' = 'wow_classic'; '_classic_ptr_' = 'wow_classic_ptr'; '_classic_beta_' = 'wow_classic_beta'
    '_classic_era_' = 'wow_classic_era'; '_classic_era_ptr_' = 'wow_classic_era_ptr'; '_anniversary_' = 'wow_anniversary'
}
$GameFamilies = @{
    'wow' = 'retail'; 'wowt' = 'retail'; 'wowxptr' = 'retail'; 'wow_beta' = 'retail'
    'wow_classic' = 'classic'; 'wow_classic_ptr' = 'classic'; 'wow_classic_beta' = 'classic'
    'wow_classic_era' = 'era'; 'wow_classic_era_ptr' = 'era'; 'wow_anniversary' = 'era'
}

# SavedVariables files are read and written as Latin-1, which keeps every byte as it is
# (some addons store binary data in them). Names are turned into the same form to match.
$Latin1 = [Text.Encoding]::GetEncoding(28591)
$Utf8   = New-Object System.Text.UTF8Encoding($false)
$KeyLineRegex = New-Object System.Text.RegularExpressions.Regex('^\["((?:[^"\\]|\\.)*)"\] = ', [System.Text.RegularExpressions.RegexOptions]::Compiled)

$script:CanAsk = -not $Yes
$script:Log = New-Object System.Collections.Generic.List[string]
$script:StopMessage = $null
$script:BackupDir = $null
$script:SkipList = @()
$script:RealmNameCache = @{}
$script:RealmNameMap = @{}
foreach ($r in @($RealmNames)) {
    if ($r -and $r -match '^\s*(.+?)\s*=\s*(.+?)\s*$') { $script:RealmNameMap[$Matches[1]] = $Matches[2] }
}

# ------------------------------------------------------------------ output and questions

function Write-Line([string]$Text = '', [string]$Color = '') {
    $script:Log.Add($Text)
    if ($Color) { Write-Host $Text -ForegroundColor $Color } else { Write-Host $Text }
}
function Write-Title([string]$Text) { Write-Line ''; Write-Line ('== ' + $Text) 'Cyan' }
function Write-Note([string]$Text) { Write-Line ('   ' + $Text) }
function Write-Ok([string]$Text)   { Write-Line (' + ' + $Text) 'Green' }
function Write-Warn([string]$Text) { Write-Line (' ! ' + $Text) 'Yellow' }
function Stop-Tool([string]$Text)  { $script:StopMessage = $Text; throw $Text }
function Test-Any($Value) { return ($null -ne $Value -and @($Value).Count -gt 0) }

function Read-Answer([string]$Prompt) {
    if (-not $script:CanAsk) { Stop-Tool "A choice is needed ($Prompt), but -Yes was given. Add the missing option to the command." }
    $a = Read-Host $Prompt
    if ($null -eq $a) { $a = '' }
    $script:Log.Add("$Prompt : $a")
    return $a.Trim()
}

function Read-YesNo([string]$Prompt, [bool]$Default) {
    $hint = '[y/N]'
    if ($Default) { $hint = '[Y/n]' }
    while ($true) {
        $a = Read-Answer "$Prompt $hint"
        if ($a -eq '') { return $Default }
        if ($a -match '^(y|yes)$') { return $true }
        if ($a -match '^(n|no)$') { return $false }
        Write-Host '   Please type Y or N.' -ForegroundColor Yellow
    }
}

# Returns the chosen positions (0-based). Default is used when Enter is pressed.
function Read-Numbers([string]$Prompt, [int]$Count, $Default, [switch]$Multi, [switch]$AllowNone) {
    while ($true) {
        $a = Read-Answer $Prompt
        if ($a -eq '' -and (Test-Any $Default)) { return , @($Default) }
        if ($AllowNone -and $a -eq '0') { return , @() }
        if ($Multi -and $a -match '^(all|a)$') { return , @(0..($Count - 1)) }
        $ok = $true
        $result = New-Object System.Collections.Generic.List[int]
        foreach ($p in @($a -split '[,;\s]+' | Where-Object { $_ })) {
            $n = 0
            if ([int]::TryParse($p, [ref]$n) -and $n -ge 1 -and $n -le $Count) {
                if (-not $result.Contains($n - 1)) { $result.Add($n - 1) }
            } else { $ok = $false }
        }
        if ($result.Count -eq 0 -or (-not $Multi -and $result.Count -ne 1)) { $ok = $false }
        if ($ok) { return , $result.ToArray() }
        if ($Multi) { Write-Host "   Please type numbers from 1 to $Count, separated by commas." -ForegroundColor Yellow }
        else { Write-Host "   Please type one number from 1 to $Count." -ForegroundColor Yellow }
    }
}

function Resolve-YesNo([string]$Given, [string]$Prompt, [bool]$Default) {
    if ($Given -eq 'Yes') { return $true }
    if ($Given -eq 'No') { return $false }
    if (-not $script:CanAsk) { return $Default }
    return (Read-YesNo $Prompt $Default)
}

# ------------------------------------------------------------------ finding the game

function Get-CandidateRoots {
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($p in @($WowPath)) { if ($p) { $list.Add($p) } }
    foreach ($p in @($From, $To)) { if ($p -and $p -match '[\\/:]') { $list.Add($p) } }
    foreach ($base in 'HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment', 'HKLM:\SOFTWARE\Blizzard Entertainment') {
        if (Test-Path $base) {
            Get-ChildItem $base -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                try { $v = $_.GetValue('InstallPath'); if ($v) { $list.Add([string]$v) } } catch { }
            }
        }
    }
    foreach ($u in 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall') {
        if (Test-Path $u) {
            Get-ChildItem $u -ErrorAction SilentlyContinue | ForEach-Object {
                try {
                    $dn = [string]$_.GetValue('DisplayName'); $il = [string]$_.GetValue('InstallLocation')
                    if ($dn -like 'World of Warcraft*' -and $il) { $list.Add($il) }
                } catch { }
            }
        }
    }
    foreach ($d in [IO.DriveInfo]::GetDrives()) {
        try { if (-not $d.IsReady -or ($d.DriveType -ne 'Fixed' -and $d.DriveType -ne 'Removable')) { continue } } catch { continue }
        foreach ($rel in 'Program Files (x86)\World of Warcraft', 'Program Files\World of Warcraft', 'World of Warcraft',
                         'Games\World of Warcraft', 'Blizzard\World of Warcraft', 'Battle.net\World of Warcraft',
                         'Program Files (x86)\Battle.net\World of Warcraft') {
            $list.Add((Join-Path $d.RootDirectory.FullName $rel))
        }
    }
    $seen = @{}
    foreach ($p in $list) {
        $q = $p.Trim().Trim('"').TrimEnd('\', '/')
        if (-not $q) { continue }
        try {
            if ((Split-Path $q -Leaf) -match '^_[A-Za-z0-9_]+_$') { $q = Split-Path $q -Parent }
            if (-not (Test-Path -LiteralPath $q -PathType Container)) { continue }
            $full = (Get-Item -LiteralPath $q).FullName.TrimEnd('\')
        } catch { continue }
        if (-not $seen.ContainsKey($full.ToLowerInvariant())) { $seen[$full.ToLowerInvariant()] = $true; $full }
    }
}

function Get-Installs([string[]]$Roots) {
    foreach ($root in $Roots) {
        Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^_[A-Za-z0-9_]+_$' } |
            ForEach-Object {
                $p = $_.FullName
                $wtf = Join-Path $p 'WTF'
                if (-not (Test-Path -LiteralPath $wtf) -and -not (Test-Path -LiteralPath (Join-Path $p 'Interface'))) { return }
                $code = ''
                $fi = Join-Path $p '.flavor.info'
                if (Test-Path -LiteralPath $fi) {
                    $lines = @(Get-Content -LiteralPath $fi | Where-Object { $_.Trim() })
                    if ($lines.Count -gt 1) { $code = $lines[$lines.Count - 1].Trim() }
                }
                if (-not $code -and $FolderCodes.ContainsKey($_.Name)) { $code = $FolderCodes[$_.Name] }
                $name = $_.Name
                if ($code -and $GameNames.ContainsKey($code)) { $name = $GameNames[$code] } elseif ($code) { $name = "WoW ($code)" }
                $family = $_.Name
                if ($code -and $GameFamilies.ContainsKey($code)) { $family = $GameFamilies[$code] } elseif ($code) { $family = $code }
                [pscustomobject]@{
                    Root = $root; Folder = $_.Name; Path = $p; Code = $code; Name = $name; Family = $family
                    Wtf = $wtf; AddOns = (Join-Path $p 'Interface\AddOns')
                }
            }
    }
}

function Format-Install($Inst) { return ('{0}  [{1}]  in {2}' -f $Inst.Name, $Inst.Folder, $Inst.Root) }

function Get-Accounts($Inst) {
    $dir = Join-Path $Inst.Wtf 'Account'
    if (-not (Test-Path -LiteralPath $dir)) { return }
    Get-ChildItem -LiteralPath $dir -Directory | Where-Object { $_.Name -ne 'SavedVariables' } | Sort-Object Name | ForEach-Object { $_.Name }
}

function Get-Characters($Inst, [string]$Account) {
    $dir = Join-Path $Inst.Wtf ('Account\' + $Account)
    if (-not (Test-Path -LiteralPath $dir)) { return }
    Get-ChildItem -LiteralPath $dir -Directory | Where-Object { $_.Name -ne 'SavedVariables' } | ForEach-Object {
        $realm = $_.Name
        Get-ChildItem -LiteralPath $_.FullName -Directory | ForEach-Object {
            [pscustomobject]@{ Realm = $realm; Name = $_.Name; Path = $_.FullName }
        }
    } | Sort-Object Realm, Name
}

function Select-Install($Installs, [string]$Want, [string]$What) {
    if ($Want) {
        $w = $Want.Trim().Trim('"').TrimEnd('\', '/')
        $m = @($Installs | Where-Object { $_.Path -ieq $w -or $_.Folder -ieq $w -or $_.Folder -ieq ('_' + $w.Trim('_') + '_') -or ($_.Code -and $_.Code -ieq $w) })
        if ($m.Count -eq 1) { Write-Note ('{0}: {1}' -f $What, (Format-Install $m[0])); return $m[0] }
        if ($m.Count -gt 1) { Stop-Tool "More than one game folder matches '$Want'. Give its full path instead." }
        Stop-Tool "The game folder '$Want' was not found."
    }
    Write-Line ''
    Write-Line "Which game do you want to $($What)?"
    for ($i = 0; $i -lt $Installs.Count; $i++) { Write-Line ('  {0,2}) {1}' -f ($i + 1), (Format-Install $Installs[$i])) }
    $pick = Read-Numbers 'Type a number' $Installs.Count $null
    return $Installs[$pick[0]]
}

function Select-Account($Inst, [string]$Want, [string]$What) {
    $accounts = @(Get-Accounts $Inst)
    if ($accounts.Count -eq 0) {
        Stop-Tool "$($Inst.Name) [$($Inst.Folder)] has no account folder yet. Start that game, log in once, close it, and run this again."
    }
    if ($Want) {
        $m = @($accounts | Where-Object { $_ -ieq $Want })
        if ($m.Count -eq 0) { Stop-Tool "Account '$Want' was not found in $($Inst.Folder). Found: $($accounts -join ', ')" }
        Write-Note "Account to $($What): $($m[0])"
        return $m[0]
    }
    if ($accounts.Count -eq 1) { Write-Note "Account to $($What): $($accounts[0])"; return $accounts[0] }
    Write-Line ''
    Write-Line "Which account folder do you want to $What in $($Inst.Name)?"
    for ($i = 0; $i -lt $accounts.Count; $i++) {
        $n = @(Get-Characters $Inst $accounts[$i]).Count
        Write-Line ('  {0,2}) {1}  ({2} characters)' -f ($i + 1), $accounts[$i], $n)
    }
    $pick = Read-Numbers 'Type a number' $accounts.Count $null
    return $accounts[$pick[0]]
}

function Add-Mapping($Maps, $Src, $Dst) {
    if ($Src.Path -ieq $Dst.Path) { Write-Warn "$($Src.Name) cannot be copied onto itself; skipped."; return }
    foreach ($m in $Maps) {
        if ($m.Dst.Path -ieq $Dst.Path) {
            if ($m.Src.Path -ieq $Src.Path) { return }
            Stop-Tool "$($Dst.Realm) / $($Dst.Name) was chosen twice as a target. Each target character can get settings from one character only."
        }
    }
    $Maps.Add([pscustomobject]@{ Src = $Src; Dst = $Dst; SrcRealmName = $null; DstRealmName = $null })
}

function Select-Mappings($SrcChars, $DstChars) {
    $maps = New-Object System.Collections.Generic.List[object]
    if (Test-Any $Characters) {
        foreach ($spec in @($Characters | ForEach-Object { $_ -split ',' })) {
            if (-not $spec.Trim()) { continue }
            if ($spec -notmatch '^\s*(.+?)\s*/\s*(.+?)\s*>\s*(.+?)\s*/\s*(.+?)\s*$') {
                Stop-Tool "Could not read '$spec'. Write characters as 'Realm/Name>Realm/Name'."
            }
            $sr = $Matches[1]; $sn = $Matches[2]; $dr = $Matches[3]; $dn = $Matches[4]
            $s = @($SrcChars | Where-Object { $_.Realm -ieq $sr -and $_.Name -ieq $sn })
            $d = @($DstChars | Where-Object { $_.Realm -ieq $dr -and $_.Name -ieq $dn })
            if ($s.Count -eq 0) { Stop-Tool "The character $sn on $sr was not found in the game you copy from." }
            if ($d.Count -eq 0) { Stop-Tool "The character $dn on $dr was not found in the game you copy to. Log in once with it there, close the game, and run this again." }
            Add-Mapping $maps $s[0] $d[0]
        }
        return $maps.ToArray()
    }

    Write-Line ''
    Write-Line 'Characters you can copy FROM:'
    for ($i = 0; $i -lt $SrcChars.Count; $i++) { Write-Line ('  {0,2}) {1} / {2}' -f ($i + 1), $SrcChars[$i].Realm, $SrcChars[$i].Name) }
    $picked = Read-Numbers 'Which ones? Type numbers separated by commas, or ALL' $SrcChars.Count $null -Multi
    foreach ($i in $picked) {
        $s = $SrcChars[$i]
        $choices = @($DstChars | Where-Object { $_.Path -ine $s.Path })
        if ($choices.Count -eq 0) { Write-Warn "There is no other character to copy $($s.Name) to."; continue }
        $default = @()
        for ($j = 0; $j -lt $choices.Count; $j++) { if ($choices[$j].Name -ieq $s.Name) { $default = @($j); break } }
        Write-Line ''
        Write-Line ("Copy {0} ({1}) to which character?" -f $s.Name, $s.Realm)
        for ($j = 0; $j -lt $choices.Count; $j++) {
            $tag = ''
            if ($default.Count -and $default[0] -eq $j) { $tag = '   <- same name' }
            Write-Line ('  {0,2}) {1} / {2}{3}' -f ($j + 1), $choices[$j].Realm, $choices[$j].Name, $tag)
        }
        $hint = ''
        if ($default.Count) { $hint = "Enter = $($default[0] + 1), " }
        $targets = Read-Numbers ("Type numbers separated by commas ({0}0 = skip this character)" -f $hint) $choices.Count $default -Multi -AllowNone
        foreach ($j in $targets) { Add-Mapping $maps $s $choices[$j] }
    }
    return $maps.ToArray()
}

# Addon data stores characters as "Name - Realm" and similar, using the realm name the game
# shows. Realm folders are normally that name; a few clients use a number instead.
function Get-RealmDisplayName($Inst, [string]$Account, [string]$RealmFolder) {
    $cacheKey = $Inst.Path + '|' + $Account + '|' + $RealmFolder
    if ($script:RealmNameCache.ContainsKey($cacheKey)) { return $script:RealmNameCache[$cacheKey] }
    $name = $RealmFolder
    if ($script:RealmNameMap.ContainsKey($RealmFolder)) {
        $name = $script:RealmNameMap[$RealmFolder]
    } elseif ($RealmFolder -match '^\d+$') {
        $name = Find-RealmNameInAddOnData $Inst $Account $RealmFolder
        if ($name) {
            Write-Note "Realm folder '$RealmFolder' in $($Inst.Folder) is the realm '$name' (found in addon data)."
        } else {
            if ($script:CanAsk) {
                Write-Warn "The realm folder '$RealmFolder' in $($Inst.Folder) is a number, not the realm's name."
                $name = Read-Answer 'Type the realm name exactly as the game shows it (Enter = do not rename addon profiles for it)'
            }
            if (-not $name) {
                Write-Warn "Realm '$RealmFolder': addon settings are copied, but their profiles are not renamed (realm name unknown)."
                $name = $null
            }
        }
    }
    $script:RealmNameCache[$cacheKey] = $name
    return $name
}

function Find-RealmNameInAddOnData($Inst, [string]$Account, [string]$RealmFolder) {
    $acctDir = Join-Path $Inst.Wtf ('Account\' + $Account)
    $svDir = Join-Path $acctDir 'SavedVariables'
    if (-not (Test-Path -LiteralPath $svDir)) { return $null }
    $names = @(Get-ChildItem -LiteralPath (Join-Path $acctDir $RealmFolder) -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    if ($names.Count -eq 0) { return $null }
    $found = @{}
    foreach ($f in @(Get-ChildItem -LiteralPath $svDir -File | Where-Object { $_.Extension -eq '.lua' })) {
        $text = [IO.File]::ReadAllText($f.FullName, $Latin1)
        foreach ($n in $names) {
            $pattern = '\["' + [regex]::Escape((ConvertTo-FileText $n)) + ' - ([^"]+)"\]'
            foreach ($m in [regex]::Matches($text, $pattern)) { $found[$m.Groups[1].Value] = $true }
        }
    }
    if ($found.Count -eq 1) { return $Utf8.GetString($Latin1.GetBytes(@($found.Keys)[0])) }
    return $null
}

# ------------------------------------------------------------------ addon data (SavedVariables)

function ConvertTo-FileText([string]$Text) { return $Latin1.GetString($Utf8.GetBytes($Text)) }

function New-KeyMap {
    return (New-Object 'System.Collections.Generic.Dictionary[string,System.Collections.Generic.List[string]]' ([StringComparer]::Ordinal))
}

# Adds the ways addons write one character, old -> new:
# "Name - Realm" (Ace3 profiles and many more), "Name-Realm", "Name-RealmWithoutSpaces",
# "Name of Realm" and "Name - Faction - Realm".
function Add-CharacterKeys($Map, [string]$SrcName, [string]$SrcRealm, [string]$DstName, [string]$DstRealm) {
    $n = ConvertTo-FileText $SrcName; $r = ConvertTo-FileText $SrcRealm
    $dn = ConvertTo-FileText $DstName; $dr = ConvertTo-FileText $DstRealm
    $rns = $r.Replace(' ', ''); $drns = $dr.Replace(' ', '')
    $pairs = New-Object System.Collections.Generic.List[object]
    $pairs.Add(@("$n - $r", "$dn - $dr"))
    $pairs.Add(@("$n-$r", "$dn-$dr"))
    $pairs.Add(@("$n of $r", "$dn of $dr"))
    foreach ($faction in 'Alliance', 'Horde', 'Neutral') { $pairs.Add(@("$n - $faction - $r", "$dn - $faction - $dr")) }
    if ($rns -cne $r) { $pairs.Add(@("$n-$rns", "$dn-$drns")) }
    elseif ($drns -cne $dr) { $pairs.Add(@("$n-$r", "$dn-$drns")) }   # old realm has no spaces: write both spellings
    foreach ($p in $pairs) {
        if ($p[0] -ceq $p[1]) { continue }
        if (-not $Map.ContainsKey($p[0])) { $Map[$p[0]] = New-Object System.Collections.Generic.List[string] }
        if (-not $Map[$p[0]].Contains($p[1])) { $Map[$p[0]].Add($p[1]) }
    }
}

# WoW writes SavedVariables one entry per line: '["key"] = value,' or '["key"] = {' ... '},'.
# For every entry whose key is an old character name, a copy under the new name is added next to
# it in the same table (an entry already there under the new name is replaced). Everything else
# stays byte for byte. Returns the new text, or $null when nothing changes.
# -KeepExisting (copying to another character of the same account): an entry the new name already
# has is kept, except in AceDB's "profileKeys" and "profiles" tables. Otherwise the main's bags,
# bank, lockouts and other data would be written over the alt's.
# A one-line entry whose value is its own key ("Name - Realm" = "Name - Realm", AceDB's own
# profile) gets the new name as value too, so the copy uses its own profile, not a shared one.
# Lines inside a multi-line string (the line before ends in an odd number of backslashes) are not
# read as table structure.
$ProfileTables = @('profileKeys', 'profiles')
function Convert-SavedVariables([string]$Text, $KeyMap, [ref]$Count, [bool]$KeepExisting = $false) {
    $Count.Value = 0
    if ($KeyMap.Count -eq 0) { return $null }
    $hit = $false
    foreach ($k in $KeyMap.Keys) {
        if ($Text.IndexOf('["' + $k + '"]', [StringComparison]::Ordinal) -ge 0) { $hit = $true; break }
    }
    if (-not $hit) { return $null }

    $dstKeys = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($list in $KeyMap.Values) { foreach ($d in $list) { [void]$dstKeys.Add($d) } }

    $lines = $Text.Split([char]10)
    $lineCount = $lines.Length
    $eStart = New-Object System.Collections.Generic.List[int]
    $eEnd = New-Object System.Collections.Generic.List[int]
    $eKey = New-Object System.Collections.Generic.List[string]
    $eParent = New-Object System.Collections.Generic.List[int]
    $blockStack = New-Object 'System.Collections.Generic.Stack[int]'
    $blockName = New-Object 'System.Collections.Generic.Dictionary[int,string]'
    $inString = $false
    $stringEntry = -1
    $entryStack = New-Object 'System.Collections.Generic.Stack[int]'
    $nextBlock = 0
    $cr = [char]13; $open = [char]'{'; $close = [char]'}'; $bracket = [char]'['; $quote = [char]'"'

    for ($i = 0; $i -lt $lineCount; $i++) {
        $c = $lines[$i]
        $len = $c.Length
        if ($len -gt 0 -and $c[$len - 1] -eq $cr) { $len-- }
        $wasInString = $inString
        $bs = 0
        while ($bs -lt $len -and $c[$len - 1 - $bs] -eq [char]'\') { $bs++ }
        $inString = (($bs % 2) -eq 1)
        if ($wasInString) {
            # a one-line entry whose string value goes on over several lines ends where the string does
            if ($stringEntry -ge 0) { $eEnd[$stringEntry] = $i; if (-not $inString) { $stringEntry = -1 } }
            continue
        }
        if ($len -eq 0) { continue }
        if ($c[0] -eq $close) {
            if ($blockStack.Count -eq 0) { throw 'unexpected }' }
            [void]$blockStack.Pop()
            $e = $entryStack.Pop()
            if ($e -ge 0) { $eEnd[$e] = $i }
            continue
        }
        $entry = -1
        $lineKey = $null
        if ($c[0] -eq $bracket -and $len -gt 2 -and $c[1] -eq $quote) {
            $m = $KeyLineRegex.Match($c)
            if ($m.Success) {
                $k = $m.Groups[1].Value
                $lineKey = $k
                if ($KeyMap.ContainsKey($k) -or $dstKeys.Contains($k)) {
                    $parent = -1
                    if ($blockStack.Count -gt 0) { $parent = $blockStack.Peek() }
                    $entry = $eStart.Count
                    $eStart.Add($i); $eEnd.Add($i); $eKey.Add($k); $eParent.Add($parent)
                }
            }
        }
        if ($entry -ge 0 -and $inString) { $stringEntry = $entry }
        if ($c[$len - 1] -eq $open) {
            $nextBlock++
            $blockName[$nextBlock] = $lineKey
            $blockStack.Push($nextBlock)
            $entryStack.Push($entry)
        }
    }
    if ($blockStack.Count -ne 0) { throw 'unclosed {' }

    # Entries the new names already have, by table.
    $existing = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    for ($e = 0; $e -lt $eStart.Count; $e++) { [void]$existing.Add(([string]$eParent[$e]) + '|' + $eKey[$e]) }

    # Copies to add, by the line they follow.
    $added = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $inserts = @{}
    for ($e = 0; $e -lt $eStart.Count; $e++) {
        $k = $eKey[$e]
        if (-not $KeyMap.ContainsKey($k)) { continue }
        $tableName = $null
        if ($eParent[$e] -ge 0 -and $blockName.ContainsKey($eParent[$e])) { $tableName = $blockName[$eParent[$e]] }
        foreach ($d in $KeyMap[$k]) {
            $slot = ([string]$eParent[$e]) + '|' + $d
            if ($KeepExisting -and $existing.Contains($slot) -and $ProfileTables -notcontains $tableName) { continue }
            if (-not $added.Add($slot)) { continue }
            $block = New-Object System.Collections.Generic.List[string]
            $first = $lines[$eStart[$e]]
            $rest = $first.Substring(4 + $k.Length)
            $selfValue = ' = "' + $k + '"'
            if ($rest.StartsWith($selfValue, [StringComparison]::Ordinal)) { $rest = ' = "' + $d + '"' + $rest.Substring($selfValue.Length) }
            $block.Add('["' + $d + '"]' + $rest)
            for ($j = $eStart[$e] + 1; $j -le $eEnd[$e]; $j++) { $block.Add($lines[$j]) }
            $at = $eEnd[$e]
            if (-not $inserts.ContainsKey($at)) { $inserts[$at] = New-Object System.Collections.Generic.List[object] }
            $inserts[$at].Add([pscustomobject]@{ Entry = $e; Lines = $block })
        }
    }
    if ($inserts.Count -eq 0) { return $null }

    # Entries already under a new name in the same table are replaced by the copy.
    $removedBy = New-Object 'int[]' $lineCount
    for ($e = 0; $e -lt $eStart.Count; $e++) {
        if ($added.Contains(([string]$eParent[$e]) + '|' + $eKey[$e])) {
            for ($j = $eStart[$e]; $j -le $eEnd[$e]; $j++) { if ($removedBy[$j] -eq 0) { $removedBy[$j] = $e + 1 } }
        }
    }

    $out = New-Object System.Collections.Generic.List[string] ($lineCount + 64)
    $n = 0
    for ($i = 0; $i -lt $lineCount; $i++) {
        if ($removedBy[$i] -eq 0) { $out.Add($lines[$i]) }
        if ($inserts.ContainsKey($i)) {
            foreach ($ins in $inserts[$i]) {
                $owner = $removedBy[$eStart[$ins.Entry]]
                if ($owner -ne 0 -and $owner -ne ($ins.Entry + 1)) { continue }   # inside a replaced entry
                $out.AddRange($ins.Lines)
                $n++
            }
        }
    }
    $Count.Value = $n
    if ($n -eq 0) { return $null }
    return [string]::Join([string][char]10, $out)
}

# A realm with spaces is written both ways ("Name-Some Realm", "Name-SomeRealm"). When the target
# file already holds one of them, only that spelling is kept for this file.
function Select-RealmSpelling($KeyMap, [string]$DstText) {
    if (-not $DstText) { return $KeyMap }
    $out = New-KeyMap
    foreach ($k in $KeyMap.Keys) {
        $keep = New-Object System.Collections.Generic.List[string]
        foreach ($group in @($KeyMap[$k] | Group-Object { $_.Replace(' ', '') })) {
            $names = @($group.Group)
            $seen = @($names | Where-Object { $DstText.IndexOf('["' + $_ + '"]', [StringComparison]::Ordinal) -ge 0 })
            if ($names.Count -gt 1 -and $seen.Count -gt 0) { $names = $seen }
            foreach ($n in $names) { $keep.Add($n) }
        }
        $out[$k] = $keep
    }
    return $out
}

# Copies one SavedVariables file (or converts it in place) and returns how many entries were added.
function Copy-SavedVariablesFile([string]$Src, [string]$Dst, $KeyMap, [bool]$KeepExisting = $false) {
    $text = $Latin1.GetString([IO.File]::ReadAllBytes($Src))
    $count = 0
    $new = $null
    if ((Test-Path -LiteralPath $Dst) -and $Src -ine $Dst) {
        $KeyMap = Select-RealmSpelling $KeyMap ($Latin1.GetString([IO.File]::ReadAllBytes($Dst)))
    } elseif ($Src -ieq $Dst) {
        $KeyMap = Select-RealmSpelling $KeyMap $text
    }
    try {
        $new = Convert-SavedVariables $text $KeyMap ([ref]$count) $KeepExisting
    } catch {
        Write-Warn ("{0}: unusual layout, copied without renaming." -f (Split-Path $Src -Leaf))
        $new = $null; $count = 0
    }
    if (-not $DryRun) {
        if ($null -ne $new) { [IO.File]::WriteAllBytes($Dst, $Latin1.GetBytes($new)) }
        elseif ($Src -ine $Dst) { [IO.File]::Copy($Src, $Dst, $true) }
    }
    return $count
}

function Test-Skipped([string]$Name) {
    foreach ($s in $script:SkipList) {
        if ($Name -ieq $s -or $Name.StartsWith($s + '_', [StringComparison]::OrdinalIgnoreCase) -or $Name.StartsWith($s + '-', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# ------------------------------------------------------------------ other files

function Update-CacheMd5([string]$Dir, $Slots, [string[]]$Files) {
    if ($DryRun -or -not (Test-Any $Files)) { return }
    $path = Join-Path $Dir 'cache.md5'
    $bytes = New-Object byte[] 240
    if (Test-Path -LiteralPath $path) {
        $old = [IO.File]::ReadAllBytes($path)
        if ($old.Length -gt $bytes.Length) { $bytes = New-Object byte[] ($old.Length + (24 - $old.Length % 24) % 24) }
        [Array]::Copy($old, $bytes, $old.Length)
    }
    $now = [BitConverter]::GetBytes([uint32][DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    $md5 = [Security.Cryptography.MD5]::Create()
    try {
        foreach ($f in $Files) {
            $fp = Join-Path $Dir $f
            if (-not (Test-Path -LiteralPath $fp)) { continue }
            if ($null -eq $Slots[$f]) { continue }
            $at = 24 * [int]$Slots[$f]
            $data = [IO.File]::ReadAllBytes($fp)
            $hash = New-Object byte[] 16
            if ($data.Length -gt 0) { $hash = $md5.ComputeHash($data) }
            [Array]::Copy($hash, 0, $bytes, $at, 16)
            [Array]::Copy($now, 0, $bytes, $at + 16, 4)
            for ($z = 20; $z -lt 24; $z++) { $bytes[$at + $z] = 0 }
        }
    } finally { $md5.Dispose() }
    [IO.File]::WriteAllBytes($path, $bytes)
}

function Merge-AddOnList([string]$SrcFile, [string]$DstFile) {
    if (-not (Test-Path -LiteralPath $SrcFile)) { return $false }
    $srcText = [IO.File]::ReadAllText($SrcFile, $Latin1)
    $nl = "`n"
    if ($srcText.Contains("`r`n")) { $nl = "`r`n" }
    $out = New-Object System.Collections.Generic.List[string]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($line in ($srcText -split "\r?\n")) {
        if ($line -eq '') { continue }
        if ($line -match '^(.+?):\s*(enabled|disabled)\s*$') {
            $name = $Matches[1]
            [void]$seen.Add($name)
            if (Test-Skipped $name) { $line = $name + ': disabled' }
        }
        $out.Add($line)
    }
    if (Test-Path -LiteralPath $DstFile) {   # keep addons that only the target has
        foreach ($line in ([IO.File]::ReadAllText($DstFile, $Latin1) -split "\r?\n")) {
            if ($line -match '^(.+?):\s*(enabled|disabled)\s*$' -and -not $seen.Contains($Matches[1])) { $out.Add($line) }
        }
    }
    if (-not $DryRun) { [IO.File]::WriteAllText($DstFile, ([string]::Join($nl, $out) + $nl), $Latin1) }
    return $true
}

function Get-ConfigValues([string]$File, [string]$Pattern) {
    $values = [ordered]@{}
    if (-not (Test-Path -LiteralPath $File)) { return $values }
    foreach ($line in ([IO.File]::ReadAllText($File, $Latin1) -split "\r?\n")) {
        if ($line -match '^SET\s+(\S+)\s+"(.*)"\s*$' -and $Matches[1] -match $Pattern) { $values[$Matches[1]] = $Matches[2] }
    }
    return $values
}

function Set-ConfigValues([string]$File, $Values) {
    $text = ''
    if (Test-Path -LiteralPath $File) { $text = [IO.File]::ReadAllText($File, $Latin1) }
    $nl = "`r`n"
    if ($text -and -not $text.Contains("`r`n")) { $nl = "`n" }
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($l in ($text -split "\r?\n")) { if ($l -ne '') { $lines.Add($l) } }
    foreach ($k in @($Values.Keys)) {
        $newLine = 'SET {0} "{1}"' -f $k, $Values[$k]
        $found = $false
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match ('^SET\s+' + [regex]::Escape($k) + '\s')) { $lines[$i] = $newLine; $found = $true }
        }
        if (-not $found) { $lines.Add($newLine) }
    }
    if (-not $DryRun) { [IO.File]::WriteAllText($File, ([string]::Join($nl, $lines) + $nl), $Latin1) }
}

# ------------------------------------------------------------------ safety checks

function Get-RunningGame($Insts) {
    $prefixes = @($Insts | ForEach-Object { $_.Path.TrimEnd('\') + '\' })
    @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'Wow*' } | Where-Object {
        $p = $null
        try { $p = $_.Path } catch { }
        if (-not $p) { return $true }
        foreach ($x in $prefixes) { if ($p.StartsWith($x, [StringComparison]::OrdinalIgnoreCase)) { return $true } }
        return $false
    })
}

function Wait-GameClosed($Insts) {
    if ($DryRun) { return }
    while ($true) {
        $running = @(Get-RunningGame $Insts)
        if ($running.Count -eq 0) { return }
        Write-Warn ('The game is running (' + (($running | ForEach-Object { $_.ProcessName }) -join ', ') + '). Close it completely first: a running game writes its settings again when it closes.')
        if (-not $script:CanAsk) { Stop-Tool 'Close the game and run this again. Nothing was changed.' }
        $a = Read-Answer 'Close the game, then press Enter (Q = quit)'
        if ($a -match '^q') { Stop-Tool 'Stopped. Nothing was changed.' }
    }
}

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-CanWrite([string]$Dir) {
    try {
        if (-not (Test-Path -LiteralPath $Dir)) { return $true }
        $t = Join-Path $Dir ('.copier-write-test-' + [guid]::NewGuid().ToString('N'))
        [IO.File]::WriteAllText($t, 'x')
        Remove-Item -LiteralPath $t -Force
        return $true
    } catch { return $false }
}

function Assert-Writable([string[]]$Dirs) {
    if ($DryRun) { return }
    $bad = @($Dirs | Where-Object { $_ -and -not (Test-CanWrite $_) })
    if ($bad.Count -eq 0) { return }
    if (Test-IsAdmin) { Stop-Tool "Windows does not allow writing to $($bad[0]). Nothing was changed." }
    Write-Warn "Windows needs administrator rights to change $($bad[0])."
    if ($script:CanAsk -and $PSCommandPath -and (Read-YesNo 'Start this tool again as administrator?' $true)) {
        $argText = '-NoExit -NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
        Start-Process -FilePath 'powershell.exe' -ArgumentList $argText -Verb RunAs | Out-Null
        Write-Line 'Continue in the new window. Nothing was changed here.'
        exit 0
    }
    Stop-Tool 'Run this tool as administrator (right-click > Run as administrator). Nothing was changed.'
}

# ------------------------------------------------------------------ backup and undo

function Save-Manifest($Manifest) {
    if ($DryRun -or -not $script:BackupDir) { return }
    $json = $Manifest | ConvertTo-Json -Depth 5
    [IO.File]::WriteAllText((Join-Path $script:BackupDir 'manifest.json'), $json, $Utf8)
}

function Save-Log {
    if ($DryRun -or -not $script:BackupDir -or -not (Test-Path -LiteralPath $script:BackupDir)) { return }
    try { [IO.File]::WriteAllLines((Join-Path $script:BackupDir 'log.txt'), $script:Log.ToArray(), $Utf8) } catch { }
}

function Invoke-Restore($Installs) {
    $withBackups = @($Installs | Where-Object { Test-Path -LiteralPath (Join-Path $_.Path $BackupRoot) })
    if ($withBackups.Count -eq 0) { Stop-Tool 'No backups made by this tool were found.' }
    Write-Title 'Undo an earlier copy'
    $want = $To
    if (-not $want) { $want = $From }
    $inst = Select-Install $withBackups $want 'undo a copy in'
    $root = Join-Path $inst.Path $BackupRoot
    $backups = @(Get-ChildItem -LiteralPath $root -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'WTF') } | Sort-Object Name -Descending)
    if ($backups.Count -eq 0) { Stop-Tool "No backups were found in $root." }

    $pick = $null
    if ($BackupName) {
        $pick = @($backups | Where-Object { $_.Name -ieq $BackupName })[0]
        if (-not $pick) { Stop-Tool "Backup '$BackupName' was not found in $root." }
    } elseif (-not $script:CanAsk) {
        $pick = $backups[0]
    } else {
        Write-Line ''
        Write-Line 'Backups (newest first):'
        for ($i = 0; $i -lt $backups.Count; $i++) {
            $info = ''
            $mf = Join-Path $backups[$i].FullName 'manifest.json'
            if (Test-Path -LiteralPath $mf) {
                try {
                    $m = [IO.File]::ReadAllText($mf, $Utf8) | ConvertFrom-Json
                    $info = '  ' + (@($m.characters) -join ', ')
                    if ($m.undone) { $info += '  (already undone once)' }
                } catch { }
            }
            Write-Line ('  {0,2}) {1}{2}' -f ($i + 1), $backups[$i].Name, $info)
        }
        $p = Read-Numbers 'Which backup? (Enter = 1, the newest)' $backups.Count @(0)
        $pick = $backups[$p[0]]
    }

    $manifest = $null
    $mfPath = Join-Path $pick.FullName 'manifest.json'
    if (Test-Path -LiteralPath $mfPath) { $manifest = [IO.File]::ReadAllText($mfPath, $Utf8) | ConvertFrom-Json }
    $stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
    $keep = Join-Path $pick.FullName "before-undo-$stamp"

    Write-Line ''
    Write-Note "This puts back $($inst.Folder)\WTF as it was before the copy of $($pick.Name)"
    if ($manifest) { Write-Note 'and takes out the addons that copy added or replaced.' }
    Write-Note "What is there now is not deleted: it is moved to $keep"
    if (-not $Yes -and -not (Read-YesNo 'Undo now?' $true)) { Stop-Tool 'Stopped. Nothing was changed.' }

    Wait-GameClosed @($inst)
    Assert-Writable @($inst.Path, $inst.Wtf, $inst.AddOns)
    if ($DryRun) { Write-Ok 'Dry run: nothing was changed.'; return }

    New-Item -ItemType Directory -Force -Path $keep | Out-Null
    if (Test-Path -LiteralPath $inst.Wtf) { Move-Item -LiteralPath $inst.Wtf -Destination (Join-Path $keep 'WTF') }
    Copy-Item -LiteralPath (Join-Path $pick.FullName 'WTF') -Destination $inst.Wtf -Recurse -Force
    Write-Ok "WTF folder put back."
    if ($manifest) {
        $keepAddOns = Join-Path $keep 'AddOns'
        $removed = 0; $restored = 0
        foreach ($a in @($manifest.addOnsAdded)) {
            if (-not $a) { continue }
            $p = Join-Path $inst.AddOns $a
            if (Test-Path -LiteralPath $p) {
                New-Item -ItemType Directory -Force -Path $keepAddOns | Out-Null
                Move-Item -LiteralPath $p -Destination (Join-Path $keepAddOns $a)
                $removed++
            }
        }
        foreach ($a in @($manifest.addOnsReplaced)) {
            if (-not $a) { continue }
            $b = Join-Path $pick.FullName ('AddOns\' + $a)
            if (-not (Test-Path -LiteralPath $b)) { continue }
            $p = Join-Path $inst.AddOns $a
            if (Test-Path -LiteralPath $p) {
                New-Item -ItemType Directory -Force -Path $keepAddOns | Out-Null
                Move-Item -LiteralPath $p -Destination (Join-Path $keepAddOns $a)
            }
            Copy-Item -LiteralPath $b -Destination $p -Recurse -Force
            $restored++
        }
        if ($removed -or $restored) { Write-Ok "Addons: $removed taken out, $restored put back." }
        $manifest | Add-Member -NotePropertyName undone -NotePropertyValue (Get-Date).ToString('s') -Force
        [IO.File]::WriteAllText($mfPath, ($manifest | ConvertTo-Json -Depth 5), $Utf8)
    }
    Write-Line ''
    Write-Line 'Undo finished.' 'Green'
}

# ------------------------------------------------------------------ the copy

function Invoke-Copy($Installs) {
    Write-Title 'Step 1 of 4: games'
    $src = Select-Install $Installs $From 'copy FROM'
    $dst = Select-Install $Installs $To 'copy TO'
    $sameInstall = ($src.Path -ieq $dst.Path)
    if (-not $sameInstall -and $src.Family -ne $dst.Family) {
        Write-Warn "$($src.Name) and $($dst.Name) look like different games. Addons and their settings may not work in both."
        if ($script:CanAsk -and -not (Read-YesNo 'Copy anyway?' $false)) { Stop-Tool 'Stopped. Nothing was changed.' }
    }
    $srcAcct = Select-Account $src $FromAccount 'copy FROM'
    $dstAcct = Select-Account $dst $ToAccount 'copy TO'
    $sameAccount = $sameInstall -and ($srcAcct -ieq $dstAcct)

    Write-Title 'Step 2 of 4: characters'
    $srcChars = @(Get-Characters $src $srcAcct)
    $dstChars = @(Get-Characters $dst $dstAcct)
    if ($srcChars.Count -eq 0) { Stop-Tool "No characters were found in $($src.Name), account $srcAcct." }
    if ($dstChars.Count -eq 0) { Stop-Tool "No characters were found in $($dst.Name), account $dstAcct. Log in once there with each character, close the game, and run this again." }
    $maps = @(Select-Mappings $srcChars $dstChars)
    if ($maps.Count -eq 0) { Stop-Tool 'No characters were chosen. Nothing was changed.' }
    foreach ($m in $maps) {
        $m.SrcRealmName = Get-RealmDisplayName $src $srcAcct $m.Src.Realm
        $m.DstRealmName = Get-RealmDisplayName $dst $dstAcct $m.Dst.Realm
    }

    Write-Title 'Step 3 of 4: options'
    $doAddOns = $false
    $doGraphics = $false
    if (-not $sameInstall) {
        $doAddOns = Resolve-YesNo $CopyAddOns "Copy your addons (Interface\AddOns) too? Addons that are already there are replaced by your copy" ($src.Family -eq $dst.Family)
    }
    if (Test-Any $Skip) {
        $script:SkipList = @($Skip | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    } elseif ($script:CanAsk) {
        $a = Read-Answer 'Addons to leave out, separated by commas (Enter = none; TradeSkillMaster is often left out on a PTR)'
        $script:SkipList = @($a -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
    if (-not $sameInstall) {
        $doGraphics = Resolve-YesNo $CopyGraphics 'Also copy graphics, sound and UI scale settings?' $false
    }

    $srcAcctDir = Join-Path $src.Wtf ('Account\' + $srcAcct)
    $dstAcctDir = Join-Path $dst.Wtf ('Account\' + $dstAcct)
    $stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
    $backupDir = Join-Path $dst.Path ($BackupRoot + '\' + $stamp)

    Write-Title 'Step 4 of 4: check and start'
    Write-Note ("From:   {0}, account {1}" -f (Format-Install $src), $srcAcct)
    Write-Note ("To:     {0}, account {1}" -f (Format-Install $dst), $dstAcct)
    foreach ($m in $maps) { Write-Note ("        {0} / {1}  ->  {2} / {3}" -f $m.Src.Realm, $m.Src.Name, $m.Dst.Realm, $m.Dst.Name) }
    if ($sameInstall) { Write-Note 'Addons: same game folder, nothing to copy' }
    elseif ($doAddOns) { Write-Note 'Addons: copied (replaced ones go to the backup)' } else { Write-Note 'Addons: not copied' }
    if ($script:SkipList.Count) { Write-Note ('Left out: ' + ($script:SkipList -join ', ')) }
    if ($doGraphics) { Write-Note 'Graphics, sound and UI scale: copied' }
    Write-Note "Backup:  $backupDir"
    if ($DryRun) { Write-Line 'DRY RUN: the steps below are only shown, nothing is changed.' 'Yellow' }
    if (-not $Yes -and -not (Read-YesNo 'Start?' $true)) { Stop-Tool 'Stopped. Nothing was changed.' }

    Wait-GameClosed @($src, $dst)
    $writeDirs = @($dst.Path, $dst.Wtf, $dstAcctDir) + @($maps | ForEach-Object { $_.Dst.Path })
    if ($doAddOns) { $writeDirs += $dst.AddOns }
    Assert-Writable $writeDirs

    Write-Title 'Copying'
    # 1. Backup
    $manifest = [ordered]@{
        tool = "$ToolName $ToolVersion"; created = (Get-Date).ToString('s')
        from = $src.Path; fromAccount = $srcAcct; to = $dst.Path; toAccount = $dstAcct
        characters = @($maps | ForEach-Object { '{0}/{1} > {2}/{3}' -f $_.Src.Realm, $_.Src.Name, $_.Dst.Realm, $_.Dst.Name })
        addOnsAdded = @(); addOnsReplaced = @(); finished = $false
    }
    if ($DryRun) {
        Write-Ok "Would back up $($dst.Folder)\WTF"
    } else {
        $script:BackupDir = $backupDir
        New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
        Copy-Item -LiteralPath $dst.Wtf -Destination (Join-Path $backupDir 'WTF') -Recurse -Force
        Save-Manifest $manifest
        Write-Ok "Backup made of $($dst.Folder)\WTF"
    }

    # 2. Addons
    if ($doAddOns) {
        $list = @(Get-ChildItem -LiteralPath $src.AddOns -Directory -ErrorAction SilentlyContinue |
            Where-Object { -not (Test-Skipped $_.Name) -and $_.Name -notlike 'Blizzard_*' })
        $added = New-Object System.Collections.Generic.List[string]
        $replaced = New-Object System.Collections.Generic.List[string]
        $backupAddOns = Join-Path $backupDir 'AddOns'
        if (-not $DryRun) {
            New-Item -ItemType Directory -Force -Path $dst.AddOns | Out-Null
            New-Item -ItemType Directory -Force -Path $backupAddOns | Out-Null
        }
        foreach ($a in $list) {
            $target = Join-Path $dst.AddOns $a.Name
            $exists = Test-Path -LiteralPath $target
            if ($exists) { $replaced.Add($a.Name) } else { $added.Add($a.Name) }
            if (-not $DryRun) {
                if ($exists) { Move-Item -LiteralPath $target -Destination (Join-Path $backupAddOns $a.Name) }
                Copy-Item -LiteralPath $a.FullName -Destination $target -Recurse -Force
                $manifest.addOnsAdded = $added.ToArray(); $manifest.addOnsReplaced = $replaced.ToArray()
            }
        }
        Save-Manifest $manifest
        Write-Ok ("Addons: {0} copied ({1} new, {2} replaced)" -f $list.Count, $added.Count, $replaced.Count)
    }

    # 3. Account-wide addon settings
    $acctMap = New-KeyMap
    foreach ($m in $maps) {
        if ($m.SrcRealmName -and $m.DstRealmName) { Add-CharacterKeys $acctMap $m.Src.Name $m.SrcRealmName $m.Dst.Name $m.DstRealmName }
    }
    $srcSv = Join-Path $srcAcctDir 'SavedVariables'
    $dstSv = Join-Path $dstAcctDir 'SavedVariables'
    if (Test-Path -LiteralPath $srcSv) {
        if (-not $DryRun) { New-Item -ItemType Directory -Force -Path $dstSv | Out-Null }
        $files = 0; $entries = 0; $changed = 0
        foreach ($f in @(Get-ChildItem -LiteralPath $srcSv -File | Where-Object { $_.Extension -eq '.lua' } | Sort-Object Name)) {
            if (Test-Skipped $f.BaseName) { continue }
            $n = Copy-SavedVariablesFile $f.FullName (Join-Path $dstSv $f.Name) $acctMap $sameAccount
            $files++
            if ($n -gt 0) { $entries += $n; $changed++ }
        }
        if ($sameAccount) {
            Write-Ok ("Account addon settings: {0} character entries added in {1} files" -f $entries, $changed)
            Write-Note 'Same account: addon profiles were copied; bags, bank, lockouts and other data the target already had were kept.'
        }
        else { Write-Ok ("Account addon settings: {0} files copied; {1} character entries added in {2} of them" -f $files, $entries, $changed) }
    }

    # 4. Keybindings, account macros, account options, Edit Mode
    if (-not $sameAccount) {
        if (-not $DryRun) { New-Item -ItemType Directory -Force -Path $dstAcctDir | Out-Null }
        $copied = @()
        foreach ($f in @($AccountFiles.Keys)) {
            $s = Join-Path $srcAcctDir $f
            if (Test-Path -LiteralPath $s) {
                if (-not $DryRun) { [IO.File]::Copy($s, (Join-Path $dstAcctDir $f), $true) }
                $copied += $f
            }
        }
        Update-CacheMd5 $dstAcctDir $AccountFiles $copied
        Write-Ok ("Keybindings, account macros and account options: {0} files copied" -f $copied.Count)
    }

    # 5. Characters
    $abcTargets = @()
    foreach ($m in $maps) {
        $sDir = $m.Src.Path; $dDir = $m.Dst.Path
        $copied = @()
        foreach ($f in @($CharacterFiles.Keys)) {
            $s = Join-Path $sDir $f
            if (Test-Path -LiteralPath $s) {
                if (-not $DryRun) { [IO.File]::Copy($s, (Join-Path $dDir $f), $true) }
                $copied += $f
            }
        }
        [void](Merge-AddOnList (Join-Path $sDir 'AddOns.txt') (Join-Path $dDir 'AddOns.txt'))
        $map = New-KeyMap
        if ($m.SrcRealmName -and $m.DstRealmName) { Add-CharacterKeys $map $m.Src.Name $m.SrcRealmName $m.Dst.Name $m.DstRealmName }
        $svCount = 0
        $svKept = 0
        $sSv = Join-Path $sDir 'SavedVariables'
        $dSv = Join-Path $dDir 'SavedVariables'
        if (Test-Path -LiteralPath $sSv) {
            if (-not $DryRun) { New-Item -ItemType Directory -Force -Path $dSv | Out-Null }
            foreach ($f in @(Get-ChildItem -LiteralPath $sSv -File | Where-Object { $_.Extension -eq '.lua' })) {
                if (Test-Skipped $f.BaseName) { continue }
                $dFile = Join-Path $dSv $f.Name
                # Same account: the target's own per-character files (quest progress, guide steps,
                # gear sets) stay; only addons it has no file for yet are copied.
                if ($sameAccount -and (Test-Path -LiteralPath $dFile) -and $f.Name -ine 'ActionBarCopy.lua') { $svKept++; continue }
                [void](Copy-SavedVariablesFile $f.FullName $dFile $map)
                $svCount++
            }
            if (Test-Path -LiteralPath (Join-Path $sSv 'ActionBarCopy.lua')) { $abcTargets += $m.Dst.Name }
        }
        Update-CacheMd5 $dDir $CharacterFiles $copied
        Write-Ok ("{0} -> {1} ({2}): chat, macros, options, positions, addon list and {3} addon files" -f $m.Src.Name, $m.Dst.Name, $m.Dst.Realm, $svCount)
        if ($svKept) { Write-Note ("{0} addon files {1} already had were kept (same account: they hold its own data)" -f $svKept, $m.Dst.Name) }
    }

    # 6. Config.wtf
    $values = [ordered]@{}
    if ($doGraphics) {
        $g = Get-ConfigValues (Join-Path $src.Wtf 'Config.wtf') $GraphicsPattern
        foreach ($k in @($g.Keys)) { $values[$k] = $g[$k] }
    }
    foreach ($k in $SyncSettings) { $values[$k] = '0' }
    Set-ConfigValues (Join-Path $dst.Wtf 'Config.wtf') $values
    if ($doGraphics) { Write-Ok ("Config.wtf: {0} graphics/sound settings copied; server sync of the copied files turned off" -f ($values.Count - $SyncSettings.Count)) }
    else { Write-Ok 'Config.wtf: server sync of the copied files turned off' }

    $manifest.finished = $true
    Save-Manifest $manifest

    Write-Line ''
    if ($DryRun) {
        Write-Line 'Dry run finished: nothing was changed.' 'Green'
        return
    }
    Write-Line 'Done!' 'Green'
    Write-Line ''
    Write-Line 'Next, in the game:'
    Write-Note "1. Start $($dst.Name) and log in with each copied character."
    Write-Note '2. On the character screen, click AddOns and check the right ones are ticked.'
    Write-Note '3. If an addon looks reset (or, on the same account, still has the old settings): open its options >'
    Write-Note '   Profiles, and pick "<name> - <old realm>" or use Copy From.'
    if ($abcTargets.Count) {
        Write-Note ('4. Action bars: on ' + (($abcTargets | Select-Object -Unique) -join ', ') + ', type /abcopy restore (out of combat; with dual spec, in each spec).')
    } else {
        Write-Note '4. Action bars are kept on the game server, not in files. To copy them, use the ActionBarCopy addon'
        Write-Note "   ($($GuideUrl)#actionbars): /abcopy save on the old character (in each spec) before copying."
    }
    Write-Note '5. Frame positions (Edit Mode): old character Esc > Edit Mode > Share > Copy to Clipboard;'
    Write-Note '   new character Esc > Edit Mode > Import, then Save.'
    Write-Note '6. WeakAuras or OPie rings that load for one character name: add the new name in their load options.'
    Write-Line ''
    Write-Note "Backup: $backupDir"
    Write-Note 'To undo, run this tool again and choose Undo.'
    Write-Note "Help: $ToolUrl"
}

# ------------------------------------------------------------------ start

function Invoke-Main {
    Write-Line "$ToolName $ToolVersion" 'Cyan'
    Write-Line 'Copies WoW addons and settings to another game folder or character.'
    Write-Line 'Close the game before you start. A backup is made before anything is changed.'
    if ($DryRun) { Write-Line 'DRY RUN: nothing will be changed.' 'Yellow' }

    $installs = @(Get-Installs @(Get-CandidateRoots))
    while ($installs.Count -eq 0) {
        Write-Warn 'No World of Warcraft folder was found.'
        $p = Read-Answer 'Paste the path of your World of Warcraft folder (the one that holds _retail_, _classic_ ...)'
        if (-not $p) { Stop-Tool 'No game folder was given.' }
        $script:WowPath = @($p)
        $installs = @(Get-Installs @(Get-CandidateRoots))
    }

    if ($Restore) { Invoke-Restore $installs; return }
    if ($script:CanAsk -and -not $From -and -not $To -and -not (Test-Any $Characters)) {
        Write-Line ''
        Write-Line 'What do you want to do?'
        Write-Line '   1) Copy addons and settings'
        Write-Line '   2) Undo an earlier copy'
        $c = Read-Numbers 'Type 1 or 2 (Enter = 1)' 2 @(0)
        if ($c[0] -eq 1) { Invoke-Restore $installs; return }
    }
    Invoke-Copy $installs
}

$exitCode = 0
try {
    Invoke-Main
} catch {
    $exitCode = 1
    Write-Line ''
    if ($script:StopMessage) {
        Write-Line $script:StopMessage 'Yellow'
    } else {
        Write-Line ('Something went wrong: ' + $_.Exception.Message) 'Red'
        Write-Line ('(line ' + $_.InvocationInfo.ScriptLineNumber + ')') 'Red'
        if ($script:BackupDir) {
            Write-Line "The copy did not finish. Your backup is in $($script:BackupDir)" 'Yellow'
            Write-Line 'Run this tool again and choose Undo to put it back.' 'Yellow'
        }
    }
} finally {
    Save-Log
}
exit $exitCode
