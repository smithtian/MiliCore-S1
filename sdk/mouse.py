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
    for x in (32,328):
        for y in (136,268):
            canvas.create_rectangle(x,y,x+280,y+116,outline='#36556e',dash=(6,4))
    canvas.create_text(320,62,text='请看开发板 HDMI 屏幕，此处只转发鼠标',fill='#9dd5cd')
    status=canvas.create_text(320,440,text=args.port,fill='#91adc8')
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
                while not closed.is_set():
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
