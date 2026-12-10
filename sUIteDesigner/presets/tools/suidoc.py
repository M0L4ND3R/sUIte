# Reads a .suiDoc project file (format version 4 or 5) into Python dicts.
# Tree kinds: 1 Parent, 3 Visual Layer, 4 Action Layer (2 = old layer kind, read as a Visual Layer).
import struct
def u(fmt,b,o): return struct.unpack_from(fmt,b,o)
def rstr(b,o):
    n=u("<I",b,o)[0]; return b[o+4:o+4+2*n].decode("utf-16-le"), o+4+2*n
def parse(b):
    assert b[:8]==b"SUITEDOC"; ver,n=u("<II",b,8); o=16; objs=[]
    for _ in range(n):
        oid,typ,stroke,fill=u("<QIII",b,o); filled,vis,locked=b[o+20],b[o+21],b[o+22]
        width=u("<d",b,o+23)[0]; layer=u("<i",b,o+31)[0]; par,node,pc=u("<QQI",b,o+35)
        p=o+55; pts=[u("<dd",b,p+16*i) for i in range(pc)]; p+=16*pc
        extra=u("<I",b,p)[0]; p+=4+extra; closed,nc=b[p],u("<I",b,p+1)[0]; p+=5
        nodes=[]
        for i in range(nc):
            t=u("<I",b,p)[0]; inx,iny,outx,outy=u("<dddd",b,p+4); nodes.append((t,inx,iny,outx,outy)); p+=36
        fill_style=0
        if ver>=5:
            fill_style=u("<I",b,p)[0]; p+=4+32; stops=u("<I",b,p)[0]; p+=4+20*stops
        objs.append(dict(fill_style=fill_style,id=oid,type=typ,stroke=stroke,fill=fill,filled=filled,vis=vis,locked=locked,width=width,layer=layer,parent=par,node=node,pts=pts,extra=extra,closed=closed,nodes=nodes)); o=p
    tc=u("<I",b,o)[0]; o+=4; tree=[]
    for _ in range(tc):
        nid,par,kind,flag=u("<QQIH",b,o); o+=22; name,o=rstr(b,o); typ,o=rstr(b,o); tree.append(dict(id=nid,parent=par,kind=kind,flag=flag,name=name,type=typ))
    return dict(ver=ver,objs=objs,tree=tree,end=o,size=len(b))
