# Reads a .suiDoc project file (format version 4 to 8) into Python dicts. See docs/props_v6.md and build/src/Document.cpp.
# Format 7 adds document properties at the end (screen.res, screen.aspect, screen.width, screen.height): returned as "docprops"
# (empty for older files). page_size(doc) gives the page size, 1920 x 1080 when the file has none.
# Tree kinds: 1 Parent, 3 Visual Layer, 4 Action Layer (2 = old layer kind, read as a Visual Layer).
# Object types: 1 Freehand, 2 Polyline (an open one in an Action Layer is its Pathing line), 3 Rectangle, 4 Ellipse, 5 Line, 6 Bezier path.
import struct
def u(fmt,b,o): return struct.unpack_from(fmt,b,o)
def rstr(b,o):
    n=u("<I",b,o)[0]; return b[o+4:o+4+2*n].decode("utf-16-le"), o+4+2*n
def parse(b):
    assert b[:8]==b"SUITEDOC"; ver,n=u("<II",b,8); o=16; objs=[]
    assert 4<=ver<=8, "format %d not handled" % ver   # 8 (sUIte 0.6): bytes as in 7; a Parent node may have a Parent as its parent (groups)
    for _ in range(n):
        oid,typ,stroke,fill=u("<QIII",b,o); filled,vis,locked=b[o+20],b[o+21],b[o+22]
        width=u("<d",b,o+23)[0]; layer=u("<i",b,o+31)[0]; par,node,pc=u("<QQI",b,o+35)
        p=o+55; pts=[u("<dd",b,p+16*i) for i in range(pc)]; p+=16*pc
        extra=u("<I",b,p)[0]; p+=4+extra; closed,nc=b[p],u("<I",b,p+1)[0]; p+=5
        nodes=[]
        for i in range(nc):
            t=u("<I",b,p)[0]; inx,iny,outx,outy=u("<dddd",b,p+4); nodes.append((t,inx,iny,outx,outy)); p+=36
        fill_style=0; fill_start=fill_end=(0.0,0.0); stops=[]; line_cap=0
        if ver>=5:
            fill_style=u("<I",b,p)[0]; fill_start=u("<dd",b,p+4); fill_end=u("<dd",b,p+20); p+=36
            sc=u("<I",b,p)[0]; p+=4
            for i in range(sc): stops.append(u("<dId",b,p)); p+=20
        if ver>=6:
            line_cap=u("<I",b,p)[0]; p+=4
        objs.append(dict(fill_style=fill_style,fill_start=fill_start,fill_end=fill_end,stops=stops,line_cap=line_cap,id=oid,type=typ,stroke=stroke,fill=fill,
                         filled=filled,vis=vis,locked=locked,width=width,layer=layer,parent=par,node=node,pts=pts,extra=extra,closed=closed,nodes=nodes)); o=p
    tc=u("<I",b,o)[0]; o+=4; tree=[]
    for _ in range(tc):
        nid,par,kind,flag=u("<QQIH",b,o); o+=22; name,o=rstr(b,o); typ,o=rstr(b,o); props={}
        if ver>=6:
            pc=u("<I",b,o)[0]; o+=4
            for i in range(pc):
                k,o=rstr(b,o); v,o=rstr(b,o); props[k]=v
        tree.append(dict(id=nid,parent=par,kind=kind,flag=flag,name=name,type=typ,props=props))
    docprops={}
    if ver>=7 and o+4<=len(b):   # (format 8 too)
        dc=u("<I",b,o)[0]; o+=4
        for i in range(dc):
            k,o=rstr(b,o); v,o=rstr(b,o); docprops[k]=v
    return dict(ver=ver,objs=objs,tree=tree,docprops=docprops,end=o,size=len(b))
def page_size(doc):
    # The in-game screen bounds (format 7 screen.width / screen.height); 1920 x 1080 without them.
    def num(k,d):
        try:
            v=int(round(float(doc.get("docprops",{}).get(k,""))))
            return v if v>0 else d
        except ValueError: return d
    return num("screen.width",1920), num("screen.height",1080)
