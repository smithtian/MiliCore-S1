`timescale 1ns/1ps
module tb;
 logic clk=0,reset=1;
 always #6.667 clk=~clk;
 logic [15:0] lfsr=16'hace1;
 wire [3:0] leds,check_leds;
 wire [31:0] pc,insn;
 wire fetch;
 logic [39:0] expected[0:7966];
 integer idx=0;
 initial $readmemh("expected.hex",expected);
 local_ram #(.IMAGE("alu.hex")) im(clk,fetch,1'b0,pc[14:2],13'b0,4'b0,32'b0,insn,);
 rv32_core alu(clk,reset,fetch,pc,insn,,,,,1'b0,1'b0,32'b0,1'b0,1'b0,1'b0,,4'b0,5'b0,32'b0,,,,1'b0);
 always @(posedge clk) if(!reset && alu.writeback) begin
   if(idx>=7967 || alu.wpc!==4*idx || {3'b0,alu.rd,alu.value}!==expected[idx])
      $fatal(1,"ALU mismatch at index %d pc=%h got x%d=%h expected=%h",idx,alu.wpc,alu.rd,alu.value,expected[idx]);
   idx<=idx+1;
 end
 wire tx;
 logic rx=1;
 wire [31:0] expansion_oe;
 soc #(.IMAGE("classic.hex"),.DIV(651)) demo(clk,reset,lfsr[0],leds,rx,tx,32'hffffffff,,expansion_oe,,,,,35'b0,48'b0,,,4'b0,,32'b0);
 always @(posedge clk) if(!reset && expansion_oe!==0) $fatal(1,"unexpected FEP driver");
 soc #(.IMAGE("test.hex")) checks(clk,reset,lfsr[1],check_leds,1'b1,,32'hffffffff,,,,,,,35'b0,48'b0,,,4'b0,,32'b0);
 // Drive '?' once. Decode physical TX independently at 115200, 8N1.
 localparam BITTIME=8681;
 logic [9:0] query={1'b1,8'h3f,1'b0};
 initial begin
   wait(!reset);
   repeat(1000) @(posedge clk);
   for(integer k=0;k<10;k=k+1) begin rx=query[k]; #(BITTIME); end
 end
 logic [7:0] ch;
 string line="";
 integer lines=0;
 initial forever begin
   @(negedge tx);
   #(BITTIME/2);
   if(tx!==0) $fatal(1,"start bit");
   for(integer k=0;k<8;k=k+1) begin #(BITTIME); ch[k]=tx; end
   #(BITTIME);
   if(tx!==1) $fatal(1,"stop bit");
   if(ch==10) begin
     $display("UART %s",line);
     case(lines)
       0:if(line!="MiliCore-S1 v0.6 4x75MHz") $fatal(1,"boot");
       1:if(line!="IO PASS IRQ=4 WDT=0") $fatal(1,"peripherals");
       2:if(line!="IPI=12 LOCK=2048 LRSC=2048 AMO=2048 PASS") $fatal(1,"atomics");
       3:if(line!="round=256 timer=1") $fatal(1,"RX or timer");
       4:if(line.substr(0,19)!="IPC 1024 PASS ticks=" || line.len()<21) $fatal(1,"IPC");
       default:$fatal(1,"unexpected line");
     endcase
     lines=lines+1; line="";
   end else if(ch!=13) line={line,ch};
 end
 integer ext_count[0:3],ipi[0:3],timers[0:3],missed[0:3];
 for(genvar h=0;h<4;h=h+1) begin: monitor
   always @(posedge clk) begin
     if(reset) begin ext_count[h]<=0; ipi[h]<=0; timers[h]<=0; missed[h]<=0; end
     else begin
       if(demo.hart[h].cpu.ex && demo.hart[h].cpu.advance && demo.hart[h].cpu.irq)
         if(demo.hart[h].cpu.external_irq) ext_count[h]<=ext_count[h]+1;
         else if(demo.hart[h].cpu.software_irq) ipi[h]<=ipi[h]+1;
         else timers[h]<=timers[h]+1;
       if(!demo.ext[h] || (demo.accept && demo.sel==h)) missed[h]<=0;
       else if(demo.accept) begin
         if(missed[h]>=3) $fatal(1,"starvation hart=%d",h);
         missed[h]<=missed[h]+1;
       end
     end
   end
 end
 integer cycles=0,rounds=0,hop=0,contested=0;
 logic [31:0] token;
 initial begin
   repeat(5) @(negedge clk);
   reset=0;
 end
 always @(posedge clk) if(!reset) begin
   lfsr<={lfsr[14:0],lfsr[13]^lfsr[15]^lfsr[12]^lfsr[10]};
   cycles<=cycles+1;
   if(checks.accept && checks.address==32'h20000000 && |checks.mask && checks.data==16)
     $fatal(1,"assembly failed hart=%d",checks.sel);
   if(cycles>2600000 || leds[2])
     $fatal(1,"failure cycle=%d LED=%h checks=%h pc=%h/%h/%h/%h",cycles,leds,check_leds,
       demo.hart[0].pc,demo.hart[1].pc,demo.hart[2].pc,demo.hart[3].pc);
   if(demo.accept && &demo.ext) begin
     contested<=contested+1;
     if(demo.sel!==((demo.last+1)&3)) $fatal(1,"round-robin");
   end
   if(demo.accept && |demo.mask && demo.address==32'h10000000) begin
     if(demo.sel!==hop) $fatal(1,"unexpected writer");
     if(hop==0) begin
       if(demo.data!==rounds+1) $fatal(1,"sequence");
     end else if(demo.data!==(token^(32'h01010101<<(hop-1)))) $fatal(1,"payload");
     token<=demo.data;
     if(hop==3) rounds<=rounds+1;
     hop<=(hop+1)&3;
   end
   if(rounds>=1024 && lines==5 && check_leds===15 && idx==7967) begin
     for(integer k=0;k<4;k=k+1) begin
       if(ext_count[k]!=1 || timers[k]!=1 || ipi[k]<1027) $fatal(1,"interrupt counts");
       $display("hart %d timer=%d ipi=%d",k,timers[k],ipi[k]);
     end
     if(!contested) $fatal(1,"no four-way contention");
     $display("PASS 7967 writebacks including 2560 RV32M instructions");
     $display("PASS 1024 four-hart ring rounds, cycles=%d all-request grants=%d",cycles,contested);
     $finish;
   end
 end
endmodule
