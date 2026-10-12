"""Generate repository-native SVG architecture, module and data-flow diagrams."""
from pathlib import Path
from html import escape
D=Path(__file__).resolve().parents[1]/'docs'
def canvas(title,sub,h=1120):
    return [f'''<svg xmlns="http://www.w3.org/2000/svg" width="1500" height="{h}" viewBox="0 0 1500 {h}" role="img" aria-label="{escape(title)}">
<defs><marker id="a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" orient="auto-start-reverse"><path d="M0 0L10 5L0 10Z" fill="#49627c"/></marker></defs>
<style>text{{font-family:'Microsoft YaHei','Noto Sans CJK SC',sans-serif;fill:#18324d}} .t{{font-size:32px;font-weight:700}} .s{{font-size:18px;fill:#536e85}} .h{{font-size:22px;font-weight:700}} .b{{font-size:18px}} .l{{font-size:17px;fill:#425f77}}</style>
<rect width="1500" height="{h}" fill="#f4f7fb"/><text x="48" y="57" class="t">{escape(title)}</text><text x="48" y="94" class="s">{escape(sub)}</text>''']
def box(s,x,y,w,h,title,lines=(),color='#e5eefc',dashed=False):
    if isinstance(lines,str):lines=(lines,)
    s.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="12" fill="{color}" stroke="#9ab0c8" stroke-width="1.5"'+(' stroke-dasharray="8 6"' if dashed else '')+'/>')
    s.append(f'<text x="{x+w/2}" y="{y+33}" text-anchor="middle" class="h">{escape(title)}</text>')
    for i,line in enumerate(lines):s.append(f'<text x="{x+w/2}" y="{y+64+i*26}" text-anchor="middle" class="b">{escape(line)}</text>')
def arrow(s,pts,label='',x=0,y=0,dash=False):
    s.append(f'<polyline points="{pts}" fill="none" stroke="#49627c" stroke-width="2.5" marker-end="url(#a)"'+(' stroke-dasharray="8 6"' if dash else '')+'/>')
    if label:s.append(f'<text x="{x}" y="{y}" text-anchor="middle" class="l">{escape(label)}</text>')
def note(s,x,y,t):s.append(f'<text x="{x}" y="{y}" class="s">{escape(t)}</text>')
def save(s,n):(D/n).write_text('\n'.join(s+['</svg>']),encoding='utf-8')

s=canvas('C09 · 缓存地址修复 / NPU可选 SoC','PG2L200H-6FBB676 | 已验收：ENABLE_NPU=0 · SoC 200 MHz · 2026-10-13',1140)
box(s,475,130,550,100,'S30来源 RISC-V CPU',('L1 I-cache 16KiB / L1 D-cache 16KiB',))
box(s,475,280,550,125,'统一 L2 · 64KiB',('2路 × 1024组 × 32B · write-back','private DDR + managed cached-DMA'),'#dff3eb')
arrow(s,'750,230 750,280','I/D AXI + 维护旁带',930,264)
box(s,475,465,550,105,'AXI端点与地址属性',('Imemory / Dmemory / soc_interconnect',))
arrow(s,'750,405 750,465')
box(s,45,280,325,125,'Boot / MMIO',('Boot 64KiB：L1D，绕过L2','UART / SD / LED；MMIO uncached'),'#fff1d9')
arrow(s,'475,516 208,516 208,405','Boot / MMIO旁路',323,496)
box(s,1130,280,325,125,'SD读取与DMA',('SD FIFO / W2 → DDR','cached缓冲需软件交接'),'#fff1d9')
box(s,475,645,550,105,'DMA4DDR_ctrl_v1',('CPU R2/R3/W1 · SD W2 · 视频W0/R0',))
arrow(s,'750,570 750,645','CPU命令 + AXIS',910,611)
arrow(s,'1293,405 1293,445 1080,445 1080,680 1025,680','SD W2',1190,432)
box(s,45,645,325,105,'视频通路',('Colorbar W0 / HDMI R0','视频窗口 uncached'),'#eee6f7')
arrow(s,'370,698 475,698')
box(s,1130,645,325,135,'可选 NPU endpoint',('ENABLE_NPU==1 才生成','MMIO / IRQ / CDC / DDR请求','开启分支尚未路由与上板'),'#f0f1f4',True)
arrow(s,'1130,728 1025,728','可选NPU流量',1127,811,True)
box(s,475,835,550,110,'AXI CDC → DDR3 IP / PHY',('core/cache 200 MHz · native UI 125 MHz','256bit DDR AXI接口'))
arrow(s,'750,750 750,835')
note(s,48,1005,'CPU L2服务I/D缓存层次；SD、视频及可选NPU DMA不经过L2，无硬件snoop。')
note(s,48,1044,'实线为已验收NPU=0结构，虚线为可选分支。图为逻辑连接，返回响应沿对应路径；省略部分控制线。')
note(s,48,1083,'Boot/DDR CoreMark实板长测：2.07677 / 2.07257 CoreMark/MHz；12次长测全部CRC正确。')
save(s,'soc-architecture.svg')

s=canvas('C09 · 模块连接与L2边界','缓存I/D行流量共同走Dmemory R2/W1；非缓存I保留R3与Boot路径',1230)
box(s,400,130,700,90,'cpu_subsystem + L1I / L1D',('I/D AXI · 分支预测与redirect开启 · 200 MHz',))
box(s,400,280,700,90,'l2_axi_unified',('I/D仲裁 · 行请求识别 · bypass · 响应分发'),'#dff3eb')
arrow(s,'750,220 750,280','维护req / done / error与AXI并列',1015,257)
box(s,480,430,540,95,'l2_cache_core',('tag/data/dirty/victim · 填充/写回/维护'),'#dff3eb')
arrow(s,'750,370 750,430')
box(s,480,580,540,90,'l2_line_axi_bridge',('32B行 ↔ AXI32八拍'),'#dff3eb')
arrow(s,'750,525 750,580')
box(s,45,580,340,90,'Imemory_subsystem',('非缓存I → Boot / DDR R3',))
arrow(s,'400,325 215,325 215,580','I bypass',300,485,True)
box(s,480,735,540,90,'soc_interconnect',('D侧存储AXI + UART loader',))
arrow(s,'750,670 750,735','缓存行',835,711)
arrow(s,'1100,325 1150,325 1150,780 1020,780','D bypass',1240,535,True)
box(s,45,735,340,90,'soc_peripheral_subsystem',('UART / SD / LED / NPU译码',),'#fff1d9')
arrow(s,'480,780 385,780')
box(s,480,890,540,90,'Dmemory_subsystem',('Boot / DDR R2读 + W1写',))
arrow(s,'750,825 750,890')
box(s,45,890,340,90,'soc_boot_sram',('I/D共享64KiB，Boot绕过L2',),'#fff1d9')
arrow(s,'480,935 385,935')
arrow(s,'215,670 215,701 25,701 25,935 45,935')
box(s,400,1050,700,90,'DMA4DDR_ctrl_v1 → AXI CDC → DDR3',('另接SD W2 / 视频W0-R0；NPU=1时增加其DDR仲裁',))
arrow(s,'750,980 750,1050')
arrow(s,'45,625 10,625 10,1095 400,1095','R3',175,1075)
note(s,48,1190,'虚线仅表示绕过L2阵列，不表示异步接口；反向响应与维护完成必须等待，图中省略单根控制线。')
save(s,'module-connections.svg')

s=canvas('C09 · 数据流与软件所有权','CPU缓存、UART/SD启动、SD DMA分别有明确通路；无硬件一致性snoop',1270)
rows=[(160,'01  private DDR读取',[('CPU + L1','L1 miss'),('统一L2','hit直接返回'),('Dmemory · R2','miss经DMA读DDR'),('返回填充','成功后安装cache行')]),
    (360,'02  脏缓存行写回',[('L1D dirty','写回统一L2'),('L2 dirty victim','替换 / clean维护'),('Dmemory · W1','DMA写DDR'),('DDR写响应','成功才确认；失败保留')]),
    (560,'03  DDR大程序启动',[('Boot @ 0x2000','64KiB本地BRAM'),('UART / SD镜像','协议与CRC检查'),('private DDR','装载 + 维护 + FENCE.I'),('CPU跳转执行','应用检查PASS')]),
    (760,'04  SD写managed cached缓冲',[('CPU release','fence + clean/invalidate'),('DEVICE独占','SD FIFO → W2 → DDR'),('等待DMA完成','CPU不访问该缓冲'),('CPU acquire','invalidate + fence再读')]),
    (960,'05  CPU数据交给设备读取',[('CPU独占写入','32B对齐的专用缓冲'),('CPU release','clean到DDR + fence'),('DEVICE读取','完成前禁止CPU改写'),('CPU acquire','确认设备完成再复用')])]
for y,title,nodes in rows:
    note(s,48,y-14,title)
    for i,(head,body) in enumerate(nodes):
        x=48+365*i;box(s,x,y,305,105,head,(body,),['#e5eefc','#dff3eb','#e5eefc','#fff1d9'][i])
        if i<3:arrow(s,f'{x+305},{y+53} {x+365},{y+53}')
note(s,48,1140,'cached-DMA专用窗口：CPU 0x98000000–0x9BFFFFFF；没有CPU cached/uncached物理alias。')
note(s,48,1179,'每个维护CSR的完成覆盖L1D→L2→DDR响应；包含中断处理程序在内都必须遵守单所有权。')
note(s,48,1218,'SD启动不是所有数据必经W2。NPU=0无加速器负载；NPU=1的吞吐与联合运行需另行验收。')
save(s,'dataflow.svg')
print('Generated three C09 SVG diagrams')
