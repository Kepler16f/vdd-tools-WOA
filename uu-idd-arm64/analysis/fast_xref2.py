import pefile, re, sys, struct
p = sys.argv[1]
pe = pefile.PE(p, fast_load=True); base = pe.OPTIONAL_HEADER.ImageBase
data = open(p, 'rb').read()
def off_to_va(off):
    for s in pe.sections:
        if s.PointerToRawData <= off < s.PointerToRawData + s.SizeOfRawData:
            return base + s.VirtualAddress + (off - s.PointerToRawData)
    return None
targets = {}
for st in sys.argv[2:]:
    for enc, name in [(st.encode('utf-16le'), 'W'), (st.encode('ascii', 'ignore'), 'A')]:
        if not enc: continue
        idx = 0
        while True:
            i = data.find(enc, idx)
            if i < 0: break
            va = off_to_va(i)
            if va: targets.setdefault(va, []).append((name, st))
            idx = i + 1
text = [s for s in pe.sections if s.Name.startswith(b'.text')][0]
code = text.get_data(); tva = base + text.VirtualAddress
pat = re.compile(bytes([0x5b,0x34,0x30,0x2d,0x34,0x66,0x5d])+b''+bytes([0x5b,0x30,0x35,0x5d]))

%-5=]')
res = []
for m in pat.finditer(code):
    off = m.start()
    insn_va = tva + off
    disp = struct.unpack_from('<i', code, off + 3)[0]
    tgt = insn_va + 7 + disp
    if tgt in targets:
        res.append((insn_va, tgt, targets[tgt][0]))
print('targets:', len(targets))
for va, v in targets.items(): print('  %x %r' % (va, v[0]))
print('xrefs:', len(res))
for va, tgt, t in res:
    print('  xref %x -> %x %r' % (va, tgt, t))
