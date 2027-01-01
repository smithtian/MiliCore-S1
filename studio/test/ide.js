// Run only in an isolated extension test profile on the dedicated test board.
const vs=require('vscode'),fs=require('fs'),path=require('path');
const root=path.resolve(__dirname,'../..');
const delay=ms=>new Promise(r=>setTimeout(r,ms));
const trace=s=>fs.appendFileSync(path.join(root,'build/ide-test.log'),s+'\n');
exports.run=async()=>{
  const ext=vs.extensions.getExtension('milicore.milios-studio');
  trace('HOST '+vs.version+' trusted='+vs.workspace.isTrusted);
  await ext.activate();
  await ext.exports.testPort('COM4');
  await vs.commands.executeCommand('milios.refresh');
  await vs.commands.executeCommand('milios.build');
  const folder=vs.workspace.workspaceFolders[0];
  if(!fs.existsSync(path.join(folder.uri.fsPath,'out/app.mxe'))) throw Error('Build failed');
  trace('BUILD PASS');
  const source=vs.Uri.joinPath(folder.uri,'src','main.c');
  await vs.window.showTextDocument(source);
  const bp=new vs.SourceBreakpoint(new vs.Location(source,new vs.Position(5,0)));
  vs.debug.addBreakpoints([bp]);
  const stops=[];
  vs.debug.registerDebugAdapterTrackerFactory('cppdbg',{createDebugAdapterTracker:s=>({
    onDidSendMessage:m=>{
      if(m.event==='stopped') stops.push(m.body.threadId);
      if(m.event==='stopped'||m.event==='terminated'||m.success===false) trace(JSON.stringify(m).slice(0,400));
    },onError:e=>trace(String(e))
  })});
  try{
    trace('DEBUG '+await vs.debug.startDebugging(folder,'MiliOS · 应用调试'));
    for(let i=0;i<180&&!stops.length;i++)await delay(250);
    const session=vs.debug.activeDebugSession;
    if(!session||!stops.length) throw Error('no debug stop');
    const tid=stops[0]||2;
    const stack=await session.customRequest('stackTrace',{threadId:tid,levels:1});
    trace('FRAME '+JSON.stringify(stack).slice(0,320));
    if(!stack.stackFrames[0].name.includes('app_main')) throw Error('wrong entry');
    if(stack.stackFrames[0].line!==6)
        await session.customRequest('continue',{threadId:tid});
    for(let i=0;i<150&&stack.stackFrames[0].line!==6&&stops.length<2;i++)await delay(200);
    if(stack.stackFrames[0].line!==6&&stops.length<2) throw Error('breakpoint missed');
    const frame=(await session.customRequest('stackTrace',{threadId:stops.at(-1),levels:1})).stackFrames[0];
    const value=await session.customRequest('evaluate',{frameId:frame.id,expression:'initial',context:'watch'});
    trace('WATCH '+JSON.stringify(value));
    if(value.result!=='43')throw Error('unexpected watch');
    trace('PASS VS Code F5');
  }finally{
    await vs.commands.executeCommand('milios.cancel');
    vs.debug.removeBreakpoints([bp]);
    await delay(1800);
  }
};
