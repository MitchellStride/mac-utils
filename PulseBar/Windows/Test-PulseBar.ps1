#requires -Version 5.1
# Protocol and routing checks. Only the native declarations are compiled.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'PulseBar.ps1')
if (!('PulseBar.WinUsbDot' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'WinUsbDot.cs') }

function Assert-That([bool]$Ok, [string]$Message) {
    if (!$Ok) { throw $Message }
}
function Expect-Error([scriptblock]$Call, [string]$Pattern) {
    try { $null = & $Call } catch {
        if ($_.Exception.Message -match $Pattern) { return }
        throw
    }
    throw "Expected failure matching $Pattern"
}
class FakeDot {
    [int]$Writes = 0
    [int]$Closed = 0
    [int]$Polls = 0
    [int]$Previous = 65535
    [string]$Fault
    [uint16]$Tag
    [byte[]]$Payload
    [void]Dispose() { $this.Closed++ }
    [void]Write([uint16]$Id, [byte[]]$Bytes) {
        $this.Writes++
        $this.Tag = $Id
        $this.Payload = $Bytes
        if ($this.Fault -eq 'lost OUT') { throw 'Write timed out' }
    }
    [byte[]]Read([byte]$Code,[uint16]$Length) {
        $b = [byte[]]::new($Length)
        if ($Code -eq 0x54 -and $Length -eq 48) {
            [Text.Encoding]::ASCII.GetBytes('SPI1').CopyTo($b,0)
            $b[4] = 1; $b[5] = 2; $b[6] = 2; $b[8] = 41
            [Text.Encoding]::ASCII.GetBytes('1.1.17').CopyTo($b,12)
            if ($this.Fault -eq 'identity') { $b[1] = 0 }
            if ($this.Fault -eq 'conflict') { $b[7] = 1 }
            if ($this.Fault -eq 'serial') { $b[8] = 0 }
        } elseif ($Code -eq 0x53 -and $Length -eq 8) {
            [Text.Encoding]::ASCII.GetBytes('SPS1').CopyTo($b,0)
            if ($this.Fault -eq 'saved') { $b[4] = 1 }
            if ($this.Fault -eq 'active') { $b[5] = 1 }
            if ($this.Fault -eq 'saving') { $b[6] = 1 }
        } elseif ($Code -eq 0x51 -and $Length -eq 16) {
            [Text.Encoding]::ASCII.GetBytes('SPC2').CopyTo($b,0)
            [BitConverter]::GetBytes([uint16]$this.Previous).CopyTo($b,12)
            if ($this.Fault -eq 'busy') { $b[6] = 2 }
            if ($this.Fault -eq 'bad status') { $b[0] = 0 }
            if ($this.Writes -gt 0) {
                $this.Polls++
                if ($this.Fault -eq 'removed') { throw 'Dot removed' }
                if ($this.Fault -eq 'timeout') { return $b }
                [BitConverter]::GetBytes($this.Tag).CopyTo($b,4)
                $b[6] = 3
                if ($this.Polls -eq 1) { $b[6] = 1 }
                [BitConverter]::GetBytes([uint16]$this.Payload.Length).CopyTo($b,8)
                [BitConverter]::GetBytes([uint16]$this.Payload.Length).CopyTo($b,10)
                $applied = ($this.Previous + 1) % 65536
                if ($this.Fault -eq 'counter') { $applied = $this.Previous }
                if ($this.Fault -eq 'partial') { $b[10]-- }
                if ($this.Fault -eq 'invalid') { $b[6] = 4 }
                [BitConverter]::GetBytes([uint16]$applied).CopyTo($b,12)
            }
        } else { throw 'Unexpected USB request' }
        return $b
    }
}

function Get-DotDrives { $script:drives }
function Open-DotUsb { $script:opens++; return $script:fake }
$script:drives = @()
$script:opens = 0
$script:fake = [FakeDot]::new()
$status = Invoke-Dot '' Auto $true
Assert-That ($status.WorkMode -and !$status.StorageActive -and !$status.StorageSaved -and
    $status.Transport -eq 'WinUSB' -and $status.Firmware -eq '1.1.17' -and $status.Serial -eq 'SPD-000041' -and
    $status.Applied -eq 65535 -and !$fake.Writes -and $fake.Closed -eq 1) 'Status must be read-only'
foreach ($signal in 'Working','Waiting','Done','Off','Demo') {
    $script:fake = [FakeDot]::new()
    $program = Get-DotProgram $signal 66
    $reply = Invoke-Dot $program Auto $false
    Assert-That ($reply -match 'WinUSB.*counter 0' -and $fake.Tag -ne 0 -and
        $fake.Writes -eq 1 -and $fake.Polls -eq 2 -and $fake.Closed -eq 1 -and
        [Text.Encoding]::ASCII.GetString($fake.Payload) -ceq $program -and $program.StartsWith('brightness 168') -and
        $program.EndsWith([char]10)) "USB program or counter rollover failed for $signal"
}
Assert-That ((Get-DotProgram Done 66) -match '#00FF00') 'Expected the pure green finish'
$script:fake = [FakeDot]::new()
$fake.Fault = 'lost OUT'
$fake.Previous = 50
$result = Invoke-Dot $program USB $false
Assert-That ($result -match 'counter 51' -and $fake.Writes -eq 1) 'Must reconcile a lost write response without resending'
$failures = @{
    identity='identity'; conflict='pending'; serial='serial'; saved='pending'; active='pending'
    saving='busy'; busy='in progress'; 'bad status'='Invalid LED status'
    partial='did not confirm'; invalid='did not confirm'; counter='did not confirm'
    timeout='acknowledgement'; removed='Dot removed'
}
foreach ($fault in $failures.Keys) {
    $script:fake = [FakeDot]::new()
    $fake.Fault = $fault
    Expect-Error { Invoke-Dot $program Auto $false } $failures[$fault]
    $expected = [int]($fault -in 'partial','invalid','counter','timeout','removed')
    Assert-That ($fake.Writes -eq $expected -and $fake.Closed -eq 1) "Unsafe transfer count or handle leak on $fault"
}
$script:fake = $null
Expect-Error { Invoke-Dot $program USB $false } 'No SidePulse'
Expect-Error { Invoke-Dot $program Drive $false } 'No mounted'
Expect-Error { Invoke-Dot ('X' * 513) USB $false } 'Invalid LED'
$tmp = [IO.Path]::GetTempFileName()
try {
    $script:drives = @([pscustomobject]@{ Transport='Drive'; Target=$tmp })
    $n = $opens
    $null = Invoke-Dot $program Auto $false
    Assert-That ([IO.File]::ReadAllText($tmp) -ceq $program -and $n -eq $opens) 'Existing drive path failed'
    $script:drives += $drives[0]
    Expect-Error { Invoke-Dot $program Auto $false } 'only one'
    Expect-Error { Invoke-Dot $program USB $false } 'No SidePulse'
} finally { [IO.File]::Delete($tmp) }
'PulseBar protocol, routing and failure checks passed. Windows hardware was not accessed.'
