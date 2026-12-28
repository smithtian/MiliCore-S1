`timescale 1ns/1ps
module rtos_tb #(parameter SMP=0);
 logic clk=0,reset=1;
 always #6.667 clk=~clk;
 wire [3:0] leds;
 wire [31:0] oe;
 wire tx;
 logic rx=1;
 // Skip the human boot window through the normal 115200 baud console.
 logic [9:0] go={1'b1,8'h47,1'b0};
 initial begin
   wait(!reset);
   repeat(1000) @(negedge clk);
   for(integer k=0;k<10;k++) begin
     rx=go[k];
     repeat(651) @(negedge clk);
   end
 end
 wire [64:0] ddr_req;
 wire [34:0] ddr_rsp;
 mig_memory model(clk,reset,ddr_req,ddr_rsp);
 soc dut(clk,reset,1'b0,leds,rx,tx,32'hffffffff,,oe,,,,ddr_req,ddr_rsp);
 integer ticks[0:3],yields[0:3],ipis[0:3];
 for(genvar h=0;h<4;h++) begin: check
   always @(posedge clk) begin
     if(reset) begin ticks[h]<=0; ipis[h]<=0; yields[h]<=0; end
     else if(dut.hart[h].cpu.advance && dut.hart[h].cpu.ex) begin
       if(dut.hart[h].cpu.irq) begin
         if(dut.hart[h].cpu.software_irq) ipis[h]<=ipis[h]+1;
         else ticks[h]<=ticks[h]+1;
       end
       else if(dut.hart[h].cpu.trap) begin
         if(dut.hart[h].cpu.why!=11)
           $fatal(1,"hart %d trap at %h cause %h",h,dut.hart[h].cpu.xpc,dut.hart[h].cpu.why);
         yields[h]<=yields[h]+1;
       end
     end
   end
 end
 initial begin
   repeat(5) @(negedge clk);
   reset=0;
   repeat(SMP ? 22000000 : 4600000) begin
     @(negedge clk);
     if(dut.accept && dut.address==32'h20001000 && |dut.mask) $write("%c",dut.data[7:0]);
     if(leds[2] || oe!==0) $fatal(1,"error or FEP drive");
     if(leds[3] && SMP) begin
       for(integer i=0;i<4;i++) begin
         $display("hart=%d timer=%d ipi=%d ecalls=%d",i,ticks[i],ipis[i],yields[i]);
         if(ipis[i]==0 || yields[i]==0) $fatal(1,"missing IPI or local yield");
         if(i==0 ? ticks[i]<120 : ticks[i]!=0) $fatal(1,"wrong tick source");
       end
       if(model.reads<1000 || model.writes<1000) $fatal(1,"missing DDR stacks");
       $display("PASS SMP single timer, four harts, DDR stacks");
       $finish;
     end else if(leds[3]) begin
       for(integer i=0;i<4;i++) begin
         $display("hart=%d ticks=%d ecalls=%d",i,ticks[i],yields[i]);
         if(ticks[i]<20 || yields[i]<2) $fatal(1,"missing tick or yield");
         if(i>0 && dut.shared_mem[12+i]!==2) $fatal(1,"missing worker reply");
       end
       if(model.reads<12 || model.writes<8) $fatal(1,"missing DDR history");
       $display("PASS DDR reads=%d writes=%d",model.reads,model.writes);
       $display("PASS FreeRTOS four schedulers and two queue jobs");
       $finish;
     end
   end
   $fatal(1,"RTOS timeout pc=%h/%h/%h/%h",dut.hart[0].pc,dut.hart[1].pc,dut.hart[2].pc,dut.hart[3].pc);
 end
endmodule
module smp_tb; rtos_tb #(.SMP(1)) test(); endmodule
