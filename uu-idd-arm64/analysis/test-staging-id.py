import ctypes as c, struct, time, uuid
from ctypes import wintypes as w
u=c.WinDLL('user32',use_last_error=True); k=c.WinDLL('kernel32',use_last_error=True)
cm=c.WinDLL('cfgmgr32')
class G(c.Structure): _fields_=[('d1',w.DWORD),('d2',w.WORD),('d3',w.WORD),('d4',c.c_ubyte*8)]
g=G(0xC5710012,0xF569,0x4079,(c.c_ubyte*8)(0x84,0x14,0x56,0x4A,0xB6,0x32,0x83,0x47))
n=w.DWORD(); cm.CM_Get_Device_Interface_List_SizeW(c.byref(n),c.byref(g),None,0)
b=c.create_unicode_buffer(n.value); cm.CM_Get_Device_Interface_ListW(c.byref(g),None,b,n.value,0)
k.CreateFileW.argtypes=[w.LPCWSTR,w.DWORD,w.DWORD,w.LPVOID,w.DWORD,w.DWORD,w.HANDLE]; k.CreateFileW.restype=w.HANDLE
def req(code,payload):
    h=k.CreateFileW(b.value,0xc0000000,3,None,3,0,None)
    if h in (None,-1): return False
    try:
        got=w.DWORD(); return bool(k.DeviceIoControl(h,code,payload,len(payload),None,0,c.byref(got),None))
    finally: k.CloseHandle(h)
def param(modes): return struct.pack('<II',0,len(modes))+b''.join(struct.pack('<III',*m) for m in modes)
class DD(c.Structure): _fields_=[('cb',c.c_uint),('name',c.c_wchar*32),('desc',c.c_wchar*128),('flags',c.c_uint),('id',c.c_wchar*128),('key',c.c_wchar*128)]
class DM(c.Structure):
    _fields_=[('dmDeviceName',c.c_wchar*32),('dmSpecVersion',c.c_ushort),('dmDriverVersion',c.c_ushort),('dmSize',c.c_ushort),('dmDriverExtra',c.c_ushort),('dmFields',c.c_uint),('dmOrientation',c.c_short),('dmPaperSize',c.c_short),('dmPaperLength',c.c_short),('dmPaperWidth',c.c_short),('dmScale',c.c_short),('dmCopies',c.c_short),('dmDefaultSource',c.c_short),('dmPrintQuality',c.c_short),('dmColor',c.c_short),('dmDuplex',c.c_short),('dmYResolution',c.c_short),('dmTTOption',c.c_short),('dmCollate',c.c_short),('dmFormName',c.c_wchar*32),('dmLogPixels',c.c_ushort),('dmBitsPerPel',c.c_uint),('dmPelsWidth',c.c_uint),('dmPelsHeight',c.c_uint),('dmDisplayFlags',c.c_uint),('dmDisplayFrequency',c.c_uint),('dmICMMethod',c.c_uint),('dmICMIntent',c.c_uint),('dmMediaType',c.c_uint),('dmDitherType',c.c_uint),('dmReserved1',c.c_uint),('dmReserved2',c.c_uint),('dmPanningWidth',c.c_uint),('dmPanningHeight',c.c_uint)]
def virt():
    i=0
    while True:
        dd=DD(); dd.cb=c.sizeof(dd)
        if not u.EnumDisplayDevicesW(None,i,c.byref(dd),0): return None
        i+=1
        if 'spacedesk' in dd.desc: return dd
def modes_of(dd):
    s=set(); j=0
    while True:
        dm=DM(); dm.dmSize=c.sizeof(dm)
        if not u.EnumDisplaySettingsW(dd.name,j,c.byref(dm)): break
        j+=1; s.add((dm.dmPelsWidth,dm.dmPelsHeight,dm.dmDisplayFrequency))
    return sorted(s)
def monitors(dd):
    out=[]; j=0
    while True:
        t=DD(); t.cb=c.sizeof(t)
        if not u.EnumDisplayDevicesW(dd.name,j,c.byref(t),0): break
        j+=1; out.append(t.id)
    return out
print('out',req(0x30c008,struct.pack('<I',0))); time.sleep(0.5)
staged=[(1080,2400,60),(1440,3200,60),(1920,1080,60)]
print('prepare',req(0x30c010,param(staged)))
print('plug',req(0x30c004,struct.pack('<II',0,99)+uuid.uuid4().bytes_le)); time.sleep(2)
dd=virt()
print('adapter',dd.name,'modes',modes_of(dd))
print('staged_present',(1080,2400,60) in modes_of(dd))
before=monitors(dd); print('monitor ids before',before)
for i in range(10):
    req(0x30c00c,param([(1440,3200,60),(2560,1600,120)]))
after=monitors(dd); print('monitor ids after ',after)
print('no_replug',before==after)
print('device_ok',req(0x30c00c,param(staged)))
print('out',req(0x30c008,struct.pack('<I',0)))
