// Mode 0, 75 MHz / 16. First eight clocks with CS high also hand CCLK
// over to the user design after configuration through STARTUPE2.
module flash_port(input wire clk,reset,go,input wire [10:0] command,
                  inout wire [3:0] dq, output logic cs, sck,
                  output logic busy, output logic [7:0] rx);
 logic [7:0] tx;
 logic [2:0] divider,remaining;
 logic quad,keep,hiz;
 assign dq[0]=(!cs && !quad && !hiz) ? tx[7] : 1'bz;
 assign dq[3:1]=3'bzzz;
 always_ff @(posedge clk) begin
   if(reset) begin
     cs<=1; sck<=0; busy<=1; remaining<=7; divider<=7;
     hiz<=0; quad<=0; keep<=0; tx<=0; rx<=0;
   end else if(!busy) begin
     if(go) begin
       cs<=0; hiz<=command[10]; quad<=command[9]; keep<=command[8]; tx<=command[7:0];
       remaining<=command[9]?1:7; busy<=1; divider<=7;
     end
   end else if(divider!=0) divider<=divider-1;
   else begin
     divider<=7;
     sck<=!sck;
     if(!sck) rx<=quad ? {rx[3:0],dq} : {rx[6:0],dq[1]};
     else begin
       tx<={tx[6:0],1'b0};
       remaining<=remaining-1;
       if(remaining==0) begin busy<=0; cs<=!keep; end
     end
   end
 end
endmodule
