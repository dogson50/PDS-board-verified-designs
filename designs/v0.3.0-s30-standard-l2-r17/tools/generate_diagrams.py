from pathlib import Path
from html import escape
D=Path(__file__).resolve().parents[1]/'docs'
def canvas(title,subtitle,h=1030):
 return [f'''<svg xmlns="http://www.w3.org/2000/svg" width="1500" height="{h}" viewBox="0 0 1500 {h}" role="img" aria-label="{escape(title)}">
<defs><marker id="arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" orient="auto-start-reverse"><path d="M0 0L10 5L0 10Z" fill="#49627c"/></marker></defs>
<style>text{{font-family:'Microsoft YaHei','Noto Sans CJK SC',sans-serif;fill:#18324d}} .title{{font-size:32px;font-weight:700}} .sub{{font-size:18px;fill:#536e85}} .head{{font-size:22px;font-weight:700}} .body{{font-size:18px}} .label{{font-size:17px;fill:#425f77}}</style>
<rect width="1500" height="{h}" fill="#f4f7fb"/><text x="48" y="57" class="title">{escape(title)}</text><text x="48" y="91" class="sub">{escape(subtitle)}</text>''']
def box(s,x,y,w,h,title,lines=(),color='#e5eefc'):
 if isinstance(lines,str):lines=(lines,)
 s.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="12" fill="{color}" stroke="#9ab0c8" stroke-width="1.5"/>')
 s.append(f'<text x="{x+w/2}" y="{y+32}" text-anchor="middle" class="head">{escape(title)}</text>')
 for i,line in enumerate(lines):s.append(f'<text x="{x+w/2}" y="{y+61+i*25}" text-anchor="middle" class="body">{escape(line)}</text>')
def arrow(s,points,label='',tx=None,ty=None,dashed=False):
 s.append(f'<polyline points="{points}" fill="none" stroke="#49627c" stroke-width="2.5" marker-end="url(#arrow)"'+(' stroke-dasharray="7 5"' if dashed else '')+'/>')
 if label:s.append(f'<text x="{tx}" y="{ty}" text-anchor="middle" class="label">{escape(label)}</text>')
def note(s,x,y,text):s.append(f'<text x="{x}" y="{y}" class="sub">{escape(text)}</text>')
def save(s,name): (D/name).write_text('\n'.join(s+['</svg>']),encoding='utf-8')
s=canvas('R17 · 标准 L2 SoC 架构','PG2L200H-6FBB676  |  S30 CPU  |  soc_clk_200 = 200MHz  |  2026-10-12 实板验证')
box(s,490,130,520,100,'S30 RISC-V CPU',('L1 I-cache 16KiB  /  L1 D-cache 16KiB',))
box(s,490,285,520,125,'统一 L2 · 64KiB',('2路 × 1024组 × 32B行','write-back / write-allocate · non-inclusive'),'#dff3eb')
arrow(s,'750,230 750,285','I / D AXI + 维护旁带',930,261)
box(s,490,470,520,105,'AXI 路由与存储端点',('Imemory / Dmemory / soc_interconnect',))
arrow(s,'750,410 750,470','缓存行 / 非缓存旁路',932,447)
box(s,65,285,320,125,'Boot 与外设',('64KiB Boot SRAM','UART / SD 寄存器 / LED'),'#fff1d9')
arrow(s,'490,523 225,523 225,410','Boot / MMIO bypass',355,501)
box(s,1110,285,330,125,'SD 卡与 DMA',('SD FIFO → W2','共享窗口 bypass'),'#fff1d9')
box(s,65,650,320,110,'视频通路',('Colorbar → W0','R0 → HDMI'),'#eee6f7')
box(s,490,650,520,110,'DMA4DDR_ctrl_v1',('CPU：W1 / R2 / R3    SD：W2','唯一物理 DDR AXI master'))
arrow(s,'750,575 750,650','CPU命令 + 32bit AXIS',960,615)
arrow(s,'1275,410 1275,705 1010,705','SD数据流',1355,553)
arrow(s,'385,705 490,705')
box(s,490,825,520,100,'DDR3 控制器 / PHY / 外部 DDR',('256bit AXI · DMA/FIFO连接各时钟域',))
arrow(s,'750,760 750,825')
note(s,48,975,'L2 仅服务 CPU 缓存层次；SD/视频 DMA 不经过 L2。逻辑结构图，非物理布图；返回响应沿对应通路。')
save(s,'soc-architecture.svg')
s=canvas('R17 · 模块连接','缓存行 I/D 合流 → L2 → Dmemory R2/W1；非缓存 I 保留 Imemory R3/Boot 通路',1190)
box(s,400,125,700,90,'cpu_subsystem + 同步排空 / 响应寄存边界',('I AXI / D AXI / L1→L2维护请求与完成',))
box(s,400,265,700,90,'l2_axi_unified',('I/D仲裁、8拍行判定、bypass、响应分发'),'#dff3eb')
arrow(s,'750,215 750,265')
box(s,480,410,540,95,'l2_cache_core',('64KiB tag / data / dirty / victim / 维护'),'#dff3eb')
arrow(s,'750,355 750,410','32B行',842,387)
box(s,480,550,540,90,'l2_line_axi_bridge',('整行 ↔ AXI32八拍读写'),'#dff3eb')
arrow(s,'750,505 750,550')
box(s,50,550,340,90,'Imemory_subsystem',('非缓存 I → Boot / R3',))
arrow(s,'400,310 220,310 220,550','m_i bypass',310,437,True)
box(s,480,705,540,90,'soc_interconnect',('m_d + UART loader → 存储 / MMIO',))
arrow(s,'750,640 750,705','行填充 / 写回',867,679)
arrow(s,'1100,310 1135,310 1135,750 1020,750','D bypass',1250,529,True)
box(s,50,705,340,90,'soc_peripheral_subsystem',('UART / SD / LED',),'#fff1d9')
arrow(s,'480,750 390,750')
box(s,480,850,540,90,'Dmemory_subsystem',('Boot SRAM / DDR R2读 + W1写',))
arrow(s,'750,795 750,850')
box(s,50,850,340,90,'soc_boot_sram',('I / D共享64KiB',),'#fff1d9')
arrow(s,'480,895 390,895')
arrow(s,'220,640 220,675 30,675 30,895 50,895')
box(s,400,1005,700,90,'DMA4DDR_ctrl_v1 → DDR3 IP',('CPU R3 / R2 / W1；并列视频 W0/R0 与 SD W2'))
arrow(s,'750,940 750,1005')
arrow(s,'50,595 15,595 15,1050 400,1050','R3',170,1034)
note(s,48,1150,'实线：缓存行/存储或模块连接。虚线：绕过L2缓存阵列。图中省略反向AXI响应及单根控制信号。')
save(s,'module-connections.svg')
s=canvas('R17 · 数据流与软件边界','读取、写回、启动与共享DMA各有明确通路；维护等待完成后才能移交数据',1060)
rows=[(150,'01  CPU读取', [('CPU + L1','L1 miss'),('统一 L2','hit直接返回'),('Dmemory · R2','L2 miss读取'),('DDR → 返回','填充成功再安装')]),
 (350,'02  脏行写回',[('L1 D脏行','写回L2'),('L2 dirty victim','替换 / 维护'),('Dmemory · W1','等待写完成'),('DDR','失败保留脏victim')]),
 (550,'03  大程序启动',[('Boot SRAM','reset = 0x2000'),('UART / SD读取','XSBI镜像与CRC'),('DDR应用区','装载 + 缓存维护'),('CPU跳转','应用校验PASS')]),
 (750,'04  SD DMA',[('SD卡 · FIFO','只读现有扇区'),('sd_dma_axis_writer','32bit数据 / WSTRB'),('DMA · W2 → DDR','共享非缓存窗口'),('CPU检查','逐字与边界保护')])]
for y,label,nodes in rows:
 note(s,48,y-12,label)
 for i,(a,b) in enumerate(nodes):
  x=48+i*365;box(s,x,y,305,100,a,(b,),['#e5eefc','#dff3eb','#e5eefc','#fff1d9'][i])
  if i<3:arrow(s,f'{x+305},{y+50} {x+365},{y+50}')
note(s,48,932,'缓存维护：L1完成 → L2维护请求 → done/error → CPU继续；代码修改还需FENCE.I。')
note(s,48,970,'SD/视频DMA无硬件snoop；共享缓冲使用非缓存窗口。本次未集成NPU、未重测CoreMark。')
note(s,48,1008,'第03行UART与SD是两个启动来源的功能概括，不代表所有SD启动数据都必经W2 DMA。')
save(s,'dataflow.svg')
print('Generated 3 SVG diagrams')
