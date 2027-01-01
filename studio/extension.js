'use strict';
const vs = require('vscode');
const fs = require('node:fs');
const path = require('node:path');
const {spawn} = require('node:child_process');
const {join} = path;
const win = vs.window, ws = vs.workspace;
const cfg = k => ws.getConfiguration('milios').get(k);
const file = vs.Uri.file;
const exists = fs.existsSync;
const parse = p => JSON.parse(fs.readFileSync(p,'utf8').replace(/^\uFEFF/,''));
const json = (p,v) => fs.writeFileSync(p,JSON.stringify(v,null,2)+'\n',{flag:'wx'});
const valid = n => /^[A-Za-z0-9_-]{1,15}$/.test(n) && !/^(idle|con|prn|nul|aux|com\d|lpt\d)$/i.test(n);
const launch = {name:'MiliOS · 应用调试',type:'milios',request:'launch'};
let ctx, log, status, kit, busy, debugChild, session, board, port, change, ready;
function project(folder) {
    const root=folder?.uri.fsPath;
    if (!root || !exists(join(root,'milicore.json'))) return;
    const c=parse(join(root,'milicore.json'));
    if(c.os==='module') return {root,name:c.name||path.basename(root),folder};
}
function active(folder) {
    return project(folder)||project(win.activeTextEditor && ws.getWorkspaceFolder(win.activeTextEditor.document.uri))
        ||(ws.workspaceFolders||[]).map(f=>project(f)).find(Boolean);
}
function required(folder) {
    const p=active(folder);
    if(!p) throw Error('请打开含 milicore.json 的 MX01 应用目录');
    if(!valid(p.name)) throw Error('请在 milicore.json 中设置 name，限 1–15 个英文字母、数字、下划线或短横线');
    return p;
}
function render() {
    let p;
    try { p=active(); } catch {}
    vs.commands.executeCommand('setContext','milios.project',!!p);
    status.text='$(circuit-board) MiliOS  '+(busy?'处理中…':debugChild?'JTAG':(port||'连接')+(board?' · '+board.current:''));
    status.show();
    change.fire();
}
function item(label,icon,cmd,detail) {
    const t=new vs.TreeItem(label);
    t.iconPath=new vs.ThemeIcon(icon);
    if(cmd) t.command={command:'milios.'+cmd,title:label};
    t.description=detail;
    return t;
}
function rows() {
    let p;
    try { p=active(); } catch {}
    const result=[
        item('新建应用','new-folder','create'),item('打开应用','folder-opened','open'),
        item(p?.name||'未打开项目','file-code',null,p?'MX01 · C':''),
        item('窗体设计器','layout','design'),item('编译','tools','build','Ctrl+Shift+B'),item('下载到 RAM','cloud-download','upload'),
        item('运行','play','run','Ctrl+F5'),item('源码调试','debug-alt','debug','F5'),
        item('停止应用','debug-stop','stop'),item('连接开发板','plug','connect',port),
        item('远程桌面','device-desktop','vnc','VNC')];
    if(debugChild) result.push(item('结束调试并恢复四核','debug-disconnect','cancel'));
    if(board) {
        result.push(item('RAM 应用','server', 'refresh',Object.keys(board.files).length+'/4'));
        for(const name of Object.keys(board.files)) result.push(item(name,name===board.current?'play-circle':'package',null,name===board.current?'运行中':''));
    }
    return result.concat([item('SDK 初始化','archive','setup',ready?'就绪':''),item('输出','output','output'),item('使用指南','book','guide')]);
}
function python(args,cwd,onLine,debug=false) {
    return new Promise((resolve,reject)=>{
        const child=spawn(cfg('python'),['-u',...args],{cwd,windowsHide:true,env:{...process.env,PYTHONUTF8:'1',PYTHONNOUSERSITE:'1'}});
        if(debug) debugChild=child;
        let text='',buffer='',settled=false;
        const timer=setTimeout(()=>{
            if(debug) child.stdin.end('stop\n'); else child.kill();
            reject(Error('操作超时，请查看 MiliOS 输出'));
        },debug?100000:180000);
        function fail(e){clearTimeout(timer);reject(e);}
        child.stdin.on('error',()=>{});
        child.on('error',fail);
        child.stdout.setEncoding('utf8');
        child.stderr.setEncoding('utf8');
        child.stderr.on('data',s=>{log.append(s);text+=s;});
        child.stdout.on('data',s=>{
            log.append(s);text+=s;
            buffer+=s;
            const lines=buffer.split(/\r?\n/);buffer=lines.pop();
            for(const line of lines) {
                onLine?.(line);
                if(debug && /^GDB \d+$/.test(line)) {
                    clearTimeout(timer);settled=true;resolve(Number(line.slice(4)));
                }
            }
        });
        child.on('close',code=>{
            clearTimeout(timer);
            if(debugChild===child) {debugChild=undefined;session=undefined;board=undefined;render();}
            if(!settled) {
                if(code===0&&!debug) resolve(text);
                else fail(Error(text.trim().split('\n').pop()||'请查看 MiliOS 输出'));
            } else if(code) log.show(true);
        });
    });
}
async function setup() {
    if(ready) return;
    const base=ctx.globalStorageUri.fsPath;
    const external=cfg('sdkRoot')||(ctx.extensionMode===vs.ExtensionMode.Test?path.dirname(ctx.extensionPath):'');
    kit=external||join(base,'sdk-'+ctx.extension.packageJSON.version);
    if(!external&&!exists(join(kit,'sdk','apps.py'))) {
        fs.mkdirSync(base,{recursive:true});
        fs.cpSync(ctx.asAbsolutePath('kit'),kit,{recursive:true});
    }
    if(!exists(join(kit,'sdk','apps.py'))) throw Error('找不到 sdk/apps.py，请检查 SDK 根目录');
    const tools=join(kit,'build','tools');
    if(!exists(join(tools,'ziglang','zig.exe'))||!exists(join(tools,'serial','__init__.py'))) {
        log.show(true);
        await python(['sdk/apps.py','setup'],kit);
    }
    ready=true;
}
function bridge(action,args=[],onLine,debug=false) {
    return python([ctx.asAbsolutePath('bridge.py'),'--kit',kit,action,...args],kit,line=>{
        if(line.startsWith('BOARD ')) board=JSON.parse(line.slice(6));
        onLine?.(line);
    },debug);
}
async function choosePort() {
    await setup();
    const ports=JSON.parse((await bridge('ports')).trim().split('\n').pop());
    const selected=await win.showQuickPick(ports.map(([label,description])=>({label,description})),{title:'选择 MiliOS 串口 · 115200',placeHolder:'请选择开发板 USB 串口'});
    if(!selected) return false;
    board=undefined;port=selected.label;
    await ctx.globalState.update('port',port);
    return true;
}
async function refresh() {
    await setup();
    if(!port && !await choosePort()) return false;
    board=undefined;
    await bridge('status',['--port',port]);
    return true;
}
async function create() {
    const choice=await win.showQuickPick([
        ['window','窗口应用','按钮、事件循环与局部更新'],['hello','Hello World','串口输出与断点示例'],
        ['counter','计数器','GUI 与持久化存储'],['pulse','LED 闪烁','定时与协作退出'],['colors','调色板','直接操作 RGB565 帧缓冲']
    ].map(([id,label,description])=>({id,label,description})),{title:'选择 MiliOS 项目模板'});
    if(!choice) return;
    const name=await win.showInputBox({title:'应用名称',value:'MyApp',validateInput:n=>valid(n)?null:'限 1–15 个字母、数字、短横线或下划线，避开系统保留名'});
    if(!name) return;
    const dir=await win.showOpenDialog({canSelectFiles:false,canSelectFolders:true,canSelectMany:false,openLabel:'选择父目录'});
    if(!dir) return;
    await setup();
    const root=join(dir[0].fsPath,name);
    fs.mkdirSync(root);
    const src=choice.id==='window'?ctx.asAbsolutePath('templates/window'):join(kit,'sdk','examples',choice.id);
    fs.cpSync(join(src,'src'),join(root,'src'),{recursive:true});
    if(choice.id==='window') {
        fs.copyFileSync(join(src,'form.json'),join(root,'form.json'));
        header(root,parse(join(root,'form.json')));
    }
    fs.mkdirSync(join(root,'include'));
    fs.mkdirSync(join(root,'.vscode'));
    json(join(root,'milicore.json'),{os:'module',name,studio:true});
    json(join(root,'.vscode','launch.json'),{version:'0.2.0',configurations:[launch]});
    fs.writeFileSync(join(root,'.gitignore'),'out/\n');
    await vs.commands.executeCommand('vscode.openFolder',file(root),true);
}
async function gdbPath(force=false) {
    const local=join(ctx.globalStorageUri.fsPath,'gdb','riscv32-esp-elf-gdb-no-python.exe');
    const pathName=cfg('gdb')||ctx.globalState.get('gdb')||(exists(local)?local:join(kit,'build/tools/riscv32-esp-elf-gdb/bin/riscv32-esp-elf-gdb-no-python.exe'));
    if(!force&&exists(pathName)) return pathName;
    const f=await win.showOpenDialog({title:'选择 RISC-V GDB，推荐 no-python.exe',filters:{GDB:['exe']},canSelectMany:false});
    if(!f) return;
    const g=f[0].fsPath;
    if(!/gdb[^/\\]*\.exe$/i.test(g)) throw Error('请选择 RISC-V GDB');
    await ctx.globalState.update('gdb',g);
    return g;
}
async function execute(action,folder) {
    const p=required(folder);
    if(!await ws.saveAll(false)) throw Error('文件未保存，已取消编译');
    await setup();
    log.show(true);
    if(exists(join(p.root,'form.json'))) header(p.root,parse(join(p.root,'form.json')));
    const args=['--project',p.root,'--name',p.name];
    let key;
    if(action!=='build') {
        if(!await refresh()) return;
        if(board.current!=='idle') throw Error('请先停止正在运行的 '+board.current);
        key='uploaded:'+port+':'+p.root;
        const crc=board.files[p.name];
        if(crc) {
            if(ctx.workspaceState.get(key)!==crc && !await win.showWarningMessage('RAM 中已有 '+p.name+'，是否替换？不会写入 Flash。',{modal:true},'替换')) return;
            args.push('--previous',crc);
        } else if(Object.keys(board.files).length>=4) throw Error('RAM 的四个应用槽已满，请先释放一个');
        args.push('--port',port);
    }
    const debug=action==='debug';
    let gdb;
    if(debug) {
        if(!exists(cfg('vivado'))) throw Error('请配置 milios.vivado');
        gdb=await gdbPath();
        if(!gdb) return;
        args.push('--vivado',cfg('vivado'));
    }
    const result=await bridge(action,args,line=>{
        if(line.startsWith('UPLOADED ')) {
            const crc=line.slice(9);
            board.files[p.name]=crc;
            ctx.workspaceState.update(key,crc);
        }
        if(line.startsWith('OK RUN ')) board.current=p.name;
        if(line.startsWith('EXIT ')) board.current='idle';
    },debug);
    if(!debug) return null;
    return {type:'cppdbg',name:launch.name,request:'launch',cwd:p.root,program:join(p.root,'out','app.elf'),
        MIMode:'gdb',miDebuggerPath:gdb,miDebuggerServerAddress:'127.0.0.1:'+result,
        hardwareBreakpoints:{require:true,limit:2},stopAtConnect:true,launchCompleteCommand:'None',
        setupCommands:[{text:'set remotetimeout 30'},{text:'set remote hardware-breakpoint-limit 2'}]};
}
async function guard(fn) {
    if(busy||debugChild) {win.showWarningMessage('请先结束当前操作或调试会话');return;}
    busy=true;render();
    try {
        return await win.withProgress({location:vs.ProgressLocation.Window,title:'MiliOS Studio'},fn);
    } catch(e) {
        log.appendLine(String(e));log.show(true);
        if(ctx.extensionMode===vs.ExtensionMode.Test) throw e;
        win.showErrorMessage('MiliOS · '+e.message);
    } finally {busy=false;render();}
}
function closeBridge() {
    if(debugChild&&!debugChild.stdin.destroyed) debugChild.stdin.end('stop\n');
}
async function activate(context) {
    ctx=context;
    change=new vs.EventEmitter();
    log=win.createOutputChannel('MiliOS');
    status=win.createStatusBarItem(vs.StatusBarAlignment.Left,20);
    status.command='milios.connect';
    port=ctx.globalState.get('port');
    const sub=(...items)=>ctx.subscriptions.push(...items);
    const cmd=(id,fn,lock=true)=>sub(vs.commands.registerCommand('milios.'+id,()=>lock?guard(fn):fn()));
    sub(log,status,change,win.registerTreeDataProvider('milios.panel',{
        onDidChangeTreeData:change.event,getTreeItem:t=>t,getChildren:()=>rows()
    }),win.onDidChangeActiveTextEditor(render),ws.onDidChangeWorkspaceFolders(render),
        ws.onDidChangeConfiguration(e=>{if(e.affectsConfiguration('milios')){ready=false;render();}}));
    cmd('setup',async()=>{await setup();win.showInformationMessage('SDK 就绪 · '+kit);});
    cmd('create',create);
    cmd('design',design);
    cmd('open',async()=>{
        const dirs=await win.showOpenDialog({canSelectFiles:false,canSelectFolders:true,canSelectMany:false});
        if(dirs) await vs.commands.executeCommand('vscode.openFolder',dirs[0],true);
    });
    cmd('connect',async()=>{if(await choosePort()) await refresh();});
    cmd('refresh',refresh);
    for(const [id,action] of [['build','build'],['upload','put'],['run','run']]) cmd(id,()=>execute(action));
    cmd('stop',async()=>{
        if(await refresh() && board.current!=='idle') {
            if(board.current!==active()?.name&&!await win.showWarningMessage('停止 '+board.current+'？未保存的数据会丢失。',{modal:true},'停止')) return;
            await bridge('stop',['--port',port]);
            await refresh();
        }
    });
    cmd('config',async()=>{await setup();await gdbPath(true);});
    cmd('vnc',async()=>{
        if(!await refresh()) return;
        if(!ctx.workspaceState.get('isolated:'+port)) {
            if(!await win.showWarningMessage('仅限电脑 192.168.1.100 直连 ETHA。VNC 无口令、无加密。',{modal:true},'确认直连')) return;
            await ctx.workspaceState.update('isolated:'+port,true);
        }
        await bridge('vnc',['--port',port]);
        const child=spawn(cfg('python'),[join(kit,'sdk','vnc.py')],{cwd:kit,windowsHide:true,stdio:'ignore',detached:true});
        child.on('error',e=>win.showErrorMessage(e.message));child.unref();
    });
    cmd('output',()=>log.show(),false);
    cmd('guide',()=>vs.commands.executeCommand('markdown.showPreview',file(ctx.asAbsolutePath('README.md'))),false);
    cmd('debug',()=>{try{return vs.debug.startDebugging(required().folder,launch);}catch(e){win.showErrorMessage(e.message);}},false);
    cmd('cancel',async()=>{if(session) await vs.debug.stopDebugging(session);else closeBridge();},false);
    sub(vs.debug.registerDebugConfigurationProvider('milios',{
        provideDebugConfigurations:()=>[launch],
        resolveDebugConfiguration:(folder,c)=>guard(()=>execute(c.noDebug?'run':'debug',folder))
    }),vs.debug.onDidStartDebugSession(s=>{
        if(debugChild&&s.type==='cppdbg'&&s.name===launch.name) session=s;
    }),vs.debug.onDidTerminateDebugSession(s=>{if(session?.id===s.id) {session=undefined;const child=debugChild;setTimeout(()=>{if(child&&child===debugChild)closeBridge();},3000);}}));
    // Supply headers without overwriting a project's C/C++ settings.
    if(active()) {
        const p=active();
        if(parse(join(p.root,'milicore.json')).studio===true)
            await setup().catch(e=>log.appendLine(String(e)));
        const dir=join(p.root,'.vscode');
        const cc=join(dir,'c_cpp_properties.json');
        if(ready&&!exists(cc)&&exists(join(dir,'launch.json'))&&parse(join(p.root,'milicore.json')).studio===true) {
            json(cc,{version:4,configurations:[{name:'MiliOS',compilerPath:'',cStandard:'c11',
                includePath:[join(kit,'sdk'),join(p.root,'src'),join(p.root,'include'),join(kit,'build/tools/ziglang/lib/include')],
                defines:['__riscv=1','__riscv_xlen=32']}]});
        }
    }
    render();
    if(ctx.extensionMode===vs.ExtensionMode.Test)
        return {testPort:async name=>{port=name;render();}};
}
module.exports={activate,deactivate:closeBridge};

const forms=require('./form');
function header(root,form) {
    const target=join(root,'src','form.generated.h');
    const data=forms.generate(form);
    if(exists(target)) {
        const old=fs.readFileSync(target,'utf8');
        if(old===data) return;
        if(!old.startsWith(forms.marker)) throw Error('已存在非生成的 form.generated.h，未覆盖');
    }
    fs.writeFileSync(target,data);
}
function design() {
    const {root,name}=required();
    const pathName=join(root,'form.json');
    if(!exists(pathName)) throw Error('请新建“窗口应用”项目，再打开设计器');
    let source=fs.readFileSync(pathName,'utf8');
    const form=JSON.parse(source);
    forms.generate(form);
    const view=win.createWebviewPanel('milios.form',name+' · 窗体',vs.ViewColumn.Active,
        {enableScripts:true,retainContextWhenHidden:true,localResourceRoots:[]});
    const nonce=require('node:crypto').randomBytes(16).toString('hex');
    view.webview.onDidReceiveMessage(m=>{
        if(m.ready) return view.webview.postMessage({form});
        try {
            if(fs.readFileSync(pathName,'utf8')!==source||ws.textDocuments.some(d=>d.fileName===pathName&&d.isDirty))
                throw Error('布局已在其他编辑器修改，请重新打开设计器');
            forms.generate(m.form);
            header(root,m.form);
            source=JSON.stringify(m.form,null,2)+'\n';
            fs.writeFileSync(pathName,source);
            view.webview.postMessage({status:'已保存并生成 form.generated.h'});
        } catch(e) {view.webview.postMessage({status:e.message});}
    });
    view.webview.html=fs.readFileSync(ctx.asAbsolutePath('form.html'),'utf8').replaceAll('#NONCE#',nonce);
}
