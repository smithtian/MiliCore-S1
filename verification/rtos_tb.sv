`timescale 1ns/1ps
module rtos_tb #(parameter SMP=0, parameter DDR_BOOT=0);
 logic clk=0,reset=1;
 always #6.667 clk=~clk;
 wire [3:0] leds;
 wire [31:0] oe;
 wire tx;
 logic rx=1;
 localparam DIV=DDR_BOOT ? 20 : 651;
 integer lines=0;
 task automatic send(input logic [7:0] byte_in);
   logic [9:0] frame;
   frame={1'b1,byte_in,1'b0};
   for(integer k=0;k<10;k++) begin
     rx=frame[k];
     repeat(DIV) @(negedge clk);
   end
 endtask
 if(DDR_BOOT) begin: uart_download
   logic [7:0] packet[0:65535];
   integer size;
   initial begin
     $readmemh("packet.hex",packet);
     size={packet[7],packet[6],packet[5],packet[4]};
     if(size<=0 || size>65524) $fatal(1,"bad test packet");
     wait(lines==1); send("G"); // execute embedded MC12 loader
     wait(lines==3); send("U");
     wait(lines==4);
     for(integer i=0;i<12;i++) send(packet[i]);
     wait(lines==5);
     for(integer i=12;i<size+12;i++) send(packet[i]);
   end
 end else begin: direct_boot
   initial begin
     wait(!reset);
     repeat(1000) @(negedge clk);
     send("G");
   end
 end
 wire [64:0] ddr_req;
 wire [34:0] ddr_rsp;
 mig_memory model(clk,reset,ddr_req,ddr_rsp);
 logic [47:0] debug_cmd=0;
 wire [43:0] debug_status;
 logic debug_checked=0;
 soc #(.DIV(DIV),.COMPACT(DDR_BOOT),.IMAGE(DDR_BOOT ? "compact.hex" : "demo.hex")) dut(clk,reset,1'b0,leds,rx,tx,32'hffffffff,,oe,,,,ddr_req,ddr_rsp,debug_cmd,debug_status,,4'b0,,32'b0);
 integer ticks[0:3],yields[0:3],ipis[0:3];
 // Exercise debug with a live scheduler after the UART transfer.
 if(DDR_BOOT && SMP) begin: live_debug
   logic [63:0] saved_time, before_step;
   initial begin
     wait(ticks[0]>=5 && yields[0]>0);
     @(negedge clk); debug_cmd=48'h1f0000000000;
     @(negedge clk); debug_cmd=0;
     wait(debug_status[35:32]==15);
     @(negedge clk);
     saved_time=dut.mtime; before_step=dut.hart[0].cpu.retired;
     repeat(1000) @(negedge clk);
     if(dut.mtime!==saved_time || |dut.req) $fatal(1,"SMP halt not quiescent");
     debug_cmd=48'h310000000000;
     @(negedge clk); debug_cmd=0;
     wait(debug_status[35:32]==15);
     @(negedge clk);
     if(debug_status[37:36]!==3 || dut.hart[0].cpu.retired!==before_step+1)
       $fatal(1,"SMP did not step one instruction");
     debug_cmd=48'h2f0000000000;
     @(negedge clk); debug_cmd=0;
     debug_checked=1;
     $display("PASS live FreeRTOS SMP halt, hart 0 step, resume");
   end
 end
 for(genvar h=0;h<4;h++) begin: check
   always @(posedge clk) begin
     if(reset) begin ticks[h]<=0; ipis[h]<=0; yields[h]<=0; end
     else if(dut.hart[h].cpu.advance && !dut.hart[h].cpu.stopping && dut.hart[h].cpu.ex) begin
       if(dut.hart[h].cpu.irq) begin
         if(dut.hart[h].cpu.software_irq) ipis[h]<=ipis[h]+1;
         else ticks[h]<=ticks[h]+1;
       end
       else if(!dut.hart[h].cpu.miss && dut.hart[h].cpu.trap) begin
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
   repeat(DDR_BOOT ? 35000000 : SMP ? 22000000 : 4600000) begin
     @(negedge clk);
     if(dut.accept && dut.address==32'h20001000 && |dut.mask) begin
       $write("%c",dut.data[7:0]);
       if(dut.data[7:0]==10) lines=lines+1;
     end
     if(leds[2] || oe!==0) $fatal(1,"error or FEP drive");
     if(leds[3] && DDR_BOOT && !SMP) begin
       if(lines!=7 || model.reads==0) $fatal(1,"missing bare-metal UART output");
       $display("PASS DDR bare-metal startup");
       $finish;
     end else if(leds[3] && SMP) begin
       for(integer i=0;i<4;i++) begin
         $display("hart=%d timer=%d ipi=%d ecalls=%d",i,ticks[i],ipis[i],yields[i]);
         if(ipis[i]==0 || yields[i]==0) $fatal(1,"missing IPI or local yield");
         if(i==0 ? ticks[i]<120 : ticks[i]!=0) $fatal(1,"wrong tick source");
       end
       if(DDR_BOOT && !debug_checked) $fatal(1,"SMP debug test skipped");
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
module ddr_smp_tb; rtos_tb #(.SMP(1),.DDR_BOOT(1)) test(); endmodule
module bare_ddr_tb; rtos_tb #(.DDR_BOOT(1)) test(); endmodule
