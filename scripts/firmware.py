from pathlib import Path
import subprocess as sp
import sys
root = Path(__file__).resolve().parents[1]
zig = root/'build/tools/ziglang/zig.exe'
def run(*args):
    sp.run([zig,*args],cwd=root,check=True)
test = 'test' in sys.argv
name = 'test' if test else 'classic'
sources = ['verification/check.S'] if test else ['firmware/start.S','firmware/main.c','firmware/sdk.c','firmware/io.c']
if not test:
    revision='96a71e474305e2ba177bcc5427a46f5429582bc8'
    cm=root/'build/coremark'
    if not cm.exists():
        sp.run(['git','clone','--no-checkout','https://github.com/eembc/coremark.git',cm],check=True)
        sp.run(['git','checkout','--detach',revision],cwd=cm,check=True)
    if sp.check_output(['git','rev-parse','HEAD'],cwd=cm,text=True).strip()!=revision:
        raise RuntimeError('Unexpected CoreMark revision in build/coremark')
    sp.run(['git','diff','--exit-code','HEAD','--','core*.c','coremark.h'],cwd=cm,check=True)
    sources+=['-Ifirmware','-Ibuild/coremark','firmware/port.c']
    sources+=['build/coremark/core_'+f+'.c' for f in ['main','list_join','matrix','state','util']]
run('cc','-target','riscv32-freestanding-none','-mcpu=baseline_rv32+m+a-c','-O2','-nostdlib','-ffreestanding','-fno-stack-protector','-Wl,-T,firmware/link.ld',*sources,'-o',f'build/{name}.elf')
run('objcopy','-O','binary',f'build/{name}.elf',f'build/{name}.bin')
data = (root/f'build/{name}.bin').read_bytes()
assert 0 < len(data) <= 32768
print(name,len(data),'bytes')
data=data.ljust(32768,b'\0')
(root/f'build/{name}.hex').write_text(''.join(data[i:i+4][::-1].hex()+'\n' for i in range(0,len(data),4)))
