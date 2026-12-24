#!/usr/bin/env python3
"""Read the actual PNG screenshot from the old Game render. Standard-library
only; validate PNG shape/CRC and bounded deflate/filter decoding. This is
an independent local marker check, not a fake screen or JEI success claim."""
import pathlib, struct, sys, zlib
p=pathlib.Path(sys.argv[1]); data=p.read_bytes()
assert 8<len(data)<32*1024*1024 and data[:8]==b'\x89PNG\r\n\x1a\n', 'invalid PNG'
i=8; chunks=[]; info=None; ended=False
while i<len(data):
 assert i+12<=len(data),'truncated PNG chunk'
 n=struct.unpack_from('>I',data,i)[0];t=data[i+4:i+8];assert i+12+n<=len(data),'truncated PNG data'
 raw=data[i+8:i+8+n];crc=struct.unpack_from('>I',data,i+8+n)[0];assert zlib.crc32(t+raw)&0xffffffff==crc,'PNG CRC mismatch'
 if t==b'IHDR': assert info is None and n==13;info=struct.unpack('>IIBBBBB',raw)
 if t==b'IDAT':chunks.append(raw)
 if t==b'IEND':ended=True;break
 i+=12+n
assert ended and info and chunks,'incomplete PNG'
w,h,depth,color,compression,filter_method,interlace=info
assert 0<w<=4096 and 0<h<=4096 and depth==8 and color in (2,6) and compression==filter_method==interlace==0,'unsupported screenshot format'
bpp=3 if color==2 else 4;stride=w*bpp;expected=h*(stride+1)
assert expected<=64*1024*1024,'decoded image size limit'
dec=zlib.decompressobj();raw=dec.decompress(b''.join(chunks),expected+1);assert len(raw)==expected and dec.eof and not dec.unconsumed_tail and not dec.unused_data,'invalid bounded PNG size'
def paeth(a,b,c):
 q=a+b-c;pa,pb,pc=abs(q-a),abs(q-b),abs(q-c)
 return a if pa<=pb and pa<=pc else b if pb<=pc else c
prior=bytearray(stride);magenta=green=cyan=0
for y in range(h):
 pos=y*(stride+1);f=raw[pos];row=bytearray(raw[pos+1:pos+stride+1]);assert f<=4,'bad PNG filter'
 for x in range(stride):
  a=row[x-bpp] if x>=bpp else 0;b=prior[x];c=prior[x-bpp] if x>=bpp else 0
  if f==1:row[x]=(row[x]+a)&255
  elif f==2:row[x]=(row[x]+b)&255
  elif f==3:row[x]=(row[x]+((a+b)//2))&255
  elif f==4:row[x]=(row[x]+paeth(a,b,c))&255
 if y<min(h,150):
  for x in range(min(w,180)):
   r,g,b=row[x*bpp:x*bpp+3];magenta+=r>200 and g<80 and b>200;green+=r<100 and g>180 and b<100;cyan+=r<80 and g>200 and b>200
 prior=row
print(f'Actual screenshot markers: size={w}x{h}, magenta={magenta}, green={green}, cyan={cyan}')
assert magenta>30 and green>10 and cyan>30,'No verified local guest drawn marker'
