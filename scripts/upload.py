"""Compile and download an MC08 (BRAM) or MC12 (DDR) application without Vivado."""
import argparse
from pathlib import Path
import subprocess
import sys
import time

from images import package, ddr_package

ROOT=Path(__file__).resolve().parents[1]

sys.path.insert(0,str(ROOT/'build/tools'))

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
        if raw.startswith((b'MC08 ERR',b'MC12 ERR')):
            raise RuntimeError(raw.decode(errors='replace'))
    raise TimeoutError('No '+reply.decode()+' reply. Check the bootloader version and COM port; retry with --manual and press KEY1.')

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

def upload_ddr(port,image,persist):
    expect(port,b'MC12 READY',10)
    port.write(b'P' if persist else b'U')
    expect(port,b'MC12 HEADER')
    port.write(image[:12])
    expect(port,b'MC12 DATA')
    print(f'Transferring {len(image)-12} bytes to DDR...',flush=True)
    if port.write(image[12:])!=len(image)-12:
        raise IOError('Short serial write')
    if persist:
        expect(port,b'MC12 SAVED',180)
    expect(port,b'MC12 OK',15)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port',required=True,help='J3, e.g. COM4')
    group=parser.add_mutually_exclusive_group()
    group.add_argument('--image',type=Path,help='Use an existing .mci file instead of compiling FreeRTOS')
    group.add_argument('--stage2',action='store_true',help='Install the MC12 loader in a legacy slot; requires v1.2 hardware')
    group.add_argument('--ddr',action='store_true',help='Build SMP for DDR (default); requires the installed MC12 loader')
    group.add_argument('--bram',action='store_true',help='Build v1.1 SMP in a legacy slot (replaces the active loader on next boot)')
    parser.add_argument('--embedded',action='store_true',help='Select the embedded MC12 loader (RAM only)')
    parser.add_argument('--bootstrap',action='store_true',help='Temporarily load stage 2 first (DDR RAM trials only)')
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
        if args.hello or args.stage2:
            name='hello' if args.hello else 'stage2'
            cmd=['scripts/boot.py','--'+name]
        else:
            name='app' if args.amp else 'smp' if args.bram else 'ddr_app'
            cmd=['scripts/rtos.py']+([] if args.amp else ['--smp' if args.bram else '--ddr'])
        subprocess.run([sys.executable,*cmd],cwd=ROOT,check=True)
        path=ROOT/'build'/(name+'.mci')
    image=path.read_bytes()
    ddr=image[:4]==b'MC12'
    if (ddr_package if ddr else package)(image[12:])!=image:
        raise ValueError('Invalid application header, length or CRC32')
    if args.embedded and (not ddr or not args.ram or args.bootstrap):
        parser.error('--embedded needs an MC12 image and --ram without --bootstrap')
    if args.bootstrap:
        if not (ddr and args.ram):
            parser.error('--bootstrap requires --ram and an MC12 application')
        subprocess.run([sys.executable,'scripts/boot.py','--stage2'],cwd=ROOT,check=True)
        loader=(ROOT/'build/stage2.mci').read_bytes()
    print(f'{path.name} -> {args.port} at 115200 8N1',flush=True)
    with serial.Serial(args.port,115200,timeout=0.1,write_timeout=5+len(image)/10000) as port:
        enter(port,args.manual)
        if args.embedded:
            time.sleep(.35)
            port.write(b'G')
            expect(port,b'MC08 OK',6)
        if args.bootstrap:
            upload(port,loader)
        if ddr:
            upload_ddr(port,image,not args.ram)
        else:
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
