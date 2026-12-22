"""Réduit les polices de l'app : caractères latins et graisses utilisées. Autres écritures : police de secours.

python -I tools/reduce_fonts.py <polices complètes> <dossier de sortie>   (pip install fonttools brotli)
Sources complètes : Google Fonts, Inter et Montserrat (licence OFL).
"""
import sys,os,brotli
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
from fontTools import subset
src,dst=sys.argv[1:3]
U=[*range(0x20,0x7f),*range(0xa0,0x250),*range(0x2b0,0x370),*range(0x1e00,0x1f00),*range(0x2000,0x2070),*range(0x2070,0x20a0),*range(0x20a0,0x20c1),0x2116,0x2122,*range(0x2190,0x219a),0x2212,0x2248,0x2260,0x2264,0x2265,0x25cf,0x2713,0xfeff]
for n,lim in (('Inter.ttf',{'opsz':14,'wght':(400,800)}),('Montserrat.ttf',{'wght':(600,900)}),('Montserrat-Italic.ttf',{'wght':(600,900)})):
    f=TTFont(f'{src}/{n}'); print(n,{a.axisTag:(a.minValue,a.defaultValue,a.maxValue) for a in f['fvar'].axes})
    o=subset.Options(); o.layout_features=['kern','mark','mkmk','ccmp','locl','calt','liga','tnum','lnum','case','frac','sups']; o.name_IDs=['*']; o.notdef_outline=True; o.hinting=False
    s=subset.Subsetter(o); s.populate(unicodes=U); s.subset(f); f.save(f'{dst}/tmp.ttf'); f=TTFont(f'{dst}/tmp.ttf')
    f=instancer.instantiateVariableFont(f,{k:v for k,v in lim.items() if k in {a.axisTag for a in f['fvar'].axes}})
    f.save(f'{dst}/{n}')
    b=lambda p:len(brotli.compress(open(p,'rb').read(),quality=5))
    print('  ',os.path.getsize(f'{src}/{n}')//1024,'->',os.path.getsize(f'{dst}/{n}')//1024,'Ko ; transféré',b(f'{src}/{n}')//1024,'->',b(f'{dst}/{n}')//1024)
os.remove(f'{dst}/tmp.ttf')
