<#
.SYNOPSIS
    Reports the SAS 9.4 license (SETINIT) status of the local machine.

.DESCRIPTION
    Locates sas.exe under SASHome, runs PROC SETINIT in batch mode, and prints
    the site number, expiration, grace and warning period lines from the
    resulting log, prefixed with the computer name.

    The script exits with sas.exe's own exit code (0 = OK, 1 = warnings,
    2 = errors such as an expired license), or 1 if SAS cannot be found.

.PARAMETER SASHome
    The SASHome directory to check. Defaults to the first of
    'C:\Program Files\SASHome' or 'C:\Program Files (x86)\SASHome' that exists.

.EXAMPLE
    .\Verify-SAS94License.ps1
    Checks the license of the SAS install in the default SASHome location.

.EXAMPLE
    .\Verify-SAS94License.ps1 -SASHome 'D:\SASHome'
    Checks the license of a SAS install in a non-default location.

.NOTES
    Author: Elane Faisal-Sage, Student Worker 3, University of Nevada, Reno
#>

param([string]$SASHome)

if (-not $SASHome) {
    $SASHome = @("$env:ProgramW6432\SASHome", "$env:ProgramFiles\SASHome", "${env:ProgramFiles(x86)}\SASHome") |
        Where-Object { Test-Path $_ } | Select-Object -First 1
}
if (-not $SASHome) { Write-Output "$env:COMPUTERNAME : SASHome not found"; exit 1 }

$sasExe = @(
    (Join-Path $SASHome 'SASFoundation\9.4\sas.exe'),
    (Join-Path $SASHome 'x86\SASFoundation\9.4\sas.exe')
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $sasExe) { Write-Output "sas.exe not found under $SASHome"; exit 1 }

$work = Join-Path $env:TEMP 'sas_setinit_check'
New-Item -ItemType Directory -Path $work -Force | Out-Null
$code = Join-Path $work 'check.sas'
$log  = Join-Path $work 'check.log'
Set-Content -Path $code -Value 'proc setinit; run;'
Remove-Item $log -ErrorAction SilentlyContinue

$p = Start-Process -FilePath $sasExe -ArgumentList "-nosplash -noterminal -sysin `"$code`" -log `"$log`"" -Wait -PassThru -WindowStyle Hidden

if (Test-Path $log) {
    $lines = Get-Content $log | Where-Object { $_ -match 'Site number|Expiration|grace|warning|Base SAS' }
    Write-Output "$env:COMPUTERNAME :"
    $lines | Select-Object -First 15 | ForEach-Object { Write-Output "  $_" }
} else {
    Write-Output "$env:COMPUTERNAME : no log produced (sas.exe exit $($p.ExitCode))"
}

exit $p.ExitCode
