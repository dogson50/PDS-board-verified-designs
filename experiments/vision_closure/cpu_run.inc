 void cpu_sample(){
  check(!(d.cpu_trap&&d.cpu_trap_exception&&d.cpu_trap_code!=11),
   "CPU exception code="+std::to_string(d.cpu_trap_code)+" pc="+std::to_string(d.cpu_trap_pc)+" tval="+std::to_string(d.cpu_trap_value));
  if(d.irq_o&&!last_irq)++irq_edges;last_irq=d.irq_o;
  if(d.irq_eoi)++irq_acks;if(d.timer_irq&&!last_tick)++ticks;last_tick=d.timer_irq;
  if(d.wr_valid_i&&d.wr_ready_o){
   ++mmio_w;
   if(d.wr_addr_i==8&&d.wr_data_i==4)++submits;
   if(d.wr_addr_i==0xf0){
    unsigned v=d.wr_data_i;
    std::cout<<"CLOSURE_CPU_MARKER value="<<std::hex<<v<<" PC="<<d.cpu_pc<<std::dec<<" cpu_cycle="<<ui<<" completed="<<completed<<" IRQ_ACK="<<irq_acks<<std::endl;
    if((v&0xfff00000)==0xbad00000){
     check(fault&&completed==0&&d.protocol_error,"unexpected firmware rejection");
     check(fault==1?ar>0:br>0,"unexercised fault");
     std::cout<<"CLOSURE_CPU_FAULT_PASS mode="<<fault<<" completed=0 MMIO_W="<<mmio_w<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<std::endl;done=true;
    }
    if((v&0xff000000)==0x91000000){
     unsigned op=v&255;check(op==(cpu_reports?cpu_reports:0),"CPU firmware completion order");
     if(!cpu_reports)cpu_reports=2;else ++cpu_reports;
    }
    if(v==0x600dcafe){
     check(!fault&&completed==74&&cpu_reports==74&&submits==72&&observed==943600,"CPU full graph coverage");
     check(aw==br&&!bpending&&!wactive&&!ractive&&!rvalid,"CPU final DMA drain");
     check(products==4371456000ull&&d.useful_products==4371456000ull,"CPU complete MAC count");
     check(irq_edges>0&&irq_acks>0&&ticks>0&&mmio_r>100,"CPU IRQ/timer/MMIO coverage");
     std::cout<<"CLOSURE_CPU_FULL74_PASS ops=74 conv=63 detections=4 CPU_cycles="<<ui<<" NPU_cycles="<<npu<<" RAW_words="<<observed
      <<" MAC="<<products<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<" private_AR="<<cpu_ar<<" private_AW="<<cpu_aw<<" MMIO_R="<<mmio_r<<" MMIO_W="<<mmio_w<<" IRQ_edges="<<irq_edges<<" IRQ_EOI="<<irq_acks<<" timer_events="<<ticks<<std::endl;
     done=true;
    }
   }
  }
  if(d.rd_valid_i&&d.rd_ready_o)++mmio_r;
 }
 void run(const std::string&root){
  while(!done){step();check(ui<150000000,"CPU bounded watchdog PC="+std::to_string(d.cpu_pc)+" completed="+std::to_string(completed));
   if(ui&&ui%5000000==0&&time%8==2)std::cout<<"CLOSURE_CPU_PROGRESS CPU="<<ui<<" PC="<<std::hex<<d.cpu_pc<<std::dec<<" completed="<<completed<<" MMIO="<<mmio_r<<" IRQ_EOI="<<irq_acks<<" timer="<<ticks<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<std::endl;
  }
 }
