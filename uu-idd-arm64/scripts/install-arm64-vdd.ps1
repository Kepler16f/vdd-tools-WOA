# Legacy entry point kept for compatibility.
# The device is now ROOT-enumerated so it survives reboot; the old SWD path
# is no longer used. Forward everything to the current installer.
param([switch]$SkipSpacedeskStage)
$ErrorActionPreference='Stop'
$target=Join-Path $PSScriptRoot 'install-root-vdd.ps1'
Write-Output "legacy install-arm64-vdd.ps1 -> $target"
& $target -SkipPackageStage:$SkipSpacedeskStage
