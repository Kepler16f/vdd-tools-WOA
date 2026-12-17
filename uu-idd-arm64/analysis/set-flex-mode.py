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
class TDN(c.Structure): _fields_=[('header',HDR),('flags',w.DWORD),('outputTechnology',w.DWORD),('edidManufactureId',w.WORD),('edidProductCodeId',w.WORD),('connectorInstance',w.DWORD),('monitorFriendlyDeviceName',c.c_wchar*64),('monitorDevicePath',c.c_wchar*128)]
u.QueryDisplayConfig.argtypes=[w.DWORD,c.POINTER(w.DWORD),c.POINTER(PI),c.POINTER(w.DWORD),c.POINTER(MI),c.POINTER(w.DWORD)]
u.SetDisplayConfig.argtypes=[w.DWORD,c.POINTER(PI),w.DWORD,c.POINTER(MI),w.DWORD]
u.DisplayConfigGetDeviceInfo.argtypes=[c.POINTER(TDN)]
QDC_ALL=1; QDC_ACTIVE=2
SDC_SUPPLIED=0x20; SDC_VALIDATE=0x40; SDC_APPLY=0x80; SDC_ALLOW_CHANGES=0x400
def paths(flag):
    pc=w.DWORD(); mc=w.DWORD()
    r=u.GetDisplayConfigBufferSizes(flag,c.byref(pc),c.byref(mc))
    if r: return r,None,None,0,0
    p=(PI*max(pc.value,1))(); m=(MI*max(mc.value,1))()
    r=u.QueryDisplayConfig(flag,c.byref(pc),p,c.byref(mc),m,None)
    return r,p,m,pc.value,mc.value
def tname(p):
    t=TDN(); t.header.type=2; t.header.size=c.sizeof(t)
    t.header.adapterId=p.targetInfo.adapterId; t.header.id=p.targetInfo.id
    r=u.DisplayConfigGetDeviceInfo(c.byref(t))
    return r,t.monitorFriendlyDeviceName,t.monitorDevicePath
# plug + modes via IOCTL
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
        got=w.DWORD()
        ok=k.DeviceIoControl(h,code,payload,len(payload),None,0,c.byref(got),None)
        return bool(ok)
    finally: k.CloseHandle(h)
print('out',req(0x30c008,struct.pack('<I',0))); time.sleep(0.6)
print('plug',req(0x30c004,struct.pack('<II',0,99)+uuid.uuid4().bytes_le)); time.sleep(2.5)
m=[(1080,2400,60),(1440,3200,60),(1920,1080,60),(2560,1600,120)]
print('modes',req(0x30c00c,struct.pack('<II',0,len(m))+b''.join(struct.pack('<III',*x) for x in m))); time.sleep(1.5)
print('extend',u.SetDisplayConfig(0,None,0,None,0x84)); time.sleep(2)
r,p,mo,pc,mc=paths(QDC_ACTIVE)
print('query active rc',r,'paths',pc)
if r: raise SystemExit('query failed')
virt=None
for i in range(pc):
    rr,fn,dp=tname(p[i])
    print(i,'friendly=',repr(fn),'path=',repr(dp),'avail',p[i].targetInfo.targetAvailable,'ti',p[i].targetInfo.modeInfoIdx,'si',p[i].sourceInfo.modeInfoIdx)
    if 'spacedesk' in fn or 'ROOT#DEVGEN' in dp.upper() or 'GameViewer' in fn or 'DEFAULT_MONITOR' in dp.upper():
        virt=i
if virt is None: raise SystemExit('virtual active path not found')
q=p[virt]; ti=q.targetInfo.modeInfoIdx; si=q.sourceInfo.modeInfoIdx
print('virtual path',virt,'target mode idx',ti,'source mode idx',si)
t=mo[ti].u.targetMode.v
print('before',t.activeSize.cx,'x',t.activeSize.cy,'@',t.vSyncFreq.Numerator,'px',t.pixelRate,'total',t.totalSize.cx,'x',t.totalSize.cy)
W,H,HZ=1080,2400,60; ht=W+80; vt=H+32; pix=ht*vt*HZ
mo[ti].u.targetMode.v.pixelRate=pix
mo[ti].u.targetMode.v.hSyncFreq.Numerator=pix//ht; mo[ti].u.targetMode.v.hSyncFreq.Denominator=1
mo[ti].u.targetMode.v.vSyncFreq.Numerator=HZ; mo[ti].u.targetMode.v.vSyncFreq.Denominator=1
mo[ti].u.targetMode.v.activeSize.cx=W; mo[ti].u.targetMode.v.activeSize.cy=H
mo[ti].u.targetMode.v.totalSize.cx=ht; mo[ti].u.targetMode.v.totalSize.cy=vt
mo[si].u.sourceMode.width=W; mo[si].u.sourceMode.height=H
flags=SDC_SUPPLIED|SDC_APPLY|SDC_ALLOW_CHANGES
print('validate',u.SetDisplayConfig(pc,p,mc,mo,SDC_SUPPLIED|SDC_VALIDATE|SDC_ALLOW_CHANGES))
print('apply custom',u.SetDisplayConfig(pc,p,mc,mo,flags)); time.sleep(2)
r2,p2,m2,pc2,mc2=paths(QDC_ACTIVE)
print('requery',r2)
if r2==0:
    for i in range(pc2):
        rr,fn,dp=tname(p2[i]); mi=p2[i].targetInfo.modeInfoIdx
        if mi<mc2 and ('spacedesk' in fn or 'DEFAULT_MONITOR' in dp.upper()):
            tt=m2[mi].u.targetMode.v
            print('NOW virtual',tt.activeSize.cx,'x',tt.activeSize.cy,'@',tt.vSyncFreq.Numerator,'pixel',tt.pixelRate)
            print('NOW source',m2[p2[i].sourceInfo.modeInfoIdx].u.sourceMode.width,'x',m2[p2[i].sourceInfo.modeInfoIdx].u.sourceMode.height)
print('desktop metrics',u.GetSystemMetrics(0),'x',u.GetSystemMetrics(1))
print('restore internal',u.SetDisplayConfig(0,None,0,None,0x81)); time.sleep(1)
print('out',req(0x30c008,struct.pack('<I',0)))
