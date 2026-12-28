// One outstanding CPU word. Source holds payload until the round trip
// completes. Four-phase level handshake tolerates either clock ratio.
module ddr_bridge(
 input wire clk,cold_reset,valid,input wire [63:0] payload,
 output wire online,done,failed,output wire [31:0] result,
 input wire ui,rst,calibrated,
 output logic [27:0] app_addr,output logic [127:0] wdata,
 output logic [15:0] wmask,output wire [2:0] cmd,
 output wire en,wren,input wire ready,wready,
 input wire rvalid,rend,input wire [127:0] rdata);
 (* ASYNC_REG="TRUE" *) logic [1:0] req_sync,ack_sync,cal_sync;
 logic request,ack;
 logic [63:0] held;
 logic [32:0] response;
 logic [1:0] lane;
 logic active,write,waiting;
 assign online=cal_sync[1];
 assign done=request && ack_sync[1];
 assign failed=response[32];
 assign result=response[31:0];
 always_ff @(posedge clk) begin
   if(cold_reset) begin request<=0; ack_sync<=0; cal_sync<=0; end
   else begin
     cal_sync<={cal_sync[0],calibrated && !rst};
     ack_sync<={ack_sync[0],ack};
     if(done) request<=0;
     else if(valid && online && !request && !ack_sync[1]) begin
       request<=1;
       held<=payload;
     end
   end
 end
 // One 128-bit native UI beat per BL8 burst on the x16 part.
 // Issue a write only when command and data FIFOs can take it together.
 assign cmd=write ? 3'b000 : 3'b001;
 assign en=active && calibrated && (!write || (ready && wready));
 assign wren=en && write;
 always_ff @(posedge ui) begin
   if(rst) begin
     req_sync<=0; ack<=0; active<=0; waiting<=0;
   end else begin
     req_sync<={req_sync[0],request};
     if(!req_sync[1]) ack<=0;
     if(req_sync[1] && !ack && !active && !waiting && calibrated) begin
       // MIG counts x16 words. Align to 16 bytes and select rank zero.
       app_addr<={1'b0,held[27:4],3'b000};
       lane<=held[3:2];
       wdata<={4{held[59:28]}};
       wmask<=~({12'b0,held[63:60]} << {held[3:2],2'b00});
       write<=|held[63:60];
       active<=1;
     end
     if(en && ready) begin
       active<=0;
       if(write) begin response<=0; ack<=1; end
       else waiting<=1;
     end
     if(waiting && rvalid) begin
       response<={!rend,rdata[32*lane+:32]};
       waiting<=0; ack<=1;
     end
   end
 end
endmodule
