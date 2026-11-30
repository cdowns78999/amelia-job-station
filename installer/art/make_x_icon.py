from PIL import Image, ImageDraw
import os, sys
S,C,OUT=1024,112,22
X=["##...##","###.###",".#####.","..###..",".#####.","###.###","##...##"]
RED=[(255,140,140),(255,90,90),(255,45,45),(235,10,20),(200,0,15),(160,0,10),(115,0,5)]
img=Image.new("RGBA",(S,S),(0,0,0,0));d=ImageDraw.Draw(img)
d.rounded_rectangle((16,16,S-16,S-16),190,fill=(16,18,24,255))
cols,rows=len(X[0]),len(X);x0=(S-cols*C)//2;y0=(S-rows*C)//2
cells=[(c,r) for r in range(rows) for c in range(cols) if X[r][c]=="#"]
for c,r in cells: d.rectangle((x0+c*C-OUT,y0+r*C-OUT,x0+(c+1)*C+OUT-1,y0+(r+1)*C+OUT-1),fill=(255,255,255,255))
for c,r in cells: d.rectangle((x0+c*C,y0+r*C,x0+(c+1)*C-1,y0+(r+1)*C-1),fill=RED[r]+(255,))
s=img.resize((256,256),Image.LANCZOS)
for out in sys.argv[1:]:
    s.save(os.path.join(out,"uninstall-256.png")); s.save(os.path.join(out,"uninstall.ico"),sizes=[(256,256),(128,128),(64,64),(48,48),(32,32),(16,16)])
