import struct, capstone, sys
sys.stdout.reconfigure(encoding='utf-8', errors='replace')
p=r'C:\Program Files\Netease\GameViewer\bin\drivers\GameViewerIddDriver\GameViewerIddDriver.dll'
b=open(p,'rb').read()
pe=struct.unpack_from('<I',b,0x3c)[0]
assert b[pe:pe+4]==b'PE\0\0'
coff=pe+4
nsec=struct.unpack_from('<H',b,coff+2)[0]
opt=coff+20
optmagic=struct.unpack_from('<H',b,opt)[0]
imagebase=struct.unpack_from('<Q',b,opt+24)[0]
# sections computed after opt_size
opt_size=struct.unpack_from('<H',b,coff+16)[0]
sec=opt+opt_size
secs=[]
for i in range(nsec):
    off=sec+i*40
    name=b[off:off+8].rstrip(b'\0').decode('latin1')
    vsz,va,rsz,raw=struct.unpack_from('<IIII',b,off+8)
    secs.append((name,imagebase+va,vsz,raw,rsz))
    print(name,hex(imagebase+va),hex(vsz),hex(raw),hex(rsz))
def rva2off(rva):
    for name,va,vsz,raw,rsz in secs:
        if va<=imagebase+rva<va+vsz:
            return raw+(imagebase+rva-va)
    return None
md=capstone.Cs(capstone.CS_ARCH_X86,capstone.CS_MODE_64); md.detail=True
for val in (0x30c004,0x30c008,0x30c00c,0x30c010,0x30c014):
    pat=struct.pack('<I',val)
    idx=0; found=[]
    while True:
        j=b.find(pat,idx)
        if j<0: break
        idx=j+1
        # map file offset to VA
        for name,va,vsz,raw,rsz in secs:
            if raw<=j<raw+rsz:
                found.append((va+(j-raw),name,j)); break
    print('===',hex(val),len(found),'hits ===')
    for va,name,j in found[:8]:
        off=j-24
        va0=va-24
        print(' hit',hex(va),name)
        code=b[off:off+72]
        for ins in md.disasm(code,va0):
            mark=' <==' if ins.address<=va<ins.address+ins.size else ''
            print('   %016x: %-8s %s%s%s'%(ins.address,ins.bytes.hex(),ins.mnemonic,ins.op_str,mark))
