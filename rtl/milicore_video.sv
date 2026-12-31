// MiliCore-S1 video: 640x480 RGB565, DVI compatible over HDMI.
// A complete 80-beat line owns the read channel. The CPU has one
// outstanding read. Never interleave the two untagged response streams.
module mc_video(
 input wire ui,rst,calibrated,pix,prst,input wire [1:0] mode,
 output wire [3:0] status,
 input wire [27:0] cpu_addr,input wire [2:0] cpu_cmd,input wire cpu_en,
 output wire cpu_ready,cpu_valid,
 output wire [27:0] mem_addr,output wire [2:0] mem_cmd,output wire mem_en,
 input wire ready,valid,last,input wire [127:0] data,
 output logic [15:0] rgb,output logic de,hs,vs);
 logic [9:0] x,y;
 logic [1:0] front;
 logic request,ack,loading,cpu_read,failed,broken,frame;
 logic [8:0] row;
 logic page;
 logic [6:0] issued,received;
 logic [15:0] beat;
 logic bank,source;
 (* ASYNC_REG="TRUE" *) logic [1:0] req_sync,ack_sync,err_sync;
 (* ASYNC_REG="TRUE" *) logic [1:0] mode_meta,mode_sync;
 (* ASYNC_REG="TRUE" *) logic [9:0] line_meta,line_sync;
 (* ram_style="block" *) logic [127:0] lines[0:255];
 wire [8:0] line_y=line_sync[8:0];
 wire start=req_sync[1]!=ack && calibrated && !loading && !cpu_read && !cpu_en;
 assign cpu_ready=ready && !loading;
 assign cpu_valid=valid && cpu_read;
 assign mem_en=loading ? issued<80 : cpu_en;
 assign mem_cmd=loading ? 3'b001 : cpu_cmd;
 // Byte bases 0x4fc00000 and 0x4fd00000. MIG addresses are 16-bit words.
 assign mem_addr=loading ? {1'b0,7'h7e,source,beat,3'b000} : cpu_addr;
 always_ff @(posedge ui) begin
   req_sync<={req_sync[0],request};
   line_meta<={page,row}; line_sync<=line_meta;
   if(rst) begin
     req_sync<=0; ack<=0; loading<=0; cpu_read<=0; failed<=0;
     issued<=0; received<=0;
   end else begin
     if(cpu_en && cpu_ready && cpu_cmd==1) cpu_read<=1;
     if(cpu_valid) cpu_read<=0;
     if(start) begin
       loading<=1; issued<=0; received<=0;
       bank<=line_y[0]; source<=line_sync[9];
       beat<={1'b0,line_y,6'b0}+{3'b0,line_y,4'b0};
       failed<=0;
     end
     if(loading && mem_en && ready) begin issued<=issued+1; beat<=beat+1; end
     if(loading && valid) begin
       received<=received+1;
       if(!last) failed<=1;
       if(received==79) begin loading<=0; ack<=req_sync[1]; end
     end
   end
 end
 always @(posedge ui) if(loading && valid) lines[{bank,received}]<=data;

 // Source holds row/page through acknowledgement. Publish request one
 // pixel later so the line metadata settles before its synchronized toggle.
 logic post,missing;
 wire idle=ack_sync[1]==request && !post;
 assign status={frame,broken,front};
 always_ff @(posedge pix) begin
   mode_meta<=mode; mode_sync<=mode_meta;
   ack_sync<={ack_sync[0],ack}; err_sync<={err_sync[0],failed};
   post<=0;
   if(prst) begin
     x<=0; y<=0; frame<=0; request<=0; front<=0; broken<=0;
     missing<=0; ack_sync<=0; err_sync<=0;
   end else begin
     if(post) request<=~request;
     if(x==799) begin
       x<=0;
       y<=y==524 ? 0 : y+1;
       if(y==490) begin
         front<=mode_sync;
         frame<=~frame;
         broken<=0;
       end
       if(y==524 || y<479) begin
         missing<=!idle || err_sync[1] || (y!=524 && missing);
         if(front[1] && (!idle || err_sync[1])) broken<=1;
       end
     end else x<=x+1;
     if(x==1 && front[1] && idle && (y==524 || (y<479 && !missing))) begin
       row<=y==524 ? 0 : y[8:0]+1;
       page<=front[0]; post<=1;
     end
   end
 end
 logic [127:0] group_q;
 logic [9:0] sx,sy;
 logic [1:0] sm;
 logic bad;
 always @(posedge pix) group_q<=lines[{y[0],x[9:3]}];
 function automatic [15:0] bars(input [9:0] pos);
   if(pos<80) bars=16'hffff;
   else if(pos<160) bars=16'hffe0;
   else if(pos<240) bars=16'h07ff;
   else if(pos<320) bars=16'h07e0;
   else if(pos<400) bars=16'hf81f;
   else if(pos<480) bars=16'hf800;
   else if(pos<560) bars=16'h001f;
   else bars=0;
 endfunction
 always_ff @(posedge pix) begin
   sx<=x; sy<=y; sm<=front; bad<=missing;
   de<=sx<640 && sy<480;
   hs<=!(sx>=656 && sx<752);
   vs<=!(sy>=490 && sy<492);
   rgb<=sm[1] ? (bad ? 16'hf800 : group_q[16*sx[2:0]+:16]) : bars(sx);
 end
endmodule

// TMDS transition minimization and running disparity, LSB first.
module mc_tmds(input wire clk,rst,de,input wire [1:0] control,input wire [7:0] d,
 output logic [9:0] symbol);
 function automatic [3:0] ones(input [7:0] v);
   ones=0;
   for(integer i=0;i<8;i++) ones=ones+v[i];
 endfunction
 wire invert=ones(d)>4 || (ones(d)==4 && !d[0]);
 wire [8:0] q;
 assign q[0]=d[0]; assign q[8]=!invert;
 for(genvar k=1;k<8;k++) assign q[k]=q[k-1]^d[k]^invert;
 logic signed [5:0] disparity;
 wire signed [5:0] delta=$signed({1'b0,ones(q[7:0]),1'b0})-6'sd8;
 always_ff @(posedge clk) begin
   if(rst || !de) begin
     disparity<=0;
     case(control)
       0:symbol<=10'b1101010100;
       1:symbol<=10'b0010101011;
       2:symbol<=10'b0101010100;
       3:symbol<=10'b1010101011;
     endcase
   end else if(disparity==0 || delta==0) begin
     symbol<={~q[8],q[8],q[8] ? q[7:0] : ~q[7:0]};
     disparity<=q[8] ? disparity+delta : disparity-delta;
   end else if(disparity[5]==delta[5]) begin
     symbol<={1'b1,q[8],~q[7:0]};
     disparity<=disparity-delta+(q[8] ? 6'sd2 : 6'sd0);
   end else begin
     symbol<={1'b0,q};
     disparity<=disparity+delta-(q[8] ? 6'sd0 : 6'sd2);
   end
 end
endmodule

`ifdef SYNTHESIS
module mc_lane(input wire pix,fast,rst,input wire [9:0] bits,output wire p,n);
 wire a,b,serial;
 OSERDESE2 #(.DATA_RATE_OQ("DDR"),.DATA_WIDTH(10),.TRISTATE_WIDTH(1),.DATA_RATE_TQ("BUF"),.SERDES_MODE("SLAVE")) tail(
  .CLK(fast),.CLKDIV(pix),.RST(rst),.OCE(1'b1),.D1(1'b0),.D2(1'b0),.D3(bits[8]),.D4(bits[9]),
  .D5(1'b0),.D6(1'b0),.D7(1'b0),.D8(1'b0),.SHIFTIN1(1'b0),.SHIFTIN2(1'b0),
  .SHIFTOUT1(a),.SHIFTOUT2(b),.TCE(1'b0),.T1(1'b0),.T2(1'b0),.T3(1'b0),.T4(1'b0),.TBYTEIN(1'b0));
 OSERDESE2 #(.DATA_RATE_OQ("DDR"),.DATA_WIDTH(10),.TRISTATE_WIDTH(1),.DATA_RATE_TQ("BUF"),.SERDES_MODE("MASTER")) head(
  .CLK(fast),.CLKDIV(pix),.RST(rst),.OCE(1'b1),.D1(bits[0]),.D2(bits[1]),.D3(bits[2]),.D4(bits[3]),
  .D5(bits[4]),.D6(bits[5]),.D7(bits[6]),.D8(bits[7]),.SHIFTIN1(a),.SHIFTIN2(b),
  .OQ(serial),.TCE(1'b0),.T1(1'b0),.T2(1'b0),.T3(1'b0),.T4(1'b0),.TBYTEIN(1'b0));
 OBUFDS driver(.I(serial),.O(p),.OB(n));
endmodule
`endif
