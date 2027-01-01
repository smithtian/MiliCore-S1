`timescale 1ns/1ps
module boot_tb;
 localparam DIV=64;
 logic clk=0,reset=1,rx=1;
 always #6.667 clk=~clk;
 wire [3:0] leds;
 soc #(.DIV(DIV)) dut(clk,reset,1'b0,leds,rx,,32'hffffffff,,,,,,,35'b0,48'b0,,,4'b0,,32'b0);
 string line="";
 integer lines=0;
 // Observe UART writes. Physical TX framing is checked in the bare metal bench.
 always @(negedge clk) if(dut.accept && dut.address==32'h20001000 && |dut.mask) begin
   if(dut.data[7:0]==10) begin
     $display("%s",line);
     case(lines)
       0,3,7: if(line!="MC08 READY") $fatal(1,"not ready");
       1,4,8: if(line!="MC08 HEADER") $fatal(1,"no header");
       2: if(line!="MC08 ERR HEADER") $fatal(1,"size accepted");
       5,9: if(line!="MC08 DATA") $fatal(1,"no data request");
       6: if(line!="MC08 ERR CRC") $fatal(1,"bad CRC accepted");
       10: if(line!="MC08 OK") $fatal(1,"valid upload rejected");
       default: $fatal(1,"unexpected reply");
     endcase
     lines=lines+1;
     line="";
   end else if(dut.data[7:0]!=13) line={line,dut.data[7:0]};
 end
 task automatic send(input logic [7:0] b);
    logic [9:0] frame;
    frame={1'b1,b,1'b0};
    for(integer i=0;i<10;i++) begin
      rx=frame[i];
      repeat(DIV) @(negedge clk);
    end
 endtask
 task automatic word32(input logic [31:0] v);
    for(integer j=0;j<4;j++) send(v[8*j+:8]);
 endtask
 task automatic transfer(input integer base,input logic [31:0] crc);
    send("U");
    wait(lines==base+1);
    word32(32'h3830434d); word32(20); word32(crc);
    wait(lines==base+2);
    // lui sp,8; lui t0,0x20000; li t1,8; sw t1,0(t0); j .
    word32('h8137); word32('h200002b7); word32('h800313); word32('h62a023); word32('h6f);
    wait(lines==base+4 || lines==11);
 endtask
 for(genvar h=0;h<4;h++) begin: check
   always @(posedge clk) if(!reset && lines<10 && dut.hart[h].local_store &&
         dut.addr[h]>=32'h1000) $fatal(1,"private image overwritten before CRC");
 end
 logic [3:0] writers=0;
 always @(posedge clk) if(dut.accept && dut.address==32'h20000000 && dut.data==8)
    writers[dut.sel]<=1;
 initial begin
    repeat(5) @(negedge clk);
    reset=0;
    wait(lines==1);
    send("U"); wait(lines==2);
    word32(32'h3830434d); word32('h6004); word32(0);
    wait(lines==4);
    transfer(4,32'h00f69bec);
    transfer(8,32'h00f69bed);
    wait(writers==15 && leds==8);
    $display("PASS boot size, CRC rejection, retry and four entry points");
    $finish;
 end
 initial begin
    repeat(350000) @(negedge clk);
    $fatal(1,"boot timeout line=%d writers=%h",lines,writers);
 end
endmodule
