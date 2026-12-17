import os, shutil, pefile
SRC=r'C:\Program Files\Netease\GameViewer\bin\GameViewer.exe'
ROOT=r'C:\dev\vd\uu-idd-arm64'
BAK=os.path.join(ROOT,'backup','GameViewer.exe.orig')
OUT=os.path.join(ROOT,'patched','GameViewer.exe')
os.makedirs(os.path.dirname(BAK),exist_ok=True); os.makedirs(os.path.dirname(OUT),exist_ok=True)
PATCHES=[
 (0x140c0dab4,'75 75','EB 75','second_screen_entry: force model available'),
 (0x14064721a,'74 31','90 90','capability parse: always add screen_virtual'),
]
pe=pefile.PE(SRC,fast_load=True); base=pe.OPTIONAL_HEADER.ImageBase
data=bytearray(open(SRC,'rb').read())
def va2off(va):
    rva=va-base
    for s in pe.sections:
        if s.VirtualAddress<=rva<s.VirtualAddress+s.SizeOfRawData:
            return s.PointerToRawData+(rva-s.VirtualAddress)
for va,oldh,newh,desc in PATCHES:
    o=va2off(va); old=bytes.fromhex(oldh); new=bytes.fromhex(newh)
    cur=bytes(data[o:o+len(old)])
    print(hex(va),cur.hex(' '),'->',new.hex(' '),desc)
    if cur!=old: raise SystemExit('unexpected bytes at %x'%va)
    data[o:o+len(new)]=new
if not os.path.exists(BAK): shutil.copy2(SRC,BAK)
open(OUT,'wb').write(bytes(data))
print('backup',BAK); print('patched',OUT)
