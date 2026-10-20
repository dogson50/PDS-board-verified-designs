"""Read actual active Windows display paths and signal modes (interactive session)."""
import ctypes as c
import json
import struct
import sys
from pathlib import Path

def query():
    u = c.WinDLL('user32', use_last_error=True)
    for _ in range(3):
        np, nm = c.c_uint32(), c.c_uint32()
        rc = u.GetDisplayConfigBufferSizes(2, c.byref(np), c.byref(nm))
        if rc: return {'error': rc, 'stage': 'sizes'}
        paths = c.create_string_buffer(np.value*72)
        modes = c.create_string_buffer(nm.value*64)
        rc = u.QueryDisplayConfig(2, c.byref(np), paths, c.byref(nm), modes, None)
        if rc != 122: break
    if rc: return {'error': rc, 'stage': 'query'}
    def device(kind, size, luid, ident):
        buf = c.create_string_buffer(size)
        buf[:20] = struct.pack('<II8sI',kind,size,luid,ident)
        return u.DisplayConfigGetDeviceInfo(buf),buf.raw
    result = []
    for i in range(np.value):
        p=paths.raw[i*72:(i+1)*72]
        sid,smi=struct.unpack_from('<II',p,8)
        tid,tmi,tech=struct.unpack_from('<III',p,28)
        sr,s=device(1,84,p[:8],sid)
        tr,t=device(2,420,p[20:28],tid)
        entry=dict(source_id=sid,target_id=tid,output_technology=tech,
            source_name=s[20:84].decode('utf-16le').split('\0')[0] if sr==0 else None,
            monitor_name=t[36:164].decode('utf-16le').split('\0')[0] if tr==0 else None,
            monitor_device_path=t[164:420].decode('utf-16le').split('\0')[0] if tr==0 else None,
            refresh=struct.unpack_from('<II',p,48),source_info_rc=sr,target_info_rc=tr)
        if tmi<nm.value:
            mode=modes.raw[tmi*64:(tmi+1)*64]
            if struct.unpack_from('<I',mode)[0]==2:
                entry['signal']={'pixel_rate':struct.unpack_from('<Q',mode,16)[0],
                    'active':struct.unpack_from('<II',mode,40),
                    'total':struct.unpack_from('<II',mode,48),
                    'vsync':struct.unpack_from('<II',mode,32)}
        if smi<nm.value:
            mode=modes.raw[smi*64:(smi+1)*64]
            if struct.unpack_from('<I',mode)[0]==1:
                entry['desktop_size']=struct.unpack_from('<II',mode,16)
                entry['desktop_position']=struct.unpack_from('<ii',mode,28)
        result.append(entry)
    return {'paths':result}

if __name__=='__main__':
    data=query()
    Path(sys.argv[1]).write_text(json.dumps(data,indent=2),encoding='utf-8')
    print(json.dumps(data))
