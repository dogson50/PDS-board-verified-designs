"""Derive isolated retaining producers only after the Compute mapping gate."""
import difflib
from pathlib import Path

from run_c10_boot_placement import read, sha, write
from run_c10_k_replay import OUT, RTL, identity, idle_gate


def change(text, old, new):
    if text.count(old) != 1:
        raise RuntimeError('ambiguous lifecycle anchor: ' + old)
    return text.replace(old, new)


def declaration_order(text):
    # Same ModelSim compatibility transform as the qualified single-stripe test.
    for declaration, anchor in [
        ('wire[1:0][6:0]fill_m,exec_m;logic[1:0][6:0]mesh_m;', 'wire take_last_group='),
        ('wire native_put=(|put)&&native144[write_owner];', 'wire[8:0]native_shared_wa=')]:
        text = change(text, declaration, '')
        text = change(text, anchor, declaration + '\n ' + anchor)
    return text


def rgb(text):
    text = change(text, 'logic[1:0]state;logic', 'logic replay_pass;logic[1:0]state;logic')
    text = change(text, 'wire release_bank=last_feed&&(nt==OT-1);',
                  'wire release_bank=last_feed&&replay_pass&&(nt==OT-1);')
    text = change(text, 'input_count<=0;state<=CMD;nt<=0;read_k<=0;',
                  'input_count<=0;state<=CMD;nt<=0;read_k<=0;replay_pass<=0;')
    text = change(text, 'if(cv&&cmdready)begin state<=FEED;read_k<=0;end',
                  'if(cv&&cmdready)begin state<=FEED;read_k<=0;replay_pass<=0;end')
    text = change(text, '''   if(last_feed)begin
    state<=CMD;
    if(nt==OT-1)begin nt<=0;exec_stripe<=exec_stripe+1;end
    else nt<=nt+1;
   end''', '''   if(last_feed)begin
    if(!replay_pass)begin read_k<=0;replay_pass<=1;end
    else begin
     replay_pass<=0;state<=CMD;
     if(nt==OT-1)begin nt<=0;exec_stripe<=exec_stripe+1;end
     else nt<=nt+1;
    end
   end''')
    return change(text, '\nendmodule', '''
`ifndef SYNTHESIS
 always@(posedge clk)if(rst_n)begin
  if(state==FEED&&!ready_bank[bank])$fatal(1,"RGB replay lost A owner");
  if(release_bank&&!replay_pass)$fatal(1,"RGB premature bank release");
 end
`endif
endmodule''')


def generic(text):
    text = change(text, 'logic feeding,feed_owner,rd_valid;',
                  'logic replay_pass;logic feeding,feed_owner,rd_valid;')
    text = change(text, 'if(|(sa_cmdValid&sa_cmdReady))begin read_word<=0;read_byte<=0;end',
                  'if((|(sa_cmdValid&sa_cmdReady))||(last_feed&&!replay_pass))begin read_word<=0;read_byte<=0;end')
    text = change(text, 'feeding<=0;feed_owner<=0;rd_valid<=0;read_k<=0;',
                  'feeding<=0;feed_owner<=0;rd_valid<=0;read_k<=0;replay_pass<=0;')
    text = change(text, "feeding<=1;feed_owner<=1'(f);read_k<=0;",
                  "feeding<=1;feed_owner<=1'(f);read_k<=0;replay_pass<=0;")
    text = change(text, '''   if(last_feed)begin
    feeding<=0;
    if(last_nt)begin
     ready_bank[feed_owner][exec_stripe[feed_owner][0]]<=0;
     nt[feed_owner]<=0;nbase[feed_owner]<=0;exec_stripe[feed_owner]<=exec_stripe[feed_owner]+1;
    end else begin
     nt[feed_owner]<=nt[feed_owner]+1;
     if(!mesh64[feed_owner]||cout[feed_owner]!=80||nt[feed_owner][0])nbase[feed_owner]<=nbase[feed_owner]+ksize[feed_owner];
    end
   end''', '''   if(last_feed)begin
    if(!replay_pass)begin read_k<=0;replay_pass<=1;end
    else begin
     replay_pass<=0;feeding<=0;
     if(last_nt)begin
      ready_bank[feed_owner][exec_stripe[feed_owner][0]]<=0;
      nt[feed_owner]<=0;nbase[feed_owner]<=0;exec_stripe[feed_owner]<=exec_stripe[feed_owner]+1;
     end else begin
      nt[feed_owner]<=nt[feed_owner]+1;
      if(!mesh64[feed_owner]||cout[feed_owner]!=80||nt[feed_owner][0])nbase[feed_owner]<=nbase[feed_owner]+ksize[feed_owner];
     end
    end
   end''')
    return change(text, '\nendmodule', '''
`ifndef SYNTHESIS
 always@(posedge clk)if(rst_n&&feeding)begin
  if(!ready_bank[feed_owner][exec_stripe[feed_owner][0]])
   $fatal(1,"generic replay lost A owner");
  if(cfg_valid[feed_owner]&&cfg_ready[feed_owner])
   $fatal(1,"generic replay owner reconfigured while feeding");
 end
`endif
endmodule''')


def main(out=None):
    idle_gate()
    identity()
    mapping = read(OUT / 'SYNTHESIS.json')
    if mapping['status'] != 'PASS_MODULE_MAPPING_ONLY_FRONTEND_FULL74_PENDING':
        raise RuntimeError('no producer changes before real Compute module gate')
    out = out or OUT.parent / 'frontends_r2'
    out.mkdir(exist_ok=False)
    inputs = {}
    outputs = {}
    for name, transform in [('p125_rgb_frontend.sv', rgb),
                            ('p125_graph74_frontend.sv', generic)]:
        source = RTL / name
        original = source.read_text()
        compatible = declaration_order(original) if 'graph74' in name else original
        modified = transform(compatible)
        target = out / name
        target.write_text(modified)
        (out / (name + '.patch')).write_text(''.join(difflib.unified_diff(
            original.splitlines(True), modified.splitlines(True),
            fromfile='frozen/' + name, tofile='isolated/' + name)))
        inputs[str(source)] = sha(source)
        outputs[str(target)] = sha(target)
    write(out / 'PREPARED.json', {
        'status': 'PREPARED_PRODUCER_REPLAY_NOT_RTL_PASS',
        'original_sha256': inputs, 'candidate_sha256': outputs,
        'mapping_sha256': sha(OUT / 'SYNTHESIS.json'),
        'declaration_transform': 'Two forward declarations moved identically on baseline and candidate; no expression or scheduling change.',
        'ownership': 'Single feed_owner retained through both K passes; A stripe release and N/B-page progression only after second pass. Fill ownership, ports, weight/packet phase and DDR interfaces unchanged.',
        'verification_required': 'Actual RGB and generic accepted-vector comparison, two Contexts/stripes, producer stalls, bank reuse and midfeed reset; new Full74 numeric/port coverage; no qualification inherited.',
        'production_rtl_changed': False})
    print(out)


if __name__ == '__main__':
    main()
