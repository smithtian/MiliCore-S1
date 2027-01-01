"""MiliOS direct-cable VNC viewer. No serial port or Python packages required."""
import queue
import socket
import struct
import threading
import tkinter as tk

HOST='192.168.1.50'
PORT=5900
CACHE=0x4d434331  # Optional MiliCore full-frame cache extension
KEYS={'Escape':0xff1b,'F1':0xffbe,'F2':0xffbf,'F3':0xffc0,'F4':0xffc1,'Home':0xff50}
KEYS.update({str(i):48+i for i in range(1,5)})


class Viewer:
    def __init__(self,link):
        self.link=link
        self.reader=link.makefile('rb')
        self.cache={}
        self.frame=bytearray(640*480*2)

    def read(self,size):
        data=self.reader.read(size)
        if len(data)!=size:
            raise EOFError('连接已关闭')
        return data

    def hello(self):
        if self.read(12)!=b'RFB 003.008\n':
            raise ValueError('需要 RFB 3.8')
        self.link.sendall(b'RFB 003.008\n')
        if self.read(2)!=b'\x01\x01':
            raise ValueError('需要直连模式')
        self.link.sendall(b'\x01')
        if self.read(4)!=bytes(4):
            raise ValueError('协商失败')
        self.link.sendall(b'\x01')
        head=self.read(24)
        length=int.from_bytes(head[20:24],'big')
        if head[:4]!=struct.pack('>HH',640,480) or length>256:
            raise ValueError('屏幕尺寸不匹配')
        name=self.read(length).decode('utf8','replace')
        fmt=struct.pack('>BBBBHHHBBBxxx',16,16,0,1,31,63,31,11,5,0)
        self.link.sendall(bytes(4)+fmt+struct.pack('>BBHiii',2,0,3,5,0,CACHE))
        return name

    def request(self,incremental=True):
        self.link.sendall(struct.pack('>BBHHHH',3,incremental,0,0,640,480))

    def click(self,x,y,button=1):
        self.link.sendall(b''.join(struct.pack('>BBHH',5,v,x,y) for v in (button,0)))

    def key(self,k):
        self.link.sendall(b''.join(struct.pack('>BBHI',4,v,0,k) for v in (1,0)))

    def update(self):
        kind,_,count=struct.unpack('>BBH',self.read(4))
        if kind!=0 or count>2:
            raise ValueError('未知帧消息')
        self.dirty=None
        store=0
        for _ in range(count):
            x,y,w,h,enc=struct.unpack('>HHHHi',self.read(12))
            if enc==CACHE:
                if not (1<=x<=5 and y in (0,1) and w==h==0):
                    raise ValueError('缓存编号错误')
                if y:
                    self.frame[:]=self.cache[x]
                    self.dirty=(0,0,640,480)
                else:
                    store=x
                continue
            if x+w>640 or y+h>480 or enc not in (0,5):
                raise ValueError('矩形越界')
            self.dirty=(x,y,w,h)
            step=16 if enc==5 else 640
            for j in range(y,y+h,step):
                for i in range(x,x+w,step):
                    width,height=min(step,x+w-i),min(step,y+h-j)
                    sub=self.read(1)[0] if enc else 1
                    if sub==2:
                        data=self.read(2)*(width*height)
                    elif sub==1:
                        data=self.read(2*width*height)
                    else:
                        raise ValueError('编码不匹配')
                    for row in range(height):
                        a=2*((j+row)*640+i)
                        self.frame[a:a+2*width]=data[row*2*width:(row+1)*2*width]
        if store:
            self.cache[store]=bytes(self.frame)
        return bytes(self.frame)


def main():
    root=tk.Tk()
    root.title('MiliOS   /   VNC')
    root.resizable(False,False)
    root.configure(bg='#101c32')
    events=queue.Queue()
    live=[None]
    epoch=[0]
    status=tk.StringVar(value='连接中')
    tk.Label(root,textvariable=status,bg='#101c32',fg='#68e7cd',pady=8).pack()
    canvas=tk.Canvas(root,width=640,height=480,bg='#081628',highlightthickness=0)
    canvas.pack()
    photo=tk.PhotoImage(width=640,height=480)
    canvas.create_image(0,0,anchor='nw',image=photo)
    bottom=tk.Frame(root,bg='#101c32')
    bottom.pack(fill='x')
    def send(method,*args):
        if live[0]:
            try:
                getattr(live[0],method)(*args)
            except OSError:
                status.set('连接已中断')
    def run(token):
        try:
            with socket.create_connection((HOST,PORT),timeout=6,source_address=('192.168.1.100',0)) as s:
                s.setsockopt(socket.IPPROTO_TCP,socket.TCP_NODELAY,1)
                s.settimeout(90)
                v=Viewer(s)
                v.hello()
                events.put((token,'connected',v))
                v.request(False)
                while token==epoch[0]:
                    frame=v.update()
                    s.settimeout(None)
                    v.request()
                    if v.dirty:
                        x,y,w,h=v.dirty
                        src=memoryview(frame).cast('H')
                        rgb=b''.join(palette[p] for j in range(y,y+h)
                                     for p in src[j*640+x:j*640+x+w])
                        ppm=f'P6\n{w} {h}\n255\n'.encode()+rgb
                        events.put((token,'frame',(x,y,ppm)))
        except Exception as e:
            events.put((token,'error',str(e)))
    def connect():
        epoch[0]+=1
        if live[0]:
            try: live[0].link.shutdown(socket.SHUT_RDWR)
            except OSError: pass
        live[0]=None
        status.set('连接中   ·   '+HOST)
        threading.Thread(target=run,args=(epoch[0],),daemon=True).start()
    for caption,key in [('开始 F1','F1'),('文件 F2','F2'),('设置 F3','F3'),('信息 F4','F4'),('退出应用 Esc','Escape')]:
        tk.Button(bottom,text=caption,command=lambda k=key:send('key',KEYS[k]),relief='flat',
                  fg='#eff8ff',bg='#213856').pack(side='left',padx=3,pady=6)
    tk.Button(bottom,text='重新连接',command=connect).pack(side='right',padx=6)
    root.bind('<KeyPress>',lambda e:send('key',KEYS[e.keysym]) if e.keysym in KEYS else None)
    def click(e):
        if live[0]:
            send('click',e.x,e.y)
            ring=canvas.create_oval(e.x-9,e.y-9,e.x+9,e.y+9,outline='#60ffda',width=2)
            root.after(160,canvas.delete,ring)
    canvas.bind('<Button-1>',click)
    canvas.bind('<Button-3>',lambda e:send('key',KEYS['Escape']))
    palette=[bytes([(i>>11)*255//31,((i>>5)&63)*255//63,(i&31)*255//31]) for i in range(65536)]
    def poll():
        while not events.empty():
            t,kind,obj=events.get()
            if t!=epoch[0]: continue
            if kind=='connected':
                live[0]=obj
                status.set('已连接    ·    等待首帧')
            elif kind=='error':
                live[0]=None
                status.set('连接失败    '+obj[:60])
            else:
                x,y,ppm=obj
                patch=tk.PhotoImage(data=ppm,format='PPM')
                photo.tk.call(str(photo),'copy',str(patch),'-to',x,y)
                root.title("MiliOS   /   VNC   ·   "+HOST)
                status.set('MiliOS     /     '+HOST+'     ·     640 × 480     ·     右键停止应用')
        root.after(10,poll)
    connect()
    poll()
    root.mainloop()


if __name__=='__main__':
    main()
