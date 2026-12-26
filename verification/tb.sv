`timescale 1ns/1ps
module tb;
 logic clk=0,reset=1;
 always #10 clk=~clk;
 logic [15:0] lfsr=16'hace1;
 wire [3:0] leds,check_leds;
 wire [31:0] pc,insn;
 wire fetch;
 logic [39:0] expected[0:4126];
 integer idx=0;
 initial $readmemh("expected.hex",expected);
 local_ram #(.IMAGE("alu.hex")) im(clk,fetch,1'b0,pc[14:2],13'b0,4'b0,32'b0,insn,);
 rv32_core alu(clk,reset,fetch,pc,insn,,,,,1'b0,1'b0,32'b0);
 always @(posedge clk) if(!reset && alu.writeback) begin
   if(idx>=4127 || alu.wpc!==4*idx || {3'b0,alu.rd,alu.value}!==expected[idx])
      $fatal(1,"ALU mismatch at index %d pc=%h got x%d=%h expected=%h",idx,alu.wpc,alu.rd,alu.value,expected[idx]);
   idx<=idx+1;
 end
 soc demo(clk,reset,lfsr[0],leds);
 soc #(.IMAGE("test.hex")) checks(clk,reset,lfsr[1],check_leds);
 integer cycles=0,msgs=0,replies=0,confirmed=0,contention=0;
 initial begin
   repeat(5) @(negedge clk);
   reset=0;
 end
 always @(posedge clk) if(!reset) begin
   lfsr<={lfsr[14:0],lfsr[15]^lfsr[13]^lfsr[12]^lfsr[10]};
   cycles<=cycles+1;
   if(cycles>150000 || leds[2] || check_leds[2])
     $fatal(1,"failure cycle=%d led=%h check=%h pc=%h %h testpc=%h",cycles,leds,check_leds,demo.hart[0].pc,demo.hart[1].pc,checks.hart[0].pc);
   if(demo.accept && &demo.ext) begin
     contention<=contention+1;
     if(demo.sel===demo.last) $fatal(1,"arbiter");
   end
   if(demo.accept && |demo.mask) case(demo.address)
    32'h10000000:begin
     if(demo.sel || demo.data!==msgs+1 || msgs!=confirmed) $fatal(1,"request");
     msgs<=msgs+1;
    end
    32'h10000004:begin
     if(!demo.sel || demo.data!==(msgs^32'h5a5aa5a5) || replies+1!=msgs) $fatal(1,"reply");
     replies<=replies+1;
    end
    32'h20002004:if(!demo.sel) begin
     if(confirmed+1!=replies) $fatal(1,"ack");
     confirmed<=confirmed+1;
    end
    32'h20000000,32'h20000004,32'h20002000:;
    default:$fatal(1,"wrong write");
   endcase
   if(confirmed==1024 && msgs==1025 && check_leds===3 && contention>0 && idx==4127) begin
      $display("PASS 4127 ALU/LUI writebacks");
      $display("PASS 1024 exchanges, cycles=%d contested=%d, both ISA tests passed",cycles,contention);
      $finish;
   end
 end
endmodule
