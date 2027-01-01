`timescale 1ns/1ps
// Small mode-0 NOR model. Only the header and first payload page of each
// application slot are backed, so a write elsewhere is a test failure.
module flash_tb;
 localparam DIV=64;
 logic clk=0,reset=1,rx=1;
 always #6.667 clk=~clk;
 wire [3:0] leds;
 wire cs,sck;
 tri [3:0] dq;
 soc #(.DIV(DIV)) dut(clk,reset,1'b0,leds,rx,,32'hffffffff,,,dq,cs,sck,,35'b0,48'b0,,,4'b0,,32'b0);
 logic [7:0] mem[0:1023];
 logic [7:0] op,sr;
 logic [23:0] addr;
 integer bits,idx,lines=0,erases=0;
 logic wel=0;
 logic [3:0] reply=4'bzzzz;
 assign dq=cs?4'bzzzz:reply;
 localparam logic [23:0] ID=24'h20ba18;
 always @(negedge cs) begin
   bits=0; sr=0; op=0; addr=0; reply=4'bzzzz;
 end
 always @(posedge sck) if(!cs) begin
   sr={sr[6:0],dq[0]};
   bits=bits+1;
   if(bits==8) op=sr;
   if(bits>8 && bits<=32) addr={addr[22:0],dq[0]};
   if(bits==32 && (op==2 || op=='h6b || op=='hd8)) begin
     if(addr[23:17]!==7'h7f || addr[15:9]!=0) $fatal(1,"unsafe flash address %h",addr);
     idx={addr[16],addr[8:0]};
   end
   if(bits>32 && bits%8==0 && op==2) begin
     if(!wel) $fatal(1,"write without enable");
     mem[idx]=mem[idx]&sr;
     idx=idx+1;
   end
 end
 always @(negedge sck) if(!cs) begin
   if(op=='h9f && bits>=8 && bits<32) reply={2'bzz,ID[31-bits],1'bz};
   if(op==5 && bits>=8) reply=4'bzz0z;
   if(op=='h6b && bits>=40) begin
     reply=bits%2 ? mem[idx][3:0] : mem[idx][7:4];
     if(bits%2) idx=idx+1;
   end
 end
 always @(posedge cs) begin
   if(op==6) wel=1;
   if(op=='hd8) begin
     if(!wel || addr[15:0]!=0 || addr[16]!=erases[0]) $fatal(1,"wrong erase");
     for(integer i=0;i<512;i++) mem[idx+i]='hff;
     erases=erases+1;
   end
   if(op==2 || op=='hd8) wel=0;
 end
 string line="";
 always @(negedge clk) if(dut.accept && dut.address==32'h20001000 && |dut.mask) begin
   if(dut.data[7:0]==10) begin
     $display("%s",line);
     if(line.substr(0,7)=="MC08 ERR") $fatal(1,"flash failure");
     if(lines==11 && line!="MC09 B") $fatal(1,"latest slot not selected");
     if(lines==14 && line!="MC09 A") $fatal(1,"no fallback");
     lines=lines+1; line="";
   end else if(dut.data[7:0]!=13) line={line,dut.data[7:0]};
 end
 task automatic send(input logic [7:0] b);
    logic [9:0] frame;
    frame={1'b1,b,1'b0};
    for(integer i=0;i<10;i++) begin
      rx=frame[i]; repeat(DIV) @(negedge clk);
    end
 endtask
 task automatic word32(input logic [31:0] v);
    for(integer j=0;j<4;j++) send(v[8*j+:8]);
 endtask
 initial begin
   for(integer i=0;i<1024;i++) mem[i]='hff;
   for(integer k=0;k<2;k++) begin
     reset=1; repeat(5) @(negedge clk); reset=0;
     wait(lines==5*k+1); send("P"); wait(lines==5*k+2);
     word32('h3830434d); word32(20); word32('h00f69bed);
     wait(lines==5*k+3);
     word32('h8137); word32('h200002b7); word32('h800313); word32('h62a023); word32('h6f);
     wait(lines==5*k+5 && leds==8);
     if(mem[k*512+4]!==k+1 || erases!=k+1) $fatal(1,"bad sequence");
   end
   for(integer trial=0;trial<2;trial++) begin
     reset=1; repeat(5) @(negedge clk);
     if(trial) mem[768]=0; // damage newest payload only
     reset=0;
     wait(lines==11+3*trial);
     repeat(1000) @(negedge clk);
     // Skip the 750 ms human input window only.
     force dut.hart[0].cpu.cycles=64'd60000000;
     repeat(300) @(negedge clk);
     release dut.hart[0].cpu.cycles;
     wait(lines==13+3*trial && leds==8);
   end
   $display("PASS QSPI A/B erase, program, quad verify, boot and CRC fallback");
   $finish;
 end
 initial begin
   repeat(500000) @(negedge clk);
   $fatal(1,"timeout line=%d pc=%h",lines,dut.hart[0].pc);
 end
endmodule
