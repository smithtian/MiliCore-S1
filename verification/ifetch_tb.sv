// Execute at +64 KiB, reuse, conflict (+8 KiB), FENCE.I and refill fault.
`timescale 1ns/1ps
module ifetch_tb;
 logic clk=0,reset=1;
 always #5 clk=~clk;
 wire fetch,req;
 wire [31:0] pc,addr,wd;
 wire [3:0] be;
 logic ready=0,fault=0;
 logic [31:0] iq,data;
 rv32_core cpu(clk,reset,fetch,pc,iq,req,addr,wd,be,ready,fault,data,1'b0,1'b0,1'b0,,4'b0,5'b0,32'b0,,,,1'b0);
 integer count=0,phase=0;
 always @(posedge clk) if(fetch) case(pc)
   0: iq<=32'h08000293;  // mtvec=128
   4: iq<=32'h30529073;
   8: iq<=32'h400102b7;  // t0=0x40010000
   12,16: iq<=32'h000280e7; // jalr ra,t0
   20: iq<=32'h400122b7;
   24: iq<=32'h000280e7;
   28: iq<=32'h400102b7;
   32: iq<=32'h000280e7;
   36: iq<=32'h0000100f;
   40: iq<=32'h000280e7;
   44: iq<=32'h400142b7;
   48: iq<=32'h000280e7;
   default: iq<=32'h0000006f;
 endcase
 always @(posedge clk) begin
   ready<=0;
   fault<=0;
   if(req && !ready) begin
     if(!cpu.filling || be!=0 || addr[4:2]!=(count%8)) $fatal(1,"bad fill");
     if(phase==2) begin
       phase<=0; ready<=1;
       case(addr[4:2])
         0: data<=count<8 ? 32'h00100513 : count<16 ? 32'h00200513 :
                  count<24 ? 32'h00300513 : 32'h00400513;
         1: data<=32'h02a505b3; // mul a1,a0,a0
         2: data<=32'h00008067;
         default: data<=32'hffffffff;
       endcase
       fault<=count==34;
       count<=count+1;
     end else phase<=phase+1;
   end
   if(cpu.writeback && cpu.rd==11) begin
     case(count)
       8: if(cpu.value!==1) $fatal(1,"first");
       16: if(cpu.value!==4) $fatal(1,"alias");
       24: if(cpu.value!==9) $fatal(1,"replacement");
       32: if(cpu.value!==16) $fatal(1,"fence");
       default: $fatal(1,"unexpected fill");
     endcase
   end
   if(!reset && pc==128) begin
     if(count!=35 || cpu.cause!==1 || cpu.epc!==32'h40014000 ||
        cpu.tval!==32'h40014000 || cpu.regs[11]!==16) $fatal(1,"bad exception");
     $display("PASS DDR instruction cache hits, conflict, MUL, FENCE.I, refill fault");
     $finish;
   end
 end
 initial begin
   repeat(4) @(negedge clk);
   reset=0;
   repeat(2000) @(negedge clk);
   $fatal(1,"timeout %h",pc);
 end
endmodule
