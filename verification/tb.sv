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
 rv32_core alu(clk,reset,fetch,pc,insn,,,,,1'b0,1'b0,32'b0,1'b0,1'b0,);
 always @(posedge clk) if(!reset && alu.writeback) begin
   if(idx>=7967 || alu.wpc!==4*idx || {3'b0,alu.rd,alu.value}!==expected[idx])
      $fatal(1,"ALU mismatch at index %d pc=%h got x%d=%h expected=%h",idx,alu.wpc,alu.rd,alu.value,expected[idx]);
   idx<=idx+1;
 end
 wire tx;
 logic rx=1;
 soc #(.DIV(651)) demo(clk,reset,lfsr[0],leds,rx,tx);
 soc #(.IMAGE("test.hex")) checks(clk,reset,lfsr[1],check_leds,1'b1,);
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
       0:if(line!="MiliCore-S1 v0.4 75MHz") $fatal(1,"boot");
       1:if(line!="LOCK=1024 LRSC=1024 AMO=1024 PASS") $fatal(1,"atomics");
       2:if(line!="round=256 timer=1") $fatal(1,"RX or timer");
       3:if(line.substr(0,19)!="IPC 1024 PASS ticks=" || line.len()<21) $fatal(1,"IPC");
       default:$fatal(1,"unexpected line");
     endcase
     lines=lines+1; line="";
   end else if(ch!=13) line={line,ch};
 end
 integer irq0=0,irq1=0,timer0=0,timer1=0;
 always @(posedge clk) if(!reset) begin
   if(demo.hart[0].cpu.ex && demo.hart[0].cpu.advance && demo.hart[0].cpu.irq)
     if(demo.hart[0].cpu.software_irq) irq0<=irq0+1; else timer0<=timer0+1;
   if(demo.hart[1].cpu.ex && demo.hart[1].cpu.advance && demo.hart[1].cpu.irq)
     if(demo.hart[1].cpu.software_irq) irq1<=irq1+1; else timer1<=timer1+1;
 end
 integer cycles=0,msgs=0,replies=0,confirmed=0,contention=0;
 initial begin
   repeat(5) @(negedge clk);
   reset=0;
 end
 always @(posedge clk) if(!reset) begin
   lfsr<={lfsr[14:0],lfsr[15]^lfsr[13]^lfsr[12]^lfsr[10]};
   cycles<=cycles+1;
   if(cycles>1800000 || leds[2] || check_leds[2])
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
    32'h20002004:if(!demo.sel && msgs>0) begin
     if(confirmed+1!=replies) $fatal(1,"ack");
     confirmed<=confirmed+1;
    end
    32'h10000010,32'h10000014,32'h10000018,32'h1000001c,
    32'h10000008,32'h20000000,32'h20000004,32'h20002000,32'h20001000,
    32'h20003008,32'h2000300c,32'h20003010,32'h20003014:;
    default:$fatal(1,"wrong write");
   endcase
   if(confirmed>=1024 && lines==4 && check_leds===3 && contention>0 && idx==7967) begin
      if(timer0!=1 || timer1!=1 || irq0<1024 || irq1<1024) $fatal(1,"interrupts");
      $display("PASS UART, timer and IPI %d/%d",irq0,irq1);
      $display("PASS 7967 writebacks including 2560 RV32M instructions");
      $display("PASS 1024 exchanges, cycles=%d contested=%d, both ISA tests passed",cycles,contention);
      $finish;
   end
 end
endmodule
