"""Bounded host checks shared by offline tests and the real full-graph runner."""
import hashlib
import re
import zlib


def require(value,message):
    if not value:
        raise RuntimeError(message)


def load_weights(manifest,payload,receive,send):
    require(len(payload)==manifest['real_weight_transport_bytes'] and
            hashlib.sha256(payload).hexdigest()==manifest['weights_sha256'],'Weight transport identity mismatch')
    end=0
    for index,span in enumerate(manifest['weight_spans']):
        require(span['payload_offset']==end and span['bytes']>0 and span['bytes']%32==0,'Weight span discontinuity/alignment')
        data=payload[end:end+span['bytes']]
        require(len(data)==span['bytes'] and '%08x'%zlib.crc32(data)==span['crc32'],'Weight span CRC mismatch')
        header=('N74_LOAD index=%08x offset=%08x bytes=%08x\r\n'%(index,span['offset'],len(data))).encode()
        receive(header,10)
        require(send(data)==len(data),'Short UART write; no automatic retransmission')
        receive(('N74_LOADED index=%08x crc=%s\r\n'%(index,span['crc32'])).encode(),10)
        end+=len(data)
    require(end==len(payload),'Unconsumed weight bytes')
    return dict(bytes=end,spans=len(manifest['weight_spans']),all_physical_readback_crc_match=True,
                sha256=manifest['weights_sha256'])


def check_compute(text,manifest,frame_id=1,generation=1):
    ops=re.findall(r'N74_OP op=([0-9a-f]{8}) cycles=([0-9a-f]{8}) products=([0-9a-f]{8}) crc=([0-9a-f]{8})',text)
    require(len(ops)==74,'Missing/duplicate graph operator records')
    cycles=0
    for i,((op,elapsed,macs,crc),gold) in enumerate(zip(ops,manifest['golden'])):
        require(int(op,16)==gold['op']==i and crc==gold['crc32'],'Operator order/numerical CRC mismatch at'+str(i))
        require(int(macs,16)==gold['products'],'Operator MAC count mismatch at'+str(i))
        cycles+=int(elapsed,16)
    expected=manifest['post_reference']['target' if manifest.get('target_osd') else 'colorbar']
    fields={0x604:'positions',0x674:'pre_nms',0x678:'candidates',0x67c:'checksum',0x680:'kept',0x69c:'pairs',0x6a0:'signature'}
    post=re.findall(r'N74_POST addr=([0-9a-f]{8}) data=([0-9a-f]{8})',text)
    require(len(post)==len(fields) and len({a for a,v in post})==len(fields),'Post register coverage incomplete')
    for address,value in post:
        require(int(address,16) in fields and int(value,16)==expected[fields[int(address,16)]],'Post result mismatch')
    done=re.findall(r'N74_DONE active_cycles=([0-9a-f]{8}) elapsed_cycles=([0-9a-f]{8}) cpu_cycles=([0-9a-f]{8}) irq_observations=([0-9a-f]{8}) macs_lo=([0-9a-f]{8}) macs_hi=([0-9a-f]{8})',text)
    require(len(done)==1,'Missing whole-graph execution counters')
    active,elapsed,cpu,irq,low,high=[int(v,16) for v in done[0]]
    require(active==cycles and 0<active<=elapsed,'Inconsistent active/elapsed cycle counts')
    require(low+(high<<32)==manifest['macs'] and irq>0,'Whole-graph MAC or IRQ evidence missing')
    result=dict(ops=74,numeric_crc_matches=74,macs=manifest['macs'],active_counted_cycles=active,
                elapsed_counted_cycles=elapsed,cpu_cycles=cpu,irq_observations=irq,
                latency_limit='Debug CRC and UART reports serialize commands; not production FPS',post=expected)
    if manifest.get('target_osd'):
        result['osd']=check_target_osd(text,expected,frame_id,generation)
    return result


def check_target_osd(text,expected,frame_id=1,generation=1):
    rows=re.findall(r'N74_DETECTION index=([0-9a-f]{8})((?: word=[0-9a-f]{8}){6})\r?\n',text)
    detections=expected['detections']
    require(len(rows)==len(detections)==expected['kept'] and 0<len(rows)<=8,'Detection record coverage mismatch')
    for i,((index,words),d) in enumerate(zip(rows,detections)):
        actual=[int(v,16) for v in re.findall(r'word=([0-9a-f]{8})',words)]
        wanted=[d[k] for k in ['x1','y1','x2','y2']]+[(d['cls']<<16)|d['score'],d['anchor']]
        require(int(index,16)==i and actual==wanted,'Actual CPU detection record mismatch at'+str(i))
    ack=re.findall(r'N74_OSD id=([0-9a-f]{8}) generation=([0-9a-f]{8}) count=([0-9a-f]{8}) status=([0-9a-f]{8})',text)
    require(len(ack)==1 and tuple(int(v,16) for v in ack[0])==(frame_id,generation,len(rows),0),'OSD frame/generation/count/ack mismatch')
    return dict(frame_id=frame_id,generation=generation,count=len(rows),status=0,actual_cpu_records_checked=True,
                limit='MMIO frame-boundary ACK; physical HDMI appearance requires user observation')


def inspect_camera_compute(text,manifest,frame_id,crc_unchecked=False,generation=None):
    """Validate execution/ACK evidence; numerical truth is checked offline later."""
    crc_pattern='unchecked' if crc_unchecked else '[0-9a-f]{8}'
    ops=re.findall(r'N74_OP op=([0-9a-f]{8}) cycles=([0-9a-f]{8}) products=([0-9a-f]{8}) crc=('+crc_pattern+r')\r?\n',text)
    compact=manifest.get('compact_runtime',False)
    if compact:
        require(crc_unchecked and not ops and re.findall(r'N74_GRAPH ops=([0-9a-f]{8}) crc=unchecked',text)==['0000004a'],
            'Missing camera graph execution summary')
    else:
        require(len(ops)==74,'Missing camera graph operator records')
    for i,((op,cycles,macs,crc),layout) in enumerate(zip(ops,manifest['golden'])):
        require(int(op,16)==i and int(macs,16)==layout['products'],'Camera operator order/MAC mismatch')
    post_rows=re.findall(r'N74_POST addr=([0-9a-f]{8}) data=([0-9a-f]{8})',text)
    post={int(a,16):int(v,16) for a,v in post_rows}
    require(len(post_rows)==len(post)==7 and post.get(0x604)==8400 and 0<=post.get(0x680,9)<=8,
        'Camera post register coverage/count mismatch')
    rows=re.findall(r'N74_DETECTION index=([0-9a-f]{8})((?: word=[0-9a-f]{8}){6})\r?\n',text)
    require(len(rows)==post[0x680],'Camera detection record count mismatch')
    detections=[]
    for i,(index,words) in enumerate(rows):
        values=[int(v,16) for v in re.findall(r'word=([0-9a-f]{8})',words)]
        x1,y1,x2,y2,packed,anchor=values
        require(int(index,16)==i and 0<=x1<x2<=640 and 0<=y1<y2<=640 and packed>>16<80,
            'Camera detection record invalid')
        detections.append(dict(x1=x1,y1=y1,x2=x2,y2=y2,cls=packed>>16,score=packed&65535,anchor=anchor))
    ack=re.findall(r'N74_OSD id=([0-9a-f]{8}) generation=([0-9a-f]{8}) count=([0-9a-f]{8}) status=([0-9a-f]{8})',text)
    if generation is None:
        generation=frame_id
    require(len(ack)==1 and tuple(int(v,16) for v in ack[0])==(frame_id,generation,len(rows),0),'Camera OSD stale/invalid ACK')
    done=re.findall(r'N74_DONE active_cycles=([0-9a-f]{8}) elapsed_cycles=([0-9a-f]{8}) cpu_cycles=([0-9a-f]{8}) irq_observations=([0-9a-f]{8}) macs_lo=([0-9a-f]{8}) macs_hi=([0-9a-f]{8})',text)
    require(len(done)==1,'Missing camera completion counters')
    active,elapsed,cpu,irq,low,high=[int(v,16) for v in done[0]]
    require((compact or active==sum(int(row[1],16) for row in ops)) and 0<active<=elapsed and
        low+(high<<32)==manifest['macs'] and irq>0,'Invalid camera compute counters')
    stages=re.findall(r'N74_STAGE prefix_cpu_cycles=([0-9a-f]{8}) graph_cpu_cycles=([0-9a-f]{8}) post_cpu_cycles=([0-9a-f]{8}) osd_cpu_cycles=([0-9a-f]{8})',text)
    if compact:
        require(len(stages)==1 and 0<sum(int(v,16) for v in stages[0])<=cpu,'Missing/invalid runtime stage timings')
    return dict(ops=74,numeric_crc_matches=None,operator_crc32=None if crc_unchecked else [row[3] for row in ops],
        active_counted_cycles=active,elapsed_counted_cycles=elapsed,cpu_cycles=cpu,irq_observations=irq,
        post=dict(registers={hex(k):v for k,v in post.items()},detections=detections,kept=len(rows)),
        osd=dict(frame_id=frame_id,generation=generation,count=len(rows),status=0),
        stage_cpu_cycles=dict(zip(['prefix','graph','post_tail','cpu_records_and_osd_ack'],map(lambda v:int(v,16),stages[0]))) if stages else None,
        qualification=('REAL_EXECUTION_AND_ACK_CRC_UNCHECKED' if crc_unchecked else
            'REAL_EXECUTION_AND_ACK_PENDING_INDEPENDENT_NUMERICAL_CHECK'))
