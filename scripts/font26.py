# Generate MiliOS Mono CJK from the OFL Noto Sans SC variable font.
# Source https://github.com/google/fonts/tree/main/ofl/notosanssc
from PIL import ImageFont,ImageDraw,Image
from pathlib import Path
from struct import pack
root=Path(__file__).resolve().parents[1]
font=ImageFont.truetype(str(root/'build/notosc.ttf'),16)
font.set_variation_by_axes([500])
chars=sorted(set(bytes([a,b]).decode('gb2312','ignore')
                 for a in range(161,248) for b in range(161,255))-{''})
data=bytearray(pack('<H',len(chars)))
for ch in chars:
    data+=pack('<H',ord(ch))
for ch in chars:
    glyph=Image.new('L',(16,16))
    ImageDraw.Draw(glyph).text((0,-5),ch,font=font,fill=255)
    pixels=glyph.tobytes()
    for i in range(0,256,4):
        data.append(sum(((pixels[i+j]+42)//85)<<(6-j*2) for j in range(4)))
(root/'milios/cjk.bin').write_bytes(data)
print(len(chars),len(data))
