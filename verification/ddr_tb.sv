`timescale 1ns/1ps
module ddr_tb;
 logic clk=0,ui=0,rst=1,cal=0,valid=0;
 always #6.667 clk=~clk;
 always #5 ui=~ui;
 logic [63:0] payload;
 wire online,done,fault;
 wire [31:0] result;
 wire [27:0] addr;
 wire [127:0] wdata;
 wire [15:0] wmask;
 wire [2:0] cmd;
 wire en,wren;
 logic ready=0,wready=0,rv=0,last=1;
 logic [127:0] rdata=128'hdeadbeef_01234567_fedcba98_13572468;
 ddr_bridge dut(clk,rst,valid,payload,online,done,fault,result,
    ui,rst,cal,addr,wdata,wmask,cmd,en,wren,ready,wready,rv,last,rdata);
 task automatic start(input logic [27:0] a,input logic [3:0] mask);
    @(negedge clk);
    payload={mask,32'ha5a5c3c3,a}; valid=1;
 endtask
 task automatic complete(input logic error);
    wait(done); @(negedge clk);
    if(fault!==error) $fatal(1,"incorrect MIG fault");
    @(negedge clk); valid=0;
    if(done) $fatal(1,"duplicate response");
 endtask
 initial begin
    repeat(6) @(negedge clk);
    rst=0;
    start(28'hffffffc,4'hf);
    repeat(10) @(negedge ui);
    if(online || en || wren) $fatal(1,"transaction before calibration");
    cal=1;
    for(integer i=0;i<=16;i++) begin
       if(i) start(28'h1234560+i-1,4'b1<<((i-1)%4));
       wait(dut.active);
       @(negedge ui);
       if(addr!==(i==0 ? 28'h7fffff8 : 28'h091a2b0) ||
          wmask!==(i==0 ? 16'h0fff : ~(16'b1<<(i-1))) ||
          wdata!=={4{32'ha5a5c3c3}} || cmd!==0) $fatal(1,"lane mapping");
       ready=i[0]; wready=!i[0];
       repeat(3) begin
         @(negedge ui);
         if(en || wren || done) $fatal(1,"split write");
       end
       ready=1; wready=1; @(posedge ui);
       if(!en || !wren) $fatal(1,"write not accepted");
       @(negedge ui); ready=0; wready=0;
       if(en || wren) $fatal(1,"duplicate write");
       complete(0);
    end
    for(integer j=0;j<6;j++) begin
       start(28'hffffff0+4*(j%4),0);
       wait(en); repeat(4) @(negedge ui);
       if(!en || wren || cmd!==1 || addr!==28'h7fffff8) $fatal(1,"read stall");
       ready=1; @(negedge ui); ready=0;
       repeat(5) @(negedge ui);
       if(en || wren || done) $fatal(1,"read response state");
       last=j!=4; rv=1; @(negedge ui); rv=0;
       complete(j==4);
       if(result!==rdata[32*(j%4)+:32]) $fatal(1,"read mux");
    end
    $display("PASS DDR calibration gate, native MIG stalls, 16 masks, 4 lanes and malformed end");
    $finish;
 end
 initial #100000 $fatal(1,"DDR handshake timeout");
endmodule
