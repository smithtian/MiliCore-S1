"""Build a local, offline Windows x64 VSIX from the MX01 SDK."""
from pathlib import Path
import hashlib
import json
from zipfile import ZipFile,ZIP_DEFLATED,ZIP_STORED
from xml.sax.saxutils import escape

here=Path(__file__).resolve().parent
root=here.parent
pkg=json.loads((here/'package.json').read_text(encoding='utf8'))
version=pkg['version']
out=root/'build'/('milios-studio-'+version+'.vsix')
files={n:here/n for n in ('package.json','extension.js','chip.svg','form.html','form.js','README.md','bridge.py')}
for name in ['src/main.c','milicore.json','form.json']:
    files['templates/window/'+name]=here/'templates/window'/name
for names,folder in [
    (['apps.py','module.c','module.h','module.ld','display.h','gui.h','vnc.py'],'sdk'),
    (['debug.tcl','gdb_hw.tcl','gdb_link.tcl','gdb_server.py','symbol.py','get_gdb.ps1'],'scripts'),
    (['pyserial-3.5-py2.py3-none-any.whl','ziglang-0.13.0-py3-none-win_amd64.whl'],'build/wheels')]:
    for name in names:
        files['kit/'+folder+'/'+name]=root/folder/name
for template in ('counter','hello','pulse','colors'):
    for name in ('src/main.c','milicore.json'):
        f='sdk/examples/'+template+'/'+name
        files['kit/'+f]=root/f
files['kit/MX01.md']=root/'MX01.md'
types=set(Path(name).suffix[1:] for name in files)|{'vsixmanifest'}
content=''.join(f'<Default Extension="{ext}" ContentType="application/octet-stream"/>' for ext in sorted(types))
with ZipFile(out.with_suffix('.tmp'),'w',compression=ZIP_DEFLATED) as z:
    z.writestr('[Content_Types].xml','<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'+content+'</Types>')
    z.writestr('extension.vsixmanifest',f'''<PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011">
<Metadata>
<Identity Language="en-US" Id="{pkg['name']}" Version="{version}" Publisher="{pkg['publisher']}" TargetPlatform="win32-x64"/>
<DisplayName>{pkg['displayName']}</DisplayName>
<Description xml:space="preserve">{escape(pkg['description'])}</Description>
<Categories>Debuggers,Programming Languages</Categories>
<Properties>
<Property Id="Microsoft.VisualStudio.Code.Engine" Value="{pkg['engines']['vscode']}"/>
<Property Id="Microsoft.VisualStudio.Code.ExtensionDependencies" Value="ms-vscode.cpptools"/>
<Property Id="Microsoft.VisualStudio.Code.ExecutesCode" Value="true"/>
</Properties></Metadata>
<Installation><InstallationTarget Id="Microsoft.VisualStudio.Code"/></Installation>
<Dependencies/><Assets>
<Asset Type="Microsoft.VisualStudio.Code.Manifest" Path="extension/package.json" Addressable="true"/>
<Asset Type="Microsoft.VisualStudio.Services.Content.Details" Path="extension/README.md" Addressable="true"/>
</Assets></PackageManifest>''')
    for name,p in files.items():
        z.write(p,'extension/'+name,compress_type=ZIP_STORED if name.endswith('.whl') else ZIP_DEFLATED)
out.with_suffix('.tmp').replace(out)
print(out,hashlib.sha256(out.read_bytes()).hexdigest())
