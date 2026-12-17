import struct, capstone, sys
sys.stdout.reconfigure(encoding='utf-8', errors='replace')
p=r'C:\Program Files\Netease\GameViewer\bin\drivers\GameViewerIddDriver\GameViewerIddDriver.dll'
b=open(p,'rb').read(); pe=struct.unpack_from('<I',b,0x3c)[0]; coff=pe+4
nsec=struct.unpack_from('<H',b,coff+2)[0]; opt=coff+20; optsz=struct.unpack_from('<H',b,coff+16)[0]
imagebase=struct.unpack_from('<Q',b,opt+24)[0]; sec=opt+optsz; secs=[]
for i in range(nsec):
    o=sec+i*40; name=b[o:o+8].rstrip(b'\0').decode('latin1'); vsz,va,rsz,raw=struct.unpack_from('<IIII',b,o+8); secs.append((name,imagebase+va,vsz,raw,rsz))
def va2off(va):
    for name,sva,vsz,raw,rsz in secs:
        if sva<=va<sva+max(vsz,rsz): return raw+(va-sva)
md=capstone.Cs(capstone.CS_ARCH_X86,capstone.CS_MODE_64)
def dis(start,end,title):
    print('\n====',title,hex(start),'====')
    o=va2off(start); code=b[o:o+(end-start)]
    for ins in md.disasm(code,start): print('%016x: %-20s %s %s'%(ins.address,ins.bytes.hex(),ins.mnemonic,ins.op_str))
dis(0x180002ff8,0x1800031e0,'0x30C004 plug-in (head)')
