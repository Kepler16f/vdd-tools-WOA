import pefile, capstone
p = r'C:\Program Files\Netease\GameViewer\bin\GameViewerServer.exe'
pe = pefile.PE(p, fast_load=True)
base = pe.OPTIONAL_HEADER.ImageBase
data = open(p, 'rb').read()

def off_to_va(off):
    for s in pe.sections:
        if s.PointerToRawData <= off < s.PointerToRawData + s.SizeOfRawData:
            return base + s.VirtualAddress + (off - s.PointerToRawData)
    return None

strings = [
    '[Engine] driver_install stage=started',
    '[Engine] driver_update stage=started',
    '[Engine] install result=%hs',
    '[Engine] driver_install result=failed reason=invalid_inf code=%lu',
    '[Engine] device_create result=failed stage=create_list code=%lu',
    '[Engine] device_enumerate result=failed code=%lu',
    '[Engine] device_restart stage=matched',
    '[Engine] driver_remove stage=started',
    '[Engine] driver_cleanup stage=started',
    '[Engine] device_state_change result=failed state=%lu code=%lu',
    'GameViewer Virtual Display Adapter',
    r'\drivers\GameViewerIddDriver\GameViewerIddDriver.inf',
    r'drivers\UMDF\GameViewerIddDriver.dll',
    r'Root\GameViewerIddDriver',
]
targets = {}
for st in strings:
    b = st.encode('utf-16le')
    idx = 0
    while True:
        i = data.find(b, idx)
        if i < 0:
            break
        va = off_to_va(i)
        if va:
            targets[va] = st
        idx = i + 2

text = [s for s in pe.sections if s.Name.startswith(b'.text')][0]
code = text.get_data()
code_va = base + text.VirtualAddress
print('text size', len(code), 'targets', len(targets))
for va, st in targets.items():
    print('  target %x %r' % (va, st))

md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_64)
md.detail = True
md.skipdata = True
xrefs = {}
for insn in md.disasm(code, code_va):
    for op in insn.operands:
        if op.type == capstone.x86.X86_OP_MEM and op.mem.base == capstone.x86.X86_REG_RIP:
            tgt = insn.address + insn.size + op.mem.disp
            if tgt in targets:
                xrefs.setdefault(targets[tgt], []).append((insn.address, insn.mnemonic + ' ' + insn.op_str))
for k, v in xrefs.items():
    print('===', k)
    for addr, txt in v[:10]:
        print('   %x: %s' % (addr, txt))
