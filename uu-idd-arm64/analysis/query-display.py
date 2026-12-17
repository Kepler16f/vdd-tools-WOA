import ctypes as c
u=c.WinDLL('user32',use_last_error=True)
class DD(c.Structure):
    _fields_=[('cb',c.c_uint),('DeviceName',c.c_wchar*32),('DeviceString',c.c_wchar*128),
              ('StateFlags',c.c_uint),('DeviceID',c.c_wchar*128),('DeviceKey',c.c_wchar*128)]
class DM(c.Structure):
    _fields_=[('dmDeviceName',c.c_wchar*32),('dmSpecVersion',c.c_ushort),('dmDriverVersion',c.c_ushort),
              ('dmSize',c.c_ushort),('dmDriverExtra',c.c_ushort),('dmFields',c.c_uint),
              ('dmOrientation',c.c_short),('dmPaperSize',c.c_short),('dmPaperLength',c.c_short),
              ('dmPaperWidth',c.c_short),('dmScale',c.c_short),('dmCopies',c.c_short),
              ('dmDefaultSource',c.c_short),('dmPrintQuality',c.c_short),('dmColor',c.c_short),
              ('dmDuplex',c.c_short),('dmYResolution',c.c_short),('dmTTOption',c.c_short),
              ('dmCollate',c.c_short),('dmFormName',c.c_wchar*32),('dmLogPixels',c.c_ushort),
              ('dmBitsPerPel',c.c_uint),('dmPelsWidth',c.c_uint),('dmPelsHeight',c.c_uint),
              ('dmDisplayFlags',c.c_uint),('dmDisplayFrequency',c.c_uint),('dmICMMethod',c.c_uint),
              ('dmICMIntent',c.c_uint),('dmMediaType',c.c_uint),('dmDitherType',c.c_uint),
              ('dmReserved1',c.c_uint),('dmReserved2',c.c_uint),('dmPanningWidth',c.c_uint),
              ('dmPanningHeight',c.c_uint)]
ENUM_CURRENT_SETTINGS=0xFFFFFFFF
CDS_TEST=0x2
CDS_UPDATEREGISTRY=0x1
i=0
target=None
while True:
    dd=DD(); dd.cb=c.sizeof(dd)
    if not u.EnumDisplayDevicesW(None,i,c.byref(dd),0): break
    i+=1
    dm=DM(); dm.dmSize=c.sizeof(dm)
    cur=u.EnumDisplaySettingsW(dd.DeviceName,ENUM_CURRENT_SETTINGS,c.byref(dm))
    print(f'[{i-1}] {dd.DeviceName} | {dd.DeviceString} | flags={dd.StateFlags} | current={dm.dmPelsWidth}x{dm.dmPelsHeight}@{dm.dmDisplayFrequency}')
    modes=set(); j=0
    while True:
        m=DM(); m.dmSize=c.sizeof(m)
        if not u.EnumDisplaySettingsW(dd.DeviceName,j,c.byref(m)): break
        j+=1
        modes.add((m.dmPelsWidth,m.dmPelsHeight,m.dmDisplayFrequency))
    print('    modes:', ', '.join(f'{w}x{h}@{f}' for w,h,f in sorted(modes)))
    if 'spacedesk' in dd.DeviceString or 'GameViewer' in dd.DeviceString:
        target=dd.DeviceName
if target:
    print('TARGET',target)
    for w,h,f in [(1080,2400,60),(1440,3200,60),(1600,2560,120),(2560,1600,120),(2400,1080,60)]:
        dm=DM(); dm.dmSize=c.sizeof(dm)
        dm.dmFields=0x180000  # DM_PELSWIDTH|DM_PELSHEIGHT
        dm.dmPelsWidth=w; dm.dmPelsHeight=h
        r=u.ChangeDisplaySettingsExW(target,c.byref(dm),None,CDS_TEST,None)
        print(f'TEST {w}x{h} -> {r}')
    dm=DM(); dm.dmSize=c.sizeof(dm); dm.dmFields=0x180000; dm.dmPelsWidth=1080; dm.dmPelsHeight=2400
    r=u.ChangeDisplaySettingsExW(target,c.byref(dm),None,0,None)
    print('APPLY 1080x2400 temporary ->',r)
    dm2=DM(); dm2.dmSize=c.sizeof(dm2)
    u.EnumDisplaySettingsW(target,ENUM_CURRENT_SETTINGS,c.byref(dm2))
    print('NOW',dm2.dmPelsWidth,'x',dm2.dmPelsHeight,'@',dm2.dmDisplayFrequency)
else:
    print('NO VIRTUAL ADAPTER FOUND')
