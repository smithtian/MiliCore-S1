"""Build resident loader or the small standalone example."""
import os
from pathlib import Path
import subprocess as sp
import argparse
from images import combine,write_package

parser=argparse.ArgumentParser()
examples=parser.add_mutually_exclusive_group()
examples.add_argument('--compact',action='store_true')
examples.add_argument('--smp',action='store_true')
examples.add_argument('--stage2',action='store_true')
examples.add_argument('--hello',action='store_true')
examples.add_argument('--ddr-hello',action='store_true')
examples.add_argument('--ddr-test',action='store_true')
examples.add_argument('--ddr-bench',action='store_true')
args=parser.parse_args()
os.chdir(Path(__file__).resolve().parents[1])
zig=Path('build/tools/ziglang/zig.exe')
name=next((n for n in ('stage2','ddr_hello','ddr_test','ddr_bench','hello') if getattr(args,n)), 'boot')
out='compact_boot' if args.compact else name
link='firmware/boot/link.ld' if name=='boot' else 'firmware/rtos/link.ld'
start=['firmware/start.S','-DRESTORE_DATA'] if name!="boot" else ['firmware/boot/start.S']
if args.ddr_hello:
    link='firmware/smp/ddr.ld'
    start.extend(['-DSINGLE_HART','-g'])
if args.compact: start.append('-DCOMPACT')
sp.run([zig,'cc','-target','riscv32-freestanding-none','-mcpu=baseline_rv32+m+a-c',
        '-Oz','-nostdlib','-ffreestanding','-fno-stack-protector','-fno-builtin',
        '-ffunction-sections','-fdata-sections','-Wl,--gc-sections',
        f'-Wl,-T,{link}','-Ifirmware',*start,'firmware/sdk.c',
        f'firmware/boot/{name}.c','-o',f'build/{out}.elf'],check=True)
sp.run([zig,'objcopy','-O','binary',f'build/{out}.elf',f'build/{out}.bin'],check=True)
if name!='boot':
    write_package(name,args.ddr_hello)
else:
    if args.compact: combine('stage2','build/compact.hex',compact=True)
    elif args.smp: combine('smp','build/smp.hex')
    else: combine()
