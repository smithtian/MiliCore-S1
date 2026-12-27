"""Read-only SMP progress check. Optional --restart resets the running application."""
import argparse
import re
import time

import serial
from upload import expect

REPORT = re.compile(rb'round=(\d+) tick=(\d+) mask=15 jobs=(\d+),(\d+),(\d+),(\d+) '
                    rb'ipi=(\d+),(\d+),(\d+),(\d+) stack=(\d+)')

def check(port, samples):
    previous = None
    for _ in range(samples):
        line = port.readline().strip()
        print(line.decode(errors='replace'),flush=True)
        match = REPORT.fullmatch(line)
        if not match:
            raise RuntimeError('Expected an SMP report')
        row = list(map(int,match.groups()))
        n,tick = row[:2]
        if sum(row[2:6]) != 20*n or min(row[2:10]) < 1 or row[10]<64:
            raise RuntimeError('Missing work, IPI or stack margin')
        if previous:
            delta = n-previous[0]
            if delta!=(21 if previous[0]==4 else 25) or abs(tick-previous[1]-40*delta)>25:
                raise RuntimeError('Lost report, reset or incorrect tick rate')
            if any(row[i]<=previous[i] for i in range(2,10)):
                raise RuntimeError('Stalled core')
        previous = row
    port.write(b'd')
    line = port.readline().strip()
    print(line.decode(),flush=True)
    if not re.fullmatch(rb'DDR status=1 heapFree=[1-9]\d*',line):
        raise RuntimeError('DDR or heap error')
    print(f'PASS SMP {samples} reports, {20*n} jobs since boot, 4 active cores',flush=True)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port',required=True)
    parser.add_argument('--samples',type=int,default=5)
    parser.add_argument('--restart',action='store_true',help='Watchdog reset and verify persistent SMP boot')
    parser.add_argument('--ddr',action='store_true',help='Expect a v1.2 MC12 boot on --restart')
    parser.add_argument('--probe',action='store_true',help='Require four PCs beyond the 64 KiB sweep on --restart')
    args=parser.parse_args()
    if args.probe and not (args.restart and args.ddr):
        parser.error('--probe needs --ddr --restart')
    if args.samples<2:
        parser.error('At least two samples required')
    with serial.Serial(args.port,115200,timeout=2,write_timeout=1) as port:
        if args.restart:
            port.write(b'w')
            expect(port,b'MC08 READY')
            slot=port.readline().strip()
            if slot not in (b'MC09 A',b'MC09 B'):
                raise RuntimeError(slot)
            print(slot.decode())
            expect(port,b'MC08 OK')
            if args.ddr:
                expect(port,b'MC12 READY')
                expect(port,b'MC12 OK',90)
                expect(port,b'MiliCore-S1 v1.2 DDR FreeRTOS V11.1.0 SMP WDT=1')
                pcs=port.readline().strip()
                print(pcs.decode())
                if not re.fullmatch(rb'DDR EXEC pc=[0-9a-fA-F]+(,[0-9a-fA-F]+){3}',pcs):
                    raise RuntimeError('Missing DDR PC report')
                low=0x40010000 if args.probe else 0x40000000
                if not all(low<=int(pc,16)<0x400fff00 for pc in pcs.split(b'=')[1].split(b',')):
                    raise RuntimeError('Unexpected execution address')
            else:
                expect(port,b'MiliCore-S1 v1.1 FreeRTOS V11.1.0 SMP WDT=1')
            expect(port,b'PASS SMP cores=4 workers=20 migration=15 queue=OK mutex=OK preempt=4')
        # Discard a partial/initial line, then sample at one-second intervals.
        port.readline()
        check(port,args.samples)

if __name__=='__main__':
    main()
