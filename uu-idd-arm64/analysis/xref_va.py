import pefile, re, sys, struct
p=sys.argv[1]; pe=pefile.PE(p, fast_load=True); base=pe.OPTIONAL_HEADER.ImageBase
data=open(p,'rb').read(); targets={int(x,16) for x in sys.argv[2:]}
text=[s for s in pe.sections if s.Name.startswith(b'.text')][0]
code=text.get_data(); tva=base+text.VirtualAddress
pat=re.compile(rb'[\x40-\x4f]\x8d[\x05\x0d\x15\x1d\x25\x2d\x35\x3d]')
hits=[]
for m in pat.finditer(code):
    off=m.start(); va=tva+off; disp=struct.unpack_from('<i',code,off+3)[0]
    tgt=va+7+disp
    if tgt in targets: hits.append((va,tgt))
print('hits',len(hits))
for a,t in hits[:20]: print(hex(a),'->',hex(t))
