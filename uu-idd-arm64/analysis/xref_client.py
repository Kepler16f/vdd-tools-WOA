import pefile, capstone, sys
p=r'C:\Program Files\Netease\GameViewer\bin\GameViewer.exe'
pe=pefile.PE(p, fast_load=True); base=pe.OPTIONAL_HEADER.ImageBase
targets={int(x,16) for x in sys.argv[1:]}
text=[s for s in pe.sections if s.Name.startswith(b'.text')][0]
code=text.get_data(); tva=base+text.VirtualAddress
md=capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_64); md.skipdata=True; md.detail=True
hits=[]
for insn in md.disasm(code, tva):
    for op in insn.operands:
        v=None
        if op.type==capstone.x86.X86_OP_IMM: v=op.imm
        elif op.type==capstone.x86.X86_OP_MEM and op.mem.base==capstone.x86.X86_REG_RIP: v=insn.address+insn.size+op.mem.disp
        if v in targets:
            hits.append((insn.address,v,insn.mnemonic+' '+insn.op_str))
            break
print('hits',len(hits))
for a,v,t in hits[:50]: print(hex(a),'->',hex(v),t)
