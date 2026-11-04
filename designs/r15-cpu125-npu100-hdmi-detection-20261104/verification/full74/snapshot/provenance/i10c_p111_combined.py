"""Freeze and qualify the B16 NPU against independent TILE4 golden data."""
import argparse
import os
from pathlib import Path
import re
import shutil

import i10c_p110_b16_integration as integration
import resource_goal31_combined as combined
from run_sppf_stream_exact import parse_snr

q,c=integration.q,integration.c
OUT=integration.ROOT/'P111_B16_COMBINED_R1'
SIM=q.P125/'analysis/P111_B16_COMBINED_R1'
EP=OUT/'endpoint'
PARENT=integration.SIM
TOP='p125_graph74_cpu_endpoint'
EXTRA_PROVENANCE = {}


def descriptor_checks():
    desired=q.read(integration.OUT/'DESCRIPTOR_AUDIT.json')['desired']
    code='integer p111_descriptors=0;\nalways@(posedge clk)if(ep.run_n&&ep.engine.job.configure)begin\n'
    code+=" case(int'(ep.engine.job.op))\n"
    for op,row in desired.items():
        if row['kind'] not in [1,4]:
            continue
        code+=op+':begin\n'
        for i in range(4):
            for signal,field in [('source_stride','source_stride_'),('source_end','segment_end_'),('source_base','source_base_')]:
                code+=f" if(ep.engine.job.{signal}[{i}]!==32'd{row[field+str(i)]})$fatal(1,\"P111_DESCRIPTOR op={op} {signal}{i}\");\n"
        code+=f" if(ep.engine.job.source_row_words!==32'd{row['row_words']}||ep.engine.job.source_single_span!==1'b{row['single_span']})$fatal(1,\"P111_DESCRIPTOR geometry op={op}\");\n"
        if row.get('join_a_stride',0):
            code+=f" if(ep.engine.job.join_a!==32'd{row['join_a']}||ep.engine.job.join_a_stride!==32'd{row['join_a_stride']})$fatal(1,\"P111_DESCRIPTOR residual op={op}\");\n"
        code+=' p111_descriptors++;end\n'
    return code+' endcase\nend\n'


def adapt_tb(text):
    text=q.one(text,' task automatic check_visible(input integer op);', ''' function automatic integer b16off(input integer y,x,c,w,channels);
  integer p;begin p=y*w+x;return (((p/16)*(channels/16)+c/16)*16+p%16)*16+c%16;end
 endfunction
 task automatic check_visible(input integer op);''')
    a=text.index('   for(integer i=0;i<byte_counts[op];i++)begin',text.index(' task automatic check_visible'))
    b=text.index('   if(kinds[op]==1&&!activations[op])',a)
    text=text[:a]+'''   for(integer i=0;i<byte_counts[op];i++)begin
    automatic integer channels=byte_counts[op]/(heights[op]*widths[op]);
    automatic integer ch=i%channels,p=i/channels;
    automatic integer actual=b16off(p/widths[op],p%widths[op],ch,widths[op],channels);
    automatic integer expected=tileoff(p/widths[op],p%widths[op],ch,heights[op],widths[op]);
    if(ddr.mem[destinations[op]+actual]!==gold_act[gold_offsets[op]+expected])$fatal(1,"CPU-visible B16 activation op=%0d p=%0d ch=%0d got=%h expected=%h addr=%h",op,p,ch,ddr.mem[destinations[op]+actual],gold_act[gold_offsets[op]+expected],destinations[op]+actual);
    if(kinds[op]==1&&activations[op]&&ddr.mem['h07000000+actual]!==gold_quant[quant_offsets[op]+expected])$fatal(1,"CPU-visible B16 quant op=%0d p=%0d ch=%0d",op,p,ch);
   end
'''+text[b:]
    text=q.one(text,'automatic integer off=tileoff(p/640,p%640,0,640,640);','automatic integer off=p*16;')
    text=q.one(text,' integer perf1_y,perf1_g,perf1_index,perf1_w,perf1_groups,perf1_slots;', ''' integer perf1_y,perf1_g,perf1_index,perf1_w,perf1_groups,perf1_slots;
 integer perf1_source_groups[0:73][0:3],perf1_source_count[0:73][0:3],perf1_source_offset[0:73][0:3];
 integer perf1_source_pixels[0:73];
 logic[31:0]perf1_source_base[0:73][0:3];
 logic[31:0]perf1_address;integer perf1_remaining;
 initial begin
'''+source_tables()+''' end''')
    text=q.one(text,'    // Check reads before recording this edge\'s writes: no same-edge publish.', '''    if(ep.engine.job.window.rd_cmd&&ep.engine.job.window.rd_cmd_ready)begin
     if(perf1_remaining!=0)$fatal(1,"P111 overlapping window command");
     perf1_address=ep.engine.job.window.rd_addr;perf1_remaining=int'(ep.engine.job.window.rd_bytes);
    end
    // Check reads before recording this edge's writes: no same-edge publish.''')
    a=text.index('      automatic integer y=perf1_y+(perf1_index/4)%4;')
    b=text.index('\n     end\n    end\n   end',a)
    text=text[:a]+'''      automatic integer op=int'(ep.engine.job.op),selected=-1,y,x,g,b,addr,p,delta,sg;
      automatic integer prior=0;
      for(integer s=0;s<4;s++)begin
       sg=perf1_source_groups[op][s];
       if(sg>0&&perf1_address>=perf1_source_base[op][s]&&
          perf1_address<perf1_source_base[op][s]+32'(perf1_source_pixels[op]*sg*16))begin
        delta=int'(perf1_address-perf1_source_base[op][s]);
        g=(delta/256)%sg;
        if(g>=perf1_source_offset[op][s]&&g<perf1_source_offset[op][s]+perf1_source_count[op][s])begin
         if(selected!=-1)$fatal(1,"P111 ambiguous software source view");
         selected=s;p=(delta/(sg*256))*16+(delta%256)/16;
         perf1_y=p/perf1_w;perf1_index=p%perf1_w;perf1_g=prior+g-perf1_source_offset[op][s];
        end
       end
       prior+=perf1_source_count[op][s];
      end
      if(selected<0||perf1_remaining<16)$fatal(1,"P111 window address outside software view %h",perf1_address);
      y=perf1_y;x=perf1_index;g=perf1_g;b=x%4;
      addr=(((y/4)%perf1_slots)*4+y%4)*(perf1_w*perf1_groups/4)+(x/4)*perf1_groups+g;
      if(!ep.engine.job.feature_we[b]||int'(ep.engine.job.feature_wa[b])!=addr)
       $fatal(1,"P111 physical write coordinate mismatch op=%0d y=%0d x=%0d g=%0d addr=%0d got=%0d",op,y,x,g,addr,ep.engine.job.feature_wa[b]);
      perf1_written[b][addr]=1;perf1_tags[b][addr]={16'(y),16'(x),16'(g)};
      perf1_values[b][addr]=word==0?ep.engine.job.rdata[0]:ep.engine.job.dd256[255:128];
      perf1_address+=16;perf1_remaining-=16;
      if(word==1&&ep.engine.job.rl[0]!=(perf1_remaining==0))$fatal(1,"P111 B16 response length");'''+text[b:]
    text=q.one(text,'   perf1_y=0;perf1_g=0;perf1_index=0;','   perf1_y=0;perf1_g=0;perf1_index=0;perf1_remaining=0;perf1_address=0;')
    text=q.one(text,'    perf1_runs++;perf1_y=0;perf1_g=0;perf1_index=0;','    perf1_runs++;perf1_y=0;perf1_g=0;perf1_index=0;perf1_remaining=0;')
    text=q.one(text,' integer arrival_native_beats=0,arrival_early_words=0,arrival_peak=0;',descriptor_checks()+'\n integer arrival_native_beats=0,arrival_early_words=0,arrival_peak=0;')
    return text


def source_tables():
    rows,_,_=integration.plan.tables()
    topology=q.read(integration.OUT/'DESCRIPTOR_AUDIT.json')['sources']
    groups={(r['op'],r['source']):r['groups'] for r in topology}
    code=''
    for row in rows:
        code+=f" perf1_source_pixels[{row['op']}]=32'd{row['src_h']*row['src_w']};\n"
        for s in range(4):
            for suffix,value in [('groups',groups.get((row['op'],s),0)),('count',row[f'source_count_{s}']),
                ('offset',row[f'source_offset_{s}']),('base',row[f'source_base_{s}'])]:
                code+=f" perf1_source_{suffix}[{row['op']}][{s}]=32'd{value};\n"
    return code


def prepare():
    assert not OUT.exists() and not SIM.exists()
    combined.verify_files(integration.OUT)
    for gate in ['producer','raster_mirror','activation','raster_reader']:
        assert q.read(integration.OUT/'local'/gate/'RESULT.json')['passed']
    OUT.mkdir();SIM.mkdir();(EP/'rtl').mkdir(parents=True);(EP/'build').mkdir()
    parent=q.read(PARENT/'INPUT_MANIFEST.json');inputs=[];names=set()
    for row in parent['inputs']:
        source=q.windows_path(row['path']);assert q.sha(source)==row['sha256'],source
        target=SIM/row['role']/source.name;target.parent.mkdir(exist_ok=True)
        replacement=integration.OUT/('firmware' if row['role']=='firmware' else 'rtl')/source.name
        selected=replacement if replacement.is_file() and row['role'] in ['firmware','rtl'] else source
        shutil.copyfile(selected,target)
        if source.name=='tb_graph74.sv':target.write_text(adapt_tb(source.read_text()),encoding='utf-8')
        inputs.append(dict(row,path=q.linux_path(target),sha256=q.sha(target),selected_from=str(selected)))
        names.add(source.name)
    for source in sorted((integration.OUT/'rtl').glob('*.sv')):
        if source.name not in names:
            target=SIM/'rtl'/source.name;shutil.copyfile(source,target)
            inputs.append(dict(role='rtl',path=q.linux_path(target),sha256=q.sha(target)))
    provenance=SIM/'provenance'/Path(__file__).name;shutil.copyfile(__file__,provenance)
    inputs.append(dict(role='provenance',path=q.linux_path(provenance),sha256=q.sha(provenance)))
    for name,source in EXTRA_PROVENANCE.items():
        target=SIM/'provenance'/name
        assert not target.exists(),target
        shutil.copyfile(source,target)
        inputs.append(dict(role='provenance',path=q.linux_path(target),sha256=q.sha(target)))
    shutil.copyfile(PARENT/'runner.py',SIM/'runner.py')
    q.save(SIM/'INPUT_MANIFEST.json',dict(parent,timestamp=q.now(),variant=SIM.name.lower(),inputs=inputs,
        runner_sha256=q.sha(SIM/'runner.py'),performance_cycles_max=6111732,promoted=False,
        parent_manifest_sha256=q.sha(PARENT/'INPUT_MANIFEST.json'),B16_actual_TILE4_independent_golden=True))
    for source in sorted((integration.OUT/'rtl').glob('*.sv')):shutil.copyfile(source,EP/'rtl'/source.name)
    old_ep=q.ROOT/'analysis/I10C_SOC_TIMING_20261031/P15_SELECTED_ASSEMBLY_R2/endpoint'
    assert (old_ep/'module.fdc').is_file()
    shutil.copyfile(old_ep/'module.fdc',EP/'module.fdc')
    for rel in ['silu.mem','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem']:
        for root in [EP,EP/'build']:
            dest=root/rel;dest.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(old_ep/rel,dest)
    flow=['set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676','set_option max_threads 4']
    flow+=['add_design {'+p.as_posix()+'} -library work' for p in sorted((EP/'rtl').glob('*.sv'))]
    flow+=['add_constraint {'+(EP/'module.fdc').as_posix()+'}',
        'set_option -options {compiler_directives {SYNTHESIS=1}} [get_filesets design_1]',
        'compile -top_module '+TOP+' -verilog_standard SystemVerilog -force_to_run',
        'synthesize -ads -fanout_guide 64 -max_path 1000 -nworst 20 -retiming -report_logic_level_distribution','save_project']
    (EP/'run.tcl').write_text('\n'.join(flow)+'\n',encoding='ascii')
    q.save(EP/'INPUT_MANIFEST.json',dict(top=TOP,threads=4,source_manifest_sha256=q.sha(SIM/'INPUT_MANIFEST.json'),
        files={p.relative_to(EP).as_posix():q.sha(p) for p in EP.rglob('*') if p.is_file()},physical=False,promoted=False))
    print(dict(prepared=str(OUT),RTL=len(list((EP/'rtl').glob('*.sv')))),flush=True)


def verify():
    combined.verify_files(integration.OUT);combined.verify_files(EP)
    manifest=q.read(SIM/'INPUT_MANIFEST.json')
    assert manifest['runner_sha256']==q.sha(SIM/'runner.py')
    assert q.read(EP/'INPUT_MANIFEST.json')['source_manifest_sha256']==q.sha(SIM/'INPUT_MANIFEST.json')
    for row in manifest['inputs']:assert q.sha(q.windows_path(row['path']))==row['sha256'],row['path']
    for p in (EP/'rtl').glob('*.sv'):assert q.sha(p)==q.sha(SIM/'rtl'/p.name),p
    return manifest


def full():
    verify()
    assert not (OUT/'FULL74_LAUNCH.json').exists()
    with c.serial_lease(simulation=True):
        proc=c.run(['wsl.exe','-d',c.contract()['wsl_distribution'],'--','python3',q.linux_path(SIM/'runner.py'),
            '--input-manifest',q.linux_path(SIM/'INPUT_MANIFEST.json')],SIM,OUT/'full74_launcher.log',timeout=7200)
    q.save(OUT/'FULL74_LAUNCH.json',proc)
    assert proc['exit_code']==0,(OUT/'full74_launcher.log').read_text(errors='replace')[-7000:]
    print(dict(full74_process_pass=True),flush=True)


def synth():
    verify()
    assert not (EP/'PROCESS.json').exists()
    with c.serial_lease():
        proc=c.run([c.contract()['required_tools']['pds_shell'],'-work_dir',EP/'build',
            '-project_name','P111_NPU','-file',EP/'run.tcl'],EP,OUT/'endpoint_pds.log',timeout=7200)
    q.save(EP/'PROCESS.json',proc)
    log=(OUT/'endpoint_pds.log').read_text(errors='replace')
    assert proc['exit_code']==0 and re.search(r'Executing : synthesize .* successfully\.',log),log[-6000:]
    assert not re.search(r'^\s*(E:|ERROR\b)|unresolved|Cannot open specified data file',log,re.M|re.I)
    directory=EP/'build/prj_tasks/syn_1/synthesize'
    snr=directory/(TOP+'.snr');vm=directory/(TOP+'_syn.vm')
    metrics=parse_snr(snr);combined.capacity.TOP=TOP
    cap=combined.capacity.capacity(vm,metrics['apm'])
    cap.update(full74_same_source_peak=None,full74_outputs_verified=False,full74_status='separate_source_bound_review_required')
    paths,untimed=combined.timing.timing_paths(snr)
    result=dict(timestamp=q.now(),stage='post_synthesis',threads=4,metrics=metrics,capacity=cap,
        worst_paths=paths[:40],untimed_examples=untimed,snr_sha256=q.sha(snr),mapped_netlist_sha256=q.sha(vm),
        input_manifest_sha256=q.sha(EP/'INPUT_MANIFEST.json'),full74=False,physical=False,promoted=False)
    q.save(EP/'RESULT.json',result);q.save(OUT/'ENDPOINT_RESULT.json',result)
    print(metrics,flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('action',choices=['prepare','verify','full','synth'])
    globals()[parser.parse_args().action]()
