"""MX01 developer tools. RAM upload by default. Only save and forget change the application store."""
import argparse
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess as sp
import sys
import time
import zlib

SDK=Path(__file__).resolve().parent
TOOLS=SDK.parent/'build/tools'
sys.path.insert(0,str(TOOLS))
ZIG=TOOLS/'ziglang/zig.exe'


def setup():
    wheels=TOOLS.parent/'wheels'
    offline=['--no-index','--find-links',str(wheels)] if wheels.is_dir() else []
    for test,package in [(ZIG,'ziglang==0.13.0'),(TOOLS/'serial/__init__.py','pyserial==3.5')]:
        if not test.exists():
            sp.run([sys.executable,'-m','pip','install',*offline,'--no-deps','--target',TOOLS,package],check=True)
    sp.run([ZIG,'version'],check=True)


def pack(data):
    if not 0<len(data)<=65536 or len(data)%4:
        raise ValueError('MX01 requires 4-byte aligned code up to 64 KiB')
    return struct.pack('<4sII',b'MX01',len(data),zlib.crc32(data))+data


def build(project, debug=False):
    project=Path(project).resolve()
    if json.loads((project/'milicore.json').read_text(encoding='utf-8-sig'))['os']!='module':
        raise ValueError('Expected an MX01 project')
    src=sorted(p for p in (project/'src').rglob('*') if p.suffix in ('.c','.S'))
    if not src or any((project/'src').rglob('*.cpp')):
        raise ValueError('MX01 SDK expects C sources under src/')
    out=project/'out'
    out.mkdir(exist_ok=True)
    args=[ZIG,'cc','-target','riscv32-freestanding-none','-mcpu=baseline_rv32+m+a-c',
          '-msmall-data-limit=0','-O1' if debug else '-Oz','-g','-ffreestanding',
          '-fno-stack-protector','-fno-builtin','-ffunction-sections','-fdata-sections',
          '-I'+str(SDK),'-I'+str(project/'include'),'-I'+str(project/'src')]
    objects=[]
    commands=[]
    for i,path in enumerate([*src,SDK/'module.c']):
        obj=out/f'{i}.o'
        cmd=[str(a) for a in [*args,'-c',path,'-o',obj]]
        commands.append(dict(directory=str(project),file=str(path),arguments=cmd))
        sp.run(cmd,cwd=project,check=True)
        objects.append(obj)
    (out/'compile_commands.json').write_text(json.dumps(commands,indent=2))
    sp.run([*args[:5],'-nostdlib','-Wl,--gc-sections','-Wl,-T,'+str(SDK/'module.ld'),
            *objects,'-o',out/'app.elf'],cwd=project,check=True)
    sp.run([ZIG,'objcopy','-O','binary',out/'app.elf',out/'app.bin'],check=True)
    path=out/'app.mxe'
    data=(out/'app.bin').read_bytes()
    image=pack(data+b'\0'*(-len(data)%4))
    path.write_bytes(image)
    print(f'MX01 {len(image)-12} bytes -> {path}',flush=True)
    return path


def read_image(path):
    with Path(path).open('rb') as f:
        image=f.read(65549)
    if image[:4]!=b'MX01' or image!=pack(image[12:]):
        raise ValueError('Invalid MX01 image or CRC')
    return image


def line(port,seconds=20):
    deadline=time.monotonic()+seconds
    while time.monotonic()<deadline:
        data=port.readline(512)
        if not data:
            continue
        msg=data.decode('utf8','replace').strip()
        if msg.startswith('ERR '):
            raise RuntimeError(msg)
        if msg:
            return msg
    raise TimeoutError('No response. Is the resident MX01 shell running?')


def request(port,action,name='',image=None,emit=print):
    if action not in ('ls','start','deskfiles','settings','about','files','save','forget','status','vnc','home','bars','run','rm','stop','put'):
        raise ValueError('Invalid command')
    if action in ('run','rm','put','save','forget'):
        if not re.fullmatch('[a-zA-Z0-9_-]{1,15}',name):
            raise ValueError('Use 1-15 letters, digits, _ or -')
    elif action=='vnc':
        if name not in ('','on','off','phy'):
            raise ValueError('Invalid VNC option')
    elif name:
        raise ValueError('Unexpected argument')
    if action=='put' and (not image or image!=pack(image[12:])):
        raise ValueError('Invalid MX01 image')
    port.write((action+(' '+name if name else '')+'\n').encode('ascii'))
    if action=='put':
        while True:
            reply=line(port)
            if reply=='MX HEADER':
                break
            if not reply.startswith(('APP ','EXIT ')):
                raise RuntimeError(reply)
        port.write(image[:12])
        for pos in range(12,len(image),16):
            token=port.read(1)
            if token!=b'+':
                raise RuntimeError('Missing block acknowledgement: '+repr(token+port.readline(100)))
            chunk=image[pos:pos+16]
            if port.write(chunk)!=len(chunk):
                raise IOError('Short serial write')
    deadline=time.monotonic()+(60 if action in ('save','forget') else 20)
    while True:
        reply=line(port,deadline-time.monotonic())
        emit(reply)
        if reply.split()[:2]==['OK',action.upper()]:
            return


def connect(device):
    import serial
    return serial.Serial(device,115200,timeout=1,write_timeout=3)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    sub=parser.add_subparsers(dest='cmd',required=True)
    for action in ('setup','new','build','ports','ls','start','deskfiles','settings','about','files','save','forget','status','vnc','home','bars','put','run','stop','rm','console'):
        p=sub.add_parser(action)
        if action in ('new','build'):
            p.add_argument('project',type=Path)
        if action=='vnc':
            p.add_argument('name',nargs='?',default='',choices=['','on','off','phy'])
        if action=='new':
            p.add_argument('-t',choices=['hello','pulse','colors','counter'],default='hello')
        if action not in ('setup','new','build','ports'):
            p.add_argument('--port',required=True)
        if action in ('put','run','rm','save','forget'):
            p.add_argument('name')
        if action=='put':
            p.add_argument('image',type=Path)
    a=parser.parse_args()
    if a.cmd=='setup':
        setup()
    elif a.cmd=='new':
        shutil.copytree(SDK/'examples'/a.t,a.project,ignore=shutil.ignore_patterns('out'))
    elif a.cmd=='build':
        build(a.project)
    elif a.cmd=='ports':
        from serial.tools.list_ports import comports
        for port in comports():
            print(port.device,port.description)
    elif a.cmd=='console':
        from serial.tools import miniterm
        sys.argv=['miniterm',a.port,'115200','--raw','--echo','--eol','LF']
        miniterm.main()
    else:
        image=read_image(a.image) if a.cmd=='put' else None
        with connect(a.port) as port:
            request(port,a.cmd,getattr(a,'name',''),image)
            if a.cmd in ('run','stop'):
                while data:=port.readline(512):
                    print(data.decode('utf8','replace').rstrip())
                    if data.startswith(b'EXIT '):
                        break


if __name__=='__main__':
    try:
        main()
    except (ValueError,KeyError,OSError,RuntimeError,sp.CalledProcessError) as e:
        sys.exit(str(e))
