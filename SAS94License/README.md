# SAS 9.4 License Renewal

An SCCM application that applies the yearly **SAS 9.4 license renewal** (SID file) silently,
plus a script to check a machine's license afterwards.

## Files

| File | Purpose |
| --- | --- |
| `install.cmd` | Install program. Runs `Install-SAS94License.ps1` in 64-bit PowerShell. |
| `Install-SAS94License.ps1` | Applies the SID file and writes a registry marker for detection. |
| `Detect-SAS94License.ps1` | Detection method. |
| `Verify-SAS94License.ps1` | Runs `PROC SETINIT` and prints the site number, expiration and grace/warning periods. |

Parameters and exit codes are in each script's `Get-Help`.

## Setup

### Content source

Put the scripts in the content source with:

- your SID file, e.g. `SAS94_XXXXXX_00000000_Win_X64_Wrkstn.txt`
- `sdm_renew_response.properties`, a SAS Deployment Manager response file

The SID file is your license key; don't commit it anywhere.

### Recording the response file

On a machine with SAS 9.4 installed, copy the SID file to `C:\ProgramData\SASLicense\`
(the install script stages it there, so the recorded path must match), then from an
elevated prompt:

```bat
"C:\Program Files\SASHome\SASDeploymentManager\9.4\sasdm.exe" -record -responsefile "C:\ProgramData\SASLicense\sdm_renew_response.properties"
```

Choose **Renew SAS Software** and browse to the SID file.

To use the SAS Renewal Utility instead of SAS Deployment Manager, pass `-Method Renew`; no
response file is needed.

### Deployment type

- Install program: `install.cmd -SidFileName "<SID file>"`
- Detection: custom PowerShell script with the contents of `Detect-SAS94License.ps1`,
  after setting `$ExpectedSidFile` to your SID file name
- Untick **Run script as 32-bit process on 64-bit clients** for detection, or the
  registry marker is looked for in the wrong place
- Install for system
- Optional: add `-ForceCloseSAS` to close running SAS sessions instead of waiting
  (users lose unsaved work)

| Code | Meaning |
| --- | --- |
| 0 | Success |
| 1 | Timeout or unhandled error |
| 2 | SID or response file missing from package |
| 3 | SAS or renewal utility not found |
| 4 | `setinit.log` missing or didn't report success |
| 1618 | SAS running; SCCM retries |

## Yearly renewal

1. Replace the SID file and update the response file in the content source.
2. Update `-SidFileName` and `$ExpectedSidFile`, then update content on the distribution
   points.

## Troubleshooting

- Install log: `C:\Windows\CCM\Logs\SAS94License_Install.log`
- SAS log: `SASHome\[x86\]SASFoundation\9.4\setinit.log`
- License check: `Verify-SAS94License.ps1` (exit code 0: OK, 1: warnings, 2: errors)
