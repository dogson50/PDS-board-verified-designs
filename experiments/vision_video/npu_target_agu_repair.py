"""Replace a priority bank-address mux with an equivalent parallel one-hot mux."""
import argparse
from pathlib import Path
import subprocess

import npu_target_mirror_repair as repair
import prepare_npu_target as target

OUT=repair.OUT/'agu_parallel_r1'


def prepare():
    OUT.mkdir(exist_ok=False)
    original=(repair.FROZEN/'source/vision_rowtile_core.sv').read_text('utf-8-sig')
    fixed=original.replace('reg[A_BITS-1:0]a_ra[0:LANES-1];',
        'reg[A_BITS-1:0]a_ra[0:LANES-1],lane_ra[0:LANES-1];')
    fixed=fixed.replace('   if(!pad[l])begin\n    a_re[bank_for_lane[l]]=1;\n    if(RECURSIVE_AGU)a_ra[bank_for_lane[l]]=',
        '   lane_ra[l]=0;\n   if(!pad[l])begin\n    if(RECURSIVE_AGU)lane_ra[l]=')
    fixed=fixed.replace('    else a_ra[bank_for_lane[l]]=', '    else lane_ra[l]=')
    boundary='  end\n end\n for(genvar bank=0;bank<LANES;bank=bank+1)begin:line_bank'
    replacement='''  end
  // Active lanes have distinct banks for both supported strides.
  for(integer b=0;b<LANES;b=b+1)begin
   for(integer l=0;l<LANES;l=l+1)begin
    if(!pad[l]&&bank_for_lane[l]==BANK_BITS'(b))begin
     a_re[b]=1;
     a_ra[b]=a_ra[b]|lane_ra[l];
    end
   end
  end
 end
 for(genvar bank=0;bank<LANES;bank=bank+1)begin:line_bank'''
    if fixed.count(boundary)!=1 or fixed==original or 'if(RECURSIVE_AGU)lane_ra[l]=' not in fixed:
        raise RuntimeError('unexpected frozen address selector')
    fixed=fixed.replace(boundary,replacement)
    (OUT/'vision_rowtile_core.sv').write_text(fixed,'utf-8')
    ports='''input wire[15:0]h,w,ow,x,y,groups,row_stride,x_column,
 input wire[8:0]ci,input wire[1:0]kx,ky,input wire kernel3,stride2,
 output wire[239:0]result,output wire[15:0]read_mask,pad_mask'''
    modules=[]
    for name,text in [('original',original),('parallel',fixed)]:
        body=text[text.index(' integer iy,'):text.index(' for(genvar bank=0;bank<LANES;bank=bank+1)begin:line_bank')]
        modules.append('module '+name+' # (parameter RECURSIVE_AGU=1)('+ports+''');
 localparam LANES=16,BANK_BITS=4,A_BITS=9;
 wire[15:0]column_step=stride2?groups<<1:groups;
 function automatic[15:0]row_offset(input[2:0]v);
  row_offset=(v[0]?row_stride:16'd0)+(v[1]?row_stride<<1:16'd0)+(kernel3&&v[2]?row_stride<<2:16'd0);
 endfunction
'''+body+'''
 assign read_mask=a_re;assign pad_mask=pad;
 for(genvar b=0;b<16;b=b+1)begin
  assign result[b*9+:9]=a_ra[b];
  assign result[176+b*4+:4]=bank_for_lane[b];
 end
 assign result[175:144]={pad,a_re};
 endmodule
''')
    modules.append('module tb_npu_agu('+ports.replace('output wire[239:0]result,','output wire mismatch,')+''');
 wire[239:0]a,b,c,d;wire[15:0]unused[0:5];
 original #(.RECURSIVE_AGU(1)) old1(.*,.result(a));
 parallel #(.RECURSIVE_AGU(1)) new1(.*,.result(b),.read_mask(unused[0]),.pad_mask(unused[1]));
 original #(.RECURSIVE_AGU(0)) old0(.*,.result(c),.read_mask(unused[2]),.pad_mask(unused[3]));
 parallel #(.RECURSIVE_AGU(0)) new0(.*,.result(d),.read_mask(unused[4]),.pad_mask(unused[5]));
 assign mismatch=(a!==b)||(c!==d);
 endmodule
''')
    (OUT/'tb_npu_agu.sv').write_text('\n'.join(modules),'utf-8')
    target.write(OUT/'PREPARED.json',dict(status='ISOLATED_EQUIVALENT_ADDRESS_SELECTION_NOT_BOARD',
        original_sha256=target.sha(repair.FROZEN/'source/vision_rowtile_core.sv'),
        source_sha256=target.sha(OUT/'vision_rowtile_core.sv'),
        change='Priority indexed address assignment -> parallel one-hot OR;no RAM contents,arithmetic,latency,ports,PE or clock change',
        timing_trigger='Actual stride2_copy->line_bank[14] address path31levels,65.8percent routing,-0.523ns;one same-layout route attempt had identical checksum'))


def test():
    for label,command,budget in [
        ('compile',['wsl','-d','Ubuntu-A','--','verilator','--cc','--exe','--build','-Wno-fatal',
            '-j','2','--top-module','tb_npu_agu','--Mdir',target.wsl(OUT/'obj'),
            target.wsl(OUT/'tb_npu_agu.sv'),target.wsl(target.HERE/'npu_target_agu.cpp')],120),
        ('simulate',['wsl','-d','Ubuntu-A','--',target.wsl(OUT/'obj/Vtb_npu_agu')],60)]:
        proc=subprocess.run(command,capture_output=True,timeout=budget)
        (OUT/(label+'.stdout')).write_bytes(proc.stdout)
        (OUT/(label+'.stderr')).write_bytes(proc.stderr)
        if proc.returncode:
            raise RuntimeError(label+' failed; logs retained')
    print((OUT/'simulate.stdout').read_text(),flush=True)
    target.write(OUT/'RESULT.json',dict(status='PASS_COMBINATIONAL_ADDRESS_EQUIVALENCE_AND_UNIQUE_BANKS',
        source_sha256=target.sha(OUT/'vision_rowtile_core.sv'),
        evidence=str(OUT/'simulate.stdout'),scope='Both AGU modes,stride1/2,kernel1/3,geometry/border/group/channel and random states;unchanged RAM/MAC/protocol reused'))


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action',choices=['prepare','test'])
    globals()[parser.parse_args().action]()
