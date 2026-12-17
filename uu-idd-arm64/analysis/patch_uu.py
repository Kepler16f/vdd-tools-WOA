import os, shutil
SRC = r'C:\Program Files\Netease\GameViewer\bin\GameViewerServer.exe'
ROOT = r'C:\dev\vd\uu-idd-arm64'
BAK = os.path.join(ROOT, 'backup', 'GameViewerServer.exe.orig')
OUT = os.path.join(ROOT, 'patched', 'GameViewerServer.exe')
os.makedirs(os.path.dirname(BAK), exist_ok=True)
os.makedirs(os.path.dirname(OUT), exist_ok=True)

PATCHES = [
    (0x1402a8810, 'B8 01 00 00 00 C3', 'getAdapterCount -> return 1'),
    (0x14003ef7c, '31 C0 C3',          'needUpdate thunk -> return false'),
    (0x14002d5ab, '6A 01 58 C3',       'updateDriver thunk -> return true'),
    (0x14004f75a, '6A 01 58 C3',       'installDriver thunk -> return true'),
    (0x1402d3170, '31 C0 C3',          'driver_remove -> return 0 (success/no-op)'),
    (0x1402d3290, '31 C0 C3',          'device_remove -> return 0 (success/no-op)'),
    (0x1402d3d60, '31 C0 C3',          'driver_cleanup -> return 0 (success/no-op)'),
    (0x1402d1a40, '31 C0 C3',          'driver_install -> return 0 (success/no-op)'),
    (0x1402d5040, '31 C0 C3',          'driver_update -> return 0 (success/no-op)'),
    (0x1402d5150, '31 C0 C3',          'UpdateDriverForPlugAndPlayDevices wrapper -> return 0'),
    (0x1402d0fb0, '31 C0 C3',          'device_create -> return 0 (success/no-op)'),
    (0x1402d1480, '31 C0 C3',          'device matcher -> return 0 (no match)'),
    (0x140aecd21, 'B8 01 00 00 00 C3', 'SetupUninstallOEMInfW thunk -> return TRUE'),
]

import pefile
pe = pefile.PE(SRC, fast_load=True)
base = pe.OPTIONAL_HEADER.ImageBase
data = bytearray(open(SRC, 'rb').read())
orig = bytes(data)

def va2off(va):
    rva = va - base
    for s in pe.sections:
        if s.VirtualAddress <= rva < s.VirtualAddress + s.SizeOfRawData:
            return s.PointerToRawData + (rva - s.VirtualAddress)
    return None

print('%-12s %-28s %-28s %s' % ('VA', 'ORIG', 'PATCHED', 'DESC'))
ok = True
for va, hexbytes, desc in PATCHES:
    off = va2off(va)
    new = bytes.fromhex(hexbytes)
    old = bytes(orig[off:off+len(new)])
    print('0x%X  %-28s %-28s %s' % (va, old.hex(' '), new.hex(' '), desc))
    assert old != new, 'already patched?'
    data[off:off+len(new)] = new

shutil.copy2(SRC, BAK)
open(OUT, 'wb').write(bytes(data))
print('backup:', BAK)
print('patched:', OUT)
print('size', len(orig), '->', len(data))
