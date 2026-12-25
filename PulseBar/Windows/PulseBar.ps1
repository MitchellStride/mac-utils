#requires -Version 5.1
param(
    [ValidateSet('Demo','Status','Install','Uninstall','Working','Waiting','Done','Off')]
    [string]$Action = 'Demo',
    [ValidateRange(1,100)][int]$Brightness = 35,
    [ValidateSet('Auto','USB','Drive')][string]$Transport = 'Auto',
    [switch]$Hook
)
$ErrorActionPreference = 'Stop'

function Get-DotDrives {
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        try {
            if ($drive.DriveType -notin 'Removable','Fixed' -or !$drive.IsReady) { continue }
            if ($drive.DriveFormat -notlike 'FAT*' -or $drive.VolumeLabel -notin 'PulseDot','SidePulseDot') { continue }
            $status = [IO.FileInfo]::new($drive.Name + 'STATUS.TXT')
            $target = [IO.FileInfo]::new($drive.Name + 'LEDS.LED')
            if (!$status.Exists -or $status.Length -gt 4096 -or !$target.Exists) { continue }
            $text = [IO.File]::ReadAllText($status.FullName)
            if ($text -notmatch '(?m)^leds_applies \d+' -or $text -notmatch '(?m)^serial (SPD-\d+)\s') { continue }
            $serial = $Matches[1]
            $version = if ($text -match '(?m)^app_version (\S+)') { $Matches[1] } else { 'Unknown' }
            [pscustomobject]@{
                Transport = 'Drive'; WorkMode = $false; Firmware = $version
                Serial = $serial; Target = $target.FullName
            }
        } catch [IO.IOException] { continue } catch [UnauthorizedAccessException] { continue }
    }
}

function Open-DotUsb {
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        throw 'WinUSB requires Windows.'
    }
    if (!('PulseBar.WinUsbDot' -as [type])) {
        $source = Join-Path $PSScriptRoot 'WinUsbDot.cs'
        if (![IO.File]::Exists($source)) { throw 'Keep WinUsbDot.cs next to PulseBar.ps1.' }
        Add-Type -Path $source
    }
    [PulseBar.WinUsbDot]::Open()
}

# Read only SPI1, SPS1 and SPC2. Storage mode is chosen on the Mac and travels with the Dot.
function Get-DotUsbInfo($Device) {
    [byte[]]$info = $Device.Read(0x54, 48)
    if ($info.Length -ne 48 -or [Text.Encoding]::ASCII.GetString($info,0,4) -cne 'SPI1' -or
        $info[4] -ne 1 -or $info[5] -notin 1,2,3,5 -or $info[6] -ne 2 -or $info[7] -gt 7 -or
        $info[43] -ne 0 -or [BitConverter]::ToUInt32($info,44) -ne 0) {
        throw 'Invalid SidePulse Dot identity.'
    }
    $serial = [BitConverter]::ToUInt32($info,8)
    $firmware = [Text.Encoding]::ASCII.GetString($info,12,32).Split([char]0)[0]
    if (!$serial -or $firmware -cnotmatch '^[!-~]+$') { throw 'Invalid Dot serial or firmware.' }
    [byte[]]$storage = $Device.Read(0x53, 8)
    if ($storage.Length -ne 8 -or [Text.Encoding]::ASCII.GetString($storage,0,4) -cne 'SPS1' -or
        $storage[4] -gt 1 -or $storage[5] -gt 1 -or $storage[6] -ne 0 -or $storage[7] -ne 0) {
        throw 'The Dot is busy or its storage status is unavailable. Reconnect and check Status.'
    }
    if ($storage[4] -or $storage[5] -or $info[7]) {
        throw 'Storage is enabled or a mode change is pending. Reconnect the Dot and check Work Mode on your Mac.'
    }
    [pscustomobject]@{
        Transport = 'WinUSB'; WorkMode = $true; Firmware = $firmware
        Serial = ('SPD-{0:D6}' -f $serial); StorageActive = $false; StorageSaved = $false
    }
}

function Get-DotLedStatus($Device) {
    [byte[]]$data = $Device.Read(0x51, 16)
    if ($data.Length -ne 16 -or [Text.Encoding]::ASCII.GetString($data,0,4) -cne 'SPC2' -or
        $data[6] -gt 5 -or $data[7] -ne 0) { throw 'Invalid LED status.' }
    $length = [BitConverter]::ToUInt16($data,8)
    $received = [BitConverter]::ToUInt16($data,10)
    if ($length -gt 512 -or $received -gt $length) { throw 'Invalid LED byte count.' }
    [pscustomobject]@{
        Tag = [BitConverter]::ToUInt16($data,4); State = $data[6]; Length = $length
        Received = $received; Applied = [BitConverter]::ToUInt16($data,12)
    }
}

function Send-DotUsb($Device, [byte[]]$Bytes) {
    if ($Bytes.Length -lt 1 -or $Bytes.Length -gt 512) { throw 'Invalid LED program size.' }
    $before = Get-DotLedStatus $Device
    if ($before.State -in 1,2) { throw 'Another LED program is in progress.' }
    $tag = Get-Random -Minimum 1 -Maximum 65536
    if ($tag -eq $before.Tag) { $tag = ($tag % 65535) + 1 }
    # An OUT error can occur after the firmware applied the program. Never replay it.
    $detail = ''
    try { $Device.Write([uint16]$tag, $Bytes) }
    catch { $detail = ' ' + $_.Exception.Message }
    $timer = [Diagnostics.Stopwatch]::StartNew()
    do {
        $result = Get-DotLedStatus $Device
        if ($result.Tag -eq $tag -and $result.State -notin 1,2) {
            if ($result.State -ne 3 -or $result.Length -ne $Bytes.Length -or
                $result.Received -ne $Bytes.Length -or
                $result.Applied -ne (([int]$before.Applied + 1) % 65536)) {
                throw 'The Dot did not confirm applying the complete LED program.'
            }
            return $result.Applied
        }
        Start-Sleep -Milliseconds 10
    } while ($timer.ElapsedMilliseconds -lt 2000)
    throw "USB result uncertain. No matching acknowledgement.$detail"
}

function Invoke-Dot([string]$Program, [string]$Mode, [bool]$StatusOnly) {
    if (!$StatusOnly) {
        if (!$Program -or $Program.Length -gt 512 -or $Program -match '[^\x0A\x20-\x7E]') {
            throw 'Invalid LED program.'
        }
        $bytes = [Text.Encoding]::ASCII.GetBytes($Program)
    }
    if ($Mode -ne 'USB') {
        $drives = @(Get-DotDrives)
        if ($drives.Count -gt 1) { throw 'Connect only one SidePulse Dot.' }
        if ($drives.Count -eq 1) {
            $drive = $drives[0]
            if ($StatusOnly) { return $drive }
            $stream = [IO.File]::Open($drive.Target, 'Open', 'Write', 'Read')
            try {
                $stream.Write($bytes, 0, $bytes.Length)
                $stream.SetLength($bytes.Length)
                $stream.Flush($true)
            } finally { $stream.Dispose() }
            return "Wrote LED program to $($drive.Target)"
        }
        if ($Mode -eq 'Drive') { throw 'No mounted Dot drive found.' }
    }
    $device = Open-DotUsb
    if ($null -eq $device) { throw 'No SidePulse Dot found. Check the USB connection.' }
    try {
        $dot = Get-DotUsbInfo $device
        if ($StatusOnly) {
            $status = Get-DotLedStatus $device
            $dot | Add-Member -NotePropertyName Applied -NotePropertyValue $status.Applied
            return $dot
        }
        $count = Send-DotUsb $device $bytes
        return "Work Mode on. Dot confirmed LED program over WinUSB (applied counter $count)."
    } finally { $device.Dispose() }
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

function Get-DotProgram([string]$Action, [int]$Brightness) {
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
    return (@("brightness $level") + @($steps) + '') -join [char]10
}

# Dot sourcing exposes the same code to the offline tests without touching a device.
if ($MyInvocation.InvocationName -eq '.') { return }
if (!$Hook -and $Action -in 'Install','Uninstall') {
    Set-CodexDot ($Action -eq 'Install')
    return
}
try {
    if ($Hook) { [Console]::OpenStandardInput().CopyTo([IO.Stream]::Null) }
    if ($Hook -and $Action -notin 'Working','Waiting','Done','Off') { throw 'Unknown signal.' }
    $program = if ($Action -ne 'Status') { Get-DotProgram $Action $Brightness }
    $lock = [Threading.Mutex]::new($false, 'Local\PulseBarDotControl')
    $owned = $false
    try {
        try { $owned = $lock.WaitOne(750) }
        catch [Threading.AbandonedMutexException] { $owned = $true }
        if (!$owned) { throw 'Another PulseBar command is still running.' }
        $result = Invoke-Dot $program $Transport ($Action -eq 'Status')
        if (!$Hook) { $result }
    } finally {
        if ($owned) { $lock.ReleaseMutex() }
        $lock.Dispose()
    }
} catch {
    if (!$Hook) { throw }
}
if ($Hook) { [Console]::WriteLine('{}') }
