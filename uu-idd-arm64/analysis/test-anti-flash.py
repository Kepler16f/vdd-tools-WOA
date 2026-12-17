import ctypes as c, struct, time, uuid
from ctypes import wintypes as w
k=c.WinDLL('kernel32',use_last_error=True); cm=c.WinDLL('cfgmgr32')
class G(c.Structure): _fields_=[('d1',w.DWORD),('d2',w.WORD),('d3',w.WORD),('d4',c.c_ubyte*8)]
g=G(0xC5710012,0xF569,0x4079,(c.c_ubyte*8)(0x84,0x14,0x56,0x4A,0xB6,0x32,0x83,0x47))
n=w.DWORD(); cm.CM_Get_Device_Interface_List_SizeW(c.byref(n),c.byref(g),None,0)
b=c.create_unicode_buffer(n.value); cm.CM_Get_Device_Interface_ListW(c.byref(g),None,b,n.value,0)
k.CreateFileW.argtypes=[w.LPCWSTR,w.DWORD,w.DWORD,w.LPVOID,w.DWORD,w.DWORD,w.HANDLE]; k.CreateFileW.restype=w.HANDLE
h=k.CreateFileW(b.value,0xc0000000,3,None,3,0,None)
def req(code,payload=b''):
    got=w.DWORD(); ok=k.DeviceIoControl(h,code,payload,len(payload),None,0,c.byref(got),None)
    print(hex(code),'ok',bool(ok))
def param(m): return struct.pack('<II',0,len(m))+b''.join(struct.pack('<III',*x) for x in m)
A=[(1080,2400,60),(1920,1080,60)]
B=[(1440,3200,60),(1920,1080,60)]
req(0x30c008,struct.pack('<I',0)); time.sleep(.3)
req(0x30c010,param(A)); req(0x30c004,struct.pack('<II',0,0)+uuid.uuid4().bytes_le); time.sleep(.5)
print('--- 5x same config+plug (should be nochange) ---')
for i in range(5):
    req(0x30c010,param(A)); req(0x30c004,struct.pack('<II',0,0)+uuid.uuid4().bytes_le); time.sleep(.12)
print('--- changed config+plug (should apply) ---')
req(0x30c010,param(B)); req(0x30c004,struct.pack('<II',0,0)+uuid.uuid4().bytes_le); time.sleep(.3)
print('--- out twice ---')
req(0x30c008,struct.pack('<I',0)); req(0x30c008,struct.pack('<I',0)); time.sleep(.3)
k.CloseHandle(h)
