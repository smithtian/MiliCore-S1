"""Build resident loader or the small standalone example."""
import os
from pathlib import Path
import subprocess as sp
import argparse
from images import combine,write_package

parser=argparse.ArgumentParser()
examples=parser.add_mutually_exclusive_group()
examples.add_argument('--smp',action='store_true')
examples.add_argument('--stage2',action='store_true')
examples.add_argument('--hello',action='store_true')
examples.add_argument('--ddr-test',action='store_true')
examples.add_argument('--ddr-bench',action='store_true')
args=parser.parse_args()
os.chdir(Path(__file__).resolve().parents[1])
zig=Path('build/tools/ziglang/zig.exe')
name=next((n for n in ('stage2','ddr_test','ddr_bench','hello') if getattr(args,n)), 'boot')
ld='rtos' if name!='boot' else 'boot'
start=['firmware/start.S','-DRESTORE_DATA'] if name!="boot" else ['firmware/boot/start.S']
sp.run([zig,'cc','-target','riscv32-freestanding-none','-mcpu=baseline_rv32+m+a-c',
        '-Oz','-nostdlib','-ffreestanding','-fno-stack-protector','-fno-builtin',
        '-ffunction-sections','-fdata-sections','-Wl,--gc-sections',
        f'-Wl,-T,firmware/{ld}/link.ld','-Ifirmware',*start,'firmware/sdk.c',
        f'firmware/boot/{name}.c','-o',f'build/{name}.elf'],check=True)
sp.run([zig,'objcopy','-O','binary',f'build/{name}.elf',f'build/{name}.bin'],check=True)
if name!='boot':
    write_package(name)
else:
    if args.smp: combine('smp','build/smp.hex')
    else: combine()
