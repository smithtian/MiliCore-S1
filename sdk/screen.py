"""Save one idle MiliOS 2.7 desktop frame as a PNG, without third-party image codecs."""
import argparse
from pathlib import Path
import struct
import zlib
import apps


def chunk(kind,data):
    return struct.pack('>I',len(data))+kind+data+struct.pack('>I',zlib.crc32(kind+data))


def capture(port):
    port.write(b'screen\n')
    if apps.line(port)!='SCREEN 640 480':
        raise ValueError('Unexpected screen header')
    data=bytearray()
    while True:
        line=apps.line(port)
        if line=='OK SCREEN':
            break
        if len(line)%8:
            raise ValueError('Invalid run length')
        for i in range(0,len(line),8):
            n=int(line[i:i+4],16)
            c=int(line[i+4:i+8],16)
            if not n or len(data)+3*n>640*480*3:
                raise ValueError('Invalid frame size')
            data.extend(bytes([(c>>11)*255//31,((c>>5)&63)*255//63,(c&31)*255//31])*n)
    if len(data)!=640*480*3:
        raise ValueError('Incomplete frame')
    rows=b''.join(b'\0'+data[i:i+1920] for i in range(0,len(data),1920))
    hdr=struct.pack('>IIBBBBB',640,480,8,2,0,0,0)
    return b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',hdr)+chunk(b'IDAT',zlib.compress(rows))+chunk(b'IEND',b'')


if __name__=='__main__':
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--port',required=True)
    cli.add_argument('path',type=Path)
    args=cli.parse_args()
    with apps.connect(args.port) as connection:
        frame=capture(connection)
    args.path.write_bytes(frame)
