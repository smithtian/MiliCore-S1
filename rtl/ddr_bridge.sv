// One outstanding CPU word. Source holds payload until the round trip
// completes. Four-phase level handshake tolerates either clock ratio.
module ddr_bridge(
 input wire clk,cold_reset,valid,input wire [63:0] payload,
 output wire online,done,failed,output wire [31:0] result,
 input wire ui,rst,calibrated,
 output logic [27:0] line_addr,output logic [127:0] wdata,
 output logic [15:0] wstrb,output logic awvalid,wvalid,arvalid,
 input wire awready,wready,arready,output wire bready,rready,
 input wire bvalid,rvalid,rlast,input wire [1:0] bresp,rresp,
 input wire [127:0] rdata);
 (* ASYNC_REG="TRUE" *) logic [1:0] req_sync,ack_sync,cal_sync;
 logic request,ack;
 logic [63:0] held;
 logic [32:0] response;
 logic [1:0] lane;
 logic active,write;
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
 assign bready=active && write && !awvalid && !wvalid;
 assign rready=active && !write && !arvalid;
 always_ff @(posedge ui) begin
   if(rst) begin
     req_sync<=0; ack<=0; active<=0;
     awvalid<=0; wvalid<=0; arvalid<=0;
   end else begin
     req_sync<={req_sync[0],request};
     if(!req_sync[1]) ack<=0;
     if(req_sync[1] && !ack && !active && calibrated) begin
       // {byte enables, store data, byte address}. Align AXI to 16 bytes.
       line_addr<={held[27:4],4'b0};
       lane<=held[3:2];
       wdata<={4{held[59:28]}};
       wstrb<={12'b0,held[63:60]} << {held[3:2],2'b00};
       write<=|held[63:60];
       awvalid<=|held[63:60]; wvalid<=|held[63:60];
       arvalid<=!(|held[63:60]); active<=1;
     end
     if(awvalid && awready) awvalid<=0;
     if(wvalid && wready) wvalid<=0;
     if(arvalid && arready) arvalid<=0;
     if(bvalid && bready) begin
       response<={|bresp,32'b0}; active<=0; ack<=1;
     end
     if(rvalid && rready) begin
       response<={(!rlast || |rresp),rdata[32*lane+:32]};
       active<=0; ack<=1;
     end
   end
 end
endmodule
