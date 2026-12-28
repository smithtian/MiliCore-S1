"""Compare four-hart DDR cycles on v1.2+ with a saved SMP application.
Temporarily boots from BRAM, overwrites test regions in volatile DDR and
uses the watchdog to restore the saved application after each sample.
"""
import argparse
import re
import statistics
import subprocess
import sys

import serial
from images import package
from upload import ROOT, enter, expect, upload

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port',required=True)
    parser.add_argument('--samples',type=int,default=3)
    args=parser.parse_args()
    if args.samples<1:
        parser.error('At least one sample required')
    subprocess.run([sys.executable,'scripts/boot.py','--ddr-bench'],cwd=ROOT,check=True)
    image=(ROOT/'build/ddr_bench.mci').read_bytes()
    if package(image[12:])!=image:
        raise ValueError('Corrupt BRAM benchmark')
    rows=[]
    with serial.Serial(args.port,115200,timeout=.15,write_timeout=5) as port:
        for _ in range(args.samples):
            enter(port,False)
            upload(port,image)
            port.timeout=3
            line=port.readline().strip()
            port.timeout=.15
            print(line.decode(errors='replace'),flush=True)
            match=re.fullmatch(rb'PASS BENCH cold=(\d+) warm=(\d+) write=(\d+) read=(\d+)',line)
            if not match:
                raise RuntimeError('Benchmark failed')
            rows.append(list(map(int,match.groups())))
            expect(port,b'MC08 READY',7)
            expect(port,b'PASS SMP cores=4 workers=20 migration=15 queue=OK mutex=OK preempt=4',90)
    print('Median cycles (cold, warm, write, read):',*[statistics.median(col) for col in zip(*rows)])

if __name__=='__main__':
    main()
