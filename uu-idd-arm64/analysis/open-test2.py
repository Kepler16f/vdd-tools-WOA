import ctypes as c
from ctypes import wintypes as w
cfgmgr=c.WinDLL('cfgmgr32',use_last_error=True)
k=c.WinDLL('kernel32',use_last_error=True)
k.CreateFileW.argtypes=[w.LPCWSTR,w.DWORD,w.DWORD,w.LPVOID,w.DWORD,w.DWORD,w.HANDLE]
k.CreateFileW.restype=w.HANDLE
class GUID(c.Structure):
    _fields_=[('Data1',w.DWORD),('Data2',w.WORD),('Data3',w.WORD),('Data4',c.c_ubyte*8)]
g=GUID(0xC5710012,0xF569,0x4079,(c.c_ubyte*8)(0x84,0x14,0x56,0x4A,0xB6,0x32,0x83,0x47))
n=w.DWORD(0); cfgmgr.CM_Get_Device_Interface_List_SizeW(c.byref(n),c.byref(g),None,0)
buf=c.create_unicode_buffer(n.value)
r=cfgmgr.CM_Get_Device_Interface_ListW(c.byref(g),None,buf,n.value,0)
p=buf.value
print('len',len(p),'path',p)
print('chars',[hex(ord(ch)) for ch in p[:10]])
h=k.CreateFileW(p,0xc0000000,3,None,3,0,None)
print('handle',h,'err',c.get_last_error())
if h not in (None,-1,0): k.CloseHandle(h)
