"""Correct sliced residual geometry and batch B16 mirrors in existing RAM."""
import argparse
import copy
import re
import shutil

import i10c_p110_b16_integration as old
import i10c_p110_local as local
import i10c_p111_combined as combined

q,c=old.q,old.c
OUT=old.ROOT/'P112_B16_REPAIR_R4'
compiler_original=old.compiler
feature_original=old.shared.feature
mirror_original=old.linear_mirror
job_original=old.job
residual_original=old.residual
activation_original=old.activation


def compiler():
    data=compiler_original()
    rows,_,_=old.plan.tables()
    views={r['dst']:r for r in rows if r['cout'] and r['kind']!=0}
    for op,row in data['desired'].items():
        row['join_a_stride']=0
        row['join_a_ratio_shift']=0
        row['join_a_chunk_bytes']=0
        if row['join_eligible']:
            add=rows[op+1];base=add['source_base_0'];offset=add['source_offset_0']
            source=views[base]
            assert row['join_a']==base+offset*add['group_bytes']
            row['join_a']=base+offset*256
            row['join_a_stride']=(source['cout']//16)*256
            selected_groups=row['cout']//16
            source_groups=source['cout']//16
            assert source_groups%selected_groups==0
            ratio=source_groups//selected_groups
            assert ratio>0 and ratio&(ratio-1)==0
            row['join_a_ratio_shift']=ratio.bit_length()-1
            row['join_a_chunk_bytes']=(4096//(selected_groups*256))*(selected_groups*256)
            data['desired'][op+1]['src_a']=row['join_a']
    original_fields=old.plan.FIELDS
    try:
        old.plan.FIELDS=original_fields+[(f'segment_end_{i}',18) for i in range(4)]+[('row_words',32)]
        old.plan.FIELDS += [(f'source_stride_{i}',32) for i in range(4)]+[('single_span',1),('join_a_stride',32),('join_a_ratio_shift',3),('join_a_chunk_bytes',16)]
        data['schema'],data['bits']=old.plan.schema(list(data['desired'].values()))
    finally:old.plan.FIELDS=original_fields
    assert data['bits']<=384,data['bits']
    return data


def feature(raw):
    # Static clients batch up to256 words; the existing512-word bank holds two windows.
    raw=q.one(raw,'localparam WORDS=16*G,DEPTH=2*WORDS,AW=$clog2(DEPTH),STRIPES=H*W/16',
        'localparam WORDS=(H*W*G)%256==0?256:16*G,PIXELS=WORDS/G,DEPTH=2*WORDS,AW=$clog2(DEPTH),STRIPES=H*W/PIXELS')
    raw=q.one(raw,"local_g=32'(read_index)/16,local_i=32'(read_index)%16", "local_g=(32'(read_index)/16)%G,local_i=32'(read_index)%16")
    raw=q.one(raw,'raster_i=local_i;',"raster_i=(32'(read_index)/(16*G))*16+local_i;")
    return raw.replace('fill_stripe*16+fill_index/G','fill_stripe*PIXELS+fill_index/G')


def mirror(raw):
    raw=mirror_original(raw)
    raw=q.one(raw,'input logic cfg_raster,','input logic cfg_raster,cfg_batch4k,input logic[31:0]cfg_bytes,')
    raw=q.one(raw,"wire[IW-1:0]write_index=raster_input?IW'((fill_group<<LB)+fill_pixel[LB-1:0]):fill_index;", "logic[IW-1:0]raster_block_offset;\n wire[IW-1:0]write_index=raster_input?raster_block_offset+IW'((fill_group<<LB)+fill_pixel[LB-1:0]):fill_index;")
    raw=q.one(raw,"wire[31:0]raster_read_frontier=(32'(read_index[LB-1:0])+1)*groups+(32'(read_index)>>LB);", "wire[31:0]raster_read_frontier=32'(raster_read_base)+(32'(read_index[LB-1:0])+1)*groups+32'(raster_read_group);\n logic[IW-1:0]raster_read_base;logic[4:0]raster_read_group;")
    # The reader visits two adjacent pixels in each group, in B16 order.
    raw=q.one(raw,'if(start&&ready)begin',"if(start&&ready)begin\n    raster_block_offset<=0;raster_read_base<=0;raster_read_group<=0;")
    raw=q.one(raw,'blocks<=cfg_pixels>>LB;', 'blocks<=cfg_batch4k?(cfg_bytes>>12):(cfg_pixels>>LB);')
    raw=q.one(raw,"block_bytes<=cfg_prepared_block_bytes;words<=IW'(cfg_prepared_block_words);", "block_bytes<=cfg_batch4k?32'd4096:cfg_prepared_block_bytes;words<=cfg_batch4k?IW'(256):IW'(cfg_prepared_block_words);")
    raw=q.one(raw,"if(raster_input)begin\n     if(fill_group+5'd1==groups)begin fill_group<=0;fill_pixel<=fill_pixel+1;end", "if(raster_input)begin\n     if(fill_group+5'd1==groups)begin\n      fill_group<=0;fill_pixel<=fill_pixel+1;\n      if(&fill_pixel[LB-1:0])raster_block_offset<=raster_block_offset+(IW'(groups)<<LB);\n     end")
    raw=q.one(raw,"ready_bank[fill_block[0]]<=1;fill_block<=fill_block+1;fill_index<=0;", "ready_bank[fill_block[0]]<=1;fill_block<=fill_block+1;fill_index<=0;raster_block_offset<=0;")
    # Later raster-counter update must not override a window reset on the same edge.
    raw=q.one(raw,'if(&fill_pixel[LB-1:0])raster_block_offset<=',"if((&fill_pixel[LB-1:0])&&fill_index+IW'(1)!=words)raster_block_offset<=")
    raw=q.one(raw,'read_index<=0;phase<=0;exhausted<=0;', 'read_index<=0;phase<=0;exhausted<=0;raster_read_base<=0;raster_read_group<=0;')
    raw=q.one(raw,'if(issue)begin\n     m_addr<=', "if(issue)begin\n     if(&read_index[LB-1:0]||read_index[LB-1:0]==BLOCK-2)begin\n      if(raster_read_group+5'd1==groups)begin raster_read_group<=0;raster_read_base<=raster_read_base+(IW'(groups)<<LB);end\n      else raster_read_group<=raster_read_group+1;\n     end\n     m_addr<=")
    raw=q.one(raw,'else begin phase<=1;packet_addr<=quant_addr;end', 'else begin phase<=1;packet_addr<=quant_addr;raster_read_base<=0;raster_read_group<=0;end')
    raw=q.one(raw,'phase<=0;rd_phase<=0;exhausted<=0;raster_input<=0;', 'phase<=0;rd_phase<=0;exhausted<=0;raster_input<=0;raster_block_offset<=0;raster_read_base<=0;raster_read_group<=0;')
    raw=q.one(raw,"wire[31:0]raster_read_frontier=32'(raster_read_base)+(32'(read_index[LB-1:0])+1)*groups+32'(raster_read_group);\n logic[IW-1:0]raster_read_base;logic[4:0]raster_read_group;",
        'logic[IW:0]raster_read_frontier;logic[4:0]raster_read_group;')
    raw=raw.replace('raster_read_base<=0;',"raster_read_frontier<=(IW+1)'(groups);")
    raw=q.one(raw,"raster_input<=0;raster_block_offset<=0;raster_read_frontier<=(IW+1)'(groups);",'raster_input<=0;raster_block_offset<=0;raster_read_frontier<=0;')
    raw=q.one(raw,"raster_block_offset<=0;raster_read_frontier<=(IW+1)'(groups);raster_read_group<=0;\n    if(cfg_pixels", "raster_block_offset<=0;raster_read_frontier<=(IW+1)'(cfg_groups);raster_read_group<=0;\n    if(cfg_pixels")
    raw=q.one(raw,"if(&read_index[LB-1:0]||read_index[LB-1:0]==BLOCK-2)begin\n      if(raster_read_group+5'd1==groups)begin raster_read_group<=0;raster_read_base<=raster_read_base+(IW'(groups)<<LB);end\n      else raster_read_group<=raster_read_group+1;\n     end", "if(read_index[LB-1:0]==BLOCK-2)begin\n      if(raster_read_group+5'd1==groups)begin\n       raster_read_group<=0;raster_read_frontier<=raster_read_frontier+(IW+1)'(groups)+1;\n      end else begin\n       raster_read_group<=raster_read_group+1;\n       raster_read_frontier<=raster_read_frontier-((IW+1)'(groups)<<LB)+((IW+1)'(groups)<<1)+1;\n      end\n     end else raster_read_frontier<=raster_read_frontier+((IW+1)'(groups)<<1);")
    return raw


def residual(raw):
    raw=residual_original(raw)
    # The logical B stream stays contiguous. Only A's accepted DDR address strides.
    a=raw.index('module p125_residual_stream_pingpong')
    b=raw.index('module p125_residual_legacy_external',a)
    head,text,tail=raw[:a],raw[a:b],raw[b:]
    head=q.one(head,'input logic[31:0]cfg_a,cfg_b,cfg_dst,cfg_bytes,','input logic[31:0]cfg_a,cfg_b,cfg_dst,cfg_bytes,cfg_a_stride,')
    head=q.one(head,'.cfg_a,.cfg_dst,.cfg_bytes,.cfg_width,.cfg_height,.cfg_groups,','.cfg_a,.cfg_dst,.cfg_bytes,.cfg_a_stride,.cfg_width,.cfg_height,.cfg_groups,')
    text=q.one(text,'input logic[31:0]cfg_a,cfg_dst,cfg_bytes,','input logic[31:0]cfg_a,cfg_dst,cfg_bytes,cfg_a_stride,')
    text=q.one(text,'logic[31:0]base_a,dst,group_bytes,stripe_bytes;', 'logic[31:0]base_a,dst,group_bytes,stripe_bytes,a_stride,a_stripe;')
    text=q.one(text,'assign rd_addr=base_a+fetch_offset;', 'assign rd_addr=base_a+a_stripe+fetch_in_group;')
    text=q.one(text,'busy<=0;done<=0;protocol_error<=0;base_a<=0;', 'busy<=0;done<=0;protocol_error<=0;a_stride<=0;a_stripe<=0;base_a<=0;')
    text=q.one(text,'busy<=1;done<=0;base_a<=cfg_a;', 'busy<=1;done<=0;base_a<=cfg_a;a_stride<=cfg_a_stride;a_stripe<=0;\n    if(cfg_a_stride<(32\'(cfg_groups)<<8)||cfg_a_stride[7:0]!=0)protocol_error<=1;')
    text=q.one(text,'fetch_stripe<=fetch_stripe+stripe_bytes;', 'fetch_stripe<=fetch_stripe+stripe_bytes;a_stripe<=a_stripe+a_stride;')
    head=q.one(head,'cfg_bytes,cfg_a_stride,','cfg_bytes,cfg_a_stride,input logic[2:0]cfg_a_ratio_shift,input logic[15:0]cfg_a_chunk_bytes,')
    head=q.one(head,'.cfg_bytes,.cfg_a_stride,.cfg_width,','.cfg_bytes,.cfg_a_stride,.cfg_a_ratio_shift,.cfg_a_chunk_bytes,.cfg_width,')
    text=q.one(text,'cfg_bytes,cfg_a_stride,','cfg_bytes,cfg_a_stride,input logic[2:0]cfg_a_ratio_shift,input logic[15:0]cfg_a_chunk_bytes,')
    text=q.one(text,'logic[31:0]base_a,dst,group_bytes,stripe_bytes,a_stride,a_stripe;', '''logic[31:0]base_a,dst,group_bytes,stripe_bytes,a_stride,a_stripe,selected_bytes;
 logic[2:0]ratio_shift;logic[15:0]chunk_limit,physical_index,physical_words,select_cursor;
 wire selected_word=32'(select_cursor)<selected_bytes;''')
    text=q.one(text,"wire[15:0]chunk_bytes=16'(left_bytes>=HALF_BYTES?HALF_BYTES:left_bytes);", "wire[15:0]chunk_bytes=16'(left_bytes>=32'(chunk_limit)?32'(chunk_limit):left_bytes);\n wire[31:0]physical_bytes=(32'(chunk_bytes)<<ratio_shift)-(a_stride-selected_bytes);")
    text=q.one(text,'wire fetch_flush=(fetch_in_group+32\'(chunk_bytes))%CHUNK==0||fetch_in_group+32\'(chunk_bytes)==stripe_bytes;', "wire fetch_flush=(fetch_offset+32'(chunk_bytes))%HALF_BYTES==0||fetch_final;")
    text=q.one(text,'assign rd_addr=base_a+a_stripe+fetch_in_group;assign rd_bytes=chunk_bytes;', "assign rd_addr=base_a+a_stripe;assign rd_bytes=16'(physical_bytes);")
    text=q.one(text,'assign mem_we=put_a;', 'assign mem_we=put_a&&selected_word;')
    text=q.one(text,'protocol_error<=0;a_stride<=0;a_stripe<=0;', 'protocol_error<=0;a_stride<=0;a_stripe<=0;selected_bytes<=0;ratio_shift<=0;chunk_limit<=0;physical_index<=0;physical_words<=0;select_cursor<=0;')
    text=q.one(text,'a_stride<=cfg_a_stride;a_stripe<=0;', "a_stride<=cfg_a_stride;a_stripe<=0;selected_bytes<=32'(cfg_groups)<<8;ratio_shift<=cfg_a_ratio_shift;chunk_limit<=cfg_a_chunk_bytes;\n    if(cfg_a_chunk_bytes==0||cfg_a_chunk_bytes>HALF_BYTES||cfg_a_chunk_bytes[3:0]!=0||cfg_a_stride!=((32'(cfg_groups)<<8)<<cfg_a_ratio_shift))protocol_error<=1;")
    text=q.one(text,"stripe_bytes<=32'(cfg_groups)<<8;groups<=16'd1;", "stripe_bytes<=cfg_bytes;groups<=16'd1;")
    text=q.one(text,'load_active<=1;load_index<=0;bank_offset[fetch_bank]<=fetch_offset;', "load_active<=1;load_index<=0;physical_index<=0;physical_words<=16'(physical_bytes>>4);select_cursor<=0;bank_offset[fetch_bank]<=fetch_offset;")
    text=q.one(text,"if(rd_keep!=16'hffff||rd_last!=(({1'b0,load_index}+17'd1)=={5'd0,bank_bytes[fetch_bank][15:4]})||load_index>=HALF_WORDS)protocol_error<=1;\n    load_index<=load_index+1;", "if(rd_keep!=16'hffff||rd_last!=(physical_index+16'd1==physical_words)||(selected_word&&load_index>=HALF_WORDS))protocol_error<=1;\n    physical_index<=physical_index+1;\n    select_cursor<=32'(select_cursor)+32'd16==a_stride?16'd0:select_cursor+16'd16;\n    if(selected_word)load_index<=load_index+1;")
    text=q.one(text,'if(rd_last)begin\n     load_active<=0;', "if(rd_last)begin\n     if(!selected_word||load_index+16'd1!={4'd0,bank_bytes[fetch_bank][15:4]})protocol_error<=1;\n     a_stripe<=a_stripe+(32'(bank_bytes[fetch_bank])<<ratio_shift);\n     load_active<=0;")
    text=q.one(text,'fetch_stripe<=fetch_stripe+stripe_bytes;a_stripe<=a_stripe+a_stride;', 'fetch_stripe<=fetch_stripe+stripe_bytes;')
    return head+text+tail


def job(raw):
    raw=job_original(raw)
    raw=q.one(raw,'input logic cfg_join_eligible,input logic[31:0]cfg_join_a,cfg_join_b,cfg_join_dst,cfg_join_bytes,', 'input logic cfg_join_eligible,input logic[31:0]cfg_join_a,cfg_join_b,cfg_join_dst,cfg_join_bytes,cfg_join_a_stride,')
    raw=q.one(raw,'logic join_eligible;logic[31:0]join_a,join_b,join_dst,join_bytes;', 'logic join_eligible;logic[31:0]join_a,join_b,join_dst,join_bytes,join_a_stride;')
    raw=q.one(raw,'join_eligible<=0;join_a<=0;', 'join_eligible<=0;join_a_stride<=0;join_a<=0;')
    raw=q.one(raw,'join_eligible<=cfg_join_eligible;', 'join_eligible<=cfg_join_eligible;join_a_stride<=cfg_join_a_stride;')
    raw=q.one(raw,'.cfg_stream(kind==1),.cfg_width(width)', '.cfg_a_stride(join_a_stride),.cfg_stream(kind==1),.cfg_width(width)')
    raw=q.one(raw,'.cfg_raster(kind==4),.cfg_pixels(runtime_pixels_prepared),', '.cfg_raster(kind==4),.cfg_batch4k(nbytes[11:0]==0),.cfg_bytes(nbytes),.cfg_pixels(runtime_pixels_prepared),')
    raw=q.one(raw,'cfg_join_bytes,cfg_join_a_stride,','cfg_join_bytes,cfg_join_a_stride,input logic[2:0]cfg_join_a_ratio_shift,input logic[15:0]cfg_join_a_chunk_bytes,')
    raw=q.one(raw,'logic join_eligible;logic[31:0]', 'logic[2:0]join_a_ratio_shift;logic[15:0]join_a_chunk_bytes;\n logic join_eligible;logic[31:0]')
    raw=q.one(raw,'join_eligible<=0;join_a_stride<=0;', 'join_eligible<=0;join_a_ratio_shift<=0;join_a_chunk_bytes<=0;join_a_stride<=0;')
    raw=q.one(raw,'join_a_stride<=cfg_join_a_stride;', 'join_a_stride<=cfg_join_a_stride;join_a_ratio_shift<=cfg_join_a_ratio_shift;join_a_chunk_bytes<=cfg_join_a_chunk_bytes;')
    return q.one(raw,'.cfg_a_stride(join_a_stride),','.cfg_a_stride(join_a_stride),.cfg_a_ratio_shift(join_a_ratio_shift),.cfg_a_chunk_bytes(join_a_chunk_bytes),')


def configure():
    old.OUT=OUT;old.compiler=compiler;old.linear_mirror=mirror;old.job=job;old.residual=residual
    old.EXTRA_TRANSFORMS={
        'p125_feature_mirror_packets_external.sv':feature,
        'p125_graph74_fabric.sv':lambda raw:q.one(raw,'.cfg_join_eligible(host_join_eligible),',
            '.cfg_join_a_ratio_shift(host_join_a_ratio_shift),.cfg_join_a_chunk_bytes(host_join_a_chunk_bytes),.cfg_join_a_stride(host_join_a_stride),.cfg_join_eligible(host_join_eligible),')}


def prepare():
    configure();old.audit_compiler();old.prepare()


def gates_prepare():
    local.OUT=OUT;local.prepare()
    d=OUT/'local/producer'
    raw=(d/'top.sv').read_text()
    raw=q.one(raw,".cfg_raster(1'b0),", ".cfg_raster(1'b0),.cfg_batch4k((cfg_pixels*32'(cfg_groups)*16)%4096==0),.cfg_bytes(cfg_pixels*32'(cfg_groups)*16),")
    (d/'top.sv').write_text(raw,encoding='ascii')
    d=OUT/'local/raster_mirror'
    raw=(d/'tb.sv').read_text().replace('.cfg_raster(1\'b1),', ".cfg_raster(1'b1),.cfg_batch4k((pixels*32'(groups)*16)%4096==0),.cfg_bytes(pixels*32'(groups)*16),")
    raw=q.one(raw,'%(int\'(groups)*16)==0', "%((pixels*32'(groups)*16)%4096==0?256:(int'(groups)*16))==0")
    raw=q.one(raw,'  $display("PASS TB_P110_RASTER_MIRROR', '  pixels=512;run_case(1);run_case(2);run_case(4);run_case(8);run_case(16);\n  $display("PASS TB_P110_RASTER_MIRROR')
    (d/'tb.sv').write_text(raw,encoding='ascii')
    d=OUT/'local/shared';d.mkdir()
    (d/'top.sv').write_text(old.shared.composite(),encoding='ascii')
    raw=(q.ROOT/'tools/tb_p109_shared_block.sv').read_text().replace('@BLOCKED@','1')
    raw=q.one(raw,'(word0+2)%(groups(i)*16)==0', '(word0+2)%(words(i)%256==0?256:groups(i)*16)==0')
    (d/'tb.sv').write_text(raw,encoding='ascii')
    shutil.copyfile(OUT/'silu.mem',d/'silu.mem')
    for name,top,modules in [('shared','tb_p109_shared_block',['p125_feature_mirror_packets_external.sv','p125_mirror_storage_pool.sv']),
            ('residual','tb_p112_residual',['p125_residual_ddr.sv'])]:
        d=OUT/'local'/name;d.mkdir(exist_ok=True)
        if name=='residual':shutil.copyfile(q.ROOT/'tools/tb_p112_residual.sv',d/'tb.sv')
        sources=[OUT/'rtl'/n for n in modules]+([d/'top.sv'] if name=='shared' else [])+[d/'tb.sv']
        q.save(d/'INPUT_MANIFEST.json',dict(top=top,pass_marker='PASS '+('P109_SHARED' if name=='shared' else 'TB_P112_RESIDUAL'),
            sources=[str(p) for p in sources],files={str(p):q.sha(p) for p in sources},parent_sha256=q.sha(OUT/'INPUT_MANIFEST.json')))
    for name in ['producer','raster_mirror']:
        path=OUT/'local'/name/'INPUT_MANIFEST.json';m=q.read(path)
        m['files']={p:q.sha(Path(p)) for p in m['files']};q.save(path,m)


def run(gate,linux=False):
    local.OUT=OUT
    if linux:local.linux(gate)
    else:
        with c.serial_lease(simulation=True):
            proc=c.run(['wsl.exe','-d',c.contract()['wsl_distribution'],'--','python3',q.linux_path(__file__),
                'linux','--gate',gate],OUT,OUT/('gate_'+gate+'_launch.log'),timeout=2400)
        assert proc['exit_code']==0,(OUT/('gate_'+gate+'_launch.log')).read_text(errors='replace')[-5000:]
        print(dict(gate=gate,passed=True),flush=True)


if __name__=='__main__':
    from pathlib import Path
    parser=argparse.ArgumentParser();parser.add_argument('action',choices=['prepare','gates_prepare','local','linux'])
    parser.add_argument('--gate',default='producer');args=parser.parse_args()
    if args.action in ['local','linux']:run(args.gate,args.action=='linux')
    else:globals()[args.action]()
