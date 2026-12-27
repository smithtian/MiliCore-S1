"""Build the default four-hart FreeRTOS image using the unmodified upstream port."""
from pathlib import Path
import subprocess as sp
import os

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
sp.run([zig,'cc','-target','riscv32-freestanding-none','-mcpu=baseline_rv32+m+a-c',
        '-Oz','-nostdlib','-ffreestanding','-fno-stack-protector','-fno-builtin',
        '-ffunction-sections','-fdata-sections','-Wl,--gc-sections',
        '-Wl,-T,firmware/rtos/link.ld','-Ifirmware/rtos','-Ifirmware',
        f'-I{kernel}/include',f'-I{port}',f'-I{ext}',
        'firmware/start.S','-DRESTORE_DATA','firmware/sdk.c','firmware/rtos/string.c',
        'firmware/rtos/app.c',kernel/'tasks.c',kernel/'queue.c',kernel/'list.c',
        port/'port.c',port/'portASM.S','-o','build/demo.elf'],check=True)
sp.run([zig,'objcopy','-O','binary','build/demo.elf','build/demo.bin'],check=True)
data = Path('build/demo.bin').read_bytes()
assert 0 < len(data) <= 32768
print('FreeRTOS V11.1.0',len(data),'bytes per hart')
data = data.ljust(32768,b'\0')
Path('build/demo.hex').write_text(''.join(data[i:i+4][::-1].hex()+'\n' for i in range(0,len(data),4)))
