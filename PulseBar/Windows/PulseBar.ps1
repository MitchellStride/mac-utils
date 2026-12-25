#requires -Version 5.1
param(
    [ValidateSet('Demo','Install','Uninstall','Working','Waiting','Done','Off')]
    [string]$Action = 'Demo',
    [ValidateRange(1,100)][int]$Brightness = 35,
    [switch]$Hook
)
$ErrorActionPreference = 'Stop'

function Send-DotProgram([string]$Program) {
    $bytes = [Text.Encoding]::ASCII.GetBytes($Program)
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        try {
            if ($drive.DriveType -notin 'Removable','Fixed' -or !$drive.IsReady) { continue }
            if ($drive.DriveFormat -notlike 'FAT*' -or $drive.VolumeLabel -notin 'PulseDot','SidePulseDot') { continue }
            $status = [IO.FileInfo]::new($drive.Name + 'STATUS.TXT')
            if (!$status.Exists -or $status.Length -gt 4096) { continue }
            $text = [IO.File]::ReadAllText($status.FullName)
            if ($text -notmatch '(?m)^serial SPD-\d+\s' -or $text -notmatch '(?m)^leds_applies \d+') { continue }
            $stream = [IO.File]::Open($drive.Name + 'LEDS.LED', 'Open', 'Write', 'Read')
            try {
                $stream.Write($bytes, 0, $bytes.Length)
                $stream.SetLength($bytes.Length)
                $stream.Flush($true)
            } finally { $stream.Dispose() }
            return $true
        } catch { continue } # The device may have been removed.
    }
    return $false
}

function Save-Text([string]$Path, [string]$Value) {
    $tmp = "$Path.$([guid]::NewGuid()).tmp"
    [IO.File]::WriteAllText($tmp, $Value, [Text.UTF8Encoding]::new($false))
    if ([IO.File]::Exists($Path)) {
        [IO.File]::Replace($tmp, $Path, "$Path.pulsebar-$([guid]::NewGuid()).bak")
    } else {
        [IO.File]::Move($tmp, $Path)
    }
}

function Set-CodexDot([bool]$Install) {
    $root = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }
    $file = Join-Path $root 'hooks.json'
    $guide = Join-Path $root 'AGENTS.md'
    $override = Join-Path $root 'AGENTS.override.md'
    if ([IO.File]::Exists($override) -and [IO.File]::ReadAllText($override).Trim()) { $guide = $override }
    $exe = [Environment]::SystemDirectory + '\WindowsPowerShell\v1.0\powershell.exe'
    if ($exe -notmatch '^[a-z]:[\\a-z0-9_.-]+$' -or $PSCommandPath -match '[%$!`"]') {
        throw 'Use a simple local path for PulseBar.'
    }
    if ($Install) { [void][IO.Directory]::CreateDirectory($root) }
    $config = [pscustomobject]@{ hooks = [pscustomobject]@{} }
    if ([IO.File]::Exists($file)) {
        $config = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file))
        if ($config.hooks -isnot [pscustomobject]) { throw "Expected a hooks object in $file" }
    }
    $events = @{UserPromptSubmit='Working'; PermissionRequest='Waiting'; PostToolUse='Working'; Stop='Done'; Interrupt='Off'}
    $changed = $false
    foreach ($eventName in $events.Keys) {
        $command = '{0} -NoProfile -NonInteractive -File "{1}" -Action {2} -Hook' -f $exe,$PSCommandPath,$events[$eventName]
        $groups = $config.hooks.$eventName
        if ($null -ne $groups -and $groups -isnot [array]) { throw "Expected an array for $eventName" }
        $keep = @(foreach ($group in $groups) {
            if ($group.hooks.Count -ne 1 -or $group.hooks[0].command -cne $command) { $group }
        })
        if ($Install -eq ($keep.Count -lt $groups.Count)) { continue }
        if ($Install) { $keep += @{hooks = @(@{type='command'; command=$command; timeout=3})} }
        $config.hooks | Add-Member -MemberType NoteProperty -Name $eventName -Value $keep -Force
        $changed = $true
    }
    $before = if ([IO.File]::Exists($guide)) { [IO.File]::ReadAllText($guide) } else { '' }
    $block = @'


<!-- PulseBar Windows -->
Use the attached SidePulse Dot on every turn through the PulseBar Codex hooks. Let the hooks signal activity, approval requests and completion. Continue silently if unavailable. Leave the startup program and firmware alone.
<!-- /PulseBar Windows -->
'@
    $after = $before
    if ($Install -and !$before.Contains('<!-- PulseBar Windows -->')) { $after += $block }
    if (!$Install) { $after = $before.Replace($block, '') }
    if ($changed) { Save-Text $file (ConvertTo-Json -InputObject $config -Depth 100) }
    if ($after -cne $before) { Save-Text $guide $after }
    if ($Install) { Write-Output 'Restart Codex and review the PulseBar commands in /hooks.' }
    else { Write-Output 'PulseBar removed. Restart Codex.' }
}

if (!$Hook -and $Action -in 'Install','Uninstall') {
    Set-CodexDot ($Action -eq 'Install')
    return
}
try {
    if ($Hook) { [Console]::OpenStandardInput().CopyTo([IO.Stream]::Null) }
    $level = [Math]::Round(255 * $Brightness / 100)
    $steps = switch ($Action) {
        Working { '#00DBFF #03163D'; 'roll 1800ms'; 'repeat' }
        Waiting { 'off'; '#FF9200 1600ms pulse'; 'repeat' }
        Done    { 'off'; '#00FF00 400ms ease'; '#00FF00 6s none'; 'off 1600ms ease' }
        Off     { 'off' }
        Demo    {
            'off'; '#00DBFF #03163D 1s ease'; 'roll 2s'; '#F54189 #FFAC22 1s ease'
            'roll 2s'; '#8A4BFF #07EDAC 1s ease'; 'roll 2s'; 'off 1s ease'
        }
    }
    $program = (@("brightness $level") + @($steps) + '') -join [char]10
    $sent = Send-DotProgram $program
    if (!$Hook -and !$sent) { throw 'No writable SidePulse Dot found. Check the USB connection and storage mode.' }
} catch {
    if (!$Hook) { throw }
}
if ($Hook) { [Console]::WriteLine('{}') }
