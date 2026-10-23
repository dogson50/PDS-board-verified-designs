"""Refresh this project's UI map using existing ASCII and verified SD glyphs."""
from pathlib import Path
import hashlib
import re

R=Path(__file__).resolve().parents[1]
app=R/'software/freertos_demo/app'
path=app/'ui_font.h'
old=path.read_text()
font=(R/'software/fatfs_cn/assets/CHFONT.BIN').read_bytes()
chars=sorted(set(re.findall(r'[\u3400-\u9fff]',(app/'xingshu_ui.c').read_text(encoding='utf-8-sig'))))
fallback={chr(int(code,16)) for code,index in re.findall(r'\{0x([0-9a-f]{4}),0x[0-9a-f]{4},(\d+)\}',old) if int(index)!=65535}
fallback.update('测评可切页建议减少交互含调度与实际成绩系统原始周期计分')
prefix=old[:old.index('typedef struct { uint16_t unicode')]
rows=[]; result=[prefix.rstrip(),'typedef struct { uint16_t unicode, gb2312, fallback; } ui_glyph_t;',
    'static const ui_glyph_t ui_glyphs[] = {']
for char in chars:
    lead,trail=char.encode('gb2312'); offset=64+((lead-0xa1)*94+trail-0xa1)*32
    glyph=font[offset:offset+32]; assert len(glyph)==32 and any(glyph),char
    index=65535
    if char in fallback: index=len(rows); rows.append(glyph)
    result.append(' {0x%04x,0x%02x%02x,%d},'%(ord(char),lead,trail,index))
result+=['};','static const uint8_t ui_fallback[][32] = {']
result+=[' {'+','.join(f'0x{value:02x}' for value in row)+'},' for row in rows]
result+=['};','#define UI_GLYPH_COUNT (sizeof(ui_glyphs)/sizeof(ui_glyphs[0]))','#endif','']
path.write_text('\n'.join(result),encoding='ascii')
print(f'UI map {len(chars)}, fallback {len(rows)}, unchanged SD font SHA256 {hashlib.sha256(font).hexdigest()}')
