"""Connect a real VNC client to the firmware RFB codec on localhost."""
from pathlib import Path
import ctypes as c
import socket,threading,subprocess as sp,sys
root=Path(__file__).resolve().parents[1]
out=root/'build'
sys.path.insert(0,str(out/'vnc-tools'))
from vncdotool import api
from PIL import Image
dll=out/'rfb_native.dll'
sp.run([out/'tools/ziglang/zig.exe','cc','-shared','-O1','-Isdk','-Imilios/net',
        'verification/rfb_native.c','-o',dll],cwd=root,check=True)
m=c.CDLL(str(dll))
frame=bytes([0,248])*640*240+bytes([224,7])*640*240
m.start(frame)
def serve():
    with listener.accept()[0] as sock:
        sock.settimeout(10)
        buf=c.create_string_buffer(1040)
        while True:
            while n:=m.pull(buf):
                sock.sendall(buf.raw[:n])
            b=sock.recv(4096)
            if not b: break
            for value in b:
                assert m.feed(bytes([value]),1)==1
with socket.socket() as listener:
    listener.bind(('127.0.0.1',0))
    listener.listen()
    t=threading.Thread(target=serve,daemon=True)
    t.start()
    viewer=api.connect('127.0.0.1::'+str(listener.getsockname()[1]),timeout=12)
    viewer.captureScreen(str(out/'rfb-client.png'))
    viewer.mouseMove(170,48)
    viewer.mousePress(1)
    viewer.keyPress('f1')
    viewer.disconnect()
    t.join(3)
    image=Image.open(out/'rfb-client.png').convert('RGB')
    assert image.size==(640,480)
    assert image.getpixel((0,0))[0]>245 and image.getpixel((639,479))[1]>245
    assert m.events(1)==0xffbe and m.events(0)==(170<<16)+48
    print('PASS RFB client framebuffer, keyboard and pointer')
