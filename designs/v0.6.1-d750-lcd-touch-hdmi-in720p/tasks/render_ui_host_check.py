"""Render frames produced by production C GUI, verify full BMP conversion."""
from pathlib import Path
import hashlib
import json
import struct
import sys
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
out = Path(sys.argv[1]).resolve()
assert out.is_relative_to(ROOT / 'evidence')
source = ROOT.parent/'sdcard/xingshu_v2/SYSTEM/UI/WALL.BMP'
expected = b''.join(struct.pack('<H', ((r & 248) << 8) | ((g & 252) << 3) | (b >> 3))
                    for r, g, b in Image.open(source).convert('RGB').get_flattened_data())
assert (out/'wall.rgb565').read_bytes() == expected, 'BMP conversion differs from Pillow reference'
names = ('boot','home','models','cpu_measure','handwriting','results','diagnostics','settings','missing_card')
sheet = Image.new('RGB', (1000, 1586), (4, 9, 17))
draw = ImageDraw.Draw(sheet)
font = ImageFont.truetype('C:/Windows/Fonts/consola.ttf', 16)
for index, name in enumerate(names):
    with Image.open(out/(name+'.ppm')) as im:
        assert im.size == (320,480)
        im.save(out/(name+'.png'))
        x, y = 10+(index % 3)*330, 8+(index//3)*526
        draw.text((x+5,y),name.upper()+' / HOST C',font=font,fill=(153,174,195))
        sheet.paste(im, (x,y+26))
sheet.save(out/'firmware_overview.png')
with Image.open(out/'resource_error.ppm') as im:
    im.save(out/'resource_error.png')
for name in ('cpu_running','cpu_failed'):
    with Image.open(out/(name+'.ppm')) as im:
        im.save(out/(name+'.png'))
for name in ('performance_interactive','validation_interactive'):
    if (out/(name+'.ppm')).exists():
        with Image.open(out/(name+'.ppm')) as im:
            im.save(out/(name+'.png'))
log = (out/'host_test.log').read_text('utf-8-sig')
assert 'HOST_GUI_TEST_PASS' in log
report = {'status':'PASS','scope':'Production GUI/loader C with host RTOS/FatFs/MMIO adapters',
          'bmp_reference':'All 153600 RGB565 pixels match independent Pillow conversion',
          'bmp_rgb565_sha256':hashlib.sha256(expected).hexdigest(),
          'checks':['boot to home','six page routes','model directory scan and selection',
                    'unavailable backend dialog','multi-stroke persistence','dialog preserves strokes',
                    'clear canvas','invalid coordinates','mailbox overflow cancellation','SD reload',
                    'benchmark request and busy rejection','benchmark repeat clears old result',
                    'benchmark performance/validation failure suppresses score','benchmark UART request',
                    'touch navigation during performance and validation',
                    'busy run survives leaving and returning to CPU page',
                    'completion preserves selected diagnostics page',
                    'invalid BMP width','top-down BMP','truncated BMP','huge BMP pixel offset',
                    'font CRC failure','missing card','all memory region guards'],
          'board_verified':False,'cpu_simulation':False,'host_benchmark_results':'synthetic service/UI fixtures only',
          'screens':list(names),
          'gui_source_sha256':hashlib.sha256((ROOT/'software/freertos_demo/app/xingshu_ui.c').read_bytes()).hexdigest(),
          'test_source_sha256':hashlib.sha256((ROOT/'software/freertos_demo/tests/host_ui_test.c').read_bytes()).hexdigest(),
          'loader_source_sha256':hashlib.sha256((ROOT/'software/freertos_demo/app/storage_service.c').read_bytes()).hexdigest()}
(out/'RESULT.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
print('Host frames and all RGB565 pixels verified; no board programming.')
