"""Recolors the wait. wordmark (wordmark-mask.png: white = the letters) into an app icon
and a small Settings preview for every theme. Colors come from themes.json (run themes.py
first). Run: python3 tools/themes/icons.py

One version per icon, the same in light and dark home screens: what you pick in Settings
is what you get. (With a light and a dark version, most light ones came out pink, so
picking Velvet Dusk on a light home screen looked like nothing changed.)"""
import json, os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, '..', '..', 'Wait', 'Resources', 'Assets.xcassets')
MASK = Image.open(os.path.join(HERE, 'wordmark-mask.png')).convert('L')
# Rose Garden is the main icon; the others are "Icon-<Theme>". (They were "AppIcon-…" with
# a light and a dark version. iPhone keeps showing the picture it saved for a name, so the
# one-version icons got new names to show up at all.)
ICON_SET = {'roseGarden': 'AppIcon'}

APPICON = {"images": [{"filename": "icon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
           "info": {"author": "xcode", "version": 1}}
PREVIEW = {"images": [{"filename": "icon.png", "idiom": "universal"}], "info": {"author": "xcode", "version": 1}}
# The light, pale ones keep their light look; the rest use their deep, signature look.
LIGHT_ICONS = {'roseGarden', 'pure'}


def rgb(h):
    return ((h >> 16) & 255, (h >> 8) & 255, h & 255)


def icon(back, letters):
    return Image.composite(Image.new('RGB', MASK.size, rgb(letters)), Image.new('RGB', MASK.size, rgb(back)), MASK)


def colors(theme):
    looks = theme['looks']
    if theme['case'] in ('obsidian', 'midnightBrass'):  # moody ones: dark icon, light letters
        return looks['darkHigh']['background'], looks['dark']['primary']
    if theme['case'] in LIGHT_ICONS:
        return looks['lightHigh']['primarySoft'], looks['light']['primary']
    return looks['dark']['background'], looks['dark']['primary']


for theme in json.load(open(os.path.join(HERE, 'themes.json'))):
    case = theme['case']
    title = case[0].upper() + case[1:]
    image = icon(*colors(theme))
    folder = os.path.join(ASSETS, ICON_SET.get(case, 'Icon-' + title) + '.appiconset')
    os.makedirs(folder, exist_ok=True)
    for old in ('icon-light.png', 'icon-dark.png'):
        if os.path.exists(os.path.join(folder, old)): os.remove(os.path.join(folder, old))
    image.save(os.path.join(folder, 'icon.png'))
    json.dump(APPICON, open(os.path.join(folder, 'Contents.json'), 'w'), indent=2)
    folder = os.path.join(ASSETS, 'IconPreview-' + title + '.imageset')
    os.makedirs(folder, exist_ok=True)
    for old in ('light.png', 'dark.png'):
        if os.path.exists(os.path.join(folder, old)): os.remove(os.path.join(folder, old))
    image.resize((180, 180), Image.LANCZOS).save(os.path.join(folder, 'icon.png'))
    json.dump(PREVIEW, open(os.path.join(folder, 'Contents.json'), 'w'), indent=2)
    print(case, 'done')
