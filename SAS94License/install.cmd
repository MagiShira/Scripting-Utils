@rem Always use 64-bit PowerShell, even if SCCM starts this as a 32-bit process, so
@rem HKLM\SOFTWARE writes land where the 64-bit detection script looks (not WOW6432Node).
@set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
@if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
@"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-SAS94License.ps1" %*
@exit /b %errorlevel%
