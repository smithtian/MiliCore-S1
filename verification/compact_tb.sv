// End-to-end UART test, including the embedded MC12 loader and max MC08.
`timescale 1ns/1ps
module compact_tb;
 localparam DIV=20;
 logic clk=0,reset=1,rx=1,online=0;
 always #6.667 clk=~clk;
 wire [64:0] req;
 wire [34:0] rsp;
 wire [3:0] leds;
 wire tx;
 wire [31:0] oe;
 mig_memory #(.PRIVATE_DDR(1)) model(clk,reset,req,rsp);
 soc #(.IMAGE("compact.hex"),.DIV(DIV),.COMPACT(1)) dut(
   clk,reset,1'b0,leds,rx,tx,32'hffffffff,,oe,,,,req,online ? rsp : 35'b0,48'b0,,,4'b0,,32'b0);
 logic [7:0] legacy[0:24587],ddr[0:31];
 logic [3:0] writers=0,ends=0;
 integer lines=0;
 string line="";
 always @(negedge clk) if(!reset && dut.accept && |dut.mask) begin
    if(dut.address==32'h20000000) writers[dut.sel]=1;
    if(dut.address==32'h20001000) begin
       if(dut.data[7:0]==10) begin
          $display("%d %s",lines,line);
          case(lines)
            0,3,10: if(line!="MC08 READY") $fatal(1,"ready");
            1,11: if(line!="MC08 HEADER") $fatal(1,"header");
            2: if(line!="MC08 ERR HEADER") $fatal(1,"DDR offline not rejected");
            4,13: if(line!="MC08 OK") $fatal(1,"MC08 image");
            5: if(line!="MC12 READY") $fatal(1,"stage2");
            6: if(line!="MC12 HEADER") $fatal(1,"MC12 header");
            7: if(line!="MC12 DATA") $fatal(1,"MC12 data");
            8: if(line!="MC12 OK") $fatal(1,"MC12 image");
            12: if(line!="MC08 DATA") $fatal(1,"MC08 data");
            default: $fatal(1,"unexpected output");
          endcase
          lines=lines+1; line="";
       end else if(dut.data[7:0]!=13) line={line,dut.data[7:0]};
    end
 end
 for(genvar h=0;h<4;h++) begin
    always @(posedge clk) if(!reset && dut.hart[h].cpu.advance) begin
       if(dut.hart[h].cpu.dtrap || (dut.hart[h].cpu.ex &&
          !dut.hart[h].cpu.miss && dut.hart[h].cpu.trap))
          $fatal(1,"hart=%d exception at %h",h,dut.hart[h].cpu.xpc);
       if(dut.hart[h].cpu.commit && dut.hart[h].cpu.wpc==32'h6ffc) ends[h]<=1;
    end
 end
 task automatic send(input logic [7:0] b);
   logic [9:0] bits;
   bits={1'b1,b,1'b0};
   for(integer j=0;j<10;j++) begin
     rx=bits[j]; repeat(DIV) @(negedge clk);
   end
 endtask
 initial begin
   $readmemh("legacy.hex",legacy);
   $readmemh("ddr.hex",ddr);
   repeat(6) @(negedge clk); reset=0;
   wait(lines==1); send("U"); wait(lines==2);
   for(integer i=0;i<12;i++) send(legacy[i]);
   wait(lines==4); online=1; send("G"); wait(lines==6);
   send("U"); wait(lines==7);
   for(integer i=0;i<12;i++) send(ddr[i]);
   wait(lines==8);
   for(integer i=12;i<32;i++) send(ddr[i]);
   wait(lines==9 && writers==15 && leds==8);
   $display("PASS embedded MC12 loader and four DDR entries");
   @(negedge clk); reset=1; writers=0; lines=10;
   repeat(6) @(negedge clk); reset=0;
   wait(lines==11); send("U"); wait(lines==12);
   for(integer i=0;i<12;i++) send(legacy[i]);
   wait(lines==13);
   for(integer i=12;i<24588;i++) begin
     send(legacy[i]);
     if((i&4095)==11) $display("MC08 received %d bytes",i-11);
   end
   wait(lines==14 && writers==15 && leds==15);
   if(ends!==15 || oe!==0) $fatal(1,"missing final instruction or GPIO drive");
   $display("PASS compact 24 KiB MC08, four private windows, stack and tag isolation");
   $finish;
 end
 initial begin
   repeat(16000000) @(negedge clk);
   $fatal(1,"compact timeout line=%d pc=%h",lines,dut.hart[0].pc);
 end
endmodule
