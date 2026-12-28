"""Produce serial test packets for the compact four-hart memory map."""
from pathlib import Path
import subprocess
import sys
import struct

sys.path.insert(0,'scripts')
from images import package, ddr_package

out=Path('build/compact_sim')
(out/'test.ld').write_text('ENTRY(_start) SECTIONS { . = 0x1000; .text : { *(.text*) } }')
zig=Path('build/tools/ziglang/zig.exe')
subprocess.run([zig,'cc','-target','riscv32-freestanding-none','-mcpu=baseline_rv32+m+a-c',
                '-nostdlib','-Wl,-T,build/compact_sim/test.ld','verification/compact.S','-o',out/'test.elf'],check=True)
subprocess.run([zig,'objcopy','-O','binary',out/'test.elf',out/'test.bin'],check=True)
code=(out/'test.bin').read_bytes()
assert len(code)==0x6000
# lui sp,8; lui t0,0x20000; li t1,8; sw t1,0(t0); j .
small=struct.pack('<5I',0x8137,0x200002b7,0x800313,0x62a023,0x6f)
for name,data in [('legacy',package(code)),('ddr',ddr_package(small))]:
    (out/(name+'.hex')).write_text(''.join(f'{b:02x}\n' for b in data))
