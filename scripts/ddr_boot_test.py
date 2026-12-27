"""Nonpersistent MC12 negative and boundary tests on a v1.2 board."""
import argparse
import struct
import subprocess
import sys

import serial
from images import ddr_package
from upload import ROOT, enter, expect, upload, upload_ddr

LIMIT=0xfff00

def jump(delta):
    # RV32 JAL x0, signed 21-bit byte displacement.
    if delta%4 or not -(1<<20)<=delta<(1<<20):
        raise ValueError('jump out of range')
    return struct.pack('<I',0x6f | ((delta>>20)&1)<<31 |
                       ((delta>>1)&1023)<<21 | ((delta>>11)&1)<<20 |
                       ((delta>>12)&255)<<12)

def boundary_image(app):
    # Redirect _start through the last two words of the largest legal image.
    # Execute the original lui sp,8 there and return to _start+4.
    if app[:4]!=struct.pack('<I',0x8137) or len(app)>LIMIT-8:
        raise ValueError('Unexpected startup code')
    end=LIMIT-8
    data=(jump(end)+app[4:]).ljust(end,b'\xa5')+app[:4]+jump(-end)
    return ddr_package(data)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port',required=True)
    args=parser.parse_args()
    for cmd in (['scripts/boot.py','--stage2'],['scripts/rtos.py','--ddr','--probe']):
        subprocess.run([sys.executable,*cmd],cwd=ROOT,check=True)
    image=boundary_image((ROOT/'build/ddr_probe.bin').read_bytes())
    with serial.Serial(args.port,115200,timeout=.15,write_timeout=125) as port:
        enter(port,False)
        upload(port,(ROOT/'build/stage2.mci').read_bytes())
        for n in (0,5,LIMIT+4):
            expect(port,b'MC12 READY')
            port.write(b'U')
            expect(port,b'MC12 HEADER')
            port.write(struct.pack('<4sII',b'MC12',n,0))
            expect(port,b'MC12 ERR HEADER')
        expect(port,b'MC12 READY')
        port.write(b'U')
        expect(port,b'MC12 HEADER')
        port.write(struct.pack('<4sII',b'MC12',4,0))
        expect(port,b'MC12 DATA')
        port.write(bytes(4))
        expect(port,b'MC12 ERR CRC')
        upload_ddr(port,image,False)
        expect(port,b'PASS SMP cores=4 workers=20 migration=15 queue=OK mutex=OK preempt=4',6)
        print('PASS MC12 invalid sizes, CRC retry, 1048320 bytes and final-word execution')

if __name__=='__main__':
    main()
