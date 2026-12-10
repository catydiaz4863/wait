"""Recolors the wait. wordmark (wordmark-mask.png: white = the letters) into an app icon
and a small Settings preview for every theme, light and dark. Colors come from themes.json
(run themes.py first). Run: python3 tools/themes/icons.py"""
import json, os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, '..', '..', 'Wait', 'Resources', 'Assets.xcassets')
MASK = Image.open(os.path.join(HERE, 'wordmark-mask.png')).convert('L')
# The icon files keep the names of the first themes, so an icon picked then stays valid.
ICON_SET = {'roseGarden': 'AppIcon', 'emeraldHoney': 'AppIcon-Olive', 'velvetDusk': 'AppIcon-Blueberry', 'pure': 'AppIcon-Paper'}

APPICON = {"images": [
    {"filename": "icon-light.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"},
    {"appearances": [{"appearance": "luminosity", "value": "dark"}], "filename": "icon-dark.png",
     "idiom": "universal", "platform": "ios", "size": "1024x1024"}], "info": {"author": "xcode", "version": 1}}
PREVIEW = {"images": [
    {"filename": "light.png", "idiom": "universal"},
    {"appearances": [{"appearance": "luminosity", "value": "dark"}], "filename": "dark.png", "idiom": "universal"}],
    "info": {"author": "xcode", "version": 1}}


def rgb(h):
    return ((h >> 16) & 255, (h >> 8) & 255, h & 255)


def icon(back, letters):
    return Image.composite(Image.new('RGB', MASK.size, rgb(letters)), Image.new('RGB', MASK.size, rgb(back)), MASK)


def colors(theme):
    looks = theme['looks']
    if theme['case'] in ('obsidian', 'midnightBrass'):  # moody ones: dark icon, light letters, both ways
        return (looks['darkHigh']['background'], looks['dark']['primary']), (looks['darkHigh']['background'], looks['dark']['primary'])
    light = (looks['lightHigh']['primarySoft'], looks['light']['primary'])
    dark = (looks['dark']['background'], looks['dark']['primary'])
    return light, dark


for theme in json.load(open(os.path.join(HERE, 'themes.json'))):
    case = theme['case']
    title = case[0].upper() + case[1:]
    (lb, lf), (db, df) = colors(theme)
    light, dark = icon(lb, lf), icon(db, df)
    folder = os.path.join(ASSETS, ICON_SET.get(case, 'AppIcon-' + title) + '.appiconset')
    os.makedirs(folder, exist_ok=True)
    light.save(os.path.join(folder, 'icon-light.png'))
    dark.save(os.path.join(folder, 'icon-dark.png'))
    json.dump(APPICON, open(os.path.join(folder, 'Contents.json'), 'w'), indent=2)
    folder = os.path.join(ASSETS, 'IconPreview-' + title + '.imageset')
    os.makedirs(folder, exist_ok=True)
    light.resize((180, 180), Image.LANCZOS).save(os.path.join(folder, 'light.png'))
    dark.resize((180, 180), Image.LANCZOS).save(os.path.join(folder, 'dark.png'))
    json.dump(PREVIEW, open(os.path.join(folder, 'Contents.json'), 'w'), indent=2)
    print(case, 'done')
