`timescale 1ns/1ps
module tb_modelsim_exit_gate;
 integer f;
 initial begin
  #1;
  if($test$plusargs("timeout")) $fatal(1,"TEST_TIMEOUT");
  if(!$test$plusargs("missing")) $display("EXIT_GATE_PASS");
  if($test$plusargs("fatal")) $fatal(1,"FATAL_AFTER_PASS_MUST_FAIL");
  if(!$test$plusargs("missing"))begin
   f=$fopen("qualification.done","w");$fwrite(f,"EXIT_GATE_PASS\n");$fclose(f);
  end
  $finish;
 end
endmodule
