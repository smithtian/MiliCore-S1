"""Run after gdb_sim.ps1 -BuildOnly. No hardware required."""
from pathlib import Path
import subprocess as sp
import sys
import time

root = Path(__file__).resolve().parents[1]
build = root / 'build'
jobs = []
try:
    def spawn(name, cwd, args):
        with (build / name).open("w") as out:
            jobs.append(sp.Popen(args, cwd=cwd, stdout=out, stderr=sp.STDOUT))
    def wait_for(pattern):
        for _ in range(300):
            if any(p.poll() is not None for p in jobs):
                raise RuntimeError('Check dmi20.log and tap20.log')
            if pattern in (build / 'dmi20.log').read_text():
                return
            time.sleep(0.1)
        raise TimeoutError(pattern)
    spawn('dmi20.log', root, [sys.executable,'scripts/dmi.py'])
    wait_for(':3334')
    spawn('tap20.log', build/'gdb_sim', ['C:/Xilinx/Vivado/2021.1/bin/xsim.bat',
           'gdb_target','-tclbatch','../../verification/gdb_sim.tcl'])
    wait_for(':9824')
    with (build/'ocd20.log').open('w') as f:
        sp.run([build/'tools/openocd-esp32/bin/openocd.exe','-f','scripts/openocd.cfg',
                '-c','echo [targets]; echo [reg pc]; set w [read_memory 0x40000000 32 1]; echo [format {DDR %08x} $w]; shutdown'],cwd=root,
               stdout=f,stderr=sp.STDOUT,check=True,timeout=90)
    result=(build/'ocd20.log').read_text()
    if result.count('Examination succeed')!=4 or 'DDR 00008137' not in result:
        raise RuntimeError('Check ocd20.log')
    print('PASS OpenOCD four harts and DDR')
    for job in jobs:
        if job.wait(15):
            raise RuntimeError('transport failed')
finally:
    for job in jobs:
        if job.poll() is None:
            job.terminate()
