import pefile, re, struct, sys
path = sys.argv[1]
pe = pefile.PE(path, fast_load=True)
pe.parse_data_directories(directories=[pefile.DIRECTORY_ENTRY['IMAGE_DIRECTORY_ENTRY_IMPORT']])
base = pe.OPTIONAL_HEADER.ImageBase
imports = {}
for e in pe.DIRECTORY_ENTRY_IMPORT:
    dll = e.dll.decode(errors='ignore')
    for imp in e.imports:
        name = imp.name.decode(errors='ignore') if imp.name else ('ord%d' % imp.ordinal)
        imports[imp.address] = dll + '!' + name
text = [s for s in pe.sections if s.Name.startswith(b'.text')][0]
code = text.get_data(); code_va = base + text.VirtualAddress
want = sys.argv[2:]
for w in want:
    print('===', w)
    for i in range(len(code) - 6):
        if code[i] == 0xFF and code[i+1] == 0x15:
            disp = struct.unpack_from('<i', code, i+2)[0]
            tgt = code_va + i + 6 + disp
            if tgt in imports and w.lower() in imports[tgt].lower():
                print('  call %s at %x -> %s' % (imports[tgt], code_va + i, imports[tgt]))
