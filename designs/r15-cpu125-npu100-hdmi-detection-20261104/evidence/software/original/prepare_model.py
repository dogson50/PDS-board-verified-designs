"""Pack qualified sparse INT8 DDR data into sector-aligned SD DMA extents."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import zlib

ROOT = Path(__file__).resolve().parent
QUALIFIED = Path('E:/PDS_CPU/D750_NPU_YOLO_20261018/dataflow/P125_GRAPH_FUSED_80/analysis/P253_RGB565_SELECTED_FULL74_R1')
HEADER = struct.Struct('<8s6I')
RECORD = struct.Struct('<4I')
MAGIC = b'R15WGT1\0'


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=ROOT / 'sd_root')
    args = parser.parse_args()
    target = args.output / 'SYSTEM/MODELS/YOLOV8N'
    target.mkdir(parents=True, exist_ok=True)
    memory = {}
    pages = {}
    source = QUALIFIED / 'model/connected_model_packed.hex'
    for number, line in enumerate(source.read_text(encoding='ascii').splitlines(), 1):
        address_text, value_text = line.split()
        address = int(address_text, 16)
        if address % 16 or not 0x04000000 <= address <= 0x06e00000 - 16:
            raise ValueError(f'Unexpected qualified model address at line {number}')
        if len(value_text) != 32 or address in memory:
            raise ValueError(f'Duplicate/invalid model word at line {number}')
        value = int(value_text, 16).to_bytes(16, 'little')
        memory[address] = value
        page = pages.setdefault(address & ~511, bytearray(512))
        page[address % 512:address % 512 + 16] = value
    starts = sorted(pages)
    extents = []
    for address in starts:
        if extents and extents[-1][0] + len(extents[-1][1]) == address:
            extents[-1][1].extend(pages[address])
        else:
            extents.append((address, bytearray(pages[address])))
    if not 0 < len(extents) <= 8192:
        raise ValueError(f'Model exceeds bounded firmware extent table: {len(extents)}')
    blob = bytearray()
    records = bytearray()
    descriptions = []
    for address, payload in extents:
        offset = len(blob)
        crc = zlib.crc32(payload)
        records.extend(RECORD.pack(offset, 0x90000000 + address, len(payload), crc))
        descriptions.append(dict(file_offset=offset, cpu_address=f'0x{0x90000000 + address:08x}',
                                 ddr_local_address=f'0x{0x10000000 + address:08x}',
                                 npu_offset=f'0x{address:08x}', bytes=len(payload), crc32=f'{crc:08x}'))
        blob.extend(payload)
    data_crc = zlib.crc32(blob)
    record_crc = zlib.crc32(records)
    packed_map = HEADER.pack(MAGIC, 1, len(extents), len(blob), data_crc, record_crc, 0) + records
    (target / 'WEIGHTS.BIN').write_bytes(blob)
    (target / 'WEIGHTS.MAP').write_bytes(packed_map)
    program_source = QUALIFIED / 'firmware/npu_program.h'
    instructions = [(int(data, 16), int(opcode)) for data, opcode in
                    re.findall(r'\{0x([0-9a-fA-F]+)u,(\d+)u\}', program_source.read_text())]
    assert len(instructions) == 882
    (target / 'PROGRAM.BIN').write_bytes(b''.join(struct.pack('<II', *i) for i in instructions))
    (ROOT / 'source/app/model_identity.h').write_text(
        '#ifndef R15_MODEL_IDENTITY_H\n#define R15_MODEL_IDENTITY_H\n'
        f'#define MODEL_DATA_BYTES {len(blob)}u\n'
        f'#define MODEL_EXTENTS {len(extents)}u\n'
        f'#define MODEL_DATA_CRC32 0x{data_crc:08x}u\n'
        f'#define MODEL_RECORD_CRC32 0x{record_crc:08x}u\n#endif\n', encoding='ascii')
    (ROOT / 'source/app/npu_program.h').write_bytes(program_source.read_bytes())
    # Independent per-word reconstruction catches byte reversal and address errors.
    read_blob = (target / 'WEIGHTS.BIN').read_bytes()
    read_map = (target / 'WEIGHTS.MAP').read_bytes()
    assert HEADER.unpack_from(read_map) == (MAGIC, 1, len(extents), len(blob), data_crc, record_crc, 0)
    reconstructed = {}
    for offset in range(HEADER.size, len(read_map), RECORD.size):
        file_offset, cpu_address, length, crc = RECORD.unpack_from(read_map, offset)
        assert file_offset % 512 == cpu_address % 512 == length % 512 == 0
        segment = read_blob[file_offset:file_offset + length]
        assert len(segment) == length and zlib.crc32(segment) == crc
        base = cpu_address - 0x90000000
        for word_offset in range(0, length, 16):
            if base + word_offset in memory:
                reconstructed[base + word_offset] = segment[word_offset:word_offset + 16]
    assert reconstructed == memory
    info = dict(format='R15WGT1 sector-aligned sparse DMA image', model='YOLOv8n COCO80',
                source=str(source), source_sha256=sha(source), source_words=len(memory),
                original_data_bytes=len(memory) * 16, dma_bytes=len(blob),
                zero_padding_bytes=len(blob) - len(memory) * 16,
                data_crc32=f'{data_crc:08x}', record_crc32=f'{record_crc:08x}',
                program_words=882, program_header_sha256=sha(program_source),
                extents=descriptions, original_words_roundtrip_pass=True,
                files={p.name: dict(bytes=p.stat().st_size, sha256=sha(p))
                       for p in sorted(target.glob('*')) if p.suffix in ('.BIN', '.MAP')},
                board_dma_verified=False, board_inference_verified=False)
    (target / 'MANIFEST.JSN').write_text(json.dumps(info, indent=2) + '\n', encoding='ascii')
    (ROOT / 'MODEL_RESULT.json').write_text(json.dumps(info, indent=2) + '\n', encoding='ascii')
    print(f'Packed DMA extents: {len(extents)}')
    print(json.dumps({k: info[k] for k in ('source_words', 'original_data_bytes', 'dma_bytes',
                                        'zero_padding_bytes', 'original_words_roundtrip_pass')}, indent=2))


if __name__ == '__main__':
    main()
