import pefile, re, sys, struct

def load(path):
    pe = pefile.PE(path, fast_load=True)
    base = pe.OPTIONAL_HEADER.ImageBase
    data = open(path, 'rb').read()
    return pe, base, data

def off_to_va(pe, base, off):
    for s in pe.sections:
        if s.PointerToRawData <= off < s.PointerToRawData + s.SizeOfRawData:
            return base + s.VirtualAddress + (off - s.PointerToRawData)
    return None

def find_wide_strings(pe, base, data, needles):
    targets = {}
    for st in needles:
        b = st.encode('utf-16le')
        idx = 0
        while True:
            i = data.find(b, idx)
            if i < 0: break
            va = off_to_va(pe, base, i)
            if va: targets.setdefault(va, []).append(st)
            idx = i + 2
    return targets

def scan_xrefs(pe, base, data, targets):
    text = [s for s in pe.sections if s.Name.startswith(b'.text')][0]
    code = text.get_data()
    code_va = base + text.VirtualAddress
    # LEA reg, [rip+disp32]: REX 8D modrm with mod=00 rm=101
    pat = re.compile(rb'[\x48\x4C]\x8D[\x05\x0D\x15\x1D\x25\x2D\x35\x3D]')
    res = []
    for m in pat.finditer(code):
        off = m.start()
        insn_va = code_va + off
        disp = struct.unpack_from('<i', code, off + 3)[0]
        tgt = insn_va + 7 + disp
        if tgt in targets:
            res.append((insn_va, tgt, targets[tgt][0]))
    return res, text.VirtualAddress, base

if __name__ == '__main__':
    path = sys.argv[1]
    needles = sys.argv[2:]
    pe, base, data = load(path)
    targets = find_wide_strings(pe, base, data, needles)
    print('targets:')
    for va, ss in targets.items():
        print('  %x %r' % (va, ss))
    res, text_rva, base = scan_xrefs(pe, base, data, targets)
    print('xrefs:', len(res))
    for va, tgt, st in res:
        print('  xref %x -> %x %r' % (va, tgt, st))
