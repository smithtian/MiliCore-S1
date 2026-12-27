`timescale 1ns/1ps
module ddr_tb;
 logic clk=0,ui=0,rst=1,cal=0,valid=0;
 always #6.667 clk=~clk;
 always #5 ui=~ui;
 logic [63:0] payload;
 wire online,done,fault;
 wire [31:0] result;
 wire [27:0] line_addr;
 wire [127:0] wdata;
 wire [15:0] wstrb;
 wire aw,w,ar,br,rr;
 logic awr=0,wr=0,arr=0,bv=0,rv=0,last=1;
 logic [1:0] resp=0;
 logic [127:0] rdata=128'hdeadbeef_01234567_fedcba98_13572468;
 ddr_bridge dut(clk,rst,valid,payload,online,done,fault,result,
    ui,rst,cal,line_addr,wdata,wstrb,aw,w,ar,awr,wr,arr,br,rr,
    bv,rv,last,resp,resp,rdata);
 task automatic start(input logic [27:0] a,input logic [3:0] mask);
    @(negedge clk);
    payload={mask,32'ha5a5c3c3,a}; valid=1;
 endtask
 task automatic complete(input logic error);
    wait(done); @(negedge clk);
    if(fault!==error) $fatal(1,"incorrect AXI fault");
    @(negedge clk); valid=0;
    if(done) $fatal(1,"duplicate response");
 endtask
 initial begin
    repeat(6) @(negedge clk);
    rst=0;
    start(28'hffffffc,4'hf);
    repeat(10) @(negedge ui);
    if(online || aw || w || ar) $fatal(1,"transaction before calibration");
    cal=1;
    for(integer i=0;i<16;i++) begin
       if(i) start(i,4'b1<<i[1:0]);
       wait(aw && w);
       repeat(3) @(negedge ui);
       if(line_addr!==(i==0 ? 28'hffffff0 : 0) ||
          wstrb!==(i==0 ? 16'hf000 : 16'b1<<i) ||
          wdata!=={4{32'ha5a5c3c3}}) $fatal(1,"lane mapping");
       awr=i[0]; wr=!i[0]; @(negedge ui);
       if(aw!==!i[0] || w!==i[0] || br) $fatal(1,"split channels");
       awr=1; wr=1; @(negedge ui); awr=0; wr=0;
       if(!br || aw || w) $fatal(1,"missing B ready");
       bv=1; resp=i==7?2:0; @(negedge ui); bv=0;
       complete(i==7);
    end
    for(integer j=0;j<6;j++) begin
       start(28'hffffff0+4*(j%4),0);
       wait(ar); repeat(4) @(negedge ui);
       if(!ar || line_addr!==28'hffffff0) $fatal(1,"AR stall");
       arr=1; @(negedge ui); arr=0;
       if(!rr || ar) $fatal(1,"read response state");
       last=j!=4; resp=j==5?2:0; rv=1; @(negedge ui); rv=0;
       complete(j>=4);
       if(result!==rdata[32*(j%4)+:32]) $fatal(1,"read mux");
    end
    $display("PASS DDR calibration gate, split AW/W, 16 strobes, 4 lanes and AXI faults");
    $finish;
 end
 initial #100000 $fatal(1,"DDR handshake timeout");
endmodule
