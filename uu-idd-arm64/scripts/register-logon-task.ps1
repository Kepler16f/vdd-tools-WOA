# Legacy entry point kept for compatibility.
# The boot guard (UU-ARM64-VDD-Boot, SYSTEM/AtStartup) is registered by the
# current installer together with the persistent ROOT device.
$ErrorActionPreference='Stop'
$target=Join-Path $PSScriptRoot 'install-root-vdd.ps1'
Write-Output "legacy register-logon-task.ps1 -> $target"
& $target -SkipPackageStage
