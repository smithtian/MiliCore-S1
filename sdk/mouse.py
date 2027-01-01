"""Forward a Windows pointing surface to MiliOS. No framebuffer streaming."""
import argparse
import queue
import threading
import tkinter as tk
import time
import apps


def packet(x,y,click=False):
    x=max(0,min(639,x))
    y=max(0,min(479,y))
    return f'ptr {x:03d}{y:03d}{int(click)}\n'.encode('ascii')


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--port',required=True)
    args=cli.parse_args()
    window=tk.Tk()
    window.title('MiliOS · 鼠标转发  |  左键点击 · 右键停止应用')
    window.resizable(False,False)
    canvas=tk.Canvas(window,width=640,height=480,bg='#091929',highlightthickness=0)
    canvas.pack()
    for x in (8,120):
        for k in range(3 if x==8 else 4):
            y=18+k*102
            canvas.create_rectangle(x,y,x+104,y+94,outline='#36556e',dash=(6,4))
            if x==8:
                canvas.create_text(x+52,y+46,text=['文件管理','个性设置','系统信息'][k],fill='#92b6cc')
    canvas.create_text(428,176,text='MiliOS   /   2.7',fill='#68e7cd',font=('Segoe UI',22,'bold'))
    canvas.create_text(428,222,text='请看 HDMI 显示器，在此区域移动鼠标',fill='#dce9ff')
    canvas.create_text(428,252,text='左键打开    ·    右键停止应用',fill='#92b6cc')
    canvas.create_rectangle(0,436,640,480,fill='#192e48',outline='')
    for x,title in ((56,'开始'),(150,'文件管理'),(240,'个性设置'),(330,'系统信息')):
        canvas.create_text(x,458,text=title,fill='#dce9ff')
    status=canvas.create_text(460,362,text=args.port,fill='#91adc8')
    dot=canvas.create_oval(0,0,8,8,fill='#59e5bd')
    messages=queue.Queue()
    events=queue.Queue()
    closed=threading.Event()
    latest=[None]
    def move(e):
        latest[0]=packet(e.x,e.y)
        canvas.coords(dot,e.x-4,e.y-4,e.x+4,e.y+4)
    def click(e):
        latest[0]=None
        events.put(packet(e.x,e.y,True))
    def worker():
        try:
            with apps.connect(args.port) as port:
                last_clock=''
                while not closed.is_set():
                    now=time.strftime('%H%M')
                    if now!=last_clock:
                        port.write(('clock '+now+'\n').encode('ascii'))
                        try:
                            while not apps.line(port).startswith('OK CLOCK'):
                                pass
                        except RuntimeError:
                            pass
                        last_clock=now
                    try:
                        msg=events.get_nowait()
                    except queue.Empty:
                        msg=latest[0]
                        latest[0]=None
                    if not msg:
                        time.sleep(0.02)
                        continue
                    port.write(msg)
                    while not closed.is_set():
                        try:
                            reply=apps.line(port,30)
                        except RuntimeError as exc:
                            messages.put(str(exc))
                            time.sleep(0.05)
                            break
                        messages.put(reply)
                        if reply.startswith('OK '):
                            break
        except Exception as exc:
            messages.put(str(exc))
    def update():
        while not messages.empty():
            canvas.itemconfigure(status,text=messages.get()[:60])
        window.after(50,update)
    canvas.bind('<Motion>',move)
    canvas.bind('<Button-1>',click)
    canvas.bind('<Button-3>',lambda e:events.put(b'stop\n'))
    threading.Thread(target=worker,daemon=True).start()
    update()
    window.mainloop()
    closed.set()


if __name__=='__main__':
    main()
