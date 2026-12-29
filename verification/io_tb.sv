`timescale 1ns/1ps
module io_tb;
 logic clk=0,rst=1,hit=0;
 always #6.667 clk=!clk;
 logic [11:0] off;
 logic [3:0] mask;
 logic [31:0] din;
 wire [31:0] dout,drive,oe;
 wire error,tx,trip;
 wire [3:0] irq;
 logic scl_pull=0,sda_pull=0;
 wire [31:0] pins;
 for(genvar j=0;j<32;j=j+1) begin: pad
   assign pins[j]=oe[j] ? drive[j] : j==18 ? !scl_pull : j==19 ? !sda_pull :
                  j==13 ? drive[12] : j==17 ? drive[16] : j==9 ? drive[8] : 1'b1;
 end
 peripherals #(.DIV(16)) dut(clk,rst,hit,off,mask,din,dout,error,tx,tx,pins,drive,oe,irq,trip,1'b0);
 task automatic wr(input [11:0] a,input [31:0] v);
   @(negedge clk); off=a; mask=15; din=v; hit=1;
   @(negedge clk); if(error && a!='h200 && a!='h210 && a!='h300 && a!='h310 && a!='h100 && a!='h110)
     $fatal(1,"write fault %h",a);
   hit=0; mask=0;
 endtask
 task automatic check(input [11:0] a,input [31:0] bits,input [31:0] expect_data);
   @(negedge clk); off=a; mask=0; hit=1;
   #1;
   if(error || (dout & bits)!==expect_data) $fatal(1,"read %h got %h expected %h",a,dout,expect_data);
   @(negedge clk); hit=0;
 endtask
 initial begin #30000000; $fatal(1,"I/O timeout"); end
 integer high_count[0:7];
 logic [7:0] observed;
 initial begin
   repeat(5) @(negedge clk);
   rst=0;
   if(oe!==0) $fatal(1,"reset drive");
   wr('h004,'hffffffff);
   wr(0,32'ha55a5aa5);
   repeat(4) @(negedge clk);
   check(8,~0,32'ha55a5aa5);
   wr('h018,32'h80000000); wr('h014,32'h80000000);
   repeat(5) @(negedge clk);
   check('h700,1024,1024);
   wr('h004,0); wr('h00c,32'h003fffff);
   for(integer j=0;j<8;j++) begin
     wr('h400+4*j,32'h00100000+2*j);
     high_count[j]=0;
   end
   repeat(16) begin
     @(negedge clk);
     for(integer j=0;j<8;j++) high_count[j]=high_count[j]+pins[j];
   end
   for(integer j=0;j<8;j++) if(high_count[j]!==2*j) $fatal(1,"PWM %d",j);
   for(integer j=0;j<2;j++) begin
     for(integer n=0;n<16;n++) wr('h100+16*j,8'h80+n);
     repeat(2700) @(negedge clk);
     check('h104+16*j,32'h1f0f,32'h1003);
     for(integer n=0;n<16;n++) check('h100+16*j,255,8'h80+n);
     check('h104+16*j,2,0);
     wr('h200+16*j,9'h153);
     repeat(270) @(negedge clk);
     if(pins[10+4*j]!==0) $fatal(1,"CS hold");
     check('h200+16*j,255,8'h53);
     wr('h200+16*j,8'ha7);
     repeat(270) @(negedge clk);
     if(pins[10+4*j]!==1) $fatal(1,"CS release");
     check('h200+16*j,255,8'ha7);
   end
   // Model an external target: ACK address, stretch SCL, then return 0x96.
   wr('h300,'h1a1);
   @(negedge pins[19]);
   for(integer n=0;n<8;n++) begin
     @(posedge pins[18]); observed={observed[6:0],pins[19]};
   end
   if(observed!==8'ha1) $fatal(1,"address %h",observed);
   @(negedge pins[18]); sda_pull=1; scl_pull=1;
   repeat(850) @(negedge clk);
   if(!dut.ibusy[0]) $fatal(1,"stretch");
   scl_pull=0; @(posedge pins[18]); @(negedge pins[18]); sda_pull=0;
   wait(!dut.ibusy[0]); check('h304,7,0);
   wr('h300,'he00);
   for(integer n=7;n>=0;n--) begin
     sda_pull=!(8'h96 & (1<<n));
     @(posedge pins[18]); @(negedge pins[18]);
   end
   sda_pull=0;
   @(posedge pins[18]); if(!pins[19]) $fatal(1,"missing NACK");
   wait(!dut.ibusy[0]);
   check('h300,255,8'h96);
   if(!pins[18] || !pins[19]) $fatal(1,"STOP");
   wr('h310,'h3a0); wait(!dut.ibusy[1]); check('h314,7,2);
   scl_pull=1;
   wr('h300,'h3a0); wait(!dut.ibusy[0]); check('h304,7,4);
   if(oe[18] || oe[19]) $fatal(1,"I2C timeout did not release lines");
   scl_pull=0;
   wr('h700,'h7ff); wr('h71c,1);
   wr('h500,60); wr('h504,3);
   repeat(2) begin
     wait(irq[3]); if(irq!==8) $fatal(1,"IRQ routing");
     wr('h700,1); wait(!irq[3]);
   end
   wr('h504,0); wr('h600,80);
   repeat(50) @(negedge clk);
   wr('h604,32'h5a5acafe);
   repeat(50) @(negedge clk);
   if(trip || dut.wd==0) $fatal(1,"watchdog feed");
   wr('h604,0);
   repeat(40) begin @(negedge clk); if(trip) begin
     $display("PASS GPIO PWM8 FIFO16x2 SPI2 I2C ACK/NACK/stretch/read IRQ WDT");
     $finish;
   end end
   $fatal(1,"watchdog timeout");
 end
endmodule
