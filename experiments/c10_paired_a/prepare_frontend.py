"""Pair real C10 lower A rows with explicit compact-port serialization."""
import argparse
import hashlib
import json
from pathlib import Path


def change(text, old, new):
    if text.count(old) != 1:
        raise RuntimeError('frontend anchor changed: ' + old)
    return text.replace(old, new)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--single-stripe', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    args = ap.parse_args()
    original = args.single_stripe.read_bytes()
    if hashlib.sha256(original).hexdigest() != 'b3f42a3264d6421d0aed7d7a472765c2aa78c07516b1f27c271737bfc029e40c':
        raise RuntimeError('expected the frozen, functionally proven single-stripe source')
    text = args.single_stripe.read_text()
    text = change(text, 'logic feeding,feed_owner,rd_valid;',
                  'logic a_pending,a_native_q;logic[8:0]a_address_q;\n logic feeding,feed_owner,rd_valid;')
    text = change(text, 'wire rd=feeding&&read_k<ksize[feed_owner]&&(!rd_valid||inready);',
                  'wire rd=feeding&&!a_pending&&read_k<ksize[feed_owner]&&(!rd_valid||inready);')
    text = change(text, 'logic pack_busy,pack_owner,pack_stripe,pack_last_group,pack_last_packet;',
                  'logic pack_half;logic pack_busy,pack_owner,pack_stripe,pack_last_group,pack_last_packet;')
    text = change(text, 'wire pack_finish=pack_busy&&pack_phase==pack_final_phase;',
                  'wire pack_finish=pack_busy&&pack_half&&pack_phase==pack_final_phase;')
    text = change(text, 'pack_busy<=0;pack_owner<=0;', 'pack_half<=0;pack_busy<=0;pack_owner<=0;')
    text = change(text, '''   if(pack_busy)begin
    if(pack_finish)pack_busy<=0;
    else pack_phase<=pack_phase+1;
   end''', '''   if(pack_busy)begin
    pack_half<=!pack_half;
    if(pack_half)begin
     if(pack_finish)pack_busy<=0;
     else pack_phase<=pack_phase+1;
    end
   end''')
    text = change(text, 'pack_busy<=1;pack_phase<=0;pack_owner<=write_owner;',
                  'pack_half<=0;pack_busy<=1;pack_phase<=0;pack_owner<=write_owner;')
    text = change(text, 'if(rd||inready)rd_valid<=rd;', 'if(a_pending||inready)rd_valid<=a_pending;')
    text = change(text, 'wire write_row=pack_busy&&r>=pack_row&&r<pack_row+pack_lanes;',
                  'wire write_row=pack_busy&&!pack_half&&r>=pack_row&&r<pack_row+pack_lanes;')
    # Both serialized rows must consume the preceding packet's carry.
    text = change(text, 'if(pack_busy&&pack_phase==0&&selected_row<64&&selected_row<pack_row+pack_lanes)',
                  'if(pack_busy&&pack_half&&pack_phase==0&&selected_row<64&&selected_row<pack_row+pack_lanes)')
    start = text.index('  if(r<32)begin:original_rows')
    end = text.index('  end else begin:bounded_compact_upper', start)
    text = text[:start] + '  if(r<32)begin:paired_rows\n   // aq is driven by the sixteen physical banks below.\n' + text[end:]
    text = change(text, 'wire a_collision=(rd&&a_read_index>=ADEPTH)||',
                  'wire a_collision=(a_pending&&pack_busy&&a_address_q==wa)||(rd&&a_read_index>=ADEPTH)||')
    insertion = ''' // Two compact reads assemble both virtual row words before a feed.
 always_ff@(posedge clk)begin
  if(!rst_n)begin a_pending<=0;a_address_q<=0;a_native_q<=0;end
  else begin
   a_pending<=rd;
   if(rd)begin a_address_q<=ra;a_native_q<=native144[feed_owner];end
  end
 end
 for(genvar b=0;b<16;b++)begin:paired_a_bank
  wire[6:0]row=7'(2*b)+7'(pack_half);
  wire[1:0]lane=2'(row-pack_row);
  wire[215:0]shifted=shifted_payload[lane];
  wire[63:0]old_carry=pack_offset==0?64'd0:carry_q[row%4];
  wire[71:0]compact_data=pack_phase==0?(shifted[71:0]|{8'd0,old_carry}):
                              pack_phase==1?shifted[143:72]:shifted[215:144];
  wire compact_we=pack_busy&&row>=pack_row&&row<pack_row+pack_lanes;
  wire[8:0]write_address=native_put?native_shared_wa:{pack_half,wa[7:0]};
  wire[8:0]read_address=a_pending?{1'b1,a_address_q[7:0]}:
           native144[feed_owner]?9'((int'(read_k[7:4])<<4)+int'(4'(b)^read_k[3:0])):{1'b0,ra[7:0]};
  wire read_enable=rd||(a_pending&&!a_native_q);
  (* syn_ramstyle="block_ram" *)logic[71:0]mem[0:511];
  logic[71:0]rq,even_q;
  wire[35:0]native_data={native_wstage[1][4][b],native_wstage[0][4][b]};
  for(genvar l=0;l<8;l++)begin:byte_enable
   wire native_we;
   if(l<4)assign native_we=native_put&&(s_lanes[write_owner]==4||1'(l/2)==fill_pixel[write_owner][1])&&
                                    (s_lanes[write_owner]==4||1'(l%2)==fill_pixel[write_owner][0]);
   else assign native_we=0;
   wire[8:0]native_byte;
   if(l<4)assign native_byte=native_data[l*9+:9];else assign native_byte=0;
   always_ff@(posedge clk)if(compact_we||native_we)
    mem[write_address][l*9+:9]<=native_put?native_byte:compact_data[l*9+:9];
  end
  always_ff@(posedge clk)begin
   if(read_enable)rq<=mem[read_address];
   if(a_pending&&!a_native_q)even_q<=rq;
  end
  assign aq[2*b]=a_native_q?{54'd0,rq[17:0]}:even_q;
  assign aq[2*b+1]=a_native_q?{54'd0,rq[35:18]}:rq;
`ifndef SYNTHESIS
  always_ff@(posedge clk)if(rst_n)begin
   if(read_enable&&(compact_we||native_put)&&read_address==write_address)
    $fatal(1,"paired A physical read/write alias bank=%0d",b);
   if(native_put&&native_shared_wa>=144)$fatal(1,"paired native address bound");
  end
`endif
 end
'''
    anchor = ' for(genvar r=0;r<64;r++)begin:abank'
    text = change(text, anchor, insertion + anchor)
    args.out.mkdir(parents=True, exist_ok=False)
    target = args.out / 'p125_graph74_frontend.sv'
    target.write_text(text)
    result = {
        'qualification': 'UNVERIFIED_INTEGRATED_FRONTEND_CANDIDATE',
        'hypothesis': 'Replace 32 lower A RAM instances by 16 paired banks; serialize compact access and hold weights until both A halves return',
        'base_source_sha256': hashlib.sha256(original).hexdigest(),
        'candidate_sha256': hashlib.sha256(target.read_bytes()).hexdigest(),
        'preserved': ['two chain contexts', 'all weight/packet ports and pages', 'all operators', 'upper pool', 'native byte enables'],
        'expected_module_drm': [102, 86], 'ddr_byte_delta_expected': 0,
        'cost': 'compact packing two phases; feed request cadence at least two cycles; measured Full74 cycles pending',
        'reject_if': ['cross-tool mismatch', 'module mapping not reduced', 'Full74 mismatch or deadlock', 'no material whole-SoC margin'],
        'gate_order': ['module function', 'module PDS', 'Full74', 'one SoC synthesis'],
        'budgets_seconds': {'directed': 90, 'module_synthesis': 180, 'Full74': 900},
    }
    (args.out / 'CANDIDATE.json').write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
