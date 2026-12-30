"""Build AMP, --smp (MC08) or --ddr SMP (MC12)."""
import argparse
from pathlib import Path
import subprocess as sp
import os

parser=argparse.ArgumentParser()
parser.add_argument("--smp",action="store_true")
parser.add_argument("--ddr",action="store_true",help="Link SMP at 0x40000000 and package MC12")
parser.add_argument("--probe",action="store_true",help="Include 64 KiB instruction sweep in DDR image")
args=parser.parse_args()
if args.probe and not args.ddr: parser.error('--probe needs --ddr')
smp=args.smp or args.ddr

root = Path(__file__).resolve().parents[1]
os.chdir(root)
kernel = Path('build/freertos')
revision = 'dbf70559b27d39c1fdb68dfb9a32140b6a6777a0'
if not kernel.exists():
    sp.run(['git','clone','--depth','1','--branch','V11.1.0',
            'https://github.com/FreeRTOS/FreeRTOS-Kernel.git',kernel],check=True)
if sp.check_output(['git','rev-parse','HEAD'],cwd=kernel,text=True).strip()!=revision:
    raise RuntimeError('Unexpected FreeRTOS revision in build/freertos')
sp.run(['git','diff','--exit-code','HEAD'],cwd=kernel,check=True)
port = kernel/'portable/GCC/RISC-V'
ext = port/'chip_specific_extensions/RISCV_MTIME_CLINT_no_extensions'
zig = Path('build/tools/ziglang/zig.exe')
name='ddr_probe' if args.probe else 'ddr_app' if args.ddr else 'smp' if smp else 'app'
sources=([
    '-Wl,-T,firmware/smp/link.ld','-Ifirmware/smp',
    'firmware/smp/context.S','firmware/smp/port.c','firmware/smp/app.c',
    kernel/'portable/MemMang/heap_4.c'
] if smp else [
    '-Wl,-T,firmware/rtos/link.ld',f'-I{port}',f'-I{ext}',
    'firmware/start.S','-DRESTORE_DATA','firmware/rtos/app.c',port/'port.c',port/'portASM.S'
])
if args.ddr:
    sources[0]='-Wl,-T,firmware/smp/ddr.ld'
    # Preserve DWARF in the ELF. objcopy omits it from the serial payload.
    sources.extend(['-DDDR_EXEC','-g','firmware/smp/monitor.c'])
    if args.probe:
        sources.extend(['-DDDR_PROBE','verification/sweep.S'])
sp.run([zig,'cc','-target','riscv32-freestanding-none','-mcpu=baseline_rv32+m+a-c',
        '-Oz','-nostdlib','-ffreestanding','-fno-stack-protector','-fno-builtin',
        '-ffunction-sections','-fdata-sections','-Wl,--gc-sections',
        *sources,'-Ifirmware/rtos','-Ifirmware',f'-I{kernel}/include',
        'firmware/sdk.c','firmware/rtos/string.c',
        kernel/'tasks.c',kernel/'queue.c',kernel/'list.c',
        '-o',f'build/{name}.elf'],check=True)
sp.run([zig,'objcopy','-O','binary',f'build/{name}.elf',f'build/{name}.bin'],check=True)
from images import write_package
write_package(name,args.ddr)
