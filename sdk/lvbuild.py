from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import subprocess as sp
import hashlib

ROOT=Path(__file__).resolve().parents[1]
LV=ROOT/'build/lvgl'
REV='74d0a816a440eea53e030c4f1af842a94f7ce3d3'


def prepare():
    if not LV.exists():
        sp.run(['git','clone','--depth','1','--branch','v8.3.11','https://github.com/lvgl/lvgl.git',LV],check=True)
    if (LV/'.git').exists():
        if sp.check_output(['git','rev-parse','HEAD'],cwd=LV,text=True).strip()!=REV:
            raise RuntimeError('Expected LVGL 8.3.11')
        sp.run(['git','diff','--quiet','HEAD','--','src','lvgl.h'],cwd=LV,check=True)
    elif (LV/'REV').read_text().strip()!=REV:
        raise RuntimeError('Wrong LVGL bundle')
    table=ROOT/'build/cjk_table.h'
    raw=(ROOT/'milios/cjk.bin').read_bytes()
    if not table.exists() or table.stat().st_mtime<(ROOT/'milios/cjk.bin').stat().st_mtime:
        table.write_text('static const unsigned char cjk[]={\n' +
            ''.join(','.join(map(str,raw[i:i+64]))+',\n' for i in range(0,len(raw),64))+'};\n')
    return ['-I'+str(ROOT/'build'),'-DLV_CONF_INCLUDE_SIMPLE','-I'+str(LV),'-I'+str(ROOT/'milios')]


def objects(zig,flags):
    src=LV/'src'
    files=[p for d in ('core','misc','draw','draw/sw','hal') for p in sorted((src/d).glob('*.c'))]
    files += [src/(s+'.c') for s in ('font/lv_font','font/lv_font_fmt_txt',
        'font/lv_font_montserrat_16','widgets/lv_label','widgets/lv_btn','widgets/lv_img','extra/lv_extra')]
    stamp=hashlib.sha256((str(flags)+REV).encode()+(ROOT/'milios/lv_conf.h').read_bytes()).hexdigest()[:16]
    out=ROOT/'build/lvobj'/stamp
    out.mkdir(parents=True,exist_ok=True)
    def compile_one(file):
        obj=out/(file.stem+'.o')
        if not obj.exists():
            sp.run([zig,'cc',*flags,'-c',file,'-o',obj],check=True)
        return obj
    with ThreadPoolExecutor(4) as pool:
        return list(pool.map(compile_one,files))
