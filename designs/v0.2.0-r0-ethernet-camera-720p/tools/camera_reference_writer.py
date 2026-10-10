"""Bounded literal source evidence writer; never drops or rewrites a frame."""
from pathlib import Path
import ctypes,hashlib,json,queue,threading,time

def available_physical_memory()->int:
    class MemoryStatus(ctypes.Structure):
        _fields_=[('length',ctypes.c_uint32),('load',ctypes.c_uint32)]+[
            (k,ctypes.c_uint64) for k in ['total','available','total_page','available_page','total_virtual','available_virtual','extended']]
    value=MemoryStatus();value.length=ctypes.sizeof(value)
    if not ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(value)):raise ctypes.WinError()
    return value.available

def reference_folder(out:Path, storage_root:Path|None, phase:int)->Path:
    """Literal references may use a named, per-run folder on another volume.

    No junctions, moves, deletion or implicit fallback. The returned absolute
    path is recorded by source and verifier; missing references remain failure.
    """
    if phase not in (0,1):raise ValueError('invalid reference epoch phase')
    out=out.resolve()
    if storage_root is None:base=out
    else:
        root=storage_root.resolve();base=root/out.name
        if not base.is_relative_to(root):raise ValueError('reference run outside storage root')
    return base/('main' if phase else 'warmup')/'reference_frames'

class CameraReferenceWriter:
    def __init__(self,folder: Path,capacity=64,write_fn=None,defer=False):
        if capacity<1:raise ValueError('positive reference capacity required')
        self.folder=folder;self.jobs=queue.Queue(capacity);self.error=None
        self.queued=0;self.written=0;self.high_water=0;self.backpressure_s=0.0
        self.write_fn=write_fn or self._write;self.closed=False;self.defer=defer
        self.thread=threading.Thread(target=self._worker,name='camera-reference-writer',daemon=True)
        if not defer:self.thread.start()
    @staticmethod
    def _write(path,raw):
        with path.open('xb') as f:
            if f.write(raw)!=len(raw):raise IOError('short literal reference write')
    def _worker(self):
        try:
            with (self.folder.parent/'reference_writes.jsonl').open('x',encoding='utf-8') as trace:
                while True:
                    job=self.jobs.get()
                    if job is None:return
                    fid,raw=job;start=time.monotonic()
                    self.write_fn(self.folder/f'{fid:08}.rgb565',raw)
                    trace.write(json.dumps({'fid':fid,'write_started':start,'write_ended':time.monotonic(),
                        'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()})+'\n');trace.flush()
                    self.written+=1
        except Exception as e:self.error=repr(e)
    def submit(self,fid,raw,timeout=30):
        if self.closed or not isinstance(raw,bytes):raise ValueError('writer requires open lifecycle and immutable literal bytes')
        if self.defer and self.jobs.full():raise BufferError('bounded deferred reference capacity exhausted; no drop or capture wait')
        start=time.monotonic();blocked=False
        while True:
            if self.error:raise IOError('reference writer failed: '+self.error)
            if time.monotonic()-start>timeout:raise TimeoutError('reference queue stalled; no acceptance')
            try:self.jobs.put((fid,raw),timeout=.05);break
            except queue.Full:blocked=True
        if blocked:self.backpressure_s+=time.monotonic()-start
        self.queued+=1;self.high_water=max(self.high_water,self.jobs.qsize())
        return time.monotonic()-start
    def close(self,timeout=30):
        if self.closed:raise ValueError('writer already closed')
        self.closed=True;end=time.monotonic()+timeout
        if self.defer:self.thread.start()
        while self.thread.is_alive() and not self.error:
            try:self.jobs.put(None,timeout=.05);break
            except queue.Full:
                if time.monotonic()>end:raise TimeoutError('reference sentinel blocked; no acceptance')
        self.thread.join(max(0,end-time.monotonic()))
        if self.thread.is_alive():raise TimeoutError('reference writer drain timeout; no acceptance')
        if self.error:raise IOError('reference writer failed: '+self.error)
        if self.written!=self.queued:raise IOError('missing literal references after drain')
        return {'queued_frames':self.queued,'written_frames':self.written,'capacity_frames':self.jobs.maxsize,
            'high_water_frames':self.high_water,'backpressure_s':self.backpressure_s,'error':self.error,
            'all_references_written':True,'reference_drops':0,
            'writes_deferred_until_close':self.defer}
