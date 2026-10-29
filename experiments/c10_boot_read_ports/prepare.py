"""Isolate Boot SRAM read-address muxing without changing capacity or AXI latency."""
import argparse
import hashlib
import json
from pathlib import Path


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def replace(text, old, new):
    if text.count(old) != 1:
        raise RuntimeError('source anchor changed: ' + old)
    return text.replace(old, new)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--source', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    args = ap.parse_args()
    text = args.source.read_text(encoding='utf-8')
    original = text
    for port in ('i', 'd'):
        text = replace(text,
            f'''                if (burst_ok({port}_araddr_i,{port}_arlen_i,{port}_arsize_i,{port}_arburst_i))
                    {port}_rdata_q <= mem_{port}[{port}_araddr_i >> 2];
                else''',
            f'''                if (!burst_ok({port}_araddr_i,{port}_arlen_i,{port}_arsize_i,{port}_arburst_i))''')
        text = replace(text,
            f'''                if (!{port}_rd_error_q)
                    {port}_rdata_q <= mem_{port}[({port}_rd_addr_q >> 2) + {port}_rd_beat_q + 1'b1];''', '')
    anchor = '    always @(posedge clk_i or posedge rst_i) begin'
    declarations = '''    // AR and next-beat accesses are mutually exclusive on each AXI reader.
    // A single address mux avoids duplicating a full RAM for each source branch.
    wire i_mem_re = i_ar_hs ? burst_ok(i_araddr_i,i_arlen_i,i_arsize_i,i_arburst_i) :
        (i_rd_active_q && i_rready_i && !i_rlast_o && !i_rd_error_q);
    wire d_mem_re = d_ar_hs ? burst_ok(d_araddr_i,d_arlen_i,d_arsize_i,d_arburst_i) :
        (d_rd_active_q && d_rready_i && !d_rlast_o && !d_rd_error_q);
    wire [ADDR_WIDTH-3:0] i_mem_ra = i_ar_hs ? (i_araddr_i >> 2) :
        ((i_rd_addr_q >> 2) + i_rd_beat_q + 1'b1);
    wire [ADDR_WIDTH-3:0] d_mem_ra = d_ar_hs ? (d_araddr_i >> 2) :
        ((d_rd_addr_q >> 2) + d_rd_beat_q + 1'b1);

'''
    text = replace(text, anchor, declarations + anchor)
    text = replace(text, '        end else begin\n            if (i_ar_hs)',
        '''        end else begin
            if (i_mem_re) i_rdata_q <= mem_i[i_mem_ra];
            if (d_mem_re) d_rdata_q <= mem_d[d_mem_ra];
            if (i_ar_hs)''')
    args.out.mkdir(parents=True, exist_ok=False)
    baseline = args.out / 'soc_boot_sram_base.v'
    baseline.write_text(original.replace('module soc_boot_sram #(', 'module soc_boot_sram_base #('))
    target = args.out / 'soc_boot_sram.v'
    target.write_text(text)
    header = args.source.parent / 'soc_address_map.vh'
    (args.out / header.name).write_bytes(header.read_bytes())
    record = {
        'scope': 'ISOLATED_UNVERIFIED_BOOT_READ_PORT_CANDIDATE_NOT_CPU_CACHE_CHANGE',
        'source': str(args.source), 'baseline_sha256': sha(args.source),
        'candidate_sha256': sha(target), 'address_header_sha256': sha(header),
        'hypothesis': 'Coalesce mutually exclusive AR/next-beat read ports; retain independent merge read, mirrored writes, 64KiB capacity and AXI timing',
        'formal_soc_baseline_drm': 80, 'potential_drm': 48,
        'expected_ddr_delta_bytes': 0, 'expected_cpu_axi_latency_delta_cycles': 0,
        'gate': 'cycle-exact differential and data scoreboard, then module PDS before any Full74',
        'reject_if': ['any AXI/data mismatch', 'no real DRM reduction', 'critical-path regression'],
    }
    (args.out / 'CANDIDATE.json').write_text(json.dumps(record, indent=2) + '\n')
    print(json.dumps(record, indent=2))


if __name__ == '__main__':
    main()
