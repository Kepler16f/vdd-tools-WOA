import ctypes as c, struct, time, uuid
from ctypes import wintypes as w
user32=c.WinDLL('user32',use_last_error=True)
kernel32=c.WinDLL('kernel32',use_last_error=True)
user32.SetDisplayConfig.argtypes=[w.UINT,c.POINTER(c.c_void_p),w.UINT,c.POINTER(c.c_void_p),w.UINT]
user32.SetDisplayConfig.restype=w.LONG
class LUID(c.Structure): _fields_=[('LowPart',w.DWORD),('HighPart',w.LONG)]
class RAT(c.Structure): _fields_=[('Numerator',w.DWORD),('Denominator',w.DWORD)]
class R2(c.Structure): _fields_=[('cx',w.DWORD),('cy',w.DWORD)]
class VSI(c.Structure):
    _fields_=[('pixelRate',c.c_uint64),('hSyncFreq',RAT),('vSyncFreq',RAT),('activeSize',R2),('totalSize',R2),('videoStandard',w.DWORD),('scanLineOrdering',w.DWORD)]
class TMODE(c.Structure): _fields_=[('targetVideoSignalInfo',VSI)]
class PT(c.Structure): _fields_=[('x',w.LONG),('y',w.LONG)]
class SMODE(c.Structure): _fields_=[('width',w.DWORD),('height',w.DWORD),('pixelFormat',w.DWORD),('position',PT)]
class DIINFO(c.Structure): _fields_=[('width',w.DWORD),('height',w.DWORD),('pathSourceSize',R2),('flags',w.DWORD)]
class U(c.Union): _fields_=[('targetMode',TMODE),('sourceMode',SMODE),('desktopImageInfo',DIINFO),('_pad',c.c_byte*64)]
class MI(c.Structure): _fields_=[('infoType',w.DWORD),('id',w.DWORD),('adapterId',LUID),('u',U)]
class SRC(c.Structure): _fields_=[('adapterId',LUID),('id',w.DWORD),('modeInfoIdx',w.DWORD),('statusFlags',w.DWORD)]
class TGT(c.Structure):
    _fields_=[('adapterId',LUID),('id',w.DWORD),('modeInfoIdx',w.DWORD),('outputTechnology',w.DWORD),('rotation',w.DWORD),('scaling',w.DWORD),('refreshRate',RAT),('scanLineOrdering',w.DWORD),('targetAvailable',w.BOOL),('statusFlags',w.DWORD)]
class PI(c.Structure): _fields_=[('sourceInfo',SRC),('targetInfo',TGT),('flags',w.DWORD)]
QDC_ALL_PATHS=1
SDC_USE_SUPPLIED_DISPLAY_CONFIG=0x20
SDC_APPLY=0x80
SDC_ALLOW_CHANGES=0x400
pc=w.UINT(); mc=w.UINT()
r=user32.GetDisplayConfigBufferSizes(QDC_ALL_PATHS,c.byref(pc),c.byref(mc))
print('buffer sizes',r,pc.value,mc.value)
paths=(PI*pc.value)(); modes=(MI*mc.value)()
r=user32.QueryDisplayConfig(QDC_ALL_PATHS,c.byref(pc),paths,c.byref(mc),modes,None)
print('query',r,'paths',pc.value,'modes',mc.value)
if r!=0: raise SystemExit('query failed')
for i in range(pc.value):
    p=paths[i]
    print(i,'src',hex(p.sourceInfo.adapterId.LowPart),p.sourceInfo.id,'modeIdx',p.sourceInfo.modeInfoIdx,'status',hex(p.sourceInfo.statusFlags),
          '| tgt',hex(p.targetInfo.adapterId.LowPart),p.targetInfo.id,'modeIdx',p.targetInfo.modeInfoIdx,'avail',p.targetInfo.targetAvailable,'flags',hex(p.flags))
# choose path whose target mode is a spacedesk 1920x1080 (the virtual one that is active)
virt=None
for i in range(pc.value):
    p=paths[i]; mi=p.targetInfo.modeInfoIdx
    if mi!=0xFFFFFFFF and mi<mc.value:
        t=modes[mi].u.targetMode.targetVideoSignalInfo
        print('  path',i,'target active',t.activeSize.cx,'x',t.activeSize.cy,'@',t.vSyncFreq.Numerator,'/',t.vSyncFreq.Denominator)
        if t.activeSize.cx==1920 and t.activeSize.cy==1080 and p.targetInfo.targetAvailable:
            virt=i
if virt is None: raise SystemExit('virtual target path not found')
p=paths[virt]
ti=p.targetInfo.modeInfoIdx; si=p.sourceInfo.modeInfoIdx
print('chosen path',virt,'target mode idx',ti,'source mode idx',si)
# build 1080x2400@60 CVT-ish timing
W,H,HZ=1080,2400,60
ht=W+80; vt=H+41
pix=ht*vt*HZ
modes[ti].u.targetMode.targetVideoSignalInfo.pixelRate=pix
modes[ti].u.targetMode.targetVideoSignalInfo.hSyncFreq.Numerator=pix//ht
modes[ti].u.targetMode.targetVideoSignalInfo.hSyncFreq.Denominator=1
modes[ti].u.targetMode.targetVideoSignalInfo.vSyncFreq.Numerator=HZ
modes[ti].u.targetMode.targetVideoSignalInfo.vSyncFreq.Denominator=1
modes[ti].u.targetMode.targetVideoSignalInfo.activeSize.cx=W
modes[ti].u.targetMode.targetVideoSignalInfo.activeSize.cy=H
modes[ti].u.targetMode.targetVideoSignalInfo.totalSize.cx=ht
modes[ti].u.targetMode.targetVideoSignalInfo.totalSize.cy=vt
modes[ti].u.targetMode.targetVideoSignalInfo.videoStandard=0
modes[ti].u.targetMode.targetVideoSignalInfo.scanLineOrdering=0
modes[si].u.sourceMode.width=W
modes[si].u.sourceMode.height=H
flags=SDC_USE_SUPPLIED_DISPLAY_CONFIG|SDC_APPLY|SDC_ALLOW_CHANGES
r=user32.SetDisplayConfig(pc.value,paths,mc.value,modes,flags)
print('SetDisplayConfig custom ->',r)
time.sleep(2)
pc2=w.UINT(); mc2=w.UINT(); user32.GetDisplayConfigBufferSizes(QDC_ALL_PATHS,c.byref(pc2),c.byref(mc2))
p2=(PI*pc2.value)(); m2=(MI*mc2.value)()
r2=user32.QueryDisplayConfig(QDC_ALL_PATHS,c.byref(pc2),p2,c.byref(mc2),m2,None)
print('requery',r2)
if r2==0:
    for i in range(pc2.value):
        q=p2[i]; mi=q.targetInfo.modeInfoIdx
        if mi!=0xFFFFFFFF and mi<mc2.value:
            t=m2[mi].u.targetMode.targetVideoSignalInfo
            print(' active target',t.activeSize.cx,'x',t.activeSize.cy,'@',t.vSyncFreq.Numerator)
