"""Assemble the screens workflow's baseline from the planned captures and any deliberately skipped parts."""
import json
import shutil
import subprocess
import sys
from pathlib import Path

from PIL import Image


def check_outline(path):
    elements = json.loads(path.read_text())
    if not elements:
        sys.exit(f'Missing window in {path}')
    _, _, width, height = elements[0]['frame']
    if width <= 0 or height <= 0:
        sys.exit(f'Invalid window in {path}')
    frames = {item['id']: item['frame'] for item in elements if item.get('id')}
    if path.name.startswith('panel-chat-shelf-'):
        x, y, w, h = frames.get('iikb.chats.shelf.0', (0, 0, 0, 0))
        if not (0 <= x < x + w <= width and 0 <= y < y + h <= height):
            sys.exit(f'First chat card is missing or offscreen in {path}')
    if path.name.startswith('extensions-off-'):
        tool = frames.get('iikb.tool.clipboard')
        word = frames.get('iikb.suggestion.0')
        if not tool or not word or tool[0] + tool[2] > word[0]:
            sys.exit(f'The Clipboard button and first suggestion need separate space in {path}')


def collect(before, parts, after, planned):
    scripts = Path(__file__).resolve().parent
    scenes = subprocess.check_output([scripts / 'stage', 'list'], text=True).splitlines()
    pages = subprocess.check_output([scripts / 'sim', 'pages'], text=True).splitlines()
    if not scenes or not pages:
        sys.exit('No stage scenes or app pages found')
    looks = ('light', 'dark')
    expected = {look: [f'{scene}-{look}' for scene in scenes] for look in looks}
    expected['app'] = [f'app-{page}{end}-{look}' for page in pages for end in ('', '-end') for look in looks]
    if not planned or not set(planned) <= expected.keys():
        sys.exit(f'Invalid capture plan: {planned}')

    kept = 0
    after.mkdir()
    for part, screens in expected.items():
        source = parts / f'shot-{part}' if part in planned else before
        if part not in planned:
            kept += len(screens)
        for screen in screens:
            png = source / f'{screen}.png'
            with Image.open(png, formats=['PNG']) as image:
                image.load()
            shutil.copyfile(png, after / png.name)
            if part != 'app':
                outline = source / f'{screen}.json'
                check_outline(outline)
                shutil.copyfile(outline, after / outline.name)
    return kept


if __name__ == '__main__':
    print(collect(*map(Path, sys.argv[1:4]), json.loads(sys.argv[4])))
