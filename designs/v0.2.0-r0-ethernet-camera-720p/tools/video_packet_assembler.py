"""Bounded strict VID0 assembly into per-frame storage, no hot-loop join/GUI/IO."""
from collections import deque
import struct
HEADER=struct.Struct('>4sIHHHHBBH')

class VideoPacketAssembler:
    def __init__(self,width=1280,height=720,payload=1400,magic=b'VID0',timeout=2,capacity=128):
        self.width=width;self.height=height;self.payload=payload;self.magic=magic
        self.bytes=width*height*2;self.count=(self.bytes+payload-1)//payload
        self.timeout=timeout;self.capacity=capacity;self.pending={};self.closed=set();self.recent=deque()
        self.counters=dict(packets=0,invalid=0,duplicates=0,incomplete=0,completed=0,capacity_drops=0)
        self.next_cleanup=0
    def expire(self,now,force=False):
        if not force and now<self.next_cleanup:return []
        self.next_cleanup=now+.05;events=[]
        for fid,p in list(self.pending.items()):
            if force or now-p['first']>self.timeout:
                del self.pending[fid];self.counters['incomplete']+=1
                events.append({'kind':'incomplete','mirror_id':fid,'got':p['got'],'expected':self.count,
                               'first':p['first'],'at':now})
        return events
    def feed(self,data,now):
        self.counters['packets']+=1
        if len(data)<20:self.counters['invalid']+=1;return None
        magic,fid,pid,count,w,h,fmt,flag,length=HEADER.unpack_from(data)
        if (magic,count,w,h,fmt,flag)!=(self.magic,self.count,self.width,self.height,1,0) or pid>=self.count:
            self.counters['invalid']+=1;return None
        wanted=min(self.payload,self.bytes-pid*self.payload)
        if length!=wanted or len(data)!=20+length:self.counters['invalid']+=1;return None
        if fid in self.closed:self.counters['duplicates']+=1;return None
        p=self.pending.get(fid)
        if p is None:
            if len(self.pending)>=self.capacity:self.counters['capacity_drops']+=1;return None
            raw=bytearray(self.bytes)
            p={'raw':raw,'view':memoryview(raw),'have':bytearray(self.count),'first':now,'got':0}
            self.pending[fid]=p
        if p['have'][pid]:self.counters['duplicates']+=1;return None
        start=pid*self.payload
        p['view'][start:start+length]=memoryview(data)[20:]
        p['have'][pid]=1;p['got']+=1
        if p['got']!=self.count:return None
        del self.pending[fid];self.closed.add(fid);self.recent.append(fid)
        if len(self.recent)>4096:self.closed.remove(self.recent.popleft())
        self.counters['completed']+=1
        return fid,p['raw'],now,self.counters['completed']
