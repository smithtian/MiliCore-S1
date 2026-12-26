"""Emit RV32I instructions and an independent expected (rd,value) trace."""
from pathlib import Path
from random import Random
rng = Random(70335)
out = Path(__file__).resolve().parents[1]/'build'
reg = [0]*32
words, trace = [], []
def emit(word, rd, result):
    words.append(f'{word:08x}')
    reg[rd] = result & 0xffffffff
    trace.append(f'{rd:02x}{reg[rd]:08x}')
def signed(x):
    return x if x < 2**31 else x - 2**32
for rd in range(1,32):
    high = rng.randrange(1<<20)<<12
    emit(high | rd<<7 | 0x37,rd,high)
for i in range(4096):
    rd = rng.randrange(1,32)
    rs = rng.randrange(32) if i%3==0 else reg_last
    rt = rng.randrange(32)
    immediate = rng.randrange(2)
    f = rng.randrange(8)
    alt = rng.randrange(2) if f==5 or (not immediate and f==0) else 0
    a = reg[rs]
    if immediate:
        field = rng.randrange(4096) if f not in (1,5) else rt | alt<<10
        b = (field if field<2048 else field-4096) & 0xffffffff
    else:
        field = rt | alt<<10
        b = reg[rt]
    n = b&31
    result = [a-b if alt else a+b, a<<n, int(signed(a)<signed(b)), int(a<b),
              a^b, (signed(a) if alt else a)>>n, a|b, a&b][f]
    emit(field<<20 | rs<<15 | f<<12 | rd<<7 | (0x13 if immediate else 0x33),rd,result)
    reg_last=rd
# Each pair uses all eight M instructions, including immediately forwarded inputs.
def load(rd,v):
    hi=(v+2048)&0xfffff000
    emit(hi | rd<<7 | 0x37,rd,hi)
    emit((v&4095)<<20 | rd<<15 | rd<<7 | 0x13,rd,v)
limits=[0,1,2,0x7fffffff,0x80000000,0x80000001,0xfffffffe,0xffffffff]
pairs=[(x,y) for x in limits for y in limits]
pairs.extend((rng.getrandbits(32),rng.getrandbits(32)) for _ in range(256))
for a,b in pairs:
    load(1,a)
    load(2,b)
    x,y=signed(a),signed(b)
    q=abs(x)//abs(y) if b else -1
    if b and (x<0)!=(y<0):
        q=-q
    values=[a*b,(x*y)>>32,(x*b)>>32,(a*b)>>32,q,a//b if b else -1,
            x-q*y,a%b if b else a]
    for f,val in enumerate(values):
        emit(1<<25 | 2<<20 | 1<<15 | f<<12 | 3<<7 | 0x33,3,val)
assert len(words)==7967
(out/'alu.hex').write_text('\n'.join(words+['0000006f']*(8192-len(words)))+'\n')
(out/'expected.hex').write_text('\n'.join(trace)+'\n')
