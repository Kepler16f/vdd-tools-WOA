import ctypes as c, struct, time, uuid
from ctypes import wintypes as w
u=c.WinDLL('user32',use_last_error=True); k=c.WinDLL('kernel32',use_last_error=True)
class LUID(c.Structure): _fields_=[('LowPart',w.DWORD),('HighPart',w.LONG)]
class RAT(c.Structure): _fields_=[('Numerator',w.DWORD),('Denominator',w.DWORD)]
class R2(c.Structure): _fields_=[('cx',w.DWORD),('cy',w.DWORD)]
class VSI(c.Structure): _fields_=[('pixelRate',c.c_uint64),('hSyncFreq',RAT),('vSyncFreq',RAT),('activeSize',R2),('totalSize',R2),('videoStandard',w.DWORD),('scanLineOrdering',w.DWORD)]
class TM(c.Structure): _fields_=[('v',VSI)]
class PT(c.Structure): _fields_=[('x',w.LONG),('y',w.LONG)]
class SM(c.Structure): _fields_=[('width',w.DWORD),('height',w.DWORD),('pixelFormat',w.DWORD),('position',PT)]
class DI(c.Structure): _fields_=[('width',w.DWORD),('height',w.DWORD),('pathSourceSize',R2),('flags',w.DWORD)]
class UN(c.Union): _fields_=[('targetMode',TM),('sourceMode',SM),('desktopImageInfo',DI),('_pad',c.c_byte*48)]
class MI(c.Structure): _fields_=[('infoType',w.DWORD),('id',w.DWORD),('adapterId',LUID),('u',UN)]
class SRC(c.Structure): _fields_=[('adapterId',LUID),('id',w.DWORD),('modeInfoIdx',w.DWORD),('statusFlags',w.DWORD)]
class TGT(c.Structure): _fields_=[('adapterId',LUID),('id',w.DWORD),('modeInfoIdx',w.DWORD),('outputTechnology',w.DWORD),('rotation',w.DWORD),('scaling',w.DWORD),('refreshRate',RAT),('scanLineOrdering',w.DWORD),('targetAvailable',w.BOOL),('statusFlags',w.DWORD)]
class PI(c.Structure): _fields_=[('sourceInfo',SRC),('targetInfo',TGT),('flags',w.DWORD)]
class HDR(c.Structure): _fields_=[('type',w.DWORD),('size',w.DWORD),('adapterId',LUID),('id',w.DWORD)]
class TDN(c.Structure): _fields_=[('header',HDR),('flags',w.DWORD),('outputTechnology',w.DWORD),('edidManufactureId',w.WORD),('edidProductCodeId',w.WORD),('connectorInstance',w.DWORD),('friendly',c.c_wchar*64),('path',c.c_wchar*128)]
u.QueryDisplayConfig.argtypes=[w.DWORD,c.POINTER(w.DWORD),c.POINTER(PI),c.POINTER(w.DWORD),c.POINTER(MI),c.POINTER(w.DWORD)]
u.SetDisplayConfig.argtypes=[w.DWORD,c.POINTER(PI),w.DWORD,c.POINTER(MI),w.DWORD]
u.DisplayConfigGetDeviceInfo.argtypes=[c.POINTER(TDN)]
class DD(c.Structure): _fields_=[('cb',c.c_uint),('name',c.c_wchar*32),('desc',c.c_wchar*128),('flags',c.c_uint),('id',c.c_wchar*128),('key',c.c_wchar*128)]
class DM(c.Structure):
    _fields_=[('dmDeviceName',c.c_wchar*32),('dmSpecVersion',c.c_ushort),('dmDriverVersion',c.c_ushort),('dmSize',c.c_ushort),('dmDriverExtra',c.c_ushort),('dmFields',c.c_uint),('dmOrientation',c.c_short),('dmPaperSize',c.c_short),('dmPaperLength',c.c_short),('dmPaperWidth',c.c_short),('dmScale',c.c_short),('dmCopies',c.c_short),('dmDefaultSource',c.c_short),('dmPrintQuality',c.c_short),('dmColor',c.c_short),('dmDuplex',c.c_short),('dmYResolution',c.c_short),('dmTTOption',c.c_short),('dmCollate',c.c_short),('dmFormName',c.c_wchar*32),('dmLogPixels',c.c_ushort),('dmBitsPerPel',c.c_uint),('dmPelsWidth',c.c_uint),('dmPelsHeight',c.c_uint),('dmDisplayFlags',c.c_uint),('dmDisplayFrequency',c.c_uint),('dmICMMethod',c.c_uint),('dmICMIntent',c.c_uint),('dmMediaType',c.c_uint),('dmDitherType',c.c_uint),('dmReserved1',c.c_uint),('dmReserved2',c.c_uint),('dmPanningWidth',c.c_uint),('dmPanningHeight',c.c_uint)]
cm=c.WinDLL('cfgmgr32')
class G(c.Structure): _fields_=[('d1',w.DWORD),('d2',w.WORD),('d3',w.WORD),('d4',c.c_ubyte*8)]
g=G(0xC5710012,0xF569,0x4079,(c.c_ubyte*8)(0x84,0x14,0x56,0x4A,0xB6,0x32,0x83,0x47))
n=w.DWORD(); cm.CM_Get_Device_Interface_List_SizeW(c.byref(n),c.byref(g),None,0)
buf=c.create_unicode_buffer(n.value); cm.CM_Get_Device_Interface_ListW(c.byref(g),None,buf,n.value,0)
devpath=buf.value
k.CreateFileW.argtypes=[w.LPCWSTR,w.DWORD,w.DWORD,w.LPVOID,w.DWORD,w.DWORD,w.HANDLE]; k.CreateFileW.restype=w.HANDLE
def req(code,payload):
    t0=time.time()
    h=k.CreateFileW(devpath,0xc0000000,3,None,3,0,None)
    if h in (None,-1,0xFFFFFFFFFFFFFFFF): return False,0,0
    try:
        got=w.DWORD()
        ok=k.DeviceIoControl(h,code,payload,len(payload),None,0,c.byref(got),None)
        return bool(ok), (time.time()-t0)*1000, c.get_last_error()
    finally: k.CloseHandle(h)
def param(modes): return struct.pack('<II',0,len(modes))+b''.join(struct.pack('<III',*m) for m in modes)
def active_paths(flag=2):
    pc=w.DWORD(); mc=w.DWORD(); u.GetDisplayConfigBufferSizes(flag,c.byref(pc),c.byref(mc))
    p=(PI*max(pc.value,1))(); m=(MI*max(mc.value,1))()
    r=u.QueryDisplayConfig(flag,c.byref(pc),p,c.byref(mc),m,None)
    return r,p,m,pc.value,mc.value
def tname(p):
    t=TDN(); t.header.type=2; t.header.size=c.sizeof(t); t.header.adapterId=p.targetInfo.adapterId; t.header.id=p.targetInfo.id
    u.DisplayConfigGetDeviceInfo(c.byref(t)); return t.friendly,t.path
def virt_path():
    r,p,m,pc,mc=active_paths()
    if r: return None,None,None,None,None
    for i in range(pc):
        fn,dp=tname(p[i])
        if 'DEFAULT_MONITOR' in dp.upper() or 'spacedesk' in fn:
            return i,p,m,pc,mc
    return None,p,m,pc,mc
def gdi_modes():
    out=[]; i=0
    while True:
        dd=DD(); dd.cb=c.sizeof(dd)
        if not u.EnumDisplayDevicesW(None,i,c.byref(dd),0): break
        i+=1
        if 'spacedesk' not in dd.desc: continue
        modes=set(); j=0
        while True:
            dm=DM(); dm.dmSize=c.sizeof(dm)
            if not u.EnumDisplaySettingsW(dd.name,j,c.byref(dm)): break
            j+=1; modes.add((dm.dmPelsWidth,dm.dmPelsHeight,dm.dmDisplayFrequency))
        out.append((dd.name,sorted(modes)))
    return out
print('cleanup out',req(0x30c008,struct.pack('<I',0))[0]); time.sleep(0.5)
staged=[(1080,2400,60),(1440,3200,60),(1920,1080,60)]
print('prepare 0x30c010',req(0x30c010,param(staged))[:2])
print('plug',req(0x30c004,struct.pack('<II',0,99)+uuid.uuid4().bytes_le)[:2]); time.sleep(2.5)
print('extend',u.SetDisplayConfig(0,None,0,None,0x84)); time.sleep(2)
vi,p,m,pc,mc=virt_path()
if vi is None: raise SystemExit('no active virtual path')
print('virtual path',vi,'mode indexes',p[vi].targetInfo.modeInfoIdx,p[vi].sourceInfo.modeInfoIdx)
gmodes=gdi_modes()
print('gdi adapters:',gmodes)
for name,modes in gmodes:
    print('staged mode present in GDI:', (1080,2400,60) in modes)
    dm=DM(); dm.dmSize=c.sizeof(dm); dm.dmFields=0x180000; dm.dmPelsWidth=1080; dm.dmPelsHeight=2400
    print('ChangeDisplaySettings 1080x2400 test:',u.ChangeDisplaySettingsExW(name,c.byref(dm),None,0x2,None))
print('--- live mode update stress ---')
for i in range(20):
    ok,ms,err=req(0x30c00c,param(staged))
    if not ok: print('same update failed',i,ms,err); break
print('20 identical updates done')
for i in range(20):
    ok,ms,err=req(0x30c00c,param([(1440,3200,60),(2560,1600,120)]))
    if not ok: print('changed update failed',i,ms,err); break
print('20 changed updates done')
time.sleep(1)
vi2,_,_,_,_=virt_path()
print('virtual path after updates',vi2)
print('active monitors',u.GetSystemMetrics(80))
print('device still OK: query via 0x30c00c',req(0x30c00c,param(staged))[:2])
print('restore internal',u.SetDisplayConfig(0,None,0,None,0x81)); time.sleep(1)
print('out',req(0x30c008,struct.pack('<I',0))[:2])
