"""Build resident loader or the small standalone example."""
import os
from pathlib import Path
import subprocess as sp
import argparse
from images import combine,write_package

parser=argparse.ArgumentParser()
parser.add_argument('--hello',action='store_true')
args=parser.parse_args()
os.chdir(Path(__file__).resolve().parents[1])
zig=Path('build/tools/ziglang/zig.exe')
name='hello' if args.hello else 'boot'
ld='rtos' if args.hello else 'boot'
start=['firmware/start.S','-DRESTORE_DATA'] if args.hello else ['firmware/boot/start.S']
sp.run([zig,'cc','-target','riscv32-freestanding-none','-mcpu=baseline_rv32+m+a-c',
        '-Oz','-nostdlib','-ffreestanding','-fno-stack-protector','-fno-builtin',
        '-ffunction-sections','-fdata-sections','-Wl,--gc-sections',
        f'-Wl,-T,firmware/{ld}/link.ld','-Ifirmware',*start,'firmware/sdk.c',
        f'firmware/boot/{name}.c','-o',f'build/{name}.elf'],check=True)
sp.run([zig,'objcopy','-O','binary',f'build/{name}.elf',f'build/{name}.bin'],check=True)
if args.hello:
    write_package(name)
else:
    combine()
