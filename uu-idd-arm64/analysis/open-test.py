import ctypes as c
from ctypes import wintypes as w
k=c.WinDLL('kernel32',use_last_error=True)
k.CreateFileW.argtypes=[w.LPCWSTR,w.DWORD,w.DWORD,w.LPVOID,w.DWORD,w.DWORD,w.HANDLE]
k.CreateFileW.restype=w.HANDLE
GENERIC_READ=0x80000000; GENERIC_WRITE=0x40000000
paths=[r'\?\ROOT#DEVGEN#GAMEVIEWERIDDDRIVER#{c5710012-f569-4079-8414-564ab6328347}',
       r'\?\root#devgen#gamevieweridddriver#{c5710012-f569-4079-8414-564ab6328347}']
for p in paths:
    for acc in (GENERIC_READ|GENERIC_WRITE, GENERIC_READ, 0):
        h=k.CreateFileW(p,acc,3,None,3,0,None)
        err=c.get_last_error()
        print(hex(acc), 'handle',h,'err',err)
        if h not in (None,-1,0xFFFFFFFFFFFFFFFF): k.CloseHandle(h)
