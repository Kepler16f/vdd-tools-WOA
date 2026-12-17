import ctypes as c, struct, time, uuid
k=c.WinDLL('kernel32',use_last_error=True)
u=c.WinDLL('user32',use_last_error=True)
k.CreateFileW.restype=c.c_void_p
from ctypes import wintypes as _w
_cm=c.WinDLL('cfgmgr32')
class _G(c.Structure):
    _fields_=[('Data1',_w.DWORD),('Data2',_w.WORD),('Data3',_w.WORD),('Data4',c.c_ubyte*8)]
_g=_G(0xC5710012,0xF569,0x4079,(c.c_ubyte*8)(0x84,0x14,0x56,0x4A,0xB6,0x32,0x83,0x47))
_n=_w.DWORD(0); _cm.CM_Get_Device_Interface_List_SizeW(c.byref(_n),c.byref(_g),None,0)
_b=c.create_unicode_buffer(_n.value); _cm.CM_Get_Device_Interface_ListW(c.byref(_g),None,_b,_n.value,0)
dev=_b.value
def request(code,buf):
    h=k.CreateFileW(dev,0xc0000000,0,None,3,0,None)
    if h==c.c_void_p(-1).value: raise c.WinError(c.get_last_error())
    try:
        n=c.c_uint()
        ok=k.DeviceIoControl(c.c_void_p(h),code,buf,len(buf),None,0,c.byref(n),None)
        rc=0 if ok else c.get_last_error()
        print(time.strftime('%H:%M:%S'),hex(code),'ok',ok,'err',rc,flush=True)
        return bool(ok)
    finally: k.CloseHandle(c.c_void_p(h))
def count(): return u.GetSystemMetrics(80)
class DD(c.Structure):
    _fields_=[('cb',c.c_uint),('name',c.c_wchar*32),('desc',c.c_wchar*128),('flags',c.c_uint),('id',c.c_wchar*128),('key',c.c_wchar*128)]
class DM(c.Structure):
    _fields_=[('dmDeviceName',c.c_wchar*32),('dmSpecVersion',c.c_ushort),('dmDriverVersion',c.c_ushort),('dmSize',c.c_ushort),('dmDriverExtra',c.c_ushort),('dmFields',c.c_uint),('dmOrientation',c.c_short),('dmPaperSize',c.c_short),('dmPaperLength',c.c_short),('dmPaperWidth',c.c_short),('dmScale',c.c_short),('dmCopies',c.c_short),('dmDefaultSource',c.c_short),('dmPrintQuality',c.c_short),('dmColor',c.c_short),('dmDuplex',c.c_short),('dmYResolution',c.c_short),('dmTTOption',c.c_short),('dmCollate',c.c_short),('dmFormName',c.c_wchar*32),('dmLogPixels',c.c_ushort),('dmBitsPerPel',c.c_uint),('dmPelsWidth',c.c_uint),('dmPelsHeight',c.c_uint),('dmDisplayFlags',c.c_uint),('dmDisplayFrequency',c.c_uint),('dmICMMethod',c.c_uint),('dmICMIntent',c.c_uint),('dmMediaType',c.c_uint),('dmDitherType',c.c_uint),('dmReserved1',c.c_uint),('dmReserved2',c.c_uint),('dmPanningWidth',c.c_uint),('dmPanningHeight',c.c_uint)]
def scan():
    out=[]; i=0
    while True:
        dd=DD(); dd.cb=c.sizeof(dd)
        if not u.EnumDisplayDevicesW(None,i,c.byref(dd),0): break
        i+=1
        dm=DM(); dm.dmSize=c.sizeof(dm)
        u.EnumDisplaySettingsW(dd.name,0xFFFFFFFF,c.byref(dm))
        modes=set(); j=0
        while True:
            m=DM(); m.dmSize=c.sizeof(m)
            if not u.EnumDisplaySettingsW(dd.name,j,c.byref(m)): break
            j+=1; modes.add((m.dmPelsWidth,m.dmPelsHeight,m.dmDisplayFrequency))
        out.append((dd.name,dd.desc,dd.flags,(dm.dmPelsWidth,dm.dmPelsHeight,dm.dmDisplayFrequency),sorted(modes)))
    return out
if count()!=1:
    print('cleanup: active=',count())
    request(0x30c008,struct.pack('<I',0)); time.sleep(1)
    u.SetDisplayConfig(0,None,0,None,0x81); time.sleep(1)
print('active before plug =',count())
request(0x30c008,struct.pack('<I',0)); time.sleep(1)
if not request(0x30c004,struct.pack('<II',0,99)+uuid.uuid4().bytes_le): raise SystemExit('plug failed')
time.sleep(3)
print('--- after plug ---')
for row in scan():
    if 'spacedesk' in row[1] or 'GameViewer' in row[1]:
        print(row)
modes=[(1080,2400,60),(1440,3200,60),(1920,1080,60),(2560,1600,120)]
param=struct.pack('<II',0,len(modes))+b''.join(struct.pack('<III',*m) for m in modes)
print('update modes ->',request(0x30c00c,param))
time.sleep(2)
print('--- after modes ---')
virt=None
for row in scan():
    if 'spacedesk' in row[1] or 'GameViewer' in row[1]:
        print(row)
        if row[4]: virt=row[0]
print('virt adapter =',virt)
print('extend ->',u.SetDisplayConfig(0,None,0,None,0x84)); time.sleep(2)
print('active after extend =',count())
for row in scan():
    if row[0]==virt: print('virt now',row)
for w,h in [(1080,2400),(1440,3200)]:
    dm=DM(); dm.dmSize=c.sizeof(dm); dm.dmFields=0x180000; dm.dmPelsWidth=w; dm.dmPelsHeight=h
    print(f'test {w}x{h} ->',u.ChangeDisplaySettingsExW(virt,c.byref(dm),None,0x2,None))
dm=DM(); dm.dmSize=c.sizeof(dm); dm.dmFields=0x180000; dm.dmPelsWidth=1080; dm.dmPelsHeight=2400
print('apply 1080x2400 ->',u.ChangeDisplaySettingsExW(virt,c.byref(dm),None,0,None)); time.sleep(1)
dm2=DM(); dm2.dmSize=c.sizeof(dm2); u.EnumDisplaySettingsW(virt,0xFFFFFFFF,c.byref(dm2))
print('current =',dm2.dmPelsWidth,'x',dm2.dmPelsHeight,'@',dm2.dmDisplayFrequency)
print('restore internal ->',u.SetDisplayConfig(0,None,0,None,0x81)); time.sleep(1)
print('unplug ->',request(0x30c008,struct.pack('<I',0))); time.sleep(1)
print('active final =',count())
