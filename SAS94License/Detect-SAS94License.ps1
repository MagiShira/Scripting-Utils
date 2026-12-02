<#
.SYNOPSIS
    SCCM detection method for the SAS 9.4 license renewal.

.DESCRIPTION
    Reports the renewal as installed only when:

        - The marker registry key records the expected SID file as applied, AND
        - A setinit.log under the marker's SASHome reports a successful apply,
          written within a day before the marker's AppliedOn time, so a successful 
          log left over from a previous renewal does not count.

.NOTES
    Author: Elane Faisal-Sage, Student Worker 3, University of Nevada, Reno
#>

$ExpectedSidFile = 'SAS94_XXXXXX_00000000_Win_X64_Wrkstn.txt'
$MarkerKey       = 'HKLM:\SOFTWARE\SAS94License'

try {
    $marker = Get-ItemProperty -Path $MarkerKey -ErrorAction Stop
    if ($marker.SIDFile -ne $ExpectedSidFile) { exit 0 }

    $earliestValidLog = ([datetime]$marker.AppliedOn).AddDays(-1)
    $sasHome = $marker.SASHome
    $successfulSetinitLogs = @(
        (Join-Path $sasHome 'SASFoundation\9.4\setinit.log'),
        (Join-Path $sasHome 'x86\SASFoundation\9.4\setinit.log')
    ) | Where-Object { Test-Path $_ } |
        Get-Item |
        Where-Object { $_.LastWriteTime -ge $earliestValidLog } |
        Where-Object { (Get-Content $_.FullName -Raw) -match 'Siteinfo data have been updated' }

    if ($successfulSetinitLogs) {
        Write-Output "SAS license $ExpectedSidFile applied $($marker.AppliedOn)"
    }
} catch {
    exit 0
}

exit 0
