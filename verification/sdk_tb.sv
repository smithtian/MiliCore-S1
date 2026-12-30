`timescale 1ns/1ps
module sdk_tb;
 gdb_tb sim();
 logic [1:0] expected[0:0];
 wire [1:0] led=expected[0];
 initial begin
   $readmemh("led.hex",expected);
   wait(sim.loaded);
   @(negedge sim.clk); sim.command=48'h2f0000000000;
   @(negedge sim.clk); sim.command=0;
   repeat(6000000) begin
     @(negedge sim.clk);
     if(sim.dut.accept && sim.dut.address==32'h20001000 && |sim.dut.mask)
        $write("%c",sim.dut.data[7:0]);
     if(sim.dut.leds[2] || sim.dut.enable!==0) $fatal(1,"unexpected failure LED or FEP drive");
     if(sim.dut.leds[led]) begin
        $display("PASS SDK LED %d",led);
        $finish;
     end
   end
   $fatal(1,"timeout");
 end
endmodule
