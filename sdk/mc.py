"""MiliCore-S1 application builder. Paths are relative to the calling project."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess as sp
import sys

SDK = Path(__file__).resolve().parent
ROOT = SDK.parent
FW = ROOT / 'firmware'
TOOLS = ROOT / 'build/tools'
ZIG = TOOLS / 'ziglang/zig.exe'
KERNEL = SDK/'kernel' if (SDK/'kernel/LICENSE.md').exists() else ROOT/'build/freertos'
REV = 'dbf70559b27d39c1fdb68dfb9a32140b6a6777a0'
sys.path.insert(0, str(ROOT / 'scripts'))
from images import ddr_package


def run(*args, **kw):
    sp.run(args, check=True, **kw)


def setup():
    wheels=ROOT/'build/wheels'
    offline=['--no-index','--find-links',str(wheels)] if wheels.exists() else []

    if not ZIG.exists():
        run(sys.executable, '-m', 'pip', 'install', *offline, '--target', TOOLS, 'ziglang==0.13.0', '--no-deps')
    if not KERNEL.exists():
        run('git', 'clone', '--depth', '1', '--branch', 'V11.1.0',
            'https://github.com/FreeRTOS/FreeRTOS-Kernel.git', KERNEL)
    if (KERNEL / '.git').exists():
        if sp.check_output(['git','rev-parse','HEAD'],cwd=KERNEL,text=True).strip()!=REV:
            raise ValueError('Unexpected kernel revision')
    try:
        import serial.tools.list_ports
    except ImportError:
        run(sys.executable, '-m', 'pip', 'install', *offline, '--target', TOOLS, 'pyserial==3.5')
    run(ZIG,'version')


def create(dest, template):
    if template in ('hello','pulse','colors','counter'):
        shutil.copytree(SDK/'examples'/template,dest,ignore=shutil.ignore_patterns('out'))
        return
    if dest.exists():
        raise ValueError('Destination already exists')
    shutil.copytree(SDK/'examples'/template, dest, ignore=shutil.ignore_patterns('out','.vscode'))
    (dest/'.gitignore').write_text('out/\n')
    (dest/'.vscode').mkdir()
    configs = json.loads((ROOT/'.vscode/launch.json').read_text())['configurations']
    board = configs[-1]
    board.update(name='MiliCore - attach',program='$'+'{workspaceFolder}/out/app.elf',
                 miDebuggerPath=(TOOLS/'riscv32-esp-elf-gdb/bin/riscv32-esp-elf-gdb.exe').as_posix())
    def save(name, data):
        (dest/'.vscode'/name).write_text(json.dumps(data,indent=2)+'\n')
    save('launch.json',dict(version='0.2.0',configurations=[board]))
    tasks=[]
    for name in ('build','ram','flash','monitor'):
        args=[str(SDK/'mc.py'),name]
        if name!='build':
            args.extend(['--port','$'+'{input:port}'])
        tasks.append(dict(label='MiliCore '+name,type='process',command='python',args=args,
                          group={'kind':'build','isDefault':True} if name=='build' else 'test',
                          problemMatcher='$gcc'))
    save('tasks.json',dict(version='2.0.0',tasks=tasks,inputs=[
        dict(id='port',type='promptString',description='J3 UART',default='COM4')]))
    save('c_cpp_properties.json',dict(version=4,configurations=[
        dict(name='RV32',compileCommands='$'+'{workspaceFolder}/out/compile_commands.json')]))
    print(dest)


def build(project, debug=False):
    config=json.loads((project/'milicore.json').read_text(encoding='utf-8-sig'))
    mode=config['os']
    if mode not in ('bare','freertos','module'):
        raise ValueError('os must be bare, freertos or module')
    if not ZIG.exists():
        raise ValueError('Run setup first')
    out=project/'out'
    out.mkdir(exist_ok=True)
    files=sorted(p for p in (project/'src').rglob('*') if p.suffix in ('.c','.cpp','.S'))
    if not files:
        raise ValueError('No source files in src/')
    if mode=='module':
        import apps
        return apps.build(project,debug)
    files.extend([SDK/'hal.c',FW/'sdk.c',FW/'io.c',FW/'rtos/string.c'])
    flags=['-target','riscv32-freestanding-none','-mcpu=baseline_rv32+m+a-c','-g',
           '-O1' if debug else '-Oz','-ffreestanding','-fno-stack-protector','-fno-builtin',
           '-ffunction-sections','-fdata-sections']
    includes=[project/'include',project/'src',SDK,FW,ROOT/'milios']
    linker=FW/'smp/ddr.ld'
    if mode=='freertos':
        flags+=['-DMC_FREERTOS','-DDDR_EXEC']
        includes.extend([FW/'smp',FW/'rtos',KERNEL/'include'])
        files.extend([FW/'smp/context.S',FW/'smp/port.c',FW/'smp/monitor.c',
                      KERNEL/'portable/MemMang/heap_4.c',KERNEL/'tasks.c',KERNEL/'queue.c',KERNEL/'list.c'])
    else:
        flags+=['-DRESTORE_DATA','-DSINGLE_HART']
        includes.append(FW/'rtos')
        files.append(FW/'start.S')
    flags.extend('-I'+str(i) for i in includes)
    objects=[]
    if config.get('lvgl'):
        import lvbuild
        flags+=lvbuild.prepare()
        objects=lvbuild.objects(ZIG,flags)
        files.append(ROOT/'milios/libc.c')
    if config.get('ethernet'):
        import netbuild
        flags+=netbuild.flags()+['-DMC_ETHERNET']
        objects+=netbuild.objects(ZIG,flags)
    commands=[]
    for i,src in enumerate(files):
        obj=out/f'{i}.o'
        cpp=src.suffix=='.cpp'
        args=[str(ZIG),'c++' if cpp else 'cc',*flags]
        if config.get('ethernet') and not debug and src.is_relative_to(project/'src'):
            args+=['-O2']
        if cpp:
            args+=['-std=c++17','-fno-exceptions','-fno-rtti','-nostdinc++']
        args+=['-c',str(src),'-o',str(obj)]
        commands.append(dict(directory=str(project),file=str(src),arguments=args))
        run(*args,cwd=project)
        objects.append(obj)
    (out/'compile_commands.json').write_text(json.dumps(commands,indent=2))
    run(ZIG,'cc',*flags[:3],'-nostdlib','-Wl,--gc-sections','-Wl,-T,'+str(linker),
        *objects,'-o',out/'app.elf',cwd=project)
    run(ZIG,'objcopy','-O','binary',out/'app.elf',out/'app.bin')
    data=(out/'app.bin').read_bytes()
    image=out/'app.mci'
    image.write_bytes(ddr_package(data))
    print(f'{mode} {len(data)} / 1048320 bytes -> {image}', flush=True)
    return image


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    sub=parser.add_subparsers(dest='cmd',required=True)
    for name in ('setup','ports','new','build','ram','flash','monitor','debug'):
        p=sub.add_parser(name)
        if name=='new':
            p.add_argument('path',type=Path)
            p.add_argument('-t','--template',choices=['blink','cpp','loopback','smp','shell','hello','pulse','colors','counter','desktop','vnc'],default='blink')
        if name in ('ram','flash','build'):
            p.add_argument('path',type=Path,nargs='?',default=Path.cwd())
            p.add_argument('--debug',action='store_true')
        if name in ('ram','flash','monitor'):
            p.add_argument('--port',required=True)
        if name in ('ram','flash'):
            p.add_argument('--manual',action='store_true')
    a=parser.parse_args()
    sys.path.insert(0,str(TOOLS))
    os.environ['PYTHONPATH']=str(TOOLS)
    if a.cmd=='setup':
        setup()
    elif a.cmd=='new':
        create(a.path.resolve(),a.template)
    elif a.cmd=='ports':
        from serial.tools.list_ports import comports
        for port in comports():
            print(port.device,port.description)
    elif a.cmd=='monitor':
        run(sys.executable,'-m','serial.tools.miniterm',a.port,'115200','--raw')
    elif a.cmd=='debug':
        run(sys.executable,ROOT/'scripts/gdb_server.py')
    else:
        image=build(a.path.resolve(),a.debug)
        if a.cmd!='build' and image.suffix=='.mxe':
            parser.error('Use sdk/apps.py put to install MX01 on the resident shell')
        if a.cmd!='build':
            flags=['--ram'] if a.cmd=='ram' else []
            if a.manual:
                flags.append('--manual')
            run(sys.executable,ROOT/'scripts/upload.py','--port',a.port,'--image',image,*flags)


if __name__=='__main__':
    try:
        main()
    except (ValueError,KeyError,OSError,sp.CalledProcessError) as exc:
        sys.exit(str(exc))
