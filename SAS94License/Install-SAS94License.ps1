<#
.SYNOPSIS
    Applies a SAS 9.4 license renewal (SID file) silently, for SCCM deployment.

.DESCRIPTION
    Locates SASHome, stages the SID file locally, and runs the renewal through
    either SAS Deployment Manager with a recorded response file (SDM) or the
    SAS Renewal Utility (Renew). Success is confirmed by a freshly written
    setinit.log reporting "Siteinfo data have been updated", after which a
    registry marker is written for Detect-SAS94License.ps1.

    Must run as a 64-bit process, so the SAS registry lookup and the marker
    use the same registry view as the detection script.

    Exit codes:
        0     Renewal applied.
        1     Timed out or an unhandled error occurred.
        2     SID or response file missing from the package.
        3     SAS, sasdm.exe or SASRenew.exe not found.
        4     setinit.log missing or did not report success.
        1618  SAS is running and -ForceCloseSAS was not given; SCCM retries later.

.PARAMETER SidFileName
    File name of the SID file shipped next to this script.

.PARAMETER Method
    SDM (default) to renew through SAS Deployment Manager with a response file,
    or Renew to use the SAS Renewal Utility.

.PARAMETER ResponseFile
    File name of the SDM response file shipped next to this script. Used only
    with -Method SDM.

.PARAMETER ForceCloseSAS
    Stop running sas.exe processes instead of exiting 1618.

.PARAMETER LocalSidFolder
    Local folder the SID file is copied to. Must match the path used when the
    SDM response file was recorded on the reference machine.

.PARAMETER MarkerKey
    Registry key for the detection marker. Must match Detect-SAS94License.ps1.

.PARAMETER LogFile
    Log file path. Defaults to the CCM logs folder.

.PARAMETER TimeoutMinutes
    How long to wait for the renewal utility before killing it.

.EXAMPLE
    .\Install-SAS94License.ps1 -SidFileName 'SAS94_XXXXXX_00000000_Win_X64_Wrkstn.txt'
    Renews through SAS Deployment Manager with the default response file.

.EXAMPLE
    .\Install-SAS94License.ps1 -SidFileName 'SAS94_XXXXXX_00000000_Win_X64_Wrkstn.txt' -Method Renew -ForceCloseSAS
    Renews through the SAS Renewal Utility, closing any running SAS sessions.

.NOTES
    Author: Elane Faisal-Sage, Student Worker 3, University of Nevada, Reno
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$SidFileName,

    [ValidateSet('SDM', 'Renew')]
    [string]$Method = 'SDM',

    [string]$ResponseFile = 'sdm_renew_response.properties',

    [switch]$ForceCloseSAS,

    [string]$LocalSidFolder = 'C:\ProgramData\SASLicense',

    [string]$MarkerKey = 'HKLM:\SOFTWARE\SAS94License',

    [string]$LogFile = "$env:WINDIR\CCM\Logs\SAS94License_Install.log",

    [int]$TimeoutMinutes = 20
)

$ErrorActionPreference = 'Stop'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RunStart  = Get-Date
New-Item -Path (Split-Path $LogFile -Parent) -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null

function Write-InstallLog {
    param([string]$Message, [string]$Level = 'INFO')
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Output $line
    Add-Content -Path $LogFile -Value $line -ErrorAction SilentlyContinue
}

function Find-SASHome {
    $regPaths = @(
        'HKLM:\SOFTWARE\SAS Institute Inc.\Common Data\Shared Files',
        'HKLM:\SOFTWARE\WOW6432Node\SAS Institute Inc.\Common Data\Shared Files'
    )
    foreach ($rp in $regPaths) {
        $v = (Get-ItemProperty -Path $rp -ErrorAction SilentlyContinue).'Shared Files'
        if ($v) {
            # "Shared Files" points at ...\SASHome\x86 or ...\SASHome\SharedFiles etc.; walk up to SASHome
            $p = $v
            while ($p -and (Split-Path $p -Leaf) -ne 'SASHome') { $p = Split-Path $p -Parent }
            if ($p -and (Test-Path $p)) { return $p }
        }
    }
    $candidates = @(
        "$env:ProgramW6432\SASHome",
        "$env:ProgramFiles\SASHome",
        "${env:ProgramFiles(x86)}\SASHome",
        'D:\Program Files\SASHome',
        'C:\SASHome'
    )
    foreach ($c in $candidates) {
        if ($c -and (Test-Path (Join-Path $c 'SASFoundation\9.4')) -or ($c -and (Test-Path (Join-Path $c 'x86\SASFoundation\9.4')))) {
            return $c
        }
    }
    return $null
}

try {
    Write-InstallLog "===== SAS 9.4 license renewal starting (Method=$Method) ====="
    Write-InstallLog "Running as: $([Security.Principal.WindowsIdentity]::GetCurrent().Name)"

    $SidSource = Join-Path $ScriptDir $SidFileName
    if (-not (Test-Path $SidSource)) { Write-InstallLog "SID file not found in package: $SidSource" 'ERROR'; exit 2 }

    if ($Method -eq 'SDM') {
        $RespSource = Join-Path $ScriptDir $ResponseFile
        if (-not (Test-Path $RespSource)) { Write-InstallLog "Response file not found in package: $RespSource" 'ERROR'; exit 2 }
    }

    $SASHome = Find-SASHome
    if (-not $SASHome) { Write-InstallLog 'SASHome not found. Is SAS 9.4 installed?' 'ERROR'; exit 3 }
    Write-InstallLog "SASHome: $SASHome"

    $Is32BitSAS = (-not (Test-Path (Join-Path $SASHome 'SASFoundation\9.4\sas.exe'))) -and
                  (Test-Path (Join-Path $SASHome 'x86\SASFoundation\9.4\sas.exe'))
    $Base = if ($Is32BitSAS) { Join-Path $SASHome 'x86' } else { $SASHome }
    Write-InstallLog "32-bit SAS: $Is32BitSAS"

    $FoundationDir = Join-Path $Base 'SASFoundation\9.4'
    $SetinitLog    = Join-Path $FoundationDir 'setinit.log'
    $SasdmExe      = Join-Path $SASHome 'SASDeploymentManager\9.4\sasdm.exe'
    $RenewExe      = Join-Path $Base 'SASRenewalUtility\9.4\SASRenew.exe'

    $sasProcs = Get-Process -Name 'sas' -ErrorAction SilentlyContinue
    if ($sasProcs) {
        if ($ForceCloseSAS) {
            Write-InstallLog "Stopping $($sasProcs.Count) running sas.exe process(es)" 'WARN'
            $sasProcs | Stop-Process -Force
            Start-Sleep -Seconds 5
        } else {
            Write-InstallLog 'SAS is running; exiting 1618 so SCCM retries later.' 'WARN'
            exit 1618
        }
    }

    if (-not (Test-Path $LocalSidFolder)) { New-Item -Path $LocalSidFolder -ItemType Directory -Force | Out-Null }
    $LocalSid = Join-Path $LocalSidFolder $SidFileName
    Copy-Item -Path $SidSource -Destination $LocalSid -Force
    Write-InstallLog "SID staged at $LocalSid"

    # SAS cannot renew if install files are read-only (SAS Note 31021)
    Get-ChildItem -Path $FoundationDir -Filter 'setinit*' -ErrorAction SilentlyContinue |
        ForEach-Object { if ($_.IsReadOnly) { $_.IsReadOnly = $false; Write-InstallLog "Cleared read-only: $($_.FullName)" } }

    if ($Method -eq 'SDM') {
        if (-not (Test-Path $SasdmExe)) { Write-InstallLog "sasdm.exe not found: $SasdmExe" 'ERROR'; exit 3 }
        $LocalResp = Join-Path $LocalSidFolder $ResponseFile
        Copy-Item -Path $RespSource -Destination $LocalResp -Force
        $exe  = $SasdmExe
        $argList = "-quiet -responsefile `"$LocalResp`""
    } else {
        if (-not (Test-Path $RenewExe)) { Write-InstallLog "SASRenew.exe not found: $RenewExe" 'ERROR'; exit 3 }
        $exe  = $RenewExe
        # Exactly one space before -s (SAS Note 31021)
        $argList = "-s `"datafile:$LocalSid`""
    }

    Write-InstallLog "Executing: `"$exe`" $argList"
    $proc = Start-Process -FilePath $exe -ArgumentList $argList -PassThru -WindowStyle Hidden
    $null = $proc.Handle
    if (-not $proc.WaitForExit($TimeoutMinutes * 60 * 1000)) {
        Write-InstallLog "Renewal did not finish within $TimeoutMinutes minutes; killing it." 'ERROR'
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        exit 1
    }
    Write-InstallLog "Renewal utility exit code: $($proc.ExitCode)"

    # SDM can hand work to child Java processes; give them a moment to flush the log
    Start-Sleep -Seconds 10

    if (-not (Test-Path $SetinitLog)) { Write-InstallLog "setinit.log not found: $SetinitLog" 'ERROR'; exit 4 }
    $logItem = Get-Item $SetinitLog
    $logText = Get-Content $SetinitLog -Raw
    $fresh   = $logItem.LastWriteTime -ge $RunStart.AddSeconds(-5)
    $ok      = $logText -match 'Siteinfo data have been updated'

    Write-InstallLog "setinit.log last written $($logItem.LastWriteTime) (fresh=$fresh), success text found=$ok"

    ($logText -split "`r?`n") | Where-Object { $_ -match 'EXPIRE|Expiration|expire' } |
        Select-Object -First 10 | ForEach-Object { Write-InstallLog "  setinit: $($_.Trim())" }

    if (-not ($fresh -and $ok)) {
        Write-InstallLog 'Renewal did not report success in setinit.log. See SAS Note 51486.' 'ERROR'
        exit 4
    }

    if (-not (Test-Path $MarkerKey)) { New-Item -Path $MarkerKey -Force | Out-Null }
    Set-ItemProperty -Path $MarkerKey -Name 'SIDFile'     -Value $SidFileName
    Set-ItemProperty -Path $MarkerKey -Name 'AppliedOn'   -Value (Get-Date -Format 's')
    Set-ItemProperty -Path $MarkerKey -Name 'SASHome'     -Value $SASHome
    Set-ItemProperty -Path $MarkerKey -Name 'Method'      -Value $Method
    Write-InstallLog "Marker written to $MarkerKey"

    Write-InstallLog '===== SAS 9.4 license renewal succeeded ====='
    exit 0
}
catch {
    Write-InstallLog "Unhandled error: $($_.Exception.Message)" 'ERROR'
    exit 1
}
finally {
    # The staged response file may hold paths/credentials; the SID file is kept for reference
    if ($Method -eq 'SDM') { Remove-Item -Path (Join-Path $LocalSidFolder $ResponseFile) -Force -ErrorAction SilentlyContinue }
}
