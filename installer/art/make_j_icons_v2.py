# Pixel J icons in the WAOV rainbow W style (black rounded tile, pixel blocks, white outline, color bands per row).
# amelia-rainbow-j = rainbow bands, miles-red-j = red bands. Run: python make_j_icons_v2.py
from PIL import Image, ImageDraw
import os
HERE = os.path.dirname(os.path.abspath(__file__))
S, C, OUT = 1024, 112, 22          # canvas, cell size, white outline
# 7 rows x 6 cols pixel J
J = ["######",
     "..##..",
     "...##.",
     "...##.",
     "##.##.",
     "##.##.",
     ".####."]
J = ["######",
     "...##.",
     "...##.",
     "...##.",
     "##.##.",
     "##.##.",
     ".###.."]
RAINBOW = [(255,20,80),(255,110,0),(255,215,0),(20,200,60),(0,225,255),(20,110,255),(150,20,255)]
RED = [(255,140,140),(255,90,90),(255,45,45),(235,10,20),(200,0,15),(160,0,10),(115,0,5)]

def build(name, bands):
    img = Image.new("RGBA", (S, S), (0,0,0,0)); d = ImageDraw.Draw(img)
    d.rounded_rectangle((16,16,S-16,S-16), 190, fill=(16,18,24,255))
    cols, rows = len(J[0]), len(J)
    x0 = (S - cols*C)//2; y0 = (S - rows*C)//2
    cells = [(c, r) for r in range(rows) for c in range(cols) if J[r][c] == "#"]
    for c, r in cells:   # white outline pass
        d.rectangle((x0+c*C-OUT, y0+r*C-OUT, x0+(c+1)*C+OUT-1, y0+(r+1)*C+OUT-1), fill=(255,255,255,255))
    for c, r in cells:
        d.rectangle((x0+c*C, y0+r*C, x0+(c+1)*C-1, y0+(r+1)*C-1), fill=bands[r]+(255,))
    small = img.resize((256,256), Image.LANCZOS)
    small.save(os.path.join(HERE, f"{name}-256.png"))
    small.save(os.path.join(HERE, f"{name}.ico"), sizes=[(256,256),(128,128),(64,64),(48,48),(32,32),(16,16)])
    return small

a = build("amelia-rainbow-j", RAINBOW); b = build("miles-red-j", RED)
p = Image.new("RGBA", (540, 280), (40,40,40,255)); p.paste(a, (10,12), a); p.paste(b, (274,12), b)
p.save(os.path.join(HERE, "j-icons-preview.png")); print("ok")
