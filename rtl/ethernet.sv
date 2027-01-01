// 100 Mbit/s full-duplex Ethernet, one TX buffer and four RX slots.
// The CPU owns a received slot until POP. Frame lengths exclude the FCS.
module mc_mac(input wire clk,rst,txclk,rxclk,
 input wire [3:0] nib,input wire valid,rxerr,output wire [3:0] out_nib,output logic te,
 input wire sel,wr,input wire [11:0] addr,input wire [31:0] wd,output logic [31:0] rd);
 function automatic [31:0] step(input [31:0] c,input [7:0] b);
   reg [31:0] v;
   v=c^{24'b0,b};
   for(integer i=0;i<8;i++) v=(v>>1)^({32{v[0]}}&32'hedb88320);
   step=v;
 endfunction
 function automatic [2:0] gray(input [2:0] v);
   gray=v^(v>>1);
 endfunction
 (* ASYNC_REG="TRUE" *) logic [2:0] tr=7,rr=7;
 always @(posedge txclk) tr<={tr[1:0],rst};
 always @(posedge rxclk) rr<={rr[1:0],rst};
 (* ram_style="block" *) logic [31:0] rxram[0:2047];
 (* ram_style="block" *) logic [31:0] txram[0:511];
 logic [2:0] head,tail,hgray,tgray;
 (* ASYNC_REG="TRUE" *) logic [2:0] h0,h1,t0,t1;
 logic [8:0] index;
 logic [31:0] rxword;
 logic req,ack;
 (* ASYNC_REG="TRUE" *) logic [1:0] rs,asyn;
 logic [10:0] length;
 wire busy=req!=asyn[1];
 wire empty=h1==tgray;
 wire full=hgray=={~t1[2:1],t1[0]};
 logic [1:0] errors;
 (* ASYNC_REG="TRUE" *) logic [1:0] e0,e1;
 always_comb begin
   rd={11'd0,e1,1'b0,busy,!empty,16'h4d45};
   if(addr==4) rd=rxword;
 end
 always @(posedge clk) begin
   rxword<=rxram[{tail[1:0],index}];
   if(sel && wr && addr[11] && !busy) txram[addr[10:2]]<=wd;
 end
 always @(posedge clk) begin
   h0<=hgray; h1<=h0; asyn<={asyn[0],ack}; e0<=errors; e1<=e0;
   if(rst) begin
     req<=0; tail<=0; tgray<=0; h0<=0; h1<=0; asyn<=0; index<=511;
   end else if(sel && wr) begin
     if(addr==0 && !busy && wd>=14 && wd<=1514) begin length<=wd[10:0];req<=!req; end
     if(addr==4 && !empty) begin tail<=tail+1'b1; tgray<=gray(tail+1'b1); index<=511; end
     if(addr==8) index<=wd[8:0];
   end
 end

 logic [7:0] txd;
 logic phase,half,low_err;
 logic [3:0] low;
 wire [7:0] rxd={nib,low};
 wire bad=rxerr || low_err;
 wire dv=valid;
 always @(posedge rxclk) begin
    if(rr[2] || !valid) half<=0;
    else begin half<=!half;low<=nib;low_err<=rxerr;end
 end
 assign out_nib=phase ? txd[3:0] : txd[7:4];
 logic inframe,discard;
 logic [10:0] count;
 logic [31:0] crc;
 logic [23:0] pack;
 wire publish=!dv && inframe && !discard && count>=64 && crc==32'hdebb20e3;
 // Final incomplete word consists only of FCS bytes.
 wire [10:0] write_slot={head[1:0],publish?9'd511:count[10:2]};
 wire [31:0] packet_word=publish ? ({21'd0,count}-32'd4) : {rxd,pack};
 always @(posedge rxclk) if(publish || (inframe && dv && half && !discard && count[1:0]==3))
   rxram[write_slot]<=packet_word;
 always @(posedge rxclk) begin
   t0<=tgray;t1<=t0;
   if(rr[2]) begin
     t0<=0;t1<=0;head<=0;hgray<=0;inframe<=0;errors<=0;discard<=0;
   end else if(!dv) begin
     if(publish) begin head<=head+1'b1;hgray<=gray(head+1'b1);end
     else if(inframe && !discard) errors[0]<=1;
     inframe<=0;
   end else if(!half) begin
   end else if(!inframe) begin
     if(rxd==8'hd5) begin
       inframe<=1;count<=0;crc<='1;discard<=full || bad;
       if(full) errors[1]<=1;
     end
   end else begin
     pack<={rxd,pack[23:8]};
     crc<=step(crc,rxd);
     if(bad || count>=1518) begin discard<=1; errors[0]<=1; end
     else count<=count+1'b1;
   end
 end

 localparam IDLE=0,PRE=1,DATA=2,FCS=3,GAP=4;
 logic [2:0] state;
 logic [10:0] n,total;
 logic [31:0] word_q,sum;
 wire [10:0] ahead=state==DATA ? n+1'b1 : 0;
 always @(posedge txclk) if(!phase) word_q<=txram[ahead[10:2]];
 wire [7:0] byte_out=n<total ? word_q[n[1:0]*8+:8] : 8'd0;
 always @(posedge txclk) begin
   rs<={rs[0],req};
   phase<=!phase;
   if(tr[2]) begin phase<=0;state<=IDLE;ack<=0;te<=0;txd<=0;rs<=0;n<=0;end
   else if(!phase) case(state)
    IDLE: if(rs[1]!=ack) begin total<=length;n<=0;state<=PRE;end
    PRE:begin
      te<=1;txd<=n==7 ? 8'hd5 : 8'h55;n<=n+1'b1;sum<='1;
      if(n==7) begin state<=DATA;n<=0;end
    end
    DATA:begin
      txd<=byte_out;sum<=step(sum,byte_out);n<=n+1'b1;
      if(n>=59 && n+1'b1>=total) begin state<=FCS;n<=0;end
    end
    FCS:begin
      txd<=~sum[7:0];sum<=sum>>8;n<=n+1'b1;
      if(n==3) begin state<=GAP;n<=0;end
    end
    default:begin
      te<=0;txd<=0;n<=n+1'b1;
      if(n==11) begin state<=IDLE;ack<=rs[1];end
    end
   endcase
 end
endmodule

`ifdef SYNTHESIS
module mc_lan(input wire clk,rst,fast,shifted,rxc,input wire [3:0] d,input wire ctl,
 output wire mdc,inout wire mdio,output wire txc,output wire [3:0] q,output wire en,output wire reset_n,
 input wire [45:0] bus,output wire [31:0] result);
 wire rxclk;
 BUFG rxbuf(.I(rxc),.O(rxclk));
 logic [20:0] hold=0;
 always @(posedge clk) if(rst) hold<=0; else if(!hold[20]) hold<=hold+1'b1;
 assign reset_n=hold[20];
 wire [7:0] rx;
 wire [3:0] tx;
 logic [2:0] management=0;
 always @(posedge clk) if(rst) management<=0;
 else if(bus[45] && bus[44] && bus[43:32]==12) management<=bus[2:0];
 assign mdc=management[0];
 assign mdio=management[1]?management[2]:1'bz;
 (* ASYNC_REG="TRUE" *) logic [1:0] md_in;
 always @(posedge clk) md_in<={md_in[0],mdio};
 wire [31:0] mac_data;
 assign result=bus[43:32]==12 ? {31'd0,md_in[1]} : mac_data;
 wire dv,fall,te;
 for(genvar k=0;k<4;k++) begin
   IDDR #(.DDR_CLK_EDGE("SAME_EDGE_PIPELINED")) din(.C(rxclk),.D(d[k]),.CE(1'b1),.R(1'b0),.S(1'b0),.Q1(rx[k]),.Q2(rx[k+4]));
   ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) dout(.C(fast),.D1(tx[k]),.D2(tx[k]),.CE(1'b1),.R(1'b0),.S(1'b0),.Q(q[k]));
 end
 IDDR #(.DDR_CLK_EDGE("SAME_EDGE_PIPELINED")) valid(.C(rxclk),.D(ctl),.CE(1'b1),.R(1'b0),.S(1'b0),.Q1(dv),.Q2(fall));
 ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) control(.C(fast),.D1(te),.D2(te),.CE(1'b1),.R(1'b0),.S(1'b0),.Q(en));
 ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) forward_clk(.C(shifted),.D1(1'b1),.D2(1'b0),.CE(1'b1),.R(1'b0),.S(1'b0),.Q(txc));
 mc_mac mac(clk,rst,fast,rxclk,rx[3:0],dv,dv^fall,tx,te,bus[45],bus[44],bus[43:32],bus[31:0],mac_data);
endmodule
`endif
