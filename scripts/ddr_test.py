"""Overwrite all volatile DDR3 with an address pattern, then restore FreeRTOS in BRAM."""
import argparse
import subprocess
import sys
import time
import serial
from images import package
from upload import ROOT,enter,expect,upload

def image(name):
    blob=(ROOT/'build'/f'{name}.mci').read_bytes()
    if package(blob[12:])!=blob:
        raise ValueError(f'Invalid package: {name}')
    return blob

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port',required=True)
    parser.add_argument('--manual',action='store_true')
    args=parser.parse_args()
    for command in (['scripts/boot.py','--ddr-test'],['scripts/rtos.py']):
        subprocess.run([sys.executable,*command],cwd=ROOT,check=True)
    test,app=image('ddr_test'),image('app')
    with serial.Serial(args.port,115200,timeout=0.5,write_timeout=5) as port:
        enter(port,args.manual)
        upload(port,test)
        start=time.monotonic()
        written=False
        while time.monotonic()-start<260:
            line=port.readline().decode('ascii',errors='replace').strip()
            if not line:
                continue
            print(f'{time.monotonic()-start:7.2f}s {line}',flush=True)
            if 'FAIL' in line:
                raise RuntimeError(line)
            if line=='PASS write 67108864 words':
                written=True
            if line=='PASS DDR3 256MiB harts=4 words=67108864' and written:
                break
        else:
            raise TimeoutError('DDR3 test did not complete')
        enter(port,False)
        upload(port,app)
        expect(port,b'DDR3 READY 256MiB history=1MiB')
        expect(port,b'PASS FreeRTOS AMP=4 preempt=4 queue=OK')
        port.write(b'd')
        line=port.readline().strip()
        if not line.startswith(b'DDR status=1 active=1 jobs='):
            raise RuntimeError(line)
        print(line.decode())

if __name__=='__main__':
    main()
