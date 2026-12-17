import struct, capstone, sys, pefile
sys.stdout.reconfigure(encoding='utf-8', errors='replace')
p=r'C:\dev\vd\uu-idd-arm64\patched\GameViewerServer.exe'
b=open(p,'rb').read(); pe=pefile.PE(p, fast_load=True); base=pe.OPTIONAL_HEADER.ImageBase
srva=struct.unpack_from('<I',b,pe.DOS_HEADER.e_lfanew+4+16)[0] # wrong; use sections
secs=[]
for s in pe.sections:
    secs.append((s.Name.rstrip(b'\0').decode('latin1'),base+s.VirtualAddress,s.Misc_VirtualSize,s.PointerToRawData,s.SizeOfRawData))
def va2off(va):
    for n,va0,vsz,raw,rsz in secs:
        if va0<=va<va0+max(vsz,rsz): return raw+(va-va0)
def off2va(off):
    for n,va0,vsz,raw,rsz in secs:
        if raw<=off<raw+rsz: return va0+(off-raw)
target=int(sys.argv[1],16)
hits=[]
for i in range(len(b)-5):
    if b[i]==0xe8:
        rel=struct.unpack_from('<i',b,i+1)[0]
        va=off2va(i)
        if va is not None and va+5+rel==target: hits.append(va)
print('callers of',hex(target),[hex(x) for x in hits])
md=capstone.Cs(capstone.CS_ARCH_X86,capstone.CS_MODE_64)
for h in hits[:6]:
    o=va2off(h-48); code=b[o:o+140]
    print('\n--- caller near',hex(h),'---')
    for ins in md.disasm(code,h-48):
        mark=' <==' if ins.address==h else ''
        print('%016x: %-20s %s %s%s'%(ins.address,ins.bytes.hex(),ins.mnemonic,ins.op_str,mark))
