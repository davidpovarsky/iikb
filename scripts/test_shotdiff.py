import shutil
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

from PIL import Image


def test_shotdiff():
    with TemporaryDirectory() as root:
        script = Path(root, 'scripts', 'shotdiff.py')
        script.parent.mkdir()
        shutil.copyfile(Path(__file__).with_name('shotdiff.py'), script)
        raw = Path(root, 'shots', 'raw')
        (raw / 'duo').mkdir(parents=True)

        def check(tag, expected):
            result = subprocess.run([sys.executable, script, tag], capture_output=True, text=True)
            assert result.returncode == (1 if expected is None else 0), result
            if expected is None:
                assert 'No comparisons' in result.stderr and 'worst' not in result.stdout, result
            else:
                assert f'worst {expected}pt' in result.stdout, result

        keys = Image.new('L', (300, 640))
        for y in (330, 430, 530):
            for x in (10, 110, 210):
                keys.paste(120, (x, y, x + 80, y + 80))
        check('v1', None)
        keys.save(raw / 'iphone-17-v1-system-dark.png')
        check('v1', None)
        Image.new('L', keys.size).save(raw / 'iphone-17-v1-iikb-dark.png')
        check('v1', None)
        keys.save(raw / 'iphone-17-v1-iikb-dark.png')
        check('v1', '0.00')
        check('1', None)
        keys.save(raw / 'duo/v2-open-portrait-system-dark.png')
        keys.crop((0, -3, 300, 637)).save(raw / 'duo/v2-open-portrait-iikb-dark.png')
        check('v2', '1.00')


if __name__ == '__main__':
    test_shotdiff()
