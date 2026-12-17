import ctypes as c
from ctypes import wintypes as w
k=c.WinDLL('kernel32',use_last_error=True); cm=c.WinDLL('cfgmgr32')
class G(c.Structure): _fields_=[('d1',w.DWORD),('d2',w.WORD),('d3',w.WORD),('d4',c.c_ubyte*8)]
g=G(0xC5710012,0xF569,0x4079,(c.c_ubyte*8)(0x84,0x14,0x56,0x4A,0xB6,0x32,0x83,0x47))
n=w.DWORD(); cm.CM_Get_Device_Interface_List_SizeW(c.byref(n),c.byref(g),None,0)
b=c.create_unicode_buffer(n.value); cm.CM_Get_Device_Interface_ListW(c.byref(g),None,b,n.value,0)
k.CreateFileW.argtypes=[w.LPCWSTR,w.DWORD,w.DWORD,w.LPVOID,w.DWORD,w.DWORD,w.HANDLE]; k.CreateFileW.restype=w.HANDLE
h=k.CreateFileW(b.value,0xc0000000,3,None,3,0,None)
buf=(c.c_char*20480)(); got=w.DWORD()
for code in (0x30c014,0x30c3c0):
    c.set_last_error(0)
    ok=k.DeviceIoControl(h,code,None,0,buf,20480,c.byref(got),None)
    print(hex(code),'ok',bool(ok),'bytes',got.value,'GetLastError',c.get_last_error())
k.CloseHandle(h)
