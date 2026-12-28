"""MC08 packages and the one-time FPGA initialization image."""
from pathlib import Path
import struct
import zlib

def package(data):
    if not (4 <= len(data) <= 0x6000 and len(data)%4==0 and data[:4]==struct.pack('<I',0x8137)):
        raise ValueError('Expected aligned MiliCore app at 0x1000, maximum 24 KiB')
    return struct.pack('<4sII',b'MC08',len(data),zlib.crc32(data))+data

def ddr_package(data):
    if not (4 <= len(data) <= 0xfff00 and len(data)%4==0):
        raise ValueError('Expected 4-byte aligned DDR image, maximum 1 MiB minus 256 bytes')
    return struct.pack('<4sII',b'MC12',len(data),zlib.crc32(data))+data

def write_package(name,ddr=False):
    data=Path(f'build/{name}.bin').read_bytes()
    Path(f'build/{name}.mci').write_bytes(ddr_package(data) if ddr else package(data))
    print(f'build/{name}.mci: {len(data)} bytes, CRC32={zlib.crc32(data):08x}')

def combine(name='app',output='build/demo.hex',compact=False):
    boot=Path('build/compact_boot.bin' if compact else 'build/boot.bin').read_bytes()
    assert 0<len(boot)<=0xe00
    app=Path(f'build/{name}.bin').read_bytes()
    image=boot.ljust(0xff8,b'\0')+package(app)[4:]
    if compact and len(app)>8192:
        raise ValueError('Compact embedded image exceeds 8 KiB')
    data=image.ljust(16384 if compact else 32768,b'\0')
    Path(output).write_text(''.join(data[i:i+4][::-1].hex()+'\n' for i in range(0,len(data),4)))
    print(f'Bootloader {len(boot)} bytes + {name} -> {output}')
