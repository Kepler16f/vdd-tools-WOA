import ctypes as c, struct, time, uuid
from ctypes import wintypes as w
u=c.WinDLL('user32',use_last_error=True); k=c.WinDLL('kernel32',use_last_error=True); cm=c.WinDLL('cfgmgr32')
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
def param(m): return struct.pack('<II',0,len(m))+b''.join(struct.pack('<III',*x) for x in m)
print('out',req(0x30c008,struct.pack('<I',0))); time.sleep(0.5)
print('prepare',req(0x30c010,param([(1080,2400,60),(1920,1080,60)])))
print('plug',req(0x30c004,struct.pack('<II',0,99)+uuid.uuid4().bytes_le)); time.sleep(1.5)
worst=0
for i in range(10):
    t0=time.time(); r1=u.SetDisplayConfig(0,None,0,0,0x84); dt1=(time.time()-t0)*1000
    time.sleep(0.35)
    t0=time.time(); r2=u.SetDisplayConfig(0,None,0,0,0x81); dt2=(time.time()-t0)*1000
    time.sleep(0.35)
    worst=max(worst,dt1,dt2)
    print(f'cycle {i}: extend={r1} {dt1:.0f}ms internal={r2} {dt2:.0f}ms')
print('worst SetDisplayConfig ms',round(worst))
print('active',u.GetSystemMetrics(80),'out',req(0x30c008,struct.pack('<I',0)))
