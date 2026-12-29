// USER1, LSB first, TCK <= 1 MHz. Sample controls after the falling
// edge has settled, before the next falling edge. No fabric JTAG clock.
module debug_scan(input wire clk,reset,tck,capture,shift,update,sel,tdi,
 output wire tdo,output logic [47:0] cmd,input wire [43:0] status);
 (* ASYNC_REG="TRUE" *) logic [5:0] meta,sync;
 logic last_tck,last_update;
 logic [55:0] frame;
 logic [5:0] count;
 logic active;
 assign tdo=frame[0];
 always_ff @(posedge clk) begin
   meta<={tck,capture,shift,update,sel,tdi};
   sync<=meta;
   last_tck<=sync[5];
   last_update<=sync[2];
   cmd<=0;
   if(reset || !sync[1]) begin
     active<=0; count<=0;
   end else if(sync[2] && !last_update) begin
     if(active && count==56 && frame[55:48]==8'hd5)
       cmd<=frame[47:0];
     active<=0;
   end else if(sync[5] && !last_tck) begin
     if(sync[4]) begin
       frame<={12'h150,status}; count<=0; active<=1;
     end else if(sync[3] && active) begin
       frame<={sync[0],frame[55:1]};
       if(count==56) active<=0;
       else count<=count+1;
     end
   end
 end
endmodule
