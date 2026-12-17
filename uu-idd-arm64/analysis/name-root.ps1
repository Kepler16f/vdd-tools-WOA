$ErrorActionPreference='Continue'
$inst='ROOT\DEVGEN\GAMEVIEWERIDDDRIVER'
$key="HKLM:\SYSTEM\CurrentControlSet\Enum\$inst"
Set-ItemProperty -Path $key -Name DeviceDesc -Value 'GameViewer Virtual Display Adapter'
Set-ItemProperty -Path $key -Name FriendlyName -Value 'GameViewer Virtual Display Adapter'
Disable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
Start-Sleep -Seconds 2
Enable-PnpDevice -InstanceId $inst -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
Start-Sleep -Seconds 5
Get-PnpDevice -InstanceId $inst | Format-List Status,Present,Problem,Class,FriendlyName
Get-PnpDeviceProperty -InstanceId $inst -KeyName 'DEVPKEY_Device_DriverInfPath' | Select-Object Data | Format-List
Get-CimInstance Win32_VideoController | Select-Object Name,Status,DriverVersion | Format-Table -AutoSize
