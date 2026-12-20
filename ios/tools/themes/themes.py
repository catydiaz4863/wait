"""Turns the colors sampled from the theme board (colors.json) into every token of the
looks, nudging a shade only where text would be hard to read, and checks them the way
ThemeTests does. Writes themes.json; the Swift in Theme.swift (Name.spec) was made from it.
Run: python3 tools/themes/themes.py"""
import json, os
HERE = os.path.dirname(os.path.abspath(__file__))
C = json.load(open(os.path.join(HERE, 'colors.json')))
def rgb(h): return ((h>>16)&255,(h>>8)&255,h&255)
def hx(s): return int(s,16)
def mix(a,b,t):
    A,B=rgb(a),rgb(b); return sum(int(round(A[i]+(B[i]-A[i])*t))<<(16-8*i) for i in range(3))
def lum(h):
    def l(v):
        v/=255; return v/12.92 if v<=0.03928 else ((v+0.055)/1.055)**2.4
    r,g,b=rgb(h); return 0.2126*l(r)+0.7152*l(g)+0.0722*l(b)
def con(a,b):
    x,y=lum(a),lum(b); return (max(x,y)+.05)/(min(x,y)+.05)
def nudge(c,toward,against,ratio):
    t=0.0; base=c
    while min(con(c,x) for x in against)<ratio and t<1:
        t+=0.01; c=mix(base,toward,t)
    assert min(con(c,x) for x in against)>=ratio-1e-9,(hex(base),ratio)
    return c
W,K=0xFFFFFF,0
STATUS={'light':[0x3D7354,0x8A5A12,0xA8323E,0x9A4A2E,0x66647C,0xC23B3B],
        'lightHigh':[0x23503A,0x664000,0x841C28,0x76341C,0x4A485E,0x9E1F1F],
        'dark':[0x86C29F,0xE2B866,0xF09097,0xE7A184,0xB4B2CA,0xFF8A8A],
        'darkHigh':[0xABDEC0,0xF2D08F,0xFFB5B8,0xF6C2A8,0xD3D1E5,0xFFB8B8]}

# theme: key, swift case, label, accent swatch index, (optional per-look accent override)
THEMES=[("Midnight & Brass","midnightBrass","midnight",1,{}),
("Autumn Ember","autumnEmber","autumn",1,{}),
("Rose Garden","roseGarden","rose",3,{}),
("Velvet Dusk","velvetDusk","blue",3,{}),
("Emerald & Honey","emeraldHoney","sage",3,{}),
("Dark Tropic","darkTropic","tropic",1,{}),
("Sugar Tide","sugarTide","sugar",1,{'light':3}),
("Peony Cream","peonyCream","peony",3,{}),
("Pure","pure","paper",1,{}),
("Obsidian","obsidian","obsidian",3,{}),
("Merlot Noir","merlotNoir","merlot",3,{}),
("Black Diamond","blackDiamond","diamond",4,{}),
("Wasabi & Clay","wasabiClay","wasabi",3,{}),
("Night Sea","nightSea","nightsea",4,{}),
("Lotus Lagoon","lotusLagoon","lotus",3,{}),
("Violet Hour","violetHour","violet",4,{}),
("Firefly Night","fireflyNight","firefly",0,{}),
("Peach Fizz","peachFizz","peach",1,{}),
("Berry Limeade","berryLimeade","limeade",2,{}),
("Razzleberry","razzleberry","razz",2,{}),
("Cosmic Candy","cosmicCandy","candy",3,{})]

def light(t,key,high,accent):
    body=7.0 if high else 4.5
    s=C[t]['LHC' if high else 'LR']
    bg=hx(s['bg']); soft=hx(s['bub']); prim=hx(s['chip'])
    # High contrast pages stay light enough for the shared status colors (7:1).
    bg=nudge(bg,W,[0x23503A,0x664000,0x841C28,0x76341C,0x4A485E,0x9E1F1F] if high else [0x3D7354,0x8A5A12,0xA8323E,0x9A4A2E,0x66647C,0xC23B3B],body)
    chip=mix(soft,W,0.7 if high else 0.45)
    primary=nudge(prim,K,[W,bg],body)
    text=nudge(mix(primary,K,0.55 if high else 0.45),K,[bg,W,chip,soft],12 if high else 9)
    sec=nudge(mix(text,bg,0.2 if high else 0.38),text,[bg,W,chip],body)
    comp=accent
    while lum(comp)<0.45: comp=mix(comp,W,0.04)
    compSoft=mix(comp,W,0.6)
    accText=nudge(mix(accent,K,0.4),K,[comp,compSoft,bg,W],body)
    border=mix(bg,text,0.40 if high else 0.12)
    strong=nudge(mix(bg,text,0.6 if high else 0.42),text,[bg],3.0)
    action=nudge(mix(primary,sec,0.5),K,[W],4.5)
    return dict(background=bg,surface=W,surfaceSecondary=chip,text=text,secondaryText=sec,primary=primary,onPrimary=W,
                primarySoft=soft,complementary=comp,complementarySoft=compSoft,onComplementary=accText,border=border,
                strongBorder=strong,secondaryAction=action)

def dark(t,key,high,accent,lightBg):
    body=7.0 if high else 4.5
    s=C[t]['DHC' if high else 'DR']
    bg=hx(s['bg'])
    while con(bg,K)>=1.9: bg=mix(bg,K,0.05)
    surface=mix(bg,W,0.07); chip=mix(bg,W,0.14)
    stat=STATUS['darkHigh' if high else 'dark']
    for c in stat: assert con(c,surface)>=body, (t,hex(c))
    text=W if high else nudge(mix(lightBg,W,0.3),W,[bg,surface,chip],7.5)
    sec=nudge(mix(text,bg,0.14 if high else 0.30),text,[bg,surface,chip],body)
    primary=nudge(hx(s['chip']),W,[bg,surface],body)
    assert con(primary,bg)>=body
    soft=nudge(hx(s['bub']),bg,[text],body)
    comp=mix(accent,bg,0.74); compSoft=mix(accent,bg,0.86)
    accText=nudge(mix(accent,W,0.7 if high else 0.45),W,[comp,compSoft,bg,surface],body)
    border=mix(bg,W,0.3 if high else 0.16)
    strong=nudge(mix(bg,W,0.55 if high else 0.42),W,[bg],3.0)
    action=nudge(mix(hx(s['chip']),K,0.35),K,[W],4.5)
    return dict(background=bg,surface=surface,surfaceSecondary=chip,text=text,secondaryText=sec,primary=primary,onPrimary=bg,
                primarySoft=soft,complementary=comp,complementarySoft=compSoft,onComplementary=accText,border=border,
                strongBorder=strong,secondaryAction=action)

out=[]
for label,case,raw,ai,over in THEMES:
    sw=[hx(x) for x in C[label]['sw']]
    acc=lambda look: sw[over.get(look,ai)]
    looks={'light':light(label,raw,False,acc('light')),'lightHigh':light(label,raw,True,acc('light'))}
    looks['dark']=dark(label,raw,False,acc('dark'),looks['light']['background'])
    looks['darkHigh']=dark(label,raw,True,acc('dark'),looks['light']['background'])
    # checks the Swift tests make
    for name,L in looks.items():
        high=name.endswith('High'); body=7.0 if high else 4.5
        for bg in (L['background'],L['surface']):
            for k in ('text','secondaryText','primary','onComplementary'): assert con(L[k],bg)>=body,(label,name,k)
            for c in STATUS[name]: assert con(c,bg)>=body,(label,name,'status',hex(c),hex(bg))
        for a,b in [('secondaryText','surfaceSecondary'),('text','surfaceSecondary'),('onPrimary','primary'),('text','primarySoft'),
                    ('onComplementary','complementary'),('onComplementary','complementarySoft')]:
            assert con(L[a],L[b])>=body,(label,name,a,b,con(L[a],L[b]))
        assert con(W,L['secondaryAction'])>=4.5
        assert con(L['strongBorder'],L['background'])>=3
        icon=L['text'] if high else L['secondaryText']
        assert con(icon,L['surface'])>=3 and con(L['primary'],L['surface'])>=3
    for d in ('','dark'):
        r,h=looks[d or 'light'] if d else looks['light'],looks[(d+'High') if d else 'lightHigh']
        assert con(h['text'],h['background'])>con(r['text'],r['background']),(label,d,'text')
        assert con(h['secondaryText'],h['surface'])>con(r['secondaryText'],r['surface']),(label,d,'sec')
        assert con(h['border'],h['surface'])>con(r['border'],r['surface']),(label,d,'border')
    out.append(dict(label=label,case=case,raw=raw,sw=sw,looks=looks,desc=None))
json.dump(out,open(os.path.join(HERE, 'themes.json'), 'w'))
for o in out:
    print(o['label']); [print('  ',k,{a:'%06X'%v for a,v in L.items() if a in('background','primary','primarySoft','complementary','text')}) for k,L in o['looks'].items()]
