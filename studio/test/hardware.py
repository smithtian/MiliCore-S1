"""Manual opt-in smoke test: use only with one free RAM slot."""
import sys, subprocess as sp, pathlib, re
root=pathlib.Path(__file__).resolve().parents[2]
gdb=root/'build/tools/riscv32-esp-elf-gdb/bin/riscv32-esp-elf-gdb-no-python.exe'
p=sp.Popen([sys.executable,'-u','studio/bridge.py','debug','--project','sdk/examples/hello','--name','mctest',
    '--port','COM4','--vivado','C:/Xilinx/Vivado/2021.1/bin/vivado.bat',*sys.argv[1:]],cwd=root,stdin=sp.PIPE,stdout=sp.PIPE,text=True)
try:
    for line in p.stdout:
        print(line.strip(),flush=True)
        if line.startswith('GDB '):
            cmd=[gdb,'-nx','-batch','sdk/examples/hello/out/app.elf']
            for x in ['set remotetimeout 25','target remote 127.0.0.1:'+line.split()[1],
                      'info threads','p initial','hbreak main.c:6','continue','p initial','p count','stepi','detach']:
                cmd.extend(['-ex',x])
            r=sp.run(cmd,cwd=root,timeout=100,capture_output=True,text=True)
            print(r.stdout,r.stderr,flush=True)
            assert not r.returncode and 'Breakpoint 1,' in r.stdout and '= 43' in r.stdout
            break
    else:
        raise RuntimeError('No GDB server')
finally:
    p.stdin.close()
    print(p.stdout.read())
    assert p.wait(timeout=20)==0
