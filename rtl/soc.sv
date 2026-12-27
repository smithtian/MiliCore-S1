module local_ram #(parameter IMAGE="demo.hex")(
 input logic clk,fetch,en, input logic [12:0] ia,da,
 input logic [3:0] be, input logic [31:0] wd, output logic [31:0] iq,dq);
 (* ram_style="block" *) logic [31:0] ram[0:8191];
 initial $readmemh(IMAGE,ram);
 always @(posedge clk) if(fetch) iq<=ram[ia];
 always @(posedge clk) if(en) begin
   dq<=ram[da];
   for(integer k=0;k<4;k=k+1) if(be[k]) ram[da][8*k+:8]<=wd[8*k+:8];
 end
endmodule

`include "flash.svh"
module soc #(parameter IMAGE="demo.hex", parameter integer DIV=651)(
 input logic clk, cold_reset, pause_bus, output logic [3:0] leds,
 input wire rx, output wire tx,input wire [31:0] pins,
 output wire [31:0] drive,enable, inout wire [3:0] flash_dq, output wire flash_cs,flash_clk,
 output wire [64:0] ddr_req,input wire [34:0] ddr_rsp);
 wire trip;
 wire reset=cold_reset || trip;
 logic watchdog_boot;
 always_ff @(posedge clk)
   if(cold_reset) watchdog_boot<=0;
   else if(trip) watchdog_boot<=1;
 localparam N=4;
 wire [N-1:0] req,ext,ready,fault;
 wire [31:0] addr[0:N-1],wd[0:N-1];
 wire [3:0] be[0:N-1];
 wire [5:0] atomic_op[0:N-1];
 logic busy,err;
 logic [1:0] owner,last,sel,grant;
 logic [N-1:0] pending;
 logic [31:0] reply;
 // Rotate from last+1, then register the selected master. Each core holds
 // its entire request until its private response register has been filled.
 always_comb begin
   grant=last;
   for(integer i=N-1;i>=1;i=i-1)
     if(ext[(last+i)%N]) grant=last+i;
 end
 logic modifying,selected;
 logic ddr_wait,ddr_timeout;
 logic [19:0] ddr_age;
 logic [63:0] ddr_payload;
 assign ddr_req={ddr_wait,ddr_payload};
 wire choose=!ddr_wait && !busy && !modifying && !selected && |ext && !pause_bus && !reset;
 wire accept=selected && !reset;
 always_ff @(posedge clk) begin
   selected<=choose;
   if(choose) sel<=grant;
 end
 wire [31:0] address=addr[sel], data=wd[sel];
 wire [3:0] mask=be[sel];
 wire ddr_hit=address[31:28]==4'h4;
 wire ddr_ok=ddr_rsp[34] && !ddr_timeout;
 wire shared_hit=address[31:15]==17'h2000;
 logic [63:0] mtime,cmp[0:N-1];
 wire [N-1:0] timer_irq;
 wire [3:0] meip;
 wire [31:0] io_result;
 wire flash_busy;
 wire [7:0] flash_rx;
 wire flash_sel=address==32'h20004610;
 flash_port nor_port(clk,reset,accept && flash_sel && &mask && !flash_busy,
   data[10:0],flash_dq,flash_cs,flash_clk,flash_busy,flash_rx);
 wire io_error;
 wire console=address[31:3]==29'h4000200;
 wire io_region=address[31:12]==20'h20004 || console;
 wire [11:0] offset=console ? {9'h020,address[2:0]} : address[11:0];
 peripherals #(.DIV(DIV)) io(clk,reset,accept && io_region,offset,mask,data,
    io_result,io_error,rx,tx,pins,drive,enable,meip,trip);
 (* ram_style="block" *) logic [31:0] shared_mem[0:8191];
 logic [31:0] shared_q;
 logic from_ram;
 // A reservation covers exactly one word. No second grant can intervene
 // between an AMO read and its registered writeback.
 wire [5:0] kind=atomic_op[sel];
 wire lr=kind==6'h22, sc=kind==6'h23;
 wire rmw=kind[5] && !lr && !sc;
 logic [N-1:0] reserved;
 logic [12:0] tag[0:N-1],rmw_addr;
 wire [12:0] word_index=address[14:2];
 wire sc_ok=reserved[sel] && tag[sel]==word_index;
 logic [4:0] operation;
 logic [31:0] operand,modified;
 always_comb case(operation)
   0:modified=shared_q+operand;
   4:modified=shared_q^operand;
   8:modified=shared_q|operand;
   12:modified=shared_q&operand;
   16:modified=$signed(shared_q)<$signed(operand) ? shared_q : operand;
   20:modified=$signed(shared_q)>$signed(operand) ? shared_q : operand;
   24:modified=shared_q<operand ? shared_q : operand;
   28:modified=shared_q>operand ? shared_q : operand;
   default:modified=operand;
 endcase
 wire [3:0] lanes=modifying ? 4'hf :
   (accept && shared_hit && !rmw && (!sc || sc_ok) ? mask : 4'h0);
 wire [31:0] payload=modifying ? modified : data;
 wire [12:0] dest=modifying ? rmw_addr : word_index;
 always @(posedge clk) begin
   if(accept && shared_hit) shared_q<=shared_mem[word_index];
   for(integer j=0;j<4;j=j+1)
     if(lanes[j] && !reset) shared_mem[dest][8*j+:8]<=payload[8*j+:8];
 end
 always_ff @(posedge clk) begin
   if(reset) begin reserved<=0; modifying<=0; end
   else begin
     modifying<=accept && shared_hit && rmw;
     if(accept && shared_hit) begin
       operation<=kind[4:0]; operand<=data; rmw_addr<=word_index;
       if(lr) begin reserved[sel]<=1; tag[sel]<=word_index; end
       if(sc) reserved[sel]<=0;
       if((|mask) && (!sc || sc_ok))
         for(integer k=0;k<N;k=k+1)
           if(tag[k]==word_index) reserved[k]<=0;
     end
   end
 end
 always_ff @(posedge clk) begin
   if(reset) begin
     ddr_wait<=0; ddr_age<=0; ddr_timeout<=0;
     busy<=0; last<=N-1; pending<=0; leds<=0; err<=0; owner<=0;
     mtime<=0;
     for(integer k=0;k<N;k=k+1) cmp[k]<='1;
   end else begin
     mtime<=mtime+1;
     busy<=modifying || (accept && !(shared_hit && rmw));
     if(ddr_wait) begin
       ddr_age<=ddr_age+1;
       if(ddr_rsp[33] || &ddr_age) begin
         ddr_wait<=0; busy<=1; reply<=ddr_rsp[31:0];
         err<=ddr_rsp[32] || !ddr_rsp[33];
         if(!ddr_rsp[33]) ddr_timeout<=1;
       end
     end
     if(accept) begin
       owner<=sel; last<=sel; err<=0; reply<=0; from_ram<=shared_hit;
       if(shared_hit && sc) begin from_ram<=0; reply<={31'b0,!sc_ok}; end
       if(ddr_hit) begin
         if(ddr_ok) begin
           busy<=0; ddr_wait<=1; ddr_age<=0;
           ddr_payload<={mask,data,address[27:0]};
         end else err<=1;
       end else if(io_region) begin
         reply<=io_result; err<=io_error;
         if(offset==12'h620) begin
           reply<={30'b0,ddr_timeout,ddr_ok}; err<=|mask;
         end
         if(flash_sel) begin
           reply<={23'b0,flash_busy,flash_rx};
           err<=(|mask) && (flash_busy || !(&mask));
         end
         if(offset==12'h608) begin reply<={31'b0,watchdog_boot}; err<=0; end
       end else if(!shared_hit) case(address)
         32'h20000000:begin reply<={28'b0,leds}; if(mask[0]) leds<=leds|data[3:0]; end
         32'h20000004:if(mask[0]) leds<=leds & ~data[3:0];
         32'h20003000:reply<=mtime[31:0];
         32'h20003004:reply<=mtime[63:32];
         32'h20002000:begin reply<={28'b0,pending}; if(mask[0]) pending<=pending|data[3:0]; end
         32'h20002004:if(mask[0]) pending<=pending & ~data[3:0];
         default:begin
           err<=1;
           for(integer k=0;k<N;k=k+1) begin
             if(address==32'h20003008+8*k) begin
               err<=0; reply<=cmp[k][31:0]; if(&mask) cmp[k][31:0]<=data;
             end
             if(address==32'h2000300c+8*k) begin
               err<=0; reply<=cmp[k][63:32]; if(&mask) cmp[k][63:32]<=data;
             end
           end
         end
       endcase
     end
   end
 end
 for(genvar h=0;h<N;h=h+1) begin: hart
   assign timer_irq[h]=mtime>=cmp[h];
   wire [31:0] pc,iq,dq;
   wire fetch;
   logic done,valid_q,error_q;
   logic [31:0] response;
   assign ext[h]=req[h] && !valid_q && addr[h]>=32768;
   wire en=req[h] && !valid_q && !ext[h] && !done && !reset;
   // A local store completes at the BRAM write edge; it has no read response.
   wire local_store=en && |be[h];
   always_ff @(posedge clk) done<=en && !(|be[h]);
   always_ff @(posedge clk) begin
     valid_q<=!reset && (done || (busy && owner==h));
     error_q<=!done && err;
     response<=done ? dq : (from_ram ? shared_q : reply);
   end
   assign ready[h]=valid_q || local_store;
   assign fault[h]=valid_q && error_q;
   local_ram #(.IMAGE(IMAGE)) ram(clk,fetch,en,pc[14:2],addr[h][14:2],be[h],wd[h],iq,dq);
   rv32_core #(.HART(h)) cpu(clk,reset,fetch,pc,iq,req[h],addr[h],wd[h],be[h],
     ready[h],fault[h],response,pending[h],timer_irq[h],meip[h],atomic_op[h]);
 end
endmodule

module board(input wire I_sysclk,I_rstn, input wire uart_rx, output wire uart_tx,
             output wire [3:0] O_led,inout wire [31:0] fep,
             inout wire [3:0] flash_dq, output wire flash_cs,
             output wire [13:0] ddr3_addr, output wire [2:0] ddr3_ba,
             output wire ddr3_cas_n,ddr3_ras_n,ddr3_we_n,ddr3_reset_n,
             output wire [0:0] ddr3_ck_p,ddr3_ck_n,ddr3_cke,ddr3_cs_n,ddr3_odt,
             output wire [1:0] ddr3_dm, inout wire [15:0] ddr3_dq,
             inout wire [1:0] ddr3_dqs_p,ddr3_dqs_n);
 wire [64:0] ddr_req;
 wire [34:0] ddr_rsp;
 (* ASYNC_REG="TRUE" *) logic [2:0] sync=3'b111;
 wire flash_clk;
 wire [31:0] drive,enable;
 for(genvar k=0;k<32;k=k+1)
   assign fep[k]=enable[k] ? drive[k] : 1'bz;
 wire clk,locked;
`ifdef SYNTHESIS
 STARTUPE2 startup(.CFGCLK(),.CFGMCLK(),.EOS(),.PREQ(),.CLK(1'b0),.GSR(1'b0),
   .GTS(1'b0),.KEYCLEARB(1'b1),.PACK(1'b0),.USRCCLKO(flash_clk),
   .USRCCLKTS(1'b0),.USRDONEO(1'b1),.USRDONETS(1'b1));
 wire raw,fb,feedback,raw200,ref200,sys50;
 // MIG occupies the clock manager beside V4. Route 50 MHz globally.
 BUFG input_buf(.I(I_sysclk),.O(sys50));
 MMCME2_BASE #(.CLKIN1_PERIOD(20.0),.CLKFBOUT_MULT_F(24.0),.CLKOUT0_DIVIDE_F(16.0),.CLKOUT1_DIVIDE(6))
   pll(.CLKIN1(sys50),.CLKFBIN(feedback),.CLKFBOUT(fb),.CLKOUT0(raw),.CLKOUT1(raw200),
       .LOCKED(locked),.PWRDWN(1'b0),.RST(1'b0));
 BUFG loop_buf(.I(fb),.O(feedback));
 BUFG sys_buf(.I(raw),.O(clk));
 BUFG ref_buf(.I(raw200),.O(ref200));
 wire ui,rst,calibrated;
 wire [27:0] line_addr;
 wire [127:0] wdata,rdata;
 wire [15:0] wstrb;
 wire [1:0] bresp,rresp;
 wire awvalid,wvalid,arvalid,awready,wready,arready,bready,rready,bvalid,rvalid,rlast;
 ddr_bridge bridge(clk,sync[2],ddr_req[64],ddr_req[63:0],
   ddr_rsp[34],ddr_rsp[33],ddr_rsp[32],ddr_rsp[31:0],
   ui,rst,calibrated,line_addr,wdata,wstrb,awvalid,wvalid,arvalid,
   awready,wready,arready,bready,rready,bvalid,rvalid,rlast,bresp,rresp,rdata);
 ddr_mig memory(
   .ddr3_addr(ddr3_addr),.ddr3_ba(ddr3_ba),.ddr3_cas_n(ddr3_cas_n),
   .ddr3_ras_n(ddr3_ras_n),.ddr3_we_n(ddr3_we_n),.ddr3_reset_n(ddr3_reset_n),
   .ddr3_ck_p(ddr3_ck_p),.ddr3_ck_n(ddr3_ck_n),.ddr3_cke(ddr3_cke),
   .ddr3_cs_n(ddr3_cs_n),.ddr3_odt(ddr3_odt),.ddr3_dm(ddr3_dm),
   .ddr3_dq(ddr3_dq),.ddr3_dqs_p(ddr3_dqs_p),.ddr3_dqs_n(ddr3_dqs_n),
   .sys_clk_i(ref200),.sys_rst(locked && I_rstn),.ui_clk(ui),
   .ui_clk_sync_rst(rst),.aresetn(!rst),.init_calib_complete(calibrated),
   .app_sr_req(1'b0),.app_ref_req(1'b0),.app_zq_req(1'b0),
   .s_axi_awaddr(line_addr),.s_axi_awid(3'b0),.s_axi_awlen(8'b0),
   .s_axi_awsize(3'd4),.s_axi_awburst(2'b01),.s_axi_awlock(1'b0),
   .s_axi_awcache(4'b0),.s_axi_awprot(3'b0),.s_axi_awqos(4'b0),
   .s_axi_awvalid(awvalid),.s_axi_awready(awready),
   .s_axi_wdata(wdata),.s_axi_wstrb(wstrb),.s_axi_wlast(1'b1),
   .s_axi_wvalid(wvalid),.s_axi_wready(wready),.s_axi_bready(bready),
   .s_axi_bvalid(bvalid),.s_axi_bresp(bresp),
   .s_axi_araddr(line_addr),.s_axi_arid(3'b0),.s_axi_arlen(8'b0),
   .s_axi_arsize(3'd4),.s_axi_arburst(2'b01),.s_axi_arlock(1'b0),
   .s_axi_arcache(4'b0),.s_axi_arprot(3'b0),.s_axi_arqos(4'b0),
   .s_axi_arvalid(arvalid),.s_axi_arready(arready),.s_axi_rready(rready),
   .s_axi_rvalid(rvalid),.s_axi_rlast(rlast),.s_axi_rresp(rresp),.s_axi_rdata(rdata));
`else
 assign clk=I_sysclk; // drive board-level RTL simulations with the internal clock
 assign locked=1'b1;
 assign ddr_rsp=0;
`endif
 always_ff @(posedge clk) sync<={sync[1:0],!I_rstn || !locked};
 soc #(.DIV(651)) dut(clk,sync[2],1'b0,O_led,uart_rx,uart_tx,fep,drive,enable,flash_dq,flash_cs,flash_clk,ddr_req,ddr_rsp);
endmodule
// Single-byte receiver. Reading DATA clears sticky errors. Keep the oldest
// unread byte on overrun. A simultaneous read and arrival takes the new byte.
module uart8n1 #(parameter integer DIV=434)(
 input wire clk,reset,rx, output wire tx,
 input wire push, input wire [7:0] din, output wire busy,
 input wire pop, output logic [7:0] dout, output logic valid,overrun,frame_err);
 localparam W=$clog2(DIV);
 logic [W-1:0] tc,rc;
 logic [3:0] left,phase;
 logic [9:0] frame;
 logic [7:0] sample;
 (* ASYNC_REG="TRUE" *) logic [1:0] sync_rx;
 assign busy=left!=0;
 assign tx=frame[0];
 always_ff @(posedge clk) begin
   if(reset) begin
     left<=0; tc<=0; frame<='1;
     phase<=0; rc<=0; sync_rx<=3; valid<=0; overrun<=0; frame_err<=0; dout<=0;
   end else begin
     if(!busy) begin
       if(push) begin frame<={1'b1,din,1'b0}; left<=10; tc<=DIV-1; end
     end else if(tc==0) begin
       tc<=DIV-1; left<=left-1; frame<={1'b1,frame[9:1]};
     end else tc<=tc-1;
     sync_rx<={sync_rx[0],rx};
     if(pop) begin valid<=0; overrun<=0; frame_err<=0; end
     if(phase==0) begin
       if(!sync_rx[1]) begin phase<=1; rc<=DIV/2-1; end
     end else if(rc!=0) rc<=rc-1;
     else begin
       rc<=DIV-1;
       if(phase==1) phase<=sync_rx[1] ? 0 : 2;
       else if(phase<10) begin
         sample<={sync_rx[1],sample[7:1]}; phase<=phase+1;
       end else begin
         phase<=0;
         if(!sync_rx[1]) frame_err<=1;
         else if(valid && !pop) overrun<=1;
         else begin dout<=sample; valid<=1; end
       end
     end
   end
 end
endmodule

`include "peripherals.svh"
