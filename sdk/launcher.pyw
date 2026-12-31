"""Windows controller for the MX01 shell."""
import queue
import threading
import tkinter as tk
from tkinter import ttk, filedialog, messagebox, simpledialog
from pathlib import Path
import apps


class Launcher:
    def __init__(self, root):
        self.root=root
        self.events=queue.Queue()
        self.busy=False
        root.title("MiliCore S1   /   应用管理器")
        root.geometry("800x580")
        root.minsize(740,540)
        root.configure(bg="#f1f5f8")
        style=ttk.Style()
        style.theme_use("clam")
        style.configure("Treeview",rowheight=32,font=("Microsoft YaHei UI",10))
        style.configure("TButton",padding=(8,6),font=("Microsoft YaHei UI",10))
        style.configure("Go.TButton",background="#096e61",foreground="white")
        style.map("Go.TButton",background=[("active","#0c8975")])
        bar=tk.Frame(root,bg="#11283a",padx=22,pady=14)
        bar.pack(fill="x")
        tk.Label(bar,text="MiliCore S1   /   板上应用",fg="white",bg="#11283a",
                 font=("Microsoft YaHei UI",15,"bold")).pack(side="left")
        self.port=ttk.Combobox(bar,width=12,state="readonly")
        ttk.Button(bar,text="刷新串口",command=self.refresh).pack(side="right")
        self.port.pack(side="right",padx=10)
        main=tk.Frame(root,bg="#f1f5f8",padx=22,pady=15)
        main.pack(fill="both",expand=True)
        row=tk.Frame(main,bg="#f1f5f8")
        row.pack(fill="x")
        for title,action in [("读取列表","ls"),("安装 .mxe","put"),("运行","run"),
                             ("停止","stop"),("查询状态","status"),("移除","rm")]:
            ttk.Button(row,text=title,width=10,style="Go.TButton" if action=="run" else "TButton",
                       command=lambda a=action:self.perform(a)).pack(side="left",padx=(0,5))
        disk=tk.Frame(main,bg="#f1f5f8")
        disk.pack(fill="x",pady=(6,0))
        for text,cmd in (("文件列表","files"),("保存到 Flash","save"),("删除存档","forget"),("显示桌面","home"),("显示彩条","bars")):
            ttk.Button(disk,text=text,command=lambda c=cmd:self.perform(c)).pack(side="left",padx=(0,5))
        self.note=tk.StringVar(value="选择 J3 串口后读取列表。双击应用即可运行。")
        tk.Label(main,textvariable=self.note,bg="#f1f5f8",fg="#22505c",anchor="w",
                 font=("Microsoft YaHei UI",10)).pack(fill="x",pady=9)
        self.tree=ttk.Treeview(main,columns=("name","bytes","crc"),show="headings",height=4,selectmode="browse")
        for key,title in zip(self.tree["columns"],("应用名","程序大小（字节）","CRC32")):
            self.tree.heading(key,text=title)
            self.tree.column(key,anchor="center")
        self.tree.pack(fill="x")
        self.tree.bind("<Double-1>",lambda e:self.perform("run") if self.tree.identify_row(e.y) else None)
        self.log=tk.Text(main,height=6,bg="#102435",fg="#a4efd7",font=("Consolas",10),
                         relief="flat",padx=12,pady=8,state="disabled")
        self.log.pack(fill="both",expand=True,pady=(12,6))
        tk.Label(main,text="MX01   •   115200 8N1   •   普通安装仅写 RAM。保存后重启恢复。只运行可信程序。",
                 bg="#f1f5f8",fg="#476175",anchor="w").pack(fill="x")
        self.port.bind("<<ComboboxSelected>>",lambda e:self.tree.delete(*self.tree.get_children()))
        self.refresh()
        root.after(80,self.poll)

    def refresh(self):
        if self.busy:
            return
        try:
            from serial.tools.list_ports import comports
            ports=[p.device for p in comports()]
        except ImportError:
            self.note.set("请先运行 python sdk/apps.py setup")
            return
        self.port["values"]=ports
        if self.port.get() not in ports:
            self.port.set("")
            self.tree.delete(*self.tree.get_children())

    def perform(self,action):
        if self.busy:
            return
        device=self.port.get()
        if not device:
            self.note.set("请先选择开发板对应的 J3 串口。")
            return
        name=""
        image=None
        if action=="put":
            path=filedialog.askopenfilename(filetypes=[("MX01","*.mxe")])
            if not path:
                return
            try:
                image=apps.read_image(path)
            except (ValueError,OSError) as e:
                messagebox.showerror("文件校验失败",str(e))
                return
            name=simpledialog.askstring("安装程序","名称（同名会替换，1～15 位英文、数字、- 或 _）",
                                        initialvalue=Path(path).stem)
            if not name:
                return
        if action in ("run","rm","save","forget"):
            ids=self.tree.selection()
            if not ids:
                self.note.set("请选中一个应用。")
                return
            name=self.tree.set(ids[0],"name")
            if action in ("save","forget"):
                op="保存或替换" if action=="save" else "删除"
                if not messagebox.askyesno("修改板载 Flash",op+"应用 "+name+" 的 Flash 副本？"):
                    return
            if action=="rm" and not messagebox.askyesno("移除","仅从内存移除 "+name+"？"):
                return
        self.busy=True
        self.port.configure(state="disabled")
        self.note.set("正在与 "+device+" 通信…")
        threading.Thread(target=self.send,args=(device,action,name,image),daemon=True).start()

    def send(self,device,action,name,image):
        try:
            with apps.connect(device) as port:
                rows=[]
                def emit(msg):
                    self.events.put(("log",msg))
                    if msg.startswith("FILE ") and len(msg.split())==4:
                        rows.append(msg.split()[1:])
                apps.request(port,action,name,image,emit)
                if action in ("put","rm"):
                    apps.request(port,"ls",emit=emit)
                if action in ("put","rm","ls"):
                    self.events.put(("rows",rows))
                if action in ("run","stop"):
                    for _ in range(12):
                        data=port.readline(512)
                        if not data:
                            break
                        emit(data.decode("utf8","replace").strip())
                        if data.startswith(b"EXIT "):
                            break
            self.events.put(("done","命令已执行。可查询状态确认程序是否仍在运行。"))
        except Exception as e:
            self.events.put(("done","操作失败  "+str(e)))

    def poll(self):
        while not self.events.empty():
            kind,msg=self.events.get()
            if kind=="done":
                self.note.set(msg)
                self.port.configure(state="readonly")
                self.busy=False
            elif kind=="rows":
                self.tree.delete(*self.tree.get_children())
                for values in msg:
                    self.tree.insert("","end",values=values)
            else:
                self.log.configure(state="normal")
                self.log.insert("end",msg+"\n")
                self.log.see("end")
                self.log.configure(state="disabled")
        self.root.after(80,self.poll)


if __name__=="__main__":
    window=tk.Tk()
    Launcher(window)
    window.mainloop()
