import struct, sys, pefile
sys.stdout.reconfigure(encoding='utf-8', errors='replace')
p=r'C:\dev\vd\uu-idd-arm64\patched\GameViewerServer.exe'
b=open(p,'rb').read(); pe=pefile.PE(p,fast_load=True); base=pe.OPTIONAL_HEADER.ImageBase
targets=[0x140ed02a0,0x1400083be,0x1400107f8]
for t in targets:
    pat=struct.pack('<Q',t)
    hits=[]; idx=0
    while True:
        i=b.find(pat,idx)
        if i<0: break
        hits.append(i); idx=i+1
    print(hex(t),'refs',[hex(x) for x in hits[:20]])
