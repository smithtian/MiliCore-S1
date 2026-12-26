from pathlib import Path
import subprocess as sp
import sys
root = Path(__file__).resolve().parents[1]
zig = root/'build/tools/ziglang/zig.exe'
def run(*args):
    sp.run([zig,*args],cwd=root,check=True)
test = 'test' in sys.argv
name = 'test' if test else 'demo'
sources = ['verification/check.S'] if test else ['firmware/start.S','firmware/main.c','firmware/sdk.c']
run('cc','-target','riscv32-freestanding-none','-mcpu=baseline_rv32-m-a-c','-Oz','-nostdlib','-ffreestanding','-fno-stack-protector','-Wl,-T,firmware/link.ld',*sources,'-o',f'build/{name}.elf')
run('objcopy','-O','binary',f'build/{name}.elf',f'build/{name}.bin')
data = (root/f'build/{name}.bin').read_bytes()
assert 0 < len(data) <= 32768
print(name,len(data),'bytes')
data=data.ljust(32768,b'\0')
(root/f'build/{name}.hex').write_text(''.join(data[i:i+4][::-1].hex()+'\n' for i in range(0,len(data),4)))
