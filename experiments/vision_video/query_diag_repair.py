"""Read tool options only; never launch tasks or save the project."""
import video_diag_impl as b

b.h.rc2.no_other_heavy()
folder=b.OUT/'repair_query';folder.mkdir(exist_ok=False)
protected={v['path']:b.c.sha(v['path']) for v in b.c.read(b.OUT/'RESULT.json')['artifacts']}
protected[str(b.rc.PROJECT)]=b.c.sha(b.rc.PROJECT)
result=b.c.step(folder,'query',[b.c.PDS,'-file',b.d.HERE/'query_diag_repair.tcl'],60)
for path,digest in protected.items():
    if b.c.sha(path)!=digest:raise RuntimeError('read-only query modified physical database')
print(result,flush=True)
