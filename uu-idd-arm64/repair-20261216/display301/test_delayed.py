import ctypes as c,struct,time,uuid,sys
k=c.WinDLL('kernel32',use_last_error=True)
u=c.WinDLL('user32',use_last_error=True)
k.CreateFileW.restype=c.c_void_p
dev=r'\\?\SWD#DEVGEN#GameViewerIddDriver#{c5710012-f569-4079-8414-564ab6328347}'
def request(code,buf):
 h=k.CreateFileW(dev,0xc0000000,0,None,3,0,None)
 if h==c.c_void_p(-1).value:raise c.WinError(c.get_last_error())
 try:
  n=c.c_uint()
  ok=k.DeviceIoControl(c.c_void_p(h),code,buf,len(buf),None,0,c.byref(n),None)
  rc=0 if ok else c.get_last_error()
  print(time.strftime('%H:%M:%S'),hex(code),'size',len(buf),'ok',ok,'Win32',rc,flush=True)
  return bool(ok)
 finally:k.CloseHandle(c.c_void_p(h))
def count():return u.GetSystemMetrics(80)
def wait_for(n):
 for _ in range(35):
  if count()==n:break
  time.sleep(.2)
 print('Active monitors:',count(),flush=True)
 return count()==n
if count()!=1:raise SystemExit('Unexpected active displays')
modes=[(w,h,f) for w,h in [(2560,1600),(1600,2560),(1920,1080)] for f in (144,120,90,60)]
param=struct.pack('<II',0,len(modes))+b''.join(struct.pack('<III',*m) for m in modes)
if request(0x30c010,param) or request(0x30c00c,param):raise SystemExit('Unexpected mode support before plug')
if not request(0x30c004,struct.pack('<II',0,0)+uuid.uuid4().bytes_le):raise SystemExit('Plug failed')
try:
 time.sleep(4)
 good=request(0x30c00c,param)
 if not wait_for(2) or not good:raise SystemExit('Display not active or modes rejected')
 time.sleep(5)
finally:
 for _ in range(4):
  if request(0x30c008,struct.pack('<I',0)):break
  time.sleep(.25)
 if not wait_for(1):raise SystemExit('Unplug not confirmed')
print('PASS')

