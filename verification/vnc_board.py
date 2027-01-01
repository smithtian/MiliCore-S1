"""Exercise a known V2.8 test desktop with counter in slot 4. Never click Save."""
from pathlib import Path
import socket
import sys
import time

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'sdk'))
from vnc import HOST, PORT, Viewer, KEYS


def test_desktop():
    out = ROOT / 'build'
    out.mkdir(exist_ok=True)
    with socket.create_connection((HOST, PORT), timeout=7,
                                  source_address=('192.168.1.100', 0)) as link:
        link.settimeout(25)
        v = Viewer(link)
        assert v.hello().startswith('MiliOS 2.8')

        def frame(name, incremental=True):
            start = time.monotonic()
            v.request(incremental)
            raw = v.update()
            im = Image.frombytes('RGB', (640, 480), raw, 'raw', 'BGR;16')
            print(name, round(time.monotonic()-start, 3), flush=True)
            im.save(out / ('eth-' + name + '.png'))
            return im

        desktop = frame('desktop', False)
        v.key(KEYS['F1'])
        menu = frame('menu')
        assert desktop.crop((20, 80, 200, 220)).tobytes() != menu.crop((20, 80, 200, 220)).tobytes()
        v.key(KEYS['Home'])
        home = frame('home')
        assert home.tobytes() == desktop.tobytes()
        v.key(KEYS['F1'])
        assert frame('repeat-menu').tobytes() == menu.tobytes()
        v.key(KEYS['Home'])
        assert frame('repeat-home').tobytes() == home.tobytes()
        v.click(170, 45)
        try:
            for i in range(4):
                app = frame('app' + str(i))
                if app.getpixel((220, 235))[1] > 180:
                    break
            else:
                raise AssertionError('Expected the counter window')
            box = (282, 148, 350, 182)
            for trial in range(4):
                start=time.monotonic()
                v.click(150, 220)
                for i in range(4):
                    after = frame(f'increment{trial}-{i}')
                    if after.crop(box).tobytes() != app.crop(box).tobytes():
                        print('Click to changed number (s)',round(time.monotonic()-start,3),flush=True)
                        app=after
                        break
                else:
                    raise AssertionError('Counter value did not change')
        finally:
            v.key(KEYS['Escape'])
        for i in range(4):
            end = frame('return' + str(i))
            if end.tobytes() == desktop.tobytes():
                print('PASS desktop, menu, counter, increment, exit')
                return
        raise AssertionError('Expected desktop after Escape')


if __name__ == '__main__':
    test_desktop()
