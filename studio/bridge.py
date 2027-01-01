"""MiliOS Studio. Only MX01 modules, no flash or FPGA programming."""
import argparse
import contextlib
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import sys
import threading
import time

ROOT = Path(__file__).resolve().parents[1]
if len(sys.argv)>2 and sys.argv[1]=='--kit':
    ROOT=Path(sys.argv[2]).resolve()
    del sys.argv[1:3]
sys.path[:0] = [str(ROOT/'sdk'), str(ROOT/'scripts')]
import apps
import gdb_server as rsp
from symbol import resolve


def query(port, action, name='', image=None):
    lines = []
    def emit(line):
        print(line, flush=True)
        lines.append(line)
    apps.request(port, action, name, image, emit)
    return lines


def snapshot(port):
    current = query(port, 'status')[-1].split()[2]
    files = {l.split()[1]: l.split()[3] for l in query(port,'ls') if l.startswith('FILE ')}
    print('BOARD '+json.dumps(dict(current=current,files=files)), flush=True)
    return current,files


def listener():
    server=socket.create_server(('127.0.0.1',0))
    server.settimeout(.3)
    return server


def wait_peer(server, process, cancelled):
    end=time.monotonic()+60
    while not cancelled.is_set() and time.monotonic()<end:
        if process.poll() is not None:
            raise RuntimeError('Vivado exited. See '+str(ROOT/'build/studio-vivado.log'))
        try:
            conn,_=server.accept()
        except socket.timeout:
            continue
        conn.setsockopt(socket.IPPROTO_TCP,socket.TCP_NODELAY,1)
        return conn
    raise RuntimeError('Debug connection cancelled or timed out')


def debug(args,port):
    pc=int(resolve(args.project/'out/app.elf','app_main'),16)
    if not 0x40190000<=pc<0x401a0000 or pc&3:
        raise ValueError('Invalid app_main')
    done=threading.Event()
    peer=[]
    def monitor():
        sys.stdin.readline()  # STOP or extension host closed
        done.set()
        if peer:
            with contextlib.suppress(OSError):
                peer[0].shutdown(socket.SHUT_RDWR)
    threading.Thread(target=monitor,daemon=True).start()
    with listener() as hw, listener() as server, open(ROOT/'build/studio-vivado.log','w') as log:
        print('Connecting Vivado USER1 ...',flush=True)
        env=dict(os.environ,MILICORE_LINK_PORT=str(hw.getsockname()[1]))
        proc=subprocess.Popen([args.vivado,'-mode','batch','-source',str(ROOT/'scripts/gdb_hw.tcl')],
                env=env,stdin=subprocess.DEVNULL,cwd=ROOT/'build',stdout=log,stderr=subprocess.STDOUT,
                creationflags=subprocess.CREATE_NO_WINDOW)
        with wait_peer(hw,proc,done) as link:
            link.settimeout(10)
            t=rsp.Target(link)
            if t.cmd()>>32 & 15:
                raise RuntimeError('CPU already halted by another session')
            try:
                t.halt()
                t.cmd(5,15)
                t.cmd(4,2,0,pc)
                t.cmd(2,15)
                query(port,'run',args.name)
                deadline=time.monotonic()+10
                while not t.cmd()>>32 & 2:
                    if done.is_set() or time.monotonic()>deadline:
                        raise RuntimeError('app_main was not reached')
                    time.sleep(.01)
                t.halt()
                t.cmd(5,15)
                t.hart=2
                t.stop='T05thread:2;'
                if t.reg(32)!=pc:
                    raise RuntimeError('Unexpected PC at module entry')
                print('STOP app_main hart1 '+hex(pc),flush=True)
                print('GDB '+str(server.getsockname()[1]),flush=True)
                with wait_peer(server,proc,done) as conn:
                    peer.append(conn)
                    if not done.is_set():
                        rsp.serve(t,conn,False)
            finally:
                # Even if the IDE disconnects without detaching, release the SoC.
                t.halt()
                t.cmd(5,15)
                t.cmd(2,15)
                print('RESUMED',flush=True)
                t.reader.close()


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('action',choices=['status','put','run','debug','stop','ports','vnc','build'])
    parser.add_argument('--port')
    parser.add_argument('--name')
    parser.add_argument('--project',type=Path)
    parser.add_argument('--vivado')
    parser.add_argument('--previous')
    a=parser.parse_args()
    if a.action=='ports':
        from serial.tools import list_ports
        print(json.dumps([[p.device,p.description] for p in list_ports.comports()]))
        return
    if a.action in ('build','put','run','debug'):
        if not re.fullmatch('[A-Za-z0-9_-]{1,15}',a.name or '') or a.name=='idle':
            raise ValueError('Invalid MX01 application name')
        image=apps.read_image(apps.build(a.project,debug=a.action=='debug'))
        if a.action=='build':
            return
    with apps.connect(a.port) as port:
        if a.action=='vnc':
            query(port,'vnc','on')
            return
        if a.action=='stop':
            query(port,'stop')
            return
        current,files=snapshot(port)
        if a.action=='status':
            return
        if current!='idle':
            raise RuntimeError('Stop the active application first: '+current)
        if a.name in files and a.previous!=files[a.name]:
            raise RuntimeError('RAM copy changed. Refresh and confirm replacement.')
        if a.name not in files and len(files)>=4:
            raise RuntimeError('No free RAM slot')
        query(port,'put',a.name,image)
        print('UPLOADED '+format(int.from_bytes(image[8:12],'little'),'08x'),flush=True)
        if a.action=='debug':
            debug(a,port)
        elif a.action=='run':
            query(port,'run',a.name)
            port.timeout=.4
            for line in iter(lambda:port.readline(512),b''):
                print(line.decode(errors='replace').rstrip(),flush=True)
                if line.startswith(b'EXIT '):
                    break


if __name__=='__main__':
    main()
