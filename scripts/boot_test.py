"""Destructive to runtime only: exercise the v0.9 loader and restore FreeRTOS."""
import argparse
import struct
import serial
from upload import ROOT,enter,expect,upload
from images import package

def image(name):
    blob=(ROOT/'build'/f'{name}.mci').read_bytes()
    if package(blob[12:])!=blob:
        raise ValueError(f'Invalid package: {name}')
    return blob

def exercise(port,hello,app):
    enter(port,False)
    upload(port,hello)
    expect(port,b'MiliCore v0.9 UART Hello!')
    port.write(b'?')
    expect(port,b'Hello, MiliCore!')
    enter(port,False)
    for kind in ('size','crc','timeout'):
        port.write(b'U')
        expect(port,b'MC08 HEADER')
        if kind=='size':
            port.write(struct.pack('<4sII',b'MC08',0x6004,0))
            expect(port,b'MC08 ERR HEADER')
        else:
            port.write(app[:12])
            expect(port,b'MC08 DATA')
            if kind=='crc':
                port.write(app[12:-1]+bytes([app[-1]^1]))
                expect(port,b'MC08 ERR CRC')
            else:
                port.write(app[12:60])
                expect(port,b'MC08 ERR RX')
        expect(port,b'MC08 READY')
    port.write(b'G')
    expect(port,b'MC08 OK')
    expect(port,b'MiliCore v0.9 UART Hello!')
    print('PASS previous image survived oversized, corrupt and interrupted transfers')
    enter(port,False)
    upload(port,app)
    expect(port,b'MiliCore-S1 v1.0 FreeRTOS V11.1.0 WDT=1')
    expect(port,b'DDR3 READY 256MiB history=1MiB')
    expect(port,b'PASS FreeRTOS AMP=4 preempt=4 queue=OK')
    print('PASS UART application replacement and four-hart restart')

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port',required=True)
    args=parser.parse_args()
    with serial.Serial(args.port,115200,timeout=0.1,write_timeout=5) as port:
        exercise(port,image('hello'),image('app'))
