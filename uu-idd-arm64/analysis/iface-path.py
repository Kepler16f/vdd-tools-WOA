import ctypes as c
from ctypes import wintypes as w
cfgmgr=c.WinDLL('cfgmgr32',use_last_error=True)
class GUID(c.Structure):
    _fields_=[('Data1',w.DWORD),('Data2',w.WORD),('Data3',w.WORD),('Data4',c.c_ubyte*8)]
g=GUID(0xC5710012,0xF569,0x4079,(c.c_ubyte*8)(0x84,0x14,0x56,0x4A,0xB6,0x32,0x83,0x47))
n=w.DWORD(0)
r=cfgmgr.CM_Get_Device_Interface_List_SizeW(c.byref(n),c.byref(g),None,0)
print('size rc',r,'n',n.value)
buf=c.create_unicode_buffer(n.value)
r=cfgmgr.CM_Get_Device_Interface_ListW(c.byref(g),None,buf,n.value,0)
print('list rc',r)
print(repr(buf[:]))
