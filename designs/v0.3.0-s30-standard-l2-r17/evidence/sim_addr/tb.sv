module tb;
reg [3:0] st; reg ev; reg [31:0] a,b;reg [10:0] w;reg [7:0] f;
wire [10:0] rx,rm,dx,dm;
addr_ref r(st,ev,a,b,w,f,rx,rm);addr_dut d(st,ev,a,b,w,f,dx,dm);
integer i,j,k,n,checks=0;
function sym(input integer v);case(v)0:sym=0;1:sym=1;2:sym=1'bx;3:sym=1'bz;endcase endfunction
initial begin
for(i=0;i<1024;i=i+1) begin
n=i;for(j=0;j<4;j=j+1)begin st[j]=sym(n%4);n=n/4;end ev=sym(n%4);
for(k=0;k<16;k=k+1)begin
a=$random;b=$random;w=$random;f=$random;
if(k>7)begin a[k]=1'bz;b[k-5]=1'bx;w[k-7]=1'bz;f[k-8]=1'bx;end
#1;if({rx,rm} !== {dx,dm}) $fatal(1,"ADDR_COMPARE_FAIL state=%b ev=%b",st,ev);checks=checks+1;
end end
$display("ADDR_COMPARE_PASS checks=%0d all_four_state_control_combinations=1024",checks);$finish;
end endmodule
