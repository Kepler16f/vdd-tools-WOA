from pathlib import Path
import hashlib,struct,json,sys
from capstone import Cs,CS_ARCH_X86,CS_MODE_64
root=Path(__file__).resolve().parent
def sha(x):return hashlib.sha256(x).hexdigest()
src=(root/'GameViewerServer.exe.before').read_bytes()
dst=bytearray(src)
assert sha(src)=='df8aea6854285c5c31c986652d6009be305c55b9a78d9548f922d7d5dd192554'
delta=0x140000c00
edits=[]
def jump(op,pos,target):return op+struct.pack('<i',target-pos-len(op)-4)
def update(pos,old,new,label):
 i=pos-delta
 old=bytes.fromhex(old)
 assert src[i:i+len(old)]==old and len(new)==len(old),(label,hex(i),len(old),len(new))
 dst[i:i+len(new)]=new
 edits.append(dict(action=label,offset=hex(i),old=old.hex(),new=new.hex()))
# The active display adapter accepts an update only for an existing connector.
update(0x1402af74e,'ba10c03000',bytes.fromhex('ba0cc03000'),'UpdateMonitorModes for the existing ARM64 adapter')
update(0x140ed04ef,'4c8b442430',jump(b'\xe9',0x140ed04ef,0x140ed0612),'Plug first, keeping the original retry paths. No hardware cursor extension.')
# Keep the original plug-in result in ESI. A failure takes the normal cleanup path.
# All successful plug attempts use the original vector and the existing mode helper.
tail=bytes.fromhex('85f6')+jump(b'\x0f\x85',0x140ed07cb,0x140ed0880)+bytes.fromhex('488b4c24384c8b442430')+jump(b'\xe9',0x140ed07db,0x140ed04f4)
update(0x140ed07c9,'b902000000e8861318ff84c00f8495000000c644242800',tail,'Pass insertion errors through unchanged, configure only on success')
# If the mode helper fails, invoke the normal removal function before returning 301.
err=bytes.fromhex('4489e1')+jump(b'\xe8',0x140ed058f,0x1400083be)+bytes.fromhex('eb05')
ok=jump(b'\xe9',0x140ed0596,0x140ed088a)
ret=bytes.fromhex('be2d010000')+jump(b'\xe9',0x140ed05a0,0x140ed088a)
update(0x140ed058c,'be2d010000e9f4020000410fb6cde8524e1aff84c0756fb903',err+ok+ret,'Unplug on mode failure and return 301. Preserve mode success.')
md=Cs(CS_ARCH_X86,CS_MODE_64)
def check(b):
 print('SHA256',sha(b))
 if b==src:
  print('BASELINE: configure before plug, 0x30c010')
  return
 assert b==dst
 def ins(a):
  return next(md.disasm_lite(bytes(b[a-delta:a-delta+16]),a))
 def target(a,want):
  _,_,m,op=ins(a)
  assert m in ['jmp','jne','call'] and int(op,16)==want,(m,op)
 for a,w in [(0x140ed04ef,0x140ed0612),(0x140ed061d,0x1400107f8),(0x140ed0640,0x1400107f8),(0x140ed06f8,0x1400107f8),(0x140ed07cb,0x140ed0880),(0x140ed07db,0x140ed04f4),(0x140ed0517,0x14006c8b4),(0x140ed051e,0x140ed0596),(0x140ed0596,0x140ed088a),(0x140ed058f,0x1400083be),(0x140ed0594,0x140ed059b),(0x140ed05a0,0x140ed088a)]:target(a,w)
 assert ins(0x140ed059b)[3]=='esi, 0x12d' and ins(0x1402af74e)[3]=='edx, 0x30c00c'
 print('Static check PASS: plug and retry targets, mode update, failure cleanup, return value')
if len(sys.argv)>1:check(Path(sys.argv[1]).read_bytes())
else:
 check(src)
 check(dst)
 (root/'GameViewerServer.exe').write_bytes(dst)
 (root/'display.diff.json').write_text(json.dumps(dict(before=sha(src),after=sha(dst),changes=edits),indent=2))
 recon=bytearray(src)
 for e in json.loads((root/'display.diff.json').read_text())['changes']:
  i=int(e['offset'],16)
  value=bytes.fromhex(e['new'])
  recon[i:i+len(value)]=value
 assert recon==(root/'GameViewerServer.exe').read_bytes()
 print('Diff round trip PASS')
