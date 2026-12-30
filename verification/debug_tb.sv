`timescale 1ns/1ps
module debug_tb;
 logic clk=0,reset=1,pause_bus=0;
 always #6.667 clk=~clk;
 logic tck=0,cap=0,shift=0,update=0,sel=0,tdi=0;
 wire tdo;
 wire [47:0] cmd;
 wire [43:0] status;
 debug_scan scan(clk,reset,tck,cap,shift,update,sel,tdi,tdo,cmd,status);
 wire [64:0] req;
 wire [34:0] rsp;
 mig_memory model(clk,reset,req,rsp);
 soc #(.IMAGE("debug.hex"),.COMPACT(1)) dut(.clk(clk),.cold_reset(reset),
   .pause_bus(pause_bus),.rx(1'b1),.pins(32'hffffffff),.ddr_req(req),.ddr_rsp(rsp),
   .debug_cmd(cmd),.debug_status(status));
 logic [55:0] reply;
 task automatic tick;
   #503; tck=1; #503; tck=0;
 endtask
 task automatic scan_dr(input logic [55:0] packet,input integer bits);
   sel=1; cap=1; tick(); cap=0; shift=1;
   for(integer i=0;i<bits;i++) begin
     tdi=packet[i%56]; reply[i%56]=tdo; tick();
   end
   shift=0; update=1; tick(); update=0; sel=0; #503;
 endtask
 task automatic send(input logic [3:0] op,mask,input logic [7:0] idx,input logic [31:0] data);
   scan_dr({8'hd5,op,mask,idx,data},56);
   if(reply[55:44]!==12'h150) $fatal(1,"bad scan %h",reply);
 endtask
 task automatic read_check(input logic [3:0] mask,input integer idx,input logic [31:0] expected);
   send(idx==32 ? 8 : 6,mask,idx,0);
   send(0,0,0,0);
   if(reply[31:0]!==expected) $fatal(1,"reg %d expected %h got %h",idx,expected,reply);
 endtask
 task automatic single_step(input integer expected);
   send(3,1,0,0); repeat(1000) @(negedge clk);
   if(status[33:32]!==3 || status[35:32]!==15 || status[37:36]!==3)
     $fatal(1,"step failed %h",status);
   read_check(1,32,expected);
 endtask
 task automatic check_mem(input logic [3:0] h,input logic [31:0] address,expected);
   send(11,h,0,address); send(13,0,0,0); send(14,0,0,0);
   if(reply[31:0]!==32'h4d431700) $fatal(1,"transfer status %h",reply);
   send(0,0,0,0);
   if(reply[31:0]!==expected) $fatal(1,"debug read %h got %h",address,reply);
 endtask
 integer stores=0;
 always @(posedge clk) if(dut.accept && dut.address==32'h10000000 && |dut.mask) stores<=stores+1;
 logic [63:0] saved;
 initial begin
   repeat(10) @(negedge clk); reset=0;
   scan_dr(56'hd51f0000000000,55);
   scan_dr(56'hd51f0000000000,57);
   scan_dr(56'h001f0000000000,56);
   if(status[35:32]!==0) $fatal(1,"bad packet accepted");
   send(1,5,0,0);
   if(status[35:32]!==5 || status[43:36]!==8'h11) $fatal(1,"hart mask");
   saved=dut.mtime; send(1,10,0,0);
   if(status[35:32]!==15 || dut.mtime==saved) $fatal(1,"partial halt");
   saved=dut.mtime;
   send(7,15,1,5); send(7,1,1,6);
   read_check(4,1,5); read_check(1,1,6);
   send(7,1,0,42); read_check(1,0,0);
   send(9,1,0,7); read_check(1,32,4);
   if(saved!==dut.mtime) $fatal(1,"timer ran while stopped");
   send(4,1,0,8); send(4,1,1,12); send(2,1,0,0);
   if(status[37:36]!==2) $fatal(1,"missed breakpoint");
   read_check(1,32,8); read_check(1,1,7);
   single_step(12); read_check(1,2,49);
   send(5,1,2,0); send(2,1,0,0);
   if(status[37:36]!==2) $fatal(1,"second breakpoint lost");
   read_check(1,32,12); send(5,1,3,0);
   single_step(16); single_step(20); read_check(1,3,49);
   single_step(28); single_step(0);
   if(dut.hart[0].cpu.cause!==3 || dut.hart[0].cpu.epc!==28) $fatal(1,"trap");
   send(5,1,0,0); send(9,1,0,40); single_step(44);
   send(7,1,4,32'h10000000); send(9,1,0,32);
   pause_bus=1; send(2,1,0,0); send(1,1,0,0);
   if(status[32]!==0 || dut.req[0]!==1) $fatal(1,"lost stalled write");
   pause_bus=0; repeat(30) @(negedge clk);
   read_check(1,32,36);
   if(stores!==1 || dut.shared_mem[0]!==49) $fatal(1,"store replay");
   // Step through a cold DDR line. A refill must not consume the step.
   model.memory[0]={32'h0000006f,32'h0000006f,32'h00128293,32'h00700293};
   model.memory[1]=0;
   send(9,1,0,32'h40000000); single_step(32'h40000004);
   read_check(1,5,7);
   send(4,1,0,32'h40000004); send(2,1,0,0);
   if(status[37:36]!==2 || model.reads!=8) $fatal(1,"DDR breakpoint");
   single_step(32'h40000008); read_check(1,5,8);
   send(5,1,0,0);
   check_mem(1,128,49);
   check_mem(1,32'h10000000,49);
   send(10,2,0,32'hdeadbeef); send(12,2,15,128);
   check_mem(2,128,32'hdeadbeef); check_mem(1,128,49);
   send(10,2,0,32'hff001100); send(12,2,2,32'h10000000);
   check_mem(8,32'h10000000,32'h1131);
   send(11,1,0,32'h20004600); send(13,0,0,0); send(0,0,0,0);
   if(reply[31:0]!==32'h4d431702) $fatal(1,"MMIO accepted");
   send(12,1,15,128); send(13,0,0,0); send(0,0,0,0);
   if(reply[31:0]!==32'h4d431702) $fatal(1,"unstaged store");
   send(10,8,0,32'h00900293); send(12,8,15,32'h40000000);
   check_mem(1,32'h40000000,32'h00900293);
   send(9,1,0,32'h40000000);
   send(3,1,0,0); repeat(1000) @(negedge clk);
   read_check(1,5,9);
   // A stopped hart freezes the watchdog even while other harts run.
   send(7,1,4,32'h20004600); send(7,1,3,1000);
   send(9,1,0,32); single_step(36);
   send(2,14,0,0); send(0,0,0,0);
   if(dut.io.wd!==1000 || status[35:32]!==1) $fatal(1,"watchdog freeze");
   send(7,1,3,0); send(9,1,0,32);
   send(2,15,0,0);
   if(status[35:32]!==0 || dut.io.wd!==0) $fatal(1,"resume");
   $display("PASS debug USER1 four harts, step, break, registers, trap, stalled WB");
   $finish;
 end
 initial #20000000 $fatal(1,"timeout");
endmodule
