"""Source-bound B16 integration and software descriptor preparation."""
import argparse
import copy
import os
from pathlib import Path
import re
import shutil

import i10c_p106_descriptor_audit as audit
import i10c_p109_shared_block as shared
import npu_cpu_plan_stage1 as plan

q, c = shared.q, shared.c
ROOT = shared.p.BASE
OUT = ROOT / 'P110_B16_INTEGRATION_R1'
SRC = shared.SRC
SIM = audit.SIM
EXTRA_TRANSFORMS = {}


def compiler():
    """Infer physical tensor strides in software, never from an RTL op table."""
    rows, _, _ = plan.tables()
    fields = q.read(audit.SCHEMA)['fields']
    old = audit.words_from_header(SIM / 'firmware/npu_program.h')
    accepted, _ = audit.records(old, fields)
    tensor_groups = {0x00400000: 1}
    for row in rows:
        if row['cout'] and row['cout'] % 16 == 0:
            tensor_groups[row['dst']] = row['cout'] // 16
    desired, topology = {}, []
    for op, record in accepted.items():
        row = copy.deepcopy(record['fields'])
        raw = rows[op]
        row.update(audit.geometry(record))
        row['single_span'] = 0
        for i in range(4):
            count, offset = raw[f'source_count_{i}'], raw[f'source_offset_{i}']
            base = raw[f'source_base_{i}']
            if i < raw['segments'] and count:
                assert base in tensor_groups, (op, i, hex(base), count, offset)
                g = tensor_groups[base]
                assert offset + count <= g, (op, i, g, offset, count)
                row[f'source_base_{i}'] = base + offset * 256
                row[f'source_stride_{i}'] = g * 256
                topology.append(dict(op=op, source=i, raw_base=base, groups=g,
                    selected_offset=offset, selected_groups=count))
            else:
                row[f'source_base_{i}'] = 0
                row[f'source_stride_{i}'] = 0
            row[f'source_offset_{i}'] = 0
            row[f'source_count_{i}'] = 0
        if raw['segments'] == 1 and raw['source_offset_0'] == 0:
            row['single_span'] = int(raw['source_count_0'] == tensor_groups[raw['source_base_0']])
        # The row product replaces the unused old plane-size field in B16.
        row['group_bytes'] = 0
        desired[op] = row
    old_fields = plan.FIELDS
    additions = [(f'segment_end_{i}', 18) for i in range(4)] + [('row_words', 32)]
    additions += [(f'source_stride_{i}', 32) for i in range(4)] + [('single_span', 1)]
    try:
        plan.FIELDS = old_fields + additions
        schema, bits = plan.schema(list(desired.values()))
    finally:
        plan.FIELDS = old_fields
    return dict(original=old, desired=desired, schema=schema, bits=bits, topology=topology)


def audit_compiler():
    OUT.mkdir(exist_ok=True)
    data = compiler()
    q.save(OUT / 'DESCRIPTOR_AUDIT.json', dict(timestamp=q.now(), bits=data['bits'],
        words=(data['bits']+31)//32, fields=data['schema'], sources=data['topology'],
        desired=data['desired'], CPU_once_NPU_autonomous=True,
        source=str(SIM / 'firmware/npu_program.h'), full74=False, promoted=False))
    print(dict(bits=data['bits'], words=(data['bits']+31)//32, source_views=len(data['topology'])), flush=True)


def pack_program(data):
    old = data['original']
    old_schema = q.read(audit.SCHEMA)['fields']
    _, locations = audit.records(old, old_schema)
    ops = list(data['desired'])
    writes = {op: {word for _, word in locations[op]} for op in ops}
    original_bits = {(f['name'], bit): f['offset']+i for f in old_schema
        if 'alias' not in f for i, bit in enumerate(f['bits'])}
    items = []
    for field in data['schema']:
        if 'alias' in field:
            continue
        for bit in field['bits']:
            values = [(data['desired'][op][field['name']] >> bit) & 1 for op in ops]
            changes = [op for i, op in enumerate(ops) if i and values[i] != values[i-1]]
            allowed = [word for word in range(12) if all(word in writes[op] for op in changes)]
            origin = original_bits.get((field['name'], bit))
            allowed.sort(key=lambda word: (word != (origin//32 if origin is not None else 6), word))
            items.append(dict(name=field['name'], bit=bit, values=values,
                allowed=allowed, original=origin))
    owners = [None] * 384

    def assign(index, visited):
        item = items[index]
        for word in item['allowed']:
            slots = list(range(word*32, word*32+32))
            if item['original'] in slots:
                slots.remove(item['original']); slots.insert(0, item['original'])
            for slot in slots:
                if slot in visited:
                    continue
                visited.add(slot)
                if owners[slot] is None or assign(owners[slot], visited):
                    owners[slot] = index
                    return True
        return False

    for index in sorted(range(len(items)), key=lambda i: (len(items[i]['allowed']), i)):
        assert assign(index, set()), ('Schedule-preserving bit placement failed', items[index])
    mapping, packed = {}, {}
    for slot, index in enumerate(owners):
        if index is not None:
            item = items[index]
            mapping.setdefault(item['name'], {})[str(item['bit'])] = slot
    for i, op in enumerate(ops):
        packed[op] = sum(items[index]['values'][i] << slot
            for slot, index in enumerate(owners) if index is not None)
    after = list(old)
    for op in ops:
        for pc, word in locations[op]:
            after[pc] = (word << 32) | ((packed[op] >> (word*32)) & 0xffffffff)
    replay, _ = audit.records(after, old_schema)
    for op in ops:
        assert replay[op]['packed'] == packed[op]
        for field in data['schema']:
            if 'alias' in field:
                continue
            value = sum(((packed[op] >> slot) & 1) << int(bit)
                for bit, slot in mapping.get(field['name'], {}).items())
            assert value == data['desired'][op][field['name']], (op, field['name'])
    assert len(after) == len(old) == 882
    assert all(a >> 32 == b >> 32 for a, b in zip(old, after, strict=True))
    iterator = iter(after)
    text = re.sub(r'\{0x[0-9a-f]+u,\d+u\}',
        lambda _: '{{0x{:08x}u,{}u}}'.format((word := next(iterator)) & 0xffffffff, word >> 32),
        (SIM/'firmware/npu_program.h').read_text())
    return text, after, mapping


def expression(field, mapping, source, prefix=''):
    if 'alias' in field:
        return prefix + field['alias']
    by_bit = mapping.get(field['name'], {})
    return '{' + ','.join(f'{source}[{by_bit[str(bit)]}]' if str(bit) in by_bit else "1'b0"
        for bit in reversed(range(field['width']))) + '}'


def linear_mirror(raw):
    raw = q.one(raw, 'input logic[15:0]cfg_groups,', 'input logic cfg_raster,\n input logic[15:0]cfg_groups,')
    raw = q.one(raw, 'logic write_quant,phase,', 'logic raster_input;\n logic write_quant,phase,')
    raw = q.one(raw, 'wire pair_ready=ready_bank[read_block[0]]||\n                  (read_block==fill_block&&read_index+IW\'(1)<fill_index);', '''wire[IW-1:0]write_index=raster_input?IW'((fill_group<<LB)+fill_pixel[LB-1:0]):fill_index;
 wire[31:0]raster_read_frontier=(32'(read_index[LB-1:0])+1)*groups+(32'(read_index)>>LB);
 wire pair_ready=ready_bank[read_block[0]]||
   (read_block==fill_block&&(raster_input?raster_read_frontier<fill_index:read_index+IW'(1)<fill_index));''')
    raw = q.one(raw, "fill_index[0]*2*SLOT+fill_block[0]*SLOT+(fill_index>>1)",
                "write_index[0]*2*SLOT+fill_block[0]*SLOT+(write_index>>1)")
    raw = q.one(raw, 'phase<=0;rd_phase<=0;exhausted<=0;\n  end else begin',
                'phase<=0;rd_phase<=0;exhausted<=0;raster_input<=0;\n  end else begin')
    raw = q.one(raw, 'busy<=1;done<=0;m_valid<=0;m_flush<=0;m_last<=0;',
                'busy<=1;done<=0;m_valid<=0;m_flush<=0;m_last<=0;raster_input<=cfg_raster;')
    raw = q.one(raw, '    if(&fill_index[LB-1:0])begin', '''    if(raster_input)begin
     if(fill_group+5'd1==groups)begin fill_group<=0;fill_pixel<=fill_pixel+1;end
     else fill_group<=fill_group+1'b1;
    end else if(&fill_index[LB-1:0])begin''')
    return raw


def activation(raw):
    raw = q.one(raw, 'WORDS=4*W*G,DEPTH=2*WORDS,AW=$clog2(DEPTH),STRIPES=H/4',
                'WORDS=16*G,DEPTH=2*WORDS,AW=$clog2(DEPTH),STRIPES=H*W/16')
    raw = q.one(raw, 'logic phase,rd_valid,rd_phase,rd_end,exhausted,half;',
                'logic phase,rd_valid,rd_phase,rd_end,rd_bank,rd_final,exhausted,half;')
    raw = q.one(raw, 'wire issue=rst_n&&read_stripe<STRIPES&&ready_bank[read_stripe[0]]',
                'wire early_ready=read_stripe==fill_stripe&&(raster_i*G+local_g)<fill_index;\n'
                ' wire issue=rst_n&&read_stripe<STRIPES&&(ready_bank[read_stripe[0]]||early_ready)')
    raw = q.one(raw, "local_g=32'(read_index)/(W*4),local_i=32'(read_index)%(W*4)",
                "local_g=32'(read_index)/16,local_i=32'(read_index)%16")
    raw = q.one(raw, 'raster_i=((local_i%16)/4)*W+(local_i/16)*4+local_i%4', 'raster_i=local_i')
    raw = q.one(raw, 'fill_stripe*W*4+fill_index/G', 'fill_stripe*16+fill_index/G')
    raw = q.one(raw, 'rd_valid<=0;exhausted<=0;', 'rd_valid<=0;rd_bank<=0;rd_final<=0;exhausted<=0;')
    raw = q.one(raw, 'if(issue)begin rd_phase<=phase;rd_end<=read_index==WORDS-1;end',
                'if(issue)begin rd_phase<=phase;rd_end<=read_index==WORDS-1;'
                'rd_bank<=read_stripe[0];rd_final<=read_stripe==STRIPES-1;end')
    raw = q.one(raw, 'if(read_index==WORDS-1)begin read_index<=0;exhausted<=1;end',
                'if(read_index==WORDS-1)begin read_index<=0;read_stripe<=read_stripe+1;end')
    raw = q.one(raw, '((read_index/(W*4))*H*W*16+read_stripe*W*4*16+(read_index%(W*4))*16)',
                '(read_stripe*WORDS*16+read_index*16)')
    raw = q.one(raw, 'm_last<=rd_end&&read_stripe==STRIPES-1;', 'm_last<=rd_end&&rd_final;')
    raw = q.one(raw, 'if(rd_end)begin ready_bank[read_stripe[0]]<=0;read_stripe<=read_stripe+1;read_index<=0;phase<=0;exhausted<=0;end',
                'if(rd_end)ready_bank[rd_bank]<=0;')
    return raw


def upper_pool(raw):
    a = raw.index('  wire[3:0][63:0]local_low,local_high;')
    b = raw.index('  assign history_rd[i]', a)
    raw = raw[:a] + '  assign mirror_rd[i]={q[i*2+1][63:0],q[i*2][63:0]};\n' + raw[b:]
    raw = q.one(raw, 'if(b<18)begin:mirror_owner\n   localparam C=b/6,S=(b%6)/2,L=b%2;',
                'if(b<6)begin:mirror_owner\n   localparam C=b/2,S=0,L=b%2;')
    raw = q.one(raw, '  end else if(b<30)begin:history_owner', '''  end else if(b<18)begin:unused_sppf_mirror_banks
   assign s_we[b]=0;assign s_re[b]=0;assign s_wa[b]=0;assign s_ra[b]=0;assign s_wd[b]=0;
  end else if(b<30)begin:history_owner''')
    return raw.replace('>=1280', '>=256')


def residual(raw):
    raw = q.one(raw, 'stripe_bytes<=32\'(cfg_width)*64;groups<=cfg_groups;',
                "stripe_bytes<=32'(cfg_groups)<<8;groups<=16'd1;")
    raw = q.one(raw, "group_bytes<=32'(cfg_height)*cfg_width*16;stripe_bytes<=32'(cfg_groups)<<8;",
                "group_bytes<=cfg_bytes;stripe_bytes<=32'(cfg_groups)<<8;")
    return raw


def ingress(raw):
    return q.one(raw, "wire[31:0]offset=TILED?32'((read_index%16)/4)*W+32'(read_index/16)*4+32'(read_index%4):32'(read_index);",
                 "wire[31:0]offset=32'(read_index);")


def post(raw):
    raw = q.one(raw, 'wire [15:0] cur_tiles_x_w = cur_w_w >> 2;',
                'wire [15:0] cur_tiles_x_w = cur_w_w >> 2;')
    raw = q.one(raw, 'wire [31:0] address_product_w=address_group_w*cur_tile_total_w;',
                "wire [31:0] address_product_w={21'd0,tile_r}*((group_r<4)?32'd4:32'd5);")
    raw = q.one(raw, '((address_product_w+{21\'d0,tile_r})<<8)', '((address_product_w+address_group_w)<<8)')
    # The existing tile coordinate pair now names the raster start of a16-pixel block.
    raw = q.one(raw, 'if(tile_x_r+1>=cur_tiles_x_w)begin tile_x_r<=0;tile_y_r<=tile_y_r+1\'b1;end\n                else tile_x_r<=tile_x_r+1\'b1;',
                "if({6'd0,tile_x_r}+16'd16>=cur_w_w)begin tile_x_r<=10'({6'd0,tile_x_r}+16'd16-cur_w_w);tile_y_r<=tile_y_r+1'b1;end\n                else tile_x_r<=tile_x_r+10'd16;")
    # All three heads have width>=20; a16-pixel block crosses at most one row.
    raw = q.one(raw, 'wire [13:0] checksum_return_center_w={tile_x_r,2\'b00}+{tile_y_r,2\'b00}+dfl_return_point[1:0]+dfl_return_point[3:2];', '''wire[15:0]return_x_sum={6'd0,tile_x_r}+{12'd0,dfl_return_point};
    wire[15:0]return_x=return_x_sum>=cur_w_w?return_x_sum-cur_w_w:return_x_sum;
    wire[15:0]return_y={6'd0,tile_y_r}+16'(return_x_sum>=cur_w_w);
    wire [13:0] checksum_return_center_w=14'(return_x+return_y);''')
    raw = q.one(raw, 'cx_q8_w=((tile_x_r*4+(point_r%4))*cur_stride_w + cur_stride_w/2)*256;',
                'cx_q8_w=((point_x_w)*cur_stride_w + cur_stride_w/2)*256;')
    raw = q.one(raw, 'cy_q8_w=((tile_y_r*4+(point_r/4))*cur_stride_w + cur_stride_w/2)*256;',
                'cy_q8_w=((point_y_w)*cur_stride_w + cur_stride_w/2)*256;')
    raw = q.one(raw, '    function automatic integer clip_q8_pixel;', '''    wire[15:0]point_x_sum_w={6'd0,tile_x_r}+{11'd0,point_r};
    wire[15:0]point_x_w=point_x_sum_w>=cur_w_w?point_x_sum_w-cur_w_w:point_x_sum_w;
    wire[15:0]point_y_w={6'd0,tile_y_r}+16'(point_x_sum_w>=cur_w_w);
    function automatic integer clip_q8_pixel;''')
    raw = q.one(raw, '((tile_y_r*4+(point_r/4))*cur_w_w)+(tile_x_r*4)+(point_r%4)',
                '(point_y_w*cur_w_w)+point_x_w')
    return raw


def raster_reader(raw):
    a = raw.index('module p125_raster_reader_external')
    head, text = raw[:a], raw[a:]
    text = q.one(text, 'parameter MAX_ROW_WORDS=640,', 'parameter MAX_ROW_WORDS=640,B16_FULL_SPAN=0,')
    text = q.one(text, "assign rd_addr=selected_base+32'(selected_group)*group_bytes+32'(load_stripe)*32'(width)*64;",
                "assign rd_addr=B16_FULL_SPAN?base[0]+32'(load_stripe)*strip_words*16:selected_base+32'(selected_group)*group_bytes+32'(load_stripe)*32'(width)*64;")
    text = q.one(text, "assign rd_bytes=16'(width<<6);", "assign rd_bytes=B16_FULL_SPAN?16'(strip_words<<4):16'(width<<6);")
    text = q.one(text, "wire[AW-1:0]wa=(AW<=30)?", '''wire[31:0]b16_pixel=(32'(load_index)/(32'(groups)<<4))*16+32'(load_index[3:0]);
 wire[15:0]b16_group=16'((32'(load_index)>>4)%groups);
 wire[AW-1:0]wa=B16_FULL_SPAN?AW'(int'(load_stripe[0])*WORDS+b16_pixel*groups+b16_group):(AW<=30)?''')
    text = q.one(text, 'rd_last!=(load_index==width*4-1)', 'rd_last!=(B16_FULL_SPAN?load_index==strip_words-1:load_index==width*4-1)')
    text = q.one(text, 'if(load_group==groups-1)begin', 'if(B16_FULL_SPAN||load_group==groups-1)begin')
    text = q.one(text, 'height<=cfg_h;width<=cfg_w;', '''if(B16_FULL_SPAN&&(cfg_segments!=1||cfg_offset[0]!=0||cfg_count[0]!=cfg_groups))protocol_error<=1;
    height<=cfg_h;width<=cfg_w;''')
    return head+text


def job(raw):
    raw = q.one(raw, ' input logic[3:0][15:0]cfg_source_offset,cfg_source_count,', ''' input logic[3:0][15:0]cfg_source_offset,cfg_source_count,
 input logic[3:0][31:0]cfg_source_stride,
 input logic[3:0][17:0]cfg_segment_end_i,input logic[31:0]cfg_row_words,input logic cfg_single_span,''')
    raw = q.one(raw, ' logic cached_weights,cached_complete;', ''' logic[3:0][31:0]source_stride;
 logic[3:0][17:0]source_end;
 logic[31:0]source_row_words;logic source_single_span;
 always_ff@(posedge clk)begin
  if(!rst_n)begin source_stride<=0;source_end<=0;source_row_words<=0;source_single_span<=0;end
  else if(start&&ready)begin source_stride<=cfg_source_stride;source_end<=cfg_segment_end_i;
   source_row_words<=cfg_row_words;source_single_span<=cfg_single_span;end
 end
 logic cached_weights,cached_complete;''')
    raw = q.one(raw, '.EXTERNAL_PIXEL_PREP(1)) window(', '.EXTERNAL_PIXEL_PREP(1),.EXTERNAL_ROW_PREP(1)) window(')
    raw = q.one(raw, ".cfg_prepared_row_words(32'd0)", '.cfg_prepared_row_words(source_row_words)')
    raw = q.one(raw, '.cfg_offset(source_offset),.cfg_count(source_count),', '''.cfg_offset(source_offset),.cfg_segment_end_i(source_end),
  .cfg_block_stride(source_stride),.cfg_single_span(source_single_span),
  .cfg_band_bytes(16'(source_row_words<<6)),
  .cfg_fragment_bytes({16'((source_end[3]-source_end[2])<<8),16'((source_end[2]-source_end[1])<<8),
   16'((source_end[1]-source_end[0])<<8),16'(source_end[0]<<8)}),''')
    raw = q.one(raw, "p125_runtime_mirror_external #(.BOUNDED_INDEX(1),.BOUNDED_GROUPS(1),.BOUNDED_STRIPES(1),.EXTERNAL_GROUP_BYTES(0)) mirror(\n  .cfg_prepared_group_bytes(runtime_pixels_prepared<<4),",
                "p107_linear_mirror #(.BLOCK(16)) mirror(\n  .cfg_raster(kind==4),.cfg_pixels(runtime_pixels_prepared),\n  .cfg_prepared_block_words(32'(cout)),.cfg_prepared_block_bytes(32'(cout)<<4),")
    raw = q.one(raw, '.cfg_h(height),.cfg_w(width),.cfg_groups(cout>>4)', '.cfg_groups(cout>>4)')
    raw = q.one(raw, ' .mirror_mem_rd(mirror_mem_rd),.mirror_pair_rd(mirror_pair_rd)', ' .mirror_pair_rd(mirror_pair_rd)')
    return raw


def prepare():
    assert not (OUT/'INPUT_MANIFEST.json').exists()
    OUT.mkdir(exist_ok=True)
    (OUT/'rtl').mkdir(exist_ok=False)
    data = compiler()
    header, program, mapping = pack_program(data)
    for source in SRC.rglob('*'):
        if source.is_file():
            target = OUT/'rtl'/source.relative_to(SRC)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, target)
    (OUT/'firmware').mkdir()
    (OUT/'firmware/npu_program.h').write_text(header, encoding='ascii')
    (OUT/'program.memh').write_text(''.join(f'{word:09x}\n' for word in program), encoding='ascii')
    q.save(OUT/'SCHEMA.json', dict(bits=data['bits'], mapping=mapping, fields=data['schema'],
        instructions=len(program), instruction_schedule_identical=True, CPU_once_NPU_autonomous=True))
    changed = {}

    def save(name, text, source=None):
        target = OUT/'rtl'/name
        target.write_text(text, encoding='utf-8')
        changed[name] = dict(source=str(source or SRC/name), sha256=q.sha(target))

    p107 = ROOT/'P107_UNIFIED_LAYOUT_R6/block16_staged/rtl'
    p108 = ROOT/'P108_BLOCK_WINDOW_R3/b16/rtl'
    p109 = ROOT/'P109_SHARED_BLOCK_R4/b16/rtl'
    save('p125_graph74_ddr_view4.sv', (p108/'p125_graph74_ddr_view4.sv').read_text(), p108)
    save('p125_graph74_retire.sv', (p107/'p125_graph74_retire.sv').read_text(), p107)
    save('p107_linear_mirror.sv', linear_mirror((p107/'p107_linear_mirror.sv').read_text()), p107)
    for name in ['p125_mirror_storage_pool.sv', 'p125_feature_mirror_packets_external.sv']:
        save(name, (p109/name).read_text(), p109)
    transforms = dict(p125_graph74_job=job, p125_activation_mirror_packets=activation,
        p125_upper_sppf_storage_pool=upper_pool, p125_residual_ddr=residual,
        p125_ingress_mirrors=ingress, bbl_npu_yolo_post_candidate=post,
        p125_raster_reader=raster_reader)
    for module, transform in transforms.items():
        save(module+'.sv', transform((SRC/(module+'.sv')).read_text()))
    raw = (SRC/'p125_graph74_cpu_plan.sv').read_text()
    raw = raw.replace('[371:0]', '[383:0]').replace('BITS=372', 'BITS=384')
    raw = q.one(raw, 'plan_q[352+:20]<=wr_data[19:0]', 'plan_q[352+:32]<=wr_data[31:0]')
    for field in data['schema']:
        if field['name'] in dict(plan.FIELDS):
            pattern = r'(?m)^ assign '+re.escape(field['name'])+r'=[^;]+;'
            raw, count = re.subn(pattern, ' assign '+field['name']+'='+expression(field, mapping, 'plan_q')+';', raw)
            assert count == 1, field['name']
    save('p125_graph74_cpu_plan.sv', raw)
    raw = (SRC/'p125_graph74_cpu_endpoint.sv').read_text().replace('[371:0]', '[383:0]')
    save('p125_graph74_cpu_endpoint.sv', raw)
    raw = (SRC/'p125_graph74_fabric.sv').read_text().replace('[371:0]', '[383:0]')
    for field in data['schema']:
        name = field['name']
        expression_rtl = expression(field, mapping, 'cpu_plan_i', 'host_')
        if name in dict(plan.FIELDS):
            pattern = r'(?m)^ assign host_'+re.escape(name)+r'=[^;]+;'
            raw, count = re.subn(pattern, ' assign host_'+name+'='+expression_rtl+';', raw)
            assert count == 1, name
        else:
            raw = q.one(raw, ' wire[31:0]host_join_bytes;',
                ' wire['+str(field['width']-1)+':0]host_'+name+';\n assign host_'+name+'='+expression_rtl+';\n wire[31:0]host_join_bytes;')
    raw = q.one(raw, '.cfg_segments(d_segs),.cfg_source_base(d_base),', '''.cfg_source_stride({host_source_stride_3,host_source_stride_2,host_source_stride_1,host_source_stride_0}),
  .cfg_segment_end_i({host_segment_end_3,host_segment_end_2,host_segment_end_1,host_segment_end_0}),
  .cfg_row_words(host_row_words),.cfg_single_span(host_single_span),
  .cfg_segments(d_segs),.cfg_source_base(d_base),''')
    raw = q.one(raw, 'p125_raster_reader_external #(.MAX_ROW_WORDS(320))',
                'p125_raster_reader_external #(.MAX_ROW_WORDS(320),.B16_FULL_SPAN(1))')
    save('p125_graph74_fabric.sv', raw)
    for name, transform in EXTRA_TRANSFORMS.items():
        save(name, transform((OUT/'rtl'/name).read_text()))
    shutil.copyfile(shared.p.PARENT/'silu.mem', OUT/'silu.mem')
    shutil.copyfile(__file__, OUT/'preparer.py')
    q.save(OUT/'INPUT_MANIFEST.json', dict(timestamp=q.now(), parent=str(SRC),
        program_words=len(program), descriptor_bits=data['bits'], changed=changed,
        files={f.relative_to(OUT).as_posix():q.sha(f) for f in OUT.rglob('*') if f.is_file()},
        CPU_frozen=True, CPU200_paused=True, clocks_MHz=dict(CPU=125,NPU=100,DMA=200,DDR=125),
        threads=4, full74=False, system=False, physical=False, promoted=False,
        local_integration_pending=True))
    print(dict(prepared=str(OUT), changed_modules=len(changed), program_words=len(program), descriptor_bits=data['bits']), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['audit_compiler', 'prepare'])
    globals()[parser.parse_args().action]()
