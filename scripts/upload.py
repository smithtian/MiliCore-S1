"""Compile and download an MC08 application without Vivado."""
import argparse
from pathlib import Path
import subprocess
import sys
import time

from images import package

ROOT=Path(__file__).resolve().parents[1]

def expect(port,reply,timeout=3):
    deadline=time.monotonic()+timeout
    line=bytearray()
    while time.monotonic()<deadline:
        ch=port.read(1)
        if not ch:
            continue
        if ch!=b'\n':
            line.extend(ch)
            continue
        raw=bytes(line).strip()
        line.clear()
        if raw.endswith(reply):
            print(reply.decode(),flush=True)
            return
        if raw.startswith(b'MC08 ERR'):
            raise RuntimeError(raw.decode(errors='replace'))
    raise TimeoutError('No '+reply.decode()+' reply. Check the v0.9 bitstream and COM port; retry with --manual and press KEY1.')

def enter(port,manual):
    port.reset_input_buffer()
    if manual:
        print('Press KEY1 now (15 s).',flush=True)
    else:
        port.write(b'!')
    expect(port,b'MC08 READY',15 if manual else 3)

def upload(port,image,persist=False):
    port.write(b'P' if persist else b'U')
    expect(port,b'MC08 HEADER')
    port.write(image[:12])
    expect(port,b'MC08 DATA')
    if port.write(image[12:])!=len(image)-12:
        raise IOError('Short serial write')
    if persist:
        expect(port,b'MC09 SAVED',15)
    expect(port,b'MC08 OK',6)
    print('Verified on all four harts. '+('Saved to Flash.' if persist else 'Temporary BRAM boot.'),flush=True)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port',required=True,help='J3, e.g. COM4')
    group=parser.add_mutually_exclusive_group()
    group.add_argument('--image',type=Path,help='Use an existing .mci file instead of compiling FreeRTOS')
    group.add_argument('--amp',action='store_true',help='Build the legacy v1.0 AMP application instead of SMP')
    group.add_argument('--hello',action='store_true',help='Build the standalone UART example')
    parser.add_argument('--manual',action='store_true',help='Wait for KEY1 instead of sending !')
    parser.add_argument('--ram',action='store_true',help='Temporary boot without writing Flash')
    parser.add_argument('--monitor',action='store_true',help='Show console output until Ctrl+C')
    args=parser.parse_args()
    try:
        import serial
    except ImportError:
        sys.exit('Install pyserial: python -m pip install pyserial==3.5')
    path=args.image
    if path is None:
        cmd=['scripts/boot.py','--hello'] if args.hello else ['scripts/rtos.py']
        if not args.hello and not args.amp:
            cmd.append('--smp')
        subprocess.run([sys.executable,*cmd],cwd=ROOT,check=True)
        path=ROOT/'build'/('hello.mci' if args.hello else 'app.mci' if args.amp else 'smp.mci')
    image=path.read_bytes()
    if package(image[12:])!=image:
        raise ValueError('Invalid MC08 header, length or CRC32')
    print(f'{path.name} -> {args.port} at 115200 8N1',flush=True)
    with serial.Serial(args.port,115200,timeout=0.1,write_timeout=5) as port:
        enter(port,args.manual)
        upload(port,image,not args.ram)
        if args.monitor:
            while True:
                sys.stdout.buffer.write(port.read(port.in_waiting or 1))
                sys.stdout.buffer.flush()

if __name__=='__main__':
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(130)
    except (OSError,RuntimeError,ValueError,subprocess.CalledProcessError) as exc:
        sys.exit(f'Upload failed: {exc}')
