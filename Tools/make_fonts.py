#!/usr/bin/env python3
"""A DAWEKI rack betűiből (Google Fonts woff2, latin + latin-ext részhalmaz) egy-egy teljes, statikus TTF
a SysAU-nak: Resources/Fonts/. Változó betűnél a kért súlyok külön fájlba kerülnek. Csak akkor kell újra futtatni,
ha a betűk változnak.  Használat: python3 Tools/make_fonts.py"""
import io, os, sys
from fontTools.ttLib import TTFont
from fontTools.merge import Merger
from fontTools.varLib import instancer

SRC = '/Volumes/FEJLESZTESEK/DAWEKI/BUNDLE/Rack/fonts'
OUT = os.path.join(os.path.dirname(__file__), '..', 'Resources', 'Fonts')

# (forrás-alapnév, kimeneti név, súlyok vagy None ha statikus)
FONTS = [
    ('BebasNeue', 'BebasNeue', None),
    ('PlusJakartaSans', 'PlusJakartaSans', [500, 600, 700, 800]),
    ('JetBrainsMono', 'JetBrainsMono', [500, 700]),
]

def load(path, wght):
    f = TTFont(path)
    if wght is not None and 'fvar' in f:
        f = instancer.instantiateVariableFont(f, {'wght': wght}, updateFontNames=True)
    f.flavor = None
    buf = io.BytesIO(); f.save(buf); buf.seek(0)
    return buf

def build(base, name, weights):
    parts = [p for p in (f'{base}-latin.woff2', f'{base}-latin-ext.woff2') if os.path.exists(os.path.join(SRC, p))]
    for w in (weights or [None]):
        bufs = [load(os.path.join(SRC, p), w) for p in parts]
        merged = Merger().merge(bufs) if len(bufs) > 1 else TTFont(bufs[0])
        out = os.path.join(OUT, f'{name}-{w}.ttf' if w else f'{name}.ttf')
        merged.save(out)
        print('kész:', os.path.basename(out))

os.makedirs(OUT, exist_ok=True)
for b, n, w in FONTS: build(b, n, w)
