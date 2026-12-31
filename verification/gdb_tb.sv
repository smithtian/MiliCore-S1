// Live debugger target. Load the actual MC12 payload directly into simulated
// DDR, bypassing the UART. Start halted at _start, with deterministic GPRs.
`timescale 1ns/1ps
module gdb_tb #(parameter DIV=651);
 logic rx=1;
 logic clk=0,reset=1;
 always #5 clk=~clk;
 logic [47:0] command=0;
 logic [47:0] init_cmd=0;
 logic loaded=0;
 wire [43:0] status;
 wire [64:0] req;
 wire [34:0] rsp;
 mig_memory model(clk,reset,req,rsp);
 soc #(.IMAGE("debug.hex"),.COMPACT(1),.DIV(DIV)) dut(.clk(clk),.cold_reset(reset),
   .pause_bus(1'b0),.rx(rx),.pins(32'hffffffff),.ddr_req(req),.ddr_rsp(rsp),
   .debug_cmd(loaded ? command : init_cmd),.debug_status(status));
 initial begin
   $readmemh("app.hex",model.memory);
   repeat(10) @(negedge clk); reset=0; init_cmd=48'h1f0000000000;
   @(negedge clk); init_cmd=0;
   wait(status[35:32]==15);
   for(integer i=1;i<32;i++) begin
     @(negedge clk); init_cmd={8'h7f,i[7:0],32'b0};
   end
   @(negedge clk); init_cmd=48'h9f0040000000;
   @(negedge clk); loaded=1;
 end
endmodule
