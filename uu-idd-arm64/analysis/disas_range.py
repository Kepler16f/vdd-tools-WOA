import pefile, capstone, sys, struct, re
sys.stdout.reconfigure(encoding='utf-8', errors='replace')

def build_tables(path):
    pe = pefile.PE(path, fast_load=True)
    pe.parse_data_directories(directories=[pefile.DIRECTORY_ENTRY['IMAGE_DIRECTORY_ENTRY_IMPORT']])
    base = pe.OPTIONAL_HEADER.ImageBase
    data = open(path, 'rb').read()
    def off_to_va(off):
        for s in pe.sections:
            if s.PointerToRawData <= off < s.PointerToRawData + s.SizeOfRawData:
                return base + s.VirtualAddress + (off - s.PointerToRawData)
        return None
    imports = {}
    for e in pe.DIRECTORY_ENTRY_IMPORT:
        dll = e.dll.decode(errors='ignore')
        for imp in e.imports:
            name = imp.name.decode(errors='ignore') if imp.name else ('ord%d' % imp.ordinal)
            imports[imp.address] = dll + '!' + name
    wide = {}
    for m in re.finditer(rb'(?:[\x20-\x7e]|[\x00-\xff][\x4e-\x9f])[^\x00]', b''):
        pass
    # simpler: scan UTF-16 printable runs (BMP non-zero, >=0x20)
    i = 0; n = len(data)
    while i + 1 < n:
        j = i; chars = []
        while j + 1 < n:
            cu = struct.unpack_from('<H', data, j)[0]
            if cu == 0 or cu < 0x20: break
            chars.append(chr(cu)); j += 2
        if len(chars) >= 4:
            va = off_to_va(i)
            if va: wide[va] = ''.join(chars)
            i = j
        else:
            i += 2
    ascii_s = {}
    for m in re.finditer(rb'[\x20-\x7e]{4,}', data):
        va = off_to_va(m.start())
        if va: ascii_s[va] = m.group().decode('ascii', errors='ignore')
    return pe, base, data, imports, wide, ascii_s

def main():
    path = sys.argv[1]
    start = int(sys.argv[2], 16)
    end = int(sys.argv[3], 16)
    pe, base, data, imports, wide, ascii_s = build_tables(path)
    # find section containing start
    sec = None
    for s in pe.sections:
        va0 = base + s.VirtualAddress
        if va0 <= start < va0 + s.SizeOfRawData:
            sec = s; break
    if sec is None:
        print('no section'); return
    off0 = sec.PointerToRawData + (start - (base + sec.VirtualAddress))
    off1 = sec.PointerToRawData + (end - (base + sec.VirtualAddress))
    code = data[off0:off1]
    md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_64)
    md.detail = True
    for insn in md.disasm(code, start):
        ann = ''
        for op in insn.operands:
            if op.type == capstone.x86.X86_OP_MEM and op.mem.base == capstone.x86.X86_REG_RIP:
                tgt = insn.address + insn.size + op.mem.disp
                if tgt in imports: ann += '  ; ' + imports[tgt]
                elif tgt in wide: ann += '  ; L"' + wide[tgt][:90].replace('\n','\n') + '"'
                elif tgt in ascii_s: ann += '  ; "' + ascii_s[tgt][:90] + '"'
                else: ann += '  ; ->%x' % tgt
        print('%x:  %-8s %s%s' % (insn.address, insn.mnemonic, insn.op_str, ann))

main()
