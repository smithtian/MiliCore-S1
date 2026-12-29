// Boot the same MC08 package as the hardware benchmark. No Flash involved.
`timescale 1ns/1ps
module bench_tb;
 logic clk=0,reset=1,rx=1;
 always #6.667 clk=~clk;
 wire [64:0] req;
 wire [34:0] rsp;
 wire [3:0] leds;
 wire tx;
 mig_memory model(clk,reset,req,rsp);
 soc dut(.clk(clk),.cold_reset(reset),.pause_bus(1'b0),.leds(leds),
         .rx(rx),.tx(tx),.pins(32'hffffffff),.ddr_req(req),.ddr_rsp(rsp),.debug_cmd(48'b0));
 logic [9:0] go={1'b1,8'h47,1'b0};
 initial begin
   repeat(5) @(negedge clk);
   reset=0;
   repeat(1000) @(negedge clk);
   for(integer k=0;k<10;k++) begin
     rx=go[k];
     repeat(651) @(negedge clk);
   end
   repeat(8000000) @(negedge clk);
   $fatal(1,"benchmark timeout");
 end
 integer fills[0:3];
 for(genvar h=0;h<4;h++) begin
   always @(posedge clk)
     if(reset) fills[h]<=0;
     else if(dut.hart[h].cpu.refill) fills[h]<=fills[h]+1;
   always @(posedge clk) if(!reset && dut.hart[h].cpu.advance &&
          (dut.hart[h].cpu.dtrap || (dut.hart[h].cpu.ex && !dut.hart[h].cpu.miss && dut.hart[h].cpu.trap)))
     $fatal(1,"hart=%d exception pc=%h insn=%h cause=%h addr=%h fills=%d reads=%d writes=%d",
       h,dut.hart[h].cpu.xpc,dut.hart[h].cpu.insn,dut.hart[h].cpu.why,
       dut.hart[h].cpu.addr,fills[h],model.reads,model.writes);
 end
 string line="";
 always @(negedge clk) if(dut.accept && dut.address==32'h20001000 && |dut.mask) begin
   if(dut.data[7:0]==10) begin
     $display("%s",line);
     if(line.substr(0,3)=="FAIL") $fatal(1,"benchmark error");
     if(line.substr(0,9)=="PASS BENCH") begin
       // Exactly one refill per cold line, no extra refills on hot calls.
       for(integer i=0;i<4;i++) if(fills[i]!==32*512) $fatal(1,"fills %d",fills[i]);
       if(model.reads!==131072 || model.writes!==66048) $fatal(1,"incorrect DDR request count");
       $display("PASS four-hart native DDR fetch and data counts");
       $finish;
     end
     line="";
   end else if(dut.data[7:0]!=13) line={line,dut.data[7:0]};
 end
endmodule
