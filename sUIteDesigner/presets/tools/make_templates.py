# Writes the frame templates in presets/frames. Run: python make_templates.py ../frames
import struct, sys, os
def rgb(r,g,b): return r | g<<8 | b<<16
def darker(c, f=0.55): return rgb(int((c&255)*f), int((c>>8&255)*f), int((c>>16&255)*f))
def s16(t): return struct.pack("<I",len(t))+t.encode("utf-16-le")
HEALTH=rgb(40,200,60); MANA=rgb(40,110,230); XP=rgb(150,70,210)
BARS={"Health","Mana","XP"}   # bars are Action Layers; window and chat parts are Visual Layers
WINDOW=rgb(28,32,40); TITLE=rgb(60,72,90); CHAT=rgb(20,24,30); INPUT=rgb(45,52,64)
def doc(parent_name, parent_type, layers):
    objs=b""; tree=struct.pack("<QQIH",1,0,1,1)+s16(parent_name)+s16(parent_type); n=0
    for i,(name,(x0,y0,x1,y1),fill) in enumerate(layers):
        node=2+2*i; oid=node+1
        pts=[(x0,y0),(x1,y0),(x1,y1),(x0,y1)]
        o=struct.pack("<QIII",oid,6,darker(fill),fill)+bytes([1,1,0])+struct.pack("<d",2.0)
        o+=struct.pack("<iQQI",0,1,node,4)+b"".join(struct.pack("<dd",*p) for p in pts)
        o+=struct.pack("<I",0)+bytes([1])+struct.pack("<I",4)+b"".join(struct.pack("<Idddd",0,x,y,x,y) for x,y in pts)
        objs+=o; n+=1
        kind,typ=(4,"Action Layer") if name in BARS else (3,"Visual Layer")   # tree kinds: 1 Parent, 3 Visual Layer, 4 Action Layer
        tree+=struct.pack("<QQIH",node,1,kind,1)+s16(name)+s16(typ)
    return b"SUITEDOC"+struct.pack("<II",4,n)+objs+struct.pack("<I",1+n)+tree
T={
 "player":   ("Player","Player Frame",[("Health",(60,40,360,80),HEALTH),("Mana",(60,86,360,104),MANA),("XP",(60,110,360,122),XP)]),
 "target":   ("Target","Target Frame",[("Health",(420,40,720,80),HEALTH),("Mana",(420,86,720,104),MANA)]),
 "focus":    ("Focus","Focus Frame",[("Health",(420,160,660,190),HEALTH),("Mana",(420,196,660,210),MANA)]),
 "pet":      ("Pet","Pet Frame",[("Health",(60,160,260,184),HEALTH),("Mana",(60,190,260,202),MANA)]),
 "settings": ("Settings","Settings Window",[("Window",(660,240,1260,840),WINDOW),("Title bar",(660,240,1260,280),TITLE)]),
 "chat":     ("Chat","Chat Widget",[("Chat box",(20,700,520,980),CHAT),("Input line",(20,990,520,1020),INPUT)]),
}
out=sys.argv[1]; os.makedirs(out,exist_ok=True)
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); import suidoc
for k,(pn,pt,ls) in T.items():
    b=doc(pn,pt,ls); d=suidoc.parse(b); assert d["end"]==len(b)
    open(os.path.join(out,k+".suiDoc"),"wb").write(b)
    print(k, len(b), "bytes:", pn, "->", ", ".join(t["name"] for t in d["tree"][1:]))
