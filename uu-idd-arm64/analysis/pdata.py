import pefile, struct, sys
p = sys.argv[1]
pe = pefile.PE(p, fast_load=True)
base = pe.OPTIONAL_HEADER.ImageBase
data = open(p, 'rb').read()
pdata = pe.OPTIONAL_HEADER.DATA_DIRECTORY[3]
rva = pdata.VirtualAddress; size = pdata.Size
if rva == 0:
    # find .pdata section
    for s in pe.sections:
        if s.Name.startswith(b'.pdata'):
            rva = s.VirtualAddress; size = s.SizeOfRawData; break
def rva2off(r):
    for s in pe.sections:
        if s.VirtualAddress <= r < s.VirtualAddress + s.SizeOfRawData:
            return s.PointerToRawData + (r - s.VirtualAddress)
    return None
o = rva2off(rva)
funcs = []
for i in range(0, size, 12):
    b, e, u = struct.unpack_from('<III', data, o + i)
    if b == 0 and e == 0: continue
    funcs.append((base + b, base + e))
funcs.sort()
def bounds(va):
    lo, hi = 0, len(funcs) - 1
    ans = None
    while lo <= hi:
        mid = (lo + hi) // 2
        if funcs[mid][0] <= va: ans = funcs[mid]; lo = mid + 1
        else: hi = mid - 1
    return ans
for a in sys.argv[2:]:
    va = int(a, 16)
    f = bounds(va)
    print(hex(va), '->', (hex(f[0]), hex(f[1])) if f else None)
