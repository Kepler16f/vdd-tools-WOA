import struct, sys, pefile
sys.stdout.reconfigure(encoding='utf-8', errors='replace')
p=r'C:\dev\vd\uu-idd-arm64\patched\GameViewerServer.exe'
b=open(p,'rb').read(); pe=pefile.PE(p,fast_load=True); base=pe.OPTIONAL_HEADER.ImageBase
def off2va(o):
 for s in pe.sections:
  raw=s.PointerToRawData; rs=s.SizeOfRawData
  if raw<=o<raw+rs: return base+s.VirtualAddress+(o-raw)
 return None
def hits(op,target):
 out=[]
 for i in range(len(b)-5):
  if b[i]!=op: continue
  va=off2va(i)
  if va is None: continue
  rel=struct.unpack_from('<i',b,i+1)[0]
  if va+5+rel==target: out.append(va)
 return out
t=0x140053bb6
print('E9 to',hex(t),[hex(x) for x in hits(0xe9,t)[:10]])
print('E8 to',hex(t),[hex(x) for x in hits(0xe8,t)[:10]])
for val,name in [(0xed02a0,'rva'),(t & 0xffffffff,'va32')]:
 pat=struct.pack('<I',val); idx=0; out=[]
 while True:
  i=b.find(pat,idx)
  if i<0: break
  out.append(i); idx=i+1
 print(name,[hex(x) for x in out[:12]])
