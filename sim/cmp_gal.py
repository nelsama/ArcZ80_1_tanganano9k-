import sys
st=open('build/rt/stim.bin','rb').read()
tiles=st[0:8192]; sprs=st[8192:16384]; lut=st[16384:16640]; prom=st[16640:16672]
vram=st[16672:16672+1024]; obj=st[16672+1024:16672+1024+256]
def rgbp(c):
    r=29*(c&1)+62*((c>>1)&1)+133*((c>>2)&1)
    g=29*((c>>3)&1)+62*((c>>4)&1)+133*((c>>5)&1)
    b=69*((c>>6)&1)+148*((c>>7)&1)
    return (r,g,b)
def pix(buf,off,x4):
    b=buf[off];k=3-x4
    return (((b>>(4+k))&1)<<1)|((b>>k)&1)
import os
MC=int(os.environ.get('MC','0')); GBK=int(os.environ.get('GBK','0'))
def ext_t(c):
    if MC and (c>>6)==2 and (GBK&4): return 0x100|((GBK&3)<<6)|(c&0x3f)
    return c
def ext_s(c):
    if MC and (c>>4)==2 and (GBK&4): return 0x40|((GBK&3)<<4)|(c&15)
    return c
W,H=256,224
img=[[(0,0,0)]*W for _ in range(H)]
cov=[[False]*W for _ in range(H)]
for y in range(H):
    for x in range(W):
        col=x//8
        yy=(y+16+obj[2*col])&255
        code=ext_t(vram[(yy//8)*32+col])
        xx=x%8
        p=pix(tiles,code*16+(8 if xx<4 else 0)+(yy%8),xx&3)
        if p:
            c=obj[2*col+1]&7
            img[y][x]=rgbp(prom[c*4+p]); cov[y][x]=True
for k in range(8):
    by=255-obj[0x60+4*k+1]; bx=255-obj[0x60+4*k+3]
    if 16<=by<=239:
        for i in range(1,5):
            if 0<=bx-i<256: img[by-16][bx-i]=(0xEF,0xEF,0x00) if k==7 else (0xEF,0xEF,0xEF); cov[by-16][bx-i]=True
for s in range(7,-1,-1):
    b=obj[0x40+4*s:0x44+4*s]
    sx=(b[3]+1)&255; sy=(240-b[0])&255
    if s<3: sy=(sy+1)&255
    code,fx,fy,col=ext_s(b[1]&63),b[1]&64,b[1]&128,b[2]&7
    for ly in range(16):
        for lx in range(16):
            lxf=15-lx if fx else lx; lyf=15-ly if fy else ly
            xb={0:8,1:16,2:24,3:0}[lxf//4]; yb=lyf if lyf<8 else lyf+24
            p=pix(sprs,code*64+xb+yb,lxf%4)
            X,Y=sx+lx,sy+ly-16
            if p and 17<=X<256 and 0<=Y<224:
                img[Y][X]=rgbp(prom[col*4+p]); cov[Y][X]=True
import os
stars=[tuple(map(int,l.split())) for l in open('build/stars.txt')]
sm=[0,194,214,255]
P=(1<<17)-1
base=[row[:] for row in img]
def with_stars(S):
    im=[row[:] for row in base]
    for sx,sy,c in stars:
        pos=((sy<<9)+sx+S)%P
        xs=(pos&511)>>1; ys=pos>>9
        if ((ys&1)^((xs>>3)&1)) and 16<=ys<=239 and not cov[ys-16][xs]:
            im[ys-16][xs]=(sm[((c>>4)&1)<<1|((c>>5)&1)],sm[((c>>2)&1)<<1|((c>>3)&1)],sm[(c&1)<<1|((c>>1)&1)])
    return im
SC_NUM,SC_DEN=3,2
RCP=(2**18+SC_NUM-1)//SC_NUM
un=lambda n:(n*SC_DEN*RCP)//2**18
DISP=int(os.environ.get('DISP','0'))
DST_W,DST_H={0:((224*SC_NUM+SC_DEN-1)//SC_DEN,(288*SC_NUM+SC_DEN-1)//SC_DEN),1:(224,288),2:(576,448),3:(576,448)}[DISP]
XO=(720-DST_W)//2; YO=(480-DST_H)//2
fr=[tuple(int(l[i:i+2],16) for i in (0,2,4)) for l in open('build/rt/frame.txt').read().split()][:720*480]
def run(img):
  bad=0;tot=0;first=[]
  for v in range(480):
      for h in range(720):
          sx=h-XO; sy=v-YO
          exp=(0,0,0)
          if 0<=sx<DST_W and 0<=sy<DST_H:
              if DISP==0: x=un(sy); y=223-un(sx)
              elif DISP==1: x=sy; y=223-sx
              elif DISP==2: x=sx//2; y=sy//2
              else: x=287-sx//2; y=223-sy//2
              if x<256 and 0<=y<224: exp=img[y][x]
          got=fr[v*720+h]; tot+=1
          if got!=exp:
              bad+=1
              if len(first)<40: first.append((h,v,got,exp))
  return tot,bad,first
best=None
for S in range(16):
  tot,bad,first=run(with_stars(S))
  if best is None or bad<best[1]: best=(S,bad,tot,first)
print('mejor scrollpos',best[0],'pixeles',best[2],'distintos',best[1],best[3])
