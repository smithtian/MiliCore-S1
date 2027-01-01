from pathlib import Path
import hashlib
import subprocess as sp
from concurrent.futures import ThreadPoolExecutor

ROOT=Path(__file__).resolve().parents[1]
LW=ROOT/'build/lwip'
REV='77dcd25a72509eb83f72b033d219b1d40cd8eb95'
NET=ROOT/'milios/net'


def flags():
    if not LW.exists():
        sp.run(['git','clone','--depth','1','--branch','STABLE-2_2_1_RELEASE',
                'https://github.com/lwip-tcpip/lwip.git',LW],check=True)
    if (LW/'.git').exists():
        rev=sp.check_output(['git','rev-parse','HEAD'],cwd=LW,text=True)
        sp.run(['git','diff','--quiet','HEAD','--','src'],cwd=LW,check=True)
    else:
        rev=(LW/'REV').read_text()
    if rev.strip()!=REV:
        raise RuntimeError('Expected lwIP 2.2.1')
    return ['-I'+str(NET),'-I'+str(LW/'src/include')]


def objects(zig,opts):
    files=['init','def','inet_chksum','ip','mem','memp','netif','pbuf','stats','sys',
           'tcp','tcp_in','tcp_out','timeouts','ipv4/icmp','ipv4/etharp','ipv4/ip4','ipv4/ip4_addr']
    src=[LW/'src/core'/(f+'.c') for f in files]+[LW/'src/netif/ethernet.c']
    stamp=hashlib.sha256((REV+str(opts)).encode()+(NET/'arch/cc.h').read_bytes()+
                         (NET/'lwipopts.h').read_bytes()).hexdigest()[:16]
    out=ROOT/'build/netobj'/stamp
    out.mkdir(parents=True,exist_ok=True)
    def one(f):
        p=out/(f.stem+'.o')
        if not p.exists():
            sp.run([zig,'cc',*opts,'-c',f,'-o',p],check=True)
        return p
    with ThreadPoolExecutor(4) as pool:
        return list(pool.map(one,src))
