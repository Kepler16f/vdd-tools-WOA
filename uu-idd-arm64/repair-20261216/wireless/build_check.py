from pathlib import Path
from hashlib import sha256
import sys, json, ctypes as c
from capstone import Cs,CS_ARCH_X86,CS_MODE_64
root=Path(__file__).resolve().parent
original='c5a6f76bddab932b4c6ee69fe699cb74b3ac53f2564fcb8fff12cece0e27a093'
before='cc51dd4f5f544c6f3f3cc5c091e6276f0beb05bb1f0ca49b40e3beeb3efdc5b5'
def digest(b):return sha256(b).hexdigest()
def require(ok,msg):
 if not ok: raise ValueError(msg)
source=(root/'official.exe.bak').read_bytes()
previous=(root/'before.exe.bak').read_bytes()
require(digest(source)==original and digest(previous)==before,'Unexpected client version or backup')
offset=0xab178c
require(source[offset-7:offset+4].hex()=='e8085d5cff84c0751ab001','unexpected compatibility branch')
target=source[:offset]+b'\x90\x90'+source[offset+2:]
md=Cs(CS_ARCH_X86,CS_MODE_64)
def test(label,b):
 buf=b[offset-2:offset+4]
 print(label,digest(b),'; '.join(m+' '+op for _,_,m,op in md.disasm_lite(buf,0x140ab238a)))
 require(buf[:2]==b'\x84\xc0' and buf[2:4] in (b'\x75\x1a',b'\x90\x90') and buf[4:]==b'\xb0\x01','unexpected code')
 # Model only this local return branch, never emulate driver or account status.
 for arm in (True,False):
  allowed=not (arm and buf[2:4]==b'\x75\x1a')
  require(allowed==((not arm) or b==target),'unexpected branch outcome')
  print('  branch simulation:','ARM64' if arm else 'x64', 'continue' if allowed else 'unsupported')
if len(sys.argv)>1:
 check=Path(sys.argv[1]).read_bytes()
 require(check in (source,previous,target),'unknown file')
 test('verify',check)
else:
 test('before',previous)
 test('vendor',source)
 test('modified',target)
 for name,b in [('official',source),('before',previous)]:
  start=0
  changes=[]
  while True:
   n=next((i for i in range(start,len(b)) if b[i]!=target[i]),None)
   if n is None:break
   end=n+1
   while end<len(b) and b[end]!=target[end]:end+=1
   changes.append(dict(offset=hex(n),old=b[n:end].hex(),new=target[n:end].hex()))
   start=end
  print(name,changes)
  patch=dict(source=digest(b),result=digest(target),changes=changes)
  (root/(name+'.diff.json')).write_text(json.dumps(patch,indent=2))
  if name=='official':require(len(changes)==1 and changes[0]['offset']==hex(offset),'unrelated changes')
  x=bytearray(b)
  for item in changes:
   i=int(item['offset'],16);new=bytes.fromhex(item['new']);x[i:i+len(new)]=new
  require(x==target,'diff reconstruction failed')
 (root/'GameViewer.exe').write_bytes(target)
 require((root/'GameViewer.exe').read_bytes()==target,'file verification failed')
 print('PASS')
