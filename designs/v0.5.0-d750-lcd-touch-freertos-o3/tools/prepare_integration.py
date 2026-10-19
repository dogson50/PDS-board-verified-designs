"""Create an isolated D750 child; both verified parents remain unchanged."""
from pathlib import Path
import difflib,hashlib,json,re,shutil,subprocess

ROOT=Path(__file__).resolve().parents[1]
WORK=ROOT.parent
RELEASE=WORK/'d750_upstream/designs/v0.4.0-d750-d715-cpu170'
LCD=WORK/'lcd_zjy350p20ctg21'
PROJECT=ROOT/'project'
assert not PROJECT.exists(), 'Prepare once; never overwrite an integration candidate.'
shutil.copytree(RELEASE/'project',PROJECT)
for name in ('freertos_demo','fatfs_cn'):
    shutil.copytree(LCD/'software'/name,ROOT/'software'/name,
        ignore=shutil.ignore_patterns('build','.git','__pycache__','*.vvp'))
(ROOT/'evidence').mkdir(exist_ok=True)
(ROOT/'tasks').mkdir(exist_ok=True)
(ROOT/'tests').mkdir(exist_ok=True)
soc=PROJECT/'snapshot/source/soc'
old_soc=LCD/'snapshot/source/soc'
def between(text,start,end):return text[text.index(start):text.index(end,text.index(start))]
def once(text,old,new):
    assert text.count(old)==1,(old,text.count(old))
    return text.replace(old,new)
def write(path,text):path.write_text(text,encoding='utf-8')

# Preserve D750's independent L2-maintenance endpoint at 0x10004000.
# LCD moves to 0x10006000; IRQ stays 0x10005000; timer uses 0x10007000.
base=(soc/'soc_peripheral_subsystem.v').read_text()
lcd=(old_soc/'soc_peripheral_subsystem.v').read_text()
s=base
s=once(s,"parameter [31:0] LED_BASE_ADDR  = 32'h1000_2000,",
    "parameter [31:0] LED_BASE_ADDR  = 32'h1000_2000,\n    parameter [31:0] LCD_BASE_ADDR = 32'h1000_6000,\n    parameter [31:0] IRQ_BASE_ADDR = 32'h1000_5000,")
ports=between(lcd,'    // CPU-controlled ZJY','\n);')
s=once(s,'output wire        led_override_o\n);','output wire        led_override_o,\n'+ports+',\n    input wire [63:0] timer_time_i,\n    output wire timer_irq_o\n);')
s=re.sub(r'localparam \[2:0\] TARGET_\w+\s*=\s*\d\x27d\d;', '', s)
start=s.index('    // The AXI sideband fields')
s=s[:start]+'''    localparam [3:0] TARGET_UART=0, TARGET_SD=1, TARGET_LED=2,
        TARGET_NPU=3, TARGET_MAINT=4, TARGET_LCD=5, TARGET_IRQ=6,
        TARGET_TIMER=7, TARGET_BAD=8;

'''+s[start:]
s=s.replace('function [2:0] decode_target','function [3:0] decode_target')
s=s.replace('reg [2:0] wr_target_r','reg [3:0] wr_target_r').replace('reg [2:0] rd_target_r','reg [3:0] rd_target_r')
s=once(s,"            else if(addr[31:12]==20'h10004)\n                decode_target = TARGET_MAINT;",
    "            else if(addr[31:12]==20'h10004)\n                decode_target = TARGET_MAINT;\n"+
    "            else if(addr[31:12]==LCD_BASE_ADDR[31:12]) decode_target=TARGET_LCD;\n"+
    "            else if(addr[31:12]==IRQ_BASE_ADDR[31:12]) decode_target=TARGET_IRQ;\n"+
    "            else if(addr[31:12]==20'h10007) decode_target=TARGET_TIMER;")
state=between(lcd,'    // Software-generated one-cycle commands','    // UART serialization')
timer='''    wire timer_write = wr_complete && !wr_internal_done_r && wr_target_r==TARGET_TIMER;
    wire [31:0] timer_read_data;
    wire [1:0] timer_write_resp, timer_read_resp;
    soc_machine_timer u_machine_timer(
        .clk_i(clk_i), .rst_i(rst_i), .time_i(timer_time_i),
        .wr_valid_i(timer_write), .wr_addr_i(wr_addr_r[11:0]),
        .wr_data_i(wr_wdata_r), .wr_strb_i(wr_wstrb_r), .wr_resp_o(timer_write_resp),
        .rd_addr_i(rd_addr_r[11:0]), .rd_data_o(timer_read_data), .rd_resp_o(timer_read_resp),
        .irq_o(timer_irq_o));

'''
s=once(s,'    // UART serialization',state+timer+'    // UART serialization')
reset=between(lcd,'            irq_clear_r        <= 32\x27d0;','        end else begin')
s=once(s,"            led_override_r     <= 1'b0;","            led_override_r     <= 1'b0;\n"+reset)
s=once(s,'        end else begin\n            // Capture AW',"        end else begin\n            irq_clear_r<=0; irq_eoi_r<=0;\n            // Capture AW")
# Use the already-tested LCD/IRQ internal write cases, preserving the D750
# maintenance handshake and dedicated selected-SD predicate above them.
new_write=between(lcd,'            end else if (wr_complete && !wr_internal_done_r','\n            if (wr_bvalid_r')
new_write=new_write.replace('wr_target_r == TARGET_IRQ || wr_target_r == TARGET_BAD',
    'wr_target_r == TARGET_IRQ || wr_target_r == TARGET_TIMER || wr_target_r == TARGET_BAD')
new_write=once(new_write,'                if (wr_target_r == TARGET_LED) begin',
    '                if (wr_target_r == TARGET_TIMER) begin\n                    wr_bresp_r <= timer_write_resp;\n                end else if (wr_target_r == TARGET_LED) begin')
old_write=between(s,'            end else if (wr_complete && !wr_internal_done_r','\n            if (wr_bvalid_r')
s=once(s,old_write,new_write)
new_read=between(lcd,'            end else if (rd_active_r && !rd_internal_done_r','\n            if (rd_rvalid_r')
new_read=new_read.replace('rd_target_r == TARGET_IRQ || rd_target_r == TARGET_BAD',
    'rd_target_r == TARGET_IRQ || rd_target_r == TARGET_TIMER || rd_target_r == TARGET_BAD')
new_read=once(new_read,'                if (rd_target_r == TARGET_LED) begin',
    '                if (rd_target_r == TARGET_TIMER) begin\n                    rd_rdata_r <= timer_read_data; rd_rresp_r <= timer_read_resp;\n                end else if (rd_target_r == TARGET_LED) begin')
old_read=between(s,'            end else if (rd_active_r && !rd_internal_done_r','\n            if (rd_rvalid_r')
s=once(s,old_read,new_read)
write(soc/'soc_peripheral_subsystem.v',s)
for name in ('soc_irq_controller.v','soc_touch_irq.v'):
    shutil.copy2(old_soc/name,soc/name)

# Adapt only the outer storage/IRQ boundary; generated Vexii CPU, L1/L2,
# DMA, DDR, HALT-drain and SD pipeline all retain D750 source identities.
p=soc/'cpu_ddr_storage_subsystem.v';s=p.read_text();old=(old_soc/p.name).read_text()
ports=between(old,'    // CPU-controlled ZJY350P20CTG21 LCD pins.','    // SD direct-to-DDR')
s=once(s,'    // Native SD',ports+'\n    // Native SD')
irq=between(old,'    wire touch_irq, touch_irq_enable','    // UART download writes')
s=once(s,'    wire cpu_irq, cpu_timer_irq;','    wire cpu_irq, cpu_timer_irq;\n    wire machine_timer_irq;\n'+irq)
s=s.replace('assign cpu_irq=cpu_intr_i | uart_rx_irq; assign cpu_timer_irq=cpu_timer_intr_i;',
    'assign cpu_irq=irq_controller_o; assign cpu_timer_irq=cpu_timer_intr_i | machine_timer_irq;')
s=s.replace('irq_meta_q<=cpu_intr_i | uart_rx_irq;', 'irq_meta_q<=irq_controller_o;')
s=s.replace('timer_meta_q<=cpu_timer_intr_i;', 'timer_meta_q<=cpu_timer_intr_i | machine_timer_irq;')
connections=between(old,'         ,.lcd_blk_o','\n    );')
s=once(s,'         .led_value_o(led_bus_value_o), .led_override_o(led_bus_override_o)',
    '         .led_value_o(led_bus_value_o), .led_override_o(led_bus_override_o)\n'+connections+
    '\n         ,.timer_time_i(d2el_time), .timer_irq_o(machine_timer_irq)')
write(p,s)

p=PROJECT/'snapshot/source/colorbar2hdmi_ddr_test.sv';s=p.read_text();old=(LCD/'snapshot/source'/p.name).read_text()
ports=between(old,'    // ZJY350P20CTG21','\n    //')
# The block spans the LCD and the following GT911 comment.
start=old.index('    // ZJY350P20CTG21');stop=old.index('    inout  wire                       touch_sda,',start)+len('    inout  wire                       touch_sda,')
ports=old[start:stop]+'\n'
assert 'touch_sda' in ports
loc=s.index('    output wire                       uart_txd')
loc=s.index('\n',loc)+1
s=s[:loc]+ports+s[loc:]
wires=between(old,'    wire [7:0] lcd_d_out;','    cpu_ddr_storage_subsystem #(')
s=once(s,'    cpu_ddr_storage_subsystem #(',wires+'    cpu_ddr_storage_subsystem #(')
connections=between(old,'         .lcd_blk_o','        .dma_r3_addr_base_o')
s=once(s,'        .dma_r3_addr_base_o',connections+'        .dma_r3_addr_base_o')
io=between(old,'    assign lcd_d =','    //------------------------------------------------------------------------')
s=once(s,'    // Init watchdog:', '    // Init watchdog:')  # assert unique marker
loc=s.index('    //------------------------------------------------------------------------\n    // Init watchdog:')
s=s[:loc]+io+'\n'+s[loc:]
s=re.sub(r'\.BOOT_INIT_FILE\("[^\"]+"\)', '.BOOT_INIT_FILE("'+(soc/'boot_image.memh').as_posix()+'")',s)
write(p,s)

# Keep every original D750 timing exception; append physical LCD/GT911 pins.
pins=(LCD/'main200.fdc').read_text();pins=pins[pins.index('# ZJY350P20CTG21'):]
write(PROJECT/'lcd_touch_pins.fdc',pins)
write(ROOT/'evidence/PARENTS.json',json.dumps(dict(
    github_commit=subprocess.check_output(['git','-C',str(WORK/'d750_upstream'),'rev-parse','HEAD'],text=True).strip(),
    cpu_parent=str(RELEASE),lcd_parent=str(LCD),
    cpu_parent_bit_sha256='89a49046ca96af5225f8c041b645aae85308128dd3ceadb09e49f1a0766885ed',
    lcd_firmware_parent_sha256='f9cf9a690cae8ad8ab032601db93f0efab236870e9b3f6b70d43978ca84db143',
    address_map={'UART':'0x10000000','SD':'0x10001000','LED':'0x10002000','NPU':'0x10003000',
        'L2_MAINT':'0x10004000','IRQ':'0x10005000','LCD_TOUCH':'0x10006000','TIMER':'0x10007000'},
    cpu_hz=170000000,npu_enabled=False,qualification_inherited=False),indent=2))
patch=[]
for p in PROJECT.rglob('*'):
    if not p.is_file():continue
    rel=p.relative_to(PROJECT);old=RELEASE/'project'/rel
    if old.exists() and p.read_bytes()!=old.read_bytes() and p.suffix in ('.v','.sv','.fdc'):
        patch.extend(difflib.unified_diff(old.read_text().splitlines(True),p.read_text().splitlines(True),
            fromfile='D750/'+rel.as_posix(),tofile='integration/'+rel.as_posix()))
write(ROOT/'evidence/initial_integration.patch',''.join(patch))
print('Prepared '+str(ROOT))
