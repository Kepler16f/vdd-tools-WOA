param([ValidateSet('driver','baseline')][string]$Source='driver')
$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
$tool=(Get-ChildItem 'C:/Program Files (x86)/Microsoft Visual Studio/2022/BuildTools/VC/Tools/MSVC' -Directory|Sort-Object Name -Descending|Select-Object -First 1).FullName
$bin="$tool/bin/Hostarm64/arm64"
$kits='C:/Program Files (x86)/Windows Kits/10'
$ver='10.0.26100.0'
$w=(Resolve-Path '../wdkroot/wdk-arm64/c').Path
$s=(Resolve-Path '../wdkroot/sdk-arm64/c').Path
$env:INCLUDE="$tool/include;$w/Include/wdf/umdf/2.25;$w/Include/$ver/um/iddcx/1.2;$w/Include/$ver/um;$w/Include/$ver/shared;$kits/Include/$ver/ucrt;$kits/Include/$ver/shared;$kits/Include/$ver/um;$kits/Include/$ver/winrt"
$env:LIB="$tool/lib/arm64;$w/Lib/wdf/umdf/arm64/2.25;$w/Lib/$ver/um/ARM64/iddcx/1.2;$w/Lib/$ver/um/ARM64;$s/um/arm64;$s/ucrt/arm64;$kits/Lib/$ver/um/arm64;$kits/Lib/$ver/ucrt/arm64"
$out="out-$Source"
New-Item -Type Directory -Force $out | Out-Null
if(Test-Path "$Source/Modes.h"){
 & "$bin/cl.exe" /nologo /std:c++17 /utf-8 /EHsc /MT /O2 "/I$Source" tests.cpp "/Fo$out/test.obj" "/Fe$out/tests.exe"
 if($LASTEXITCODE){exit $LASTEXITCODE}
 & "./$out/tests.exe"
 if($LASTEXITCODE){exit $LASTEXITCODE}
}
& "$bin/cl.exe" /nologo /std:c++17 /utf-8 /EHsc /MT /O2 /DUNICODE /D_UNICODE /DUMDF_VERSION_MAJOR=2 /DUMDF_VERSION_MINOR=25 /DUMDF_USING_NTSTATUS /D_WIN32_WINNT=0x0A00 /DNTDDI_VERSION=0x0A000006 /DWIN32_LEAN_AND_MEAN /DIDDCX_VERSION_MAJOR=1 /DIDDCX_VERSION_MINOR=2 /c "$Source/Driver.cpp" "/Fo$out/Driver.obj"
if($LASTEXITCODE){exit $LASTEXITCODE}
& "$bin/link.exe" /nologo /DLL /MACHINE:ARM64 /SUBSYSTEM:WINDOWS /DYNAMICBASE /NXCOMPAT /OPT:REF /OPT:ICF "/OUT:$out/GameViewerIddDriver.dll" "$out/Driver.obj" WdfDriverStubUm.lib iddcxstub.lib kernel32.lib user32.lib dxgi.lib d3d11.lib avrt.lib ole32.lib advapi32.lib uuid.lib ntdll.lib
if($LASTEXITCODE){exit $LASTEXITCODE}
Copy-Item "$Source/GameViewerIddDriver.inf" "$out/" -Force
& "$bin/dumpbin.exe" /headers /exports "$out/GameViewerIddDriver.dll" | Select-String 'machine \(|FxDriverEntryUm'
Get-FileHash "$out/GameViewerIddDriver.dll" | ForEach-Object {$_.Hash}
