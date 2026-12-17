import pefile, struct, sys
p=sys.argv[1]; pe=pefile.PE(p, fast_load=True)
pe.parse_data_directories(directories=[pefile.DIRECTORY_ENTRY['IMAGE_DIRECTORY_ENTRY_IMPORT']])
base=pe.OPTIONAL_HEADER.ImageBase
text=[s for s in pe.sections if s.Name.startswith(b'.text')][0]
tva=base+text.VirtualAddress; code=text.get_data()
want=sys.argv[2:]
for e in pe.DIRECTORY_ENTRY_IMPORT:
    dll=e.dll.decode(errors='ignore')
    for imp in e.imports:
        nm=imp.name.decode(errors='ignore') if imp.name else ''
        if not any(w.lower() in nm.lower() for w in want): continue
        iat=imp.address; refs=[]
        for i in range(len(code)-6):
            if code[i]==0xFF and code[i+1] in (0x15,0x25):
                disp=struct.unpack_from('<i',code,i+2)[0]
                if tva+i+6+disp==iat: refs.append(hex(tva+i))
        print(dll,nm,'IAT',hex(iat),'refs',refs[:20])
