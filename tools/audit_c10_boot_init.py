"""Inspect mapped Boot INIT planes and the intended sparse boot image."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re


def sha(path):
    digest = hashlib.sha256()
    with path.open('rb') as source:
        for block in iter(lambda: source.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--netlist', type=Path, required=True)
    ap.add_argument('--image', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    args = ap.parse_args()
    lines = []
    inside = False
    with args.netlist.open(encoding='utf-8', errors='replace') as stream:
        for line in stream:
            if re.match(r'^module soc_boot_sram\s', line):
                inside = True
            if inside:
                lines.append(line)
                if line.startswith('endmodule'):
                    break
    if not inside:
        raise RuntimeError('mapped Boot module not found')
    text = ''.join(lines)
    blocks = re.findall(r'\b(GTP_DRM\w+)\s*(?:/\*.*?\*/\s*)?#\((.*?)\)\s+(\S+)\s*\(', text, re.S)
    records = []
    planes = []
    for primitive, parameters, instance in blocks:
        init = re.findall(r"\.(INIT_[0-9A-F]{2})\((\d+)'([bh])([01a-fA-FxXzZ0-9]+)\)", parameters)
        unknown = sum(len(re.findall('[xXzZ]', digits)) for _, _, _, digits in init)
        one_bits = sum((digits.count('1') if base == 'b' else bin(int(digits, 16)).count('1'))
                       for _, _, base, digits in init if not re.search('[xXzZ]', digits))
        records.append({'instance': instance, 'primitive': primitive,
                        'init_blocks': len(init), 'unknown_literal_digits': unknown,
                        'known_one_bits': one_bits,
                        'init_sha256': hashlib.sha256(repr(init).encode('ascii')).hexdigest(),
                        'ram_configuration': dict(re.findall(r'\.(\w*(?:WIDTH|MODE)\w*)\(([^()]*)\)', parameters)),
                        'init_file': re.findall(r'\.INIT_FILE\("([^"\n]+)"\)', parameters)})
        planes.append(init)
    if not records:
        raise RuntimeError('mapped Boot DRM instances not found')
    words = {}
    address = 0
    for token in args.image.read_text(encoding='ascii').split():
        if token.startswith('@'):
            address = int(token[1:], 16)
        else:
            if not re.fullmatch('[0-9a-fA-F]{8}', token) or not 0 <= address < 16384 or address in words:
                raise RuntimeError('invalid Boot image word/address')
            words[address] = int(token, 16)
            address += 1
    same_images = Counter(row['init_sha256'] for row in records)
    source_one_bits = sum(bin(word).count('1') for word in words.values())
    mapped_one_bits = sum(row['known_one_bits'] for row in records)
    addresses = sorted(words)
    expected = Counter(hashlib.sha256(bytes((words[a] >> (lane * 2)) & 3 for a in addresses)).hexdigest()
                       for lane in range(16))
    actual = {'i': Counter(), 'd': Counter()}
    supported = all(row['ram_configuration'].get('DATA_WIDTH_A') == '2'
                    and row['ram_configuration'].get('DATA_WIDTH_B') == '2'
                    and row['init_blocks'] == 128 and not row['unknown_literal_digits'] for row in records)
    if supported:
        for row, init in zip(records, planes):
            bits = sum(int(digits, 2 if base == 'b' else 16) << (int(name[-2:], 16) * 288)
                       for name, _, base, digits in init)
            # Vendor V_DRM36K_E1 lines525-653 and669-674: four2-bit words
            # occupy bits0..7 of each9-bit cell; bit8 is unused in this mode.
            data = bytes((bits >> ((a // 4) * 9 + (a % 4) * 2)) & 3 for a in addresses)
            row['used_words_sha256'] = hashlib.sha256(data).hexdigest()
            side = 'i' if row['instance'].startswith('mem_i_') else 'd'
            actual[side][row['used_words_sha256']] += 1
    plane_match = supported and actual['i'] == expected and actual['d'] == Counter({k: v * 2 for k, v in expected.items()})
    if any(row['init_blocks'] != 128 for row in records):
        status = 'FAIL_MISSING_INIT_PARAMETERS'
    elif any(row['unknown_literal_digits'] for row in records):
        status = 'FAIL_UNKNOWN_BOOT_INIT'
    elif source_one_bits and not mapped_one_bits:
        status = 'FAIL_ALL_ZERO_MAPPED_INIT_FOR_NONZERO_BOOT_IMAGE'
    elif not supported:
        status = 'PENDING_UNSUPPORTED_RAM_PACKING'
    elif not plane_match:
        status = 'FAIL_USED_WORDS_INIT_PLANES_DIFFER_FROM_BOOT_IMAGE'
    else:
        status = 'PASS_STATIC_USED_WORDS_INIT_PLANES_NOT_CONNECTIVITY_OR_BOARD'
    result = {'scope': 'STATIC_INIT_PRESENCE_NOT_ADDRESS_CONNECTIVITY_EQUIVALENCE_OR_BOARD',
              'status': status,
              'netlist': str(args.netlist), 'netlist_sha256': sha(args.netlist),
              'image': str(args.image), 'image_sha256': sha(args.image),
              'image_words': len(words), 'first_word_address': min(words),
              'last_word_address': max(words), 'unprovided_words': 16384 - len(words),
              'source_one_bits': source_one_bits, 'mapped_one_bits': mapped_one_bits,
              'used_word_plane_match': plane_match, 'expected_plane_hashes': dict(expected),
              'mapped_planes_by_read_image': {k: dict(v) for k, v in actual.items()},
              'decode_reference': 'V_DRM36K_E1 INIT-to9-bit-cell and DATA_WIDTH_A=2 packing',
              'vendor_model_sha256': sha(Path('A:/pango/PDS_2025.2-ads/arch/vendor/pango/verilog/bsim/V_DRM36K_E1.v')),
              'primitive_count': len(records), 'init_plane_multiplicities': dict(same_images),
              'primitives': records,
              'limitation': 'Unknown bits can include unused parity/padding; no bitstream qualification without proving every used word and ROM binding'}
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({k: v for k, v in result.items() if k not in ('primitives', 'init_plane_multiplicities')}, indent=2))
    return 1 if status.startswith('FAIL') else 0


if __name__ == '__main__':
    raise SystemExit(main())
