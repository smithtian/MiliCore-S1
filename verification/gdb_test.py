"""Run after gdb_sim.ps1 -BuildOnly. No hardware required."""
from pathlib import Path
import subprocess as sp
import sys
import time

root = Path(__file__).resolve().parents[1]
build = root / 'build'
gdb = build / 'tools/riscv32-esp-elf-gdb/bin/riscv32-esp-elf-gdb.exe'
interactive = '--ide' in sys.argv
if interactive:
    print('Starting MiliCore simulator', flush=True)
    sp.run(['powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-File',
            'scripts/gdb_sim.ps1','-BuildOnly'], cwd=root, check=True)
else:
    cmd = build / 'check16.gdb'
    cmd.write_text("""set pagination off
set confirm off
set remotetimeout 15
target remote 127.0.0.1:3333
info threads
thread 2
set $t0=99
thread 1
if $t0 != 0
  quit 1
end
hbreak main
hbreak firmware/boot/ddr_hello.c:10
continue
bt
info line
delete breakpoints
set $oldpc=$pc
stepi
if $oldpc == $pc
  quit 1
end
print/x initialized
if initialized != 0x12345678
  quit 1
end
set variable initialized=0xaabbccdd
set {unsigned char}0x10000001=0x42
if initialized != 0xaabb42dd
  quit 1
end
set variable initialized=0x12345678
step
info line
printf "PASS GDB RV32 live RTL\\n"
detach
""")
jobs = []
try:
    def spawn(name, cwd, args):
        with (build / name).open("w") as out:
            jobs.append(sp.Popen(args, cwd=cwd, stdout=out, stderr=sp.STDOUT))
    def wait_for(pattern):
        for _ in range(300):
            if any(p.poll() is not None for p in jobs):
                raise RuntimeError('Check link16.log and xsim16.log')
            if pattern in (build / 'link16.log').read_text():
                return
            time.sleep(0.1)
        raise TimeoutError(pattern)
    spawn('link16.log', root, [sys.executable,'scripts/gdb_server.py','--verbose'])
    wait_for(':3334')
    spawn('xsim16.log', build/'gdb_sim', ['C:/Xilinx/Vivado/2021.1/bin/xsim.bat',
           'gdb_target','-tclbatch','../../verification/gdb_sim.tcl'])
    wait_for(':3333')
    if interactive:
        print('MiliCore GDB ready', flush=True)
        jobs[0].wait()
    else:
        sp.run([gdb,'-nx','-batch','build/ddr_hello.elf','-x',cmd], cwd=root,
           timeout=240,check=True)
    for job in jobs:
        if job.wait(15):
            raise RuntimeError('transport failed')
finally:
    for job in jobs:
        if job.poll() is None:
            job.terminate()
