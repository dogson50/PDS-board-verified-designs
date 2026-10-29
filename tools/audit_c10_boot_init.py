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


def flop_signatures(text):
    signatures = {}
    for params, name, body in re.findall(
            r'\bGTP_DFF_CE\s*#\((.*?)\)\s+(\S+)\s*\((.*?)\);', text, re.S):
        pins = dict(re.findall(r'\.(\w+)\s*\(([^()]*)\)', body))
        if set(pins) != {'Q', 'C', 'CE', 'CLK', 'D'}:
            continue
        q = pins.pop('Q').strip()
        signatures[q] = {
            'instance': name,
            'parameters': re.sub(r'\s+', '', params),
            'pins': {k: re.sub(r'\s+', '', v) for k, v in pins.items()},
        }
    return signatures


def address_binding(expression, bus, signatures):
    proof = {'bus': bus, 'expression': expression, 'replicated_flops': [], 'valid': False}
    expression = expression.strip()
    if not expression.startswith('{') or not expression.endswith('}'):
        return proof
    fields = [v.strip() for v in expression[1:-1].split(',')]
    if len(fields) != 16 or fields[0] != "1'b1" or fields[-1] != "1'b1":
        return proof
    for bit, token in zip(range(13, -1, -1), fields[1:-1]):
        canonical = f'{bus}[{bit}]'
        if token == canonical:
            continue
        reference, replica = signatures.get(canonical), signatures.get(token)
        if (not reference or not replica or reference['parameters'] != replica['parameters']
                or reference['pins'] != replica['pins']):
            return proof
        proof['replicated_flops'].append({'canonical': canonical, 'replica': token,
                                          'reference': reference, 'copy': replica})
    proof['valid'] = True
    return proof


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--netlist', type=Path, required=True)
    ap.add_argument('--image', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--check-lanes', action='store_true', help='Also bind INIT planes to actual write-data lanes and ordered14-bit read addresses')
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
    decoded = {}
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
            decoded[row['instance']] = data
            row['used_words_sha256'] = hashlib.sha256(data).hexdigest()
            side = 'i' if row['instance'].startswith('mem_i_') else 'd'
            actual[side][row['used_words_sha256']] += 1
    plane_match = supported and actual['i'] == expected and actual['d'] == Counter({k: v * 2 for k, v in expected.items()})
    lane_audit = None
    if args.check_lanes:
        signatures = flop_signatures(text)
        ports = {name: dict(re.findall(r'\.(\w+)\s*\(([^()]*)\)', body)) for name, body in re.findall(
            r'\)\s+(mem_[id]_\S+)\s*\((.*?)\);', text, re.S)}
        bindings, multiplicities = [], Counter()
        critical = sorted({addresses[0], addresses[0] + 1, addresses[0] + 2, addresses[0] + 3, addresses[-1]})
        rebuilt = {'i': {a: 0 for a in critical}, 'd': {a: 0 for a in critical}}
        seen = set()
        for row in records:
            name = row['instance']
            pin = ports.get(name, {})
            bits = list(map(int, re.findall(r'd_merged_word_q\[(\d+)\]', pin.get('DIA', ''))))
            side = 'i' if name.startswith('mem_i_') else 'd'
            read_bus = ('i_mem_ra' if side == 'i' else
                        'd_commit_addr_q' if name.startswith('mem_d_1_') else 'd_mem_ra')
            read_proof = address_binding(pin.get('ADDRB', ''), read_bus, signatures)
            write_proof = address_binding(pin.get('ADDRA', ''), 'd_commit_addr_q', signatures)
            shape = len(bits) == 2 and bits[0] == bits[1] + 1 and bits[1] % 2 == 0
            ordered = read_proof['valid'] and write_proof['valid']
            lane = bits[1] // 2 if shape else None
            match = (shape and ordered and name in decoded
                     and decoded[name] == bytes((words[a] >> (lane * 2)) & 3 for a in addresses))
            bindings.append({'instance': name, 'side': side, 'logical_2bit_lane': lane,
                             'read_address_bus': read_bus,
                             'read_address_proof': read_proof, 'write_address_proof': write_proof,
                             'ordered14bit_read_write_address': ordered, 'used_words_match_this_lane': match})
            if lane is not None:
                multiplicities[(side, lane)] += 1
            if match and (side, lane) not in seen:
                for a in critical:
                    rebuilt[side][a] |= decoded[name][addresses.index(a)] << (lane * 2)
                seen.add((side, lane))
        expected_multiplicity = Counter({(side, lane): count for side, count in [('i', 1), ('d', 2)] for lane in range(16)})
        lane_pass = (len(bindings) == 48 and all(b['used_words_match_this_lane'] for b in bindings)
                     and multiplicities == expected_multiplicity)
        lane_audit = {'status': 'PASS_WRITE_LANE_AND_ADDRESS_BINDING' if lane_pass else 'FAIL_WRITE_LANE_OR_ADDRESS_BINDING',
                      'bindings': bindings,
                      'critical_words': [{'byte_offset_hex': hex(a * 4), 'source_word_hex': format(words[a], '08x'),
                                          'i_image_hex': format(rebuilt['i'][a], '08x'), 'd_image_hex': format(rebuilt['d'][a], '08x')}
                                         for a in critical],
                      'scope': 'INIT matched to DIA lanes and ordered ADDRA/ADDRB; replicas require identical GTP_DFF_CE D/CLK/CE/C/INIT/GRS parameters. Not full CPU read-response connectivity or board equivalence'}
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
    elif lane_audit and lane_audit['status'].startswith('FAIL'):
        status = lane_audit['status']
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
    if lane_audit:
        result['write_lane_address_audit'] = lane_audit
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({k: v for k, v in result.items() if k not in ('primitives', 'init_plane_multiplicities')}, indent=2))
    return 1 if status.startswith('FAIL') else 0


if __name__ == '__main__':
    raise SystemExit(main())
