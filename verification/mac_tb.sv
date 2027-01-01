`timescale 1ns/1ps
module mac_tb;
 bit clk,txclk,rst=1,sel,wr,corrupt;
 always #6.667 clk=~clk;
 always #20 txclk=~txclk;
 wire [3:0] q;
 wire en;
 logic [11:0] addr;
 logic [31:0] data;
 wire [31:0] rd;
 integer n=0;
 wire [3:0] incoming=q^{3'd0,(corrupt && n==40)};
 mc_mac dut(clk,rst,txclk,txclk,incoming,en,1'b0,q,en,sel,wr,addr,data,rd);
 reg [3:0] lo;
 reg [7:0] frame[0:1599];
 always @(posedge txclk) begin
    if(!en) n=0;
    else begin
       if(n%2==0) lo=q;
       else frame[n/2]={q,lo};
       n++;
    end
 end
 task automatic store(input integer a,input integer v);
    @(negedge clk); addr=a; data=v; sel=1;wr=1;
    @(negedge clk);sel=0;wr=0;
 endtask
 task automatic send(input integer size);
    store(0,size);
    wait(en);wait(!en);
    repeat(15) @(negedge clk);
    if(frame[7]!==8'hd5) $fatal(1,"bad SFD");
    if(size==60 && {frame[71],frame[70],frame[69],frame[68]}!==32'hb0ec7fee) $fatal(1,"CRC");
    wait(!rd[17]);
 endtask
 task automatic check(input integer size);
    store(8,511); addr=4;
    repeat(2) @(negedge clk);
    if(rd!==size) $fatal(1,"length %d expected %d",rd,size);
    for(integer i=0;i<size;i+=4) begin
       store(8,i/4);addr=4; repeat(2) @(negedge clk);
       for(integer j=0;j<4 && i+j<size;j++)
         if(rd[8*j+:8]!==((i+j)&255)) $fatal(1,"byte %d %h",i+j,rd);
    end
    store(4,1); addr=0;
 endtask
 initial begin
    #250 rst=0;
    for(integer i=0;i<1514;i+=4) store(2048+i,32'h03020100+32'h01010101*(i&255));
    send(60);check(60);
    send(1514);check(1514);
    corrupt=1; send(61);corrupt=0;
    if(rd[16] || !rd[19]) $fatal(1,"bad CRC not dropped");
    for(integer i=0;i<5;i++) send(63+i);
    if(!rd[20]) $fatal(1,"full");
    for(integer i=0;i<4;i++) check(63+i);
    if(rd[16]) $fatal(1,"empty");
    $display("PASS mac CRC, 100M loopback, 1514 bytes, bad FCS, ring wrap/full");
    $finish;
 end
 initial begin #2000000;$fatal(1,"timeout"); end
endmodule
