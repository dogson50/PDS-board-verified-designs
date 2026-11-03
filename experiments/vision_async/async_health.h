/* CRC recovery requires the actual paired gate, filtered descriptors and W0 ACK. */
static const uint32_t async_fault_registers[]={
 0x914,0x918,0x91c,0x920,0x924,0x928,0xa1c,0xa28,0xa2c,0xa30,0xa34,0xa38,0xa3c,0xb10,0xb24,0xb2c
};
static uint32_t async_fault_baseline[sizeof(async_fault_registers)/sizeof(async_fault_registers[0])];
#ifdef ASYNC_RAW_FCS_PACKET_GATE
static uint32_t async_filtered_baseline,async_abort_baseline;
static void async_fault_snapshot(void) {
 static const uint32_t registers[]={0x904,0x908,0x914,0x918,0x91c,0x920,0x924,0x928,
  0xa0c,0xa10,0xa14,0xa1c,0xa20,0xa24,0xa28,0xa2c,0xa30,0xa34,0xa38,0xa3c,
  0xa40,0xa44,0xa4c,0xa50,0xa58,0xa5c,0xa60,0xa64,0xb0c,0xb10,0xb14,0xb24,0xb2c};
 for(unsigned i=0;i<sizeof(registers)/sizeof(registers[0]);++i) {
  text("N74_FAULT_SNAPSHOT addr=");hex(registers[i]);
  text(" data=");hex(NPU(registers[i]));text("\r\n");
 }
}
#endif

static void async_input_fault(uint32_t address,uint32_t expected,uint32_t actual) {
#ifdef ASYNC_RAW_FCS_PACKET_GATE
 async_fault_snapshot();
#endif
 text("N74_INPUT_FAULT register=");hex(address);
 text(" expected=");hex(expected);text(" actual=");hex(actual);text("\r\n");
 fail(0x7953);
}

static void async_snapshot(void) {
 uint32_t ignored=NPU(0x800),status=0;
 (void)ignored;
 for(unsigned wait=0;wait<200000;++wait) {
  status=NPU(0x804);
  if(!(status&1u))break;
 }
 if(status!=2u||NPU(0x80c)!=15u||NPU(0x814))fail(0x7952);
}

static void async_health(unsigned initialize) {
#ifdef ASYNC_RECOVERY_HOST_ACK
 if(REG(0x10000004u)&2u) {
  if((REG(0x10000008u)&255u)=='s')fail(0x7955);
 }
#endif
#ifdef ASYNC_RAW_FCS_PACKET_GATE
 uint32_t begin=ticks();
#endif
 for(;;) {
  async_snapshot();
  uint32_t cdc_status=NPU(0xa5c);
  if(cdc_status&0xc0000000u)async_input_fault(0xa5c,0,cdc_status);
#ifdef ASYNC_PHY_ID_REQUIRED
  uint32_t id=NPU(0xa68),phy=NPU(0xa60);
  if((id!=0x001cc915u&&id!=0x001cc916u)||(phy&63u)!=31u||!(NPU(0xa6c)&4u))
   async_input_fault(0xa68,0x001cc916u,id);
  if(initialize) {
   text("N74_PHY id=");hex(id);text(" status=");hex(phy);
   text(" delays=");hex(NPU(0xa64));text(" bmsr=");hex(NPU(0xa6c));text("\r\n");
  }
#endif
  for(unsigned i=0;i<sizeof(async_fault_registers)/sizeof(async_fault_registers[0]);++i) {
   uint32_t a=async_fault_registers[i],actual=NPU(a);
   if(initialize)async_fault_baseline[i]=actual;
   else if(actual!=async_fault_baseline[i]) {
#ifdef ASYNC_RAW_FCS_PACKET_GATE
    if(a==0x918u||a==0x91cu||a==0x920u)continue;
#endif
    async_input_fault(a,async_fault_baseline[i],actual);
   }
  }
#ifdef ASYNC_RAW_FCS_PACKET_GATE
  uint32_t filtered=NPU(0xa58),aborted=NPU(0xb14);
  if(initialize) {
   async_filtered_baseline=filtered;async_abort_baseline=aborted;
   return;
  }
  uint32_t raw=NPU(0x91c)-async_fault_baseline[2];
  uint32_t staged=NPU(0x920)-async_fault_baseline[3];
  uint32_t rejects=NPU(0x918)-async_fault_baseline[1];
  uint32_t packets=filtered-async_filtered_baseline;
  uint32_t aborts=aborted-async_abort_baseline;
  if(!(raw||staged||rejects||packets||aborts))return;
  /* Domain snapshots differ by a few clocks. Wait only for real filter/abort/
     commit completion, bounded by the existing 100ms rearm allowance. */
  uint32_t unfinished=NPU(0xa0c)-NPU(0xa14)-aborted;
  uint32_t gate=NPU(0xa50);
  unsigned paired=rejects==staged&&packets>=raw&&packets>=staged&&packets<=raw+staged;
  unsigned drained=aborts&&aborts<=packets&&NPU(0xa20)==aborted&&
                   NPU(0xa14)==NPU(0xb0c)&&unfinished<=1u&&
                   (unfinished==0u||((gate&0xc0u)==0x40u))&&!(gate&0x80u);
  if(paired&&drained) {
   text("N74_RECOVERABLE_PACKET_DROP raw_only=");hex(packets-staged);
   text(" staged_only=");hex(packets-raw);text(" both=");hex(raw+staged-packets);
   text(" packets=");hex(packets);text(" aborted_frames=");hex(aborts);
   text(" network=");hex(NPU(0xa4c));text(" clean_commit=");hex(NPU(0xb0c));text("\r\n");
#ifdef ASYNC_RECOVERY_HOST_ACK
   /* The existing host InputFaultWindow decides its network-attempt budget. */
   if(get_byte()!='c')fail(0x7954);
#endif
   async_fault_baseline[1]=NPU(0x918);async_fault_baseline[2]=NPU(0x91c);
   async_fault_baseline[3]=NPU(0x920);
   async_filtered_baseline=filtered;async_abort_baseline=aborted;
   return;
  }
  if(ticks()-begin>12500000u)async_input_fault(0xa58,raw+staged,packets);
#else
  return;
#endif
 }
}

#ifdef ASYNC_RAW_FCS_PACKET_GATE
static void async_rx_metrics(void) {
 static const uint32_t registers[]={0x91c,0x920,0xa58,0xa24,0xb0c,0xa0c,0xa10,0xa14,0xb14,0xa40,0xa44};
 static const char *const names[]={"raw_bad","staged_bad","filtered","post_good","clean_commit",
  "frame_start","frame_bad","frame_done","abort_ack","parser_packets","parser_pixels"};
 text("N74_RX");
 for(unsigned i=0;i<sizeof(registers)/sizeof(registers[0]);++i) {
  text(" ");text(names[i]);text("=");hex(NPU(registers[i]));
 }
 text(" sample=pre_osd\r\n");
}
#endif
