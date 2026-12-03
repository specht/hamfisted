#!/usr/bin/env python3
"""Baut die Symbolschrift der App aus den Tabler Icons (MIT-Lizenz).

Die Schrift aus dem Paket flutter_tabler_icons hat nur die Strichstärke 2,
die neben Schaltern und Text recht schwer wirkt. Das Webfont-Paket von Tabler
liefert auch dünnere Schnitte (200: Strich 1, 300: Strich 1,5). Dieses Skript
nimmt aus einem davon nur die Symbole, die lib/ verwendet (AppIcons.name),
dazu gefüllte Symbole (name_filled) aus der Füll-Schrift, und schreibt

  assets/fonts/tabler-icons-app.ttf   die Teilschrift
  lib/icons.dart                       class AppIcons mit den Codepunkten

Aufruf: scripts/icon_font.py [--weight 300] [--version 3.55.0]
Ein neues Symbol: im Code AppIcons.<name> schreiben (Name wie auf
tabler.io/icons, Bindestriche als _), Skript erneut laufen lassen.
"""

import argparse
import io
import re
import subprocess
import sys
import tarfile
from pathlib import Path

from fontTools import subset
from fontTools.merge import Merger
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / '.lokal' / 'tabler'
FONT_OUT = ROOT / 'assets' / 'fonts' / 'tabler-icons-app.ttf'
DART_OUT = ROOT / 'lib' / 'icons.dart'
FAMILY = 'TablerIconsApp'


def webfont(version: str) -> Path:
    """Entpacktes @tabler/icons-webfont, beim ersten Mal per npm geholt."""
    target = CACHE / version
    if not (target / 'package').exists():
        target.mkdir(parents=True, exist_ok=True)
        tgz = subprocess.run(
            ['npm', 'pack', f'@tabler/icons-webfont@{version}', '--silent'],
            cwd=target, check=True, capture_output=True, text=True,
        ).stdout.strip().splitlines()[-1]
        with tarfile.open(target / tgz) as t:
            t.extractall(target, filter='data')
    return target / 'package' / 'dist'


def codepoints(css: Path) -> dict[str, int]:
    return {
        name.replace('-', '_'): int(code, 16)
        for name, code in re.findall(
            r'\.ti-([\w-]+):before\s*\{\s*content:\s*"\\([0-9a-f]+)"',
            css.read_text())
    }


def used_names() -> list[str]:
    names = set()
    for f in (ROOT / 'lib').rglob('*.dart'):
        if f == DART_OUT:
            continue
        names.update(re.findall(r'\bAppIcons\.([a-z0-9_]+)', f.read_text()))
    return sorted(names)


def subset_font(path: Path, codes: list[int]) -> TTFont:
    opts = subset.Options()
    opts.layout_features = []
    opts.name_IDs = ['*']
    opts.notdef_outline = True
    font = TTFont(path)
    s = subset.Subsetter(opts)
    s.populate(unicodes=codes)
    s.subset(font)
    return font


def center_glyphs(font: TTFont) -> None:
    """Tabler setzt jedes Symbol linksbündig in sein Feld; schmale wie das §
    stehen dann neben der Mitte. Waagerecht mittig setzen, senkrecht bleibt."""
    glyf, hmtx = font['glyf'], font['hmtx']
    for name in font.getGlyphOrder():
        g = glyf[name]
        if g.numberOfContours <= 0:
            continue
        advance, _ = hmtx[name]
        dx = round(advance / 2 - (g.xMin + g.xMax) / 2)
        g.coordinates.translate((dx, 0))
        g.recalcBounds(glyf)
        hmtx[name] = (advance, g.xMin)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--weight', default='300', choices=['200', '300', '400'])
    ap.add_argument('--version', default='3.55.0')
    args = ap.parse_args()

    dist = webfont(args.version)
    suffix = '' if args.weight == '400' else f'-{args.weight}'
    outline_cp = codepoints(dist / f'tabler-icons{suffix}.css')
    # In der Füll-Schrift heißen die Symbole wie die Umrisse (ti-star)
    filled_cp = {f'{n}_filled': cp for n, cp in
                 codepoints(dist / 'tabler-icons-filled.css').items()}

    names = used_names()
    outline, filled, missing = {}, {}, []
    for n in names:
        if n in outline_cp:
            outline[n] = outline_cp[n]
        elif n in filled_cp:
            filled[n] = filled_cp[n]
        else:
            missing.append(n)
    if missing:
        print('Unbekannte Symbole:', ', '.join(missing), file=sys.stderr)
        return 1

    parts = [subset_font(dist / 'fonts' / f'tabler-icons{suffix}.ttf',
                         list(outline.values()))]
    if filled:
        parts.append(subset_font(dist / 'fonts' / 'tabler-icons-filled.ttf',
                                 list(filled.values())))
    buffers = []
    for p in parts:
        b = io.BytesIO()
        p.save(b)
        b.seek(0)
        buffers.append(b)
    font = Merger().merge(buffers) if len(buffers) > 1 else TTFont(buffers[0])
    center_glyphs(font)
    FONT_OUT.parent.mkdir(parents=True, exist_ok=True)
    font.save(FONT_OUT)
    (FONT_OUT.parent / 'tabler-icons-LICENSE.txt').write_text(
        (dist.parent / 'LICENSE').read_text())

    lines = [
        '// Erzeugt von scripts/icon_font.py, nicht von Hand bearbeiten.',
        f'// Tabler Icons {args.version} (MIT), Schnitt {args.weight}.',
        "import 'package:flutter/widgets.dart';",
        '',
        'class AppIcons {',
        '  AppIcons._();',
        '',
    ]
    for n in names:
        cp = outline.get(n, filled.get(n))
        lines.append(f"  static const IconData {n} = "
                     f"IconData(0x{cp:x}, fontFamily: '{FAMILY}');")
    lines.append('}')
    DART_OUT.write_text('\n'.join(lines) + '\n')
    print(f'{len(names)} Symbole, {FONT_OUT.stat().st_size} Bytes, '
          f'Schnitt {args.weight}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
