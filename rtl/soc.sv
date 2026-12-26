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

module soc #(parameter IMAGE="demo.hex", parameter integer DIV=434)(
 input logic clk, reset, pause_bus, output logic [3:0] leds,
 input wire rx, output wire tx);
 wire [1:0] req,ext,ready,fault;
 wire [31:0] addr[0:1],wd[0:1];
 wire [3:0] be[0:1];
 logic busy,owner,last,err;
 logic [1:0] pending;
 logic [31:0] reply;
 wire sel=ext[1] && (!ext[0] || !last);
 wire accept=!busy && |ext && !pause_bus && !reset;
 wire [31:0] address=addr[sel], data=wd[sel];
 wire [3:0] mask=be[sel];
 wire shared_hit=address[31:15]==17'h2000;
 logic [63:0] mtime,cmp0,cmp1;
 wire [1:0] timer_irq={mtime>=cmp1,mtime>=cmp0};
 wire [7:0] rxbyte;
 wire rxvalid,txbusy,overrun,frame_err;
 wire uart_data=accept && address==32'h20001000;
 uart8n1 #(.DIV(DIV)) uart(clk,reset,rx,tx,
   uart_data && mask[0],data[7:0],txbusy,
   uart_data && !(|mask),rxbyte,rxvalid,overrun,frame_err);
 (* ram_style="block" *) logic [31:0] shared_mem[0:8191];
 logic [31:0] shared_q;
 logic from_ram;
 always @(posedge clk) if(accept && shared_hit) begin
   shared_q<=shared_mem[address[14:2]];
   for(integer j=0;j<4;j=j+1)
     if(mask[j]) shared_mem[address[14:2]][8*j+:8]<=data[8*j+:8];
 end
 always_ff @(posedge clk) begin
   if(reset) begin
     busy<=0; last<=1; pending<=0; leds<=0; err<=0; owner<=0;
     mtime<=0; cmp0<='1; cmp1<='1;
   end else begin
     mtime<=mtime+1;
     busy<=accept;
     if(accept) begin
       owner<=sel; last<=sel; err<=0; reply<=0; from_ram<=shared_hit;
       if(!shared_hit) case(address)
         32'h20000000:begin reply<={28'b0,leds}; if(mask[0]) leds<=leds|data[3:0]; end
         32'h20000004:if(mask[0]) leds<=leds & ~data[3:0];
         32'h20001000:begin
           reply<={24'b0,rxbyte};
           if(mask[0] && txbusy) err<=1;
         end
         32'h20001004:reply<={28'b0,frame_err,overrun,rxvalid,!txbusy};
         32'h20003000:reply<=mtime[31:0];
         32'h20003004:reply<=mtime[63:32];
         32'h20003008:begin reply<=cmp0[31:0]; if(&mask) cmp0[31:0]<=data; end
         32'h2000300c:begin reply<=cmp0[63:32]; if(&mask) cmp0[63:32]<=data; end
         32'h20003010:begin reply<=cmp1[31:0]; if(&mask) cmp1[31:0]<=data; end
         32'h20003014:begin reply<=cmp1[63:32]; if(&mask) cmp1[63:32]<=data; end
         32'h20002000:begin reply<={30'b0,pending}; if(mask[0]) pending<=pending|data[1:0]; end
         32'h20002004:if(mask[0]) pending<=pending & ~data[1:0];
         default:err<=1;
       endcase
     end
   end
 end
 for(genvar h=0;h<2;h=h+1) begin: hart
   wire [31:0] pc,iq,dq;
   wire fetch;
   logic done;
   assign ext[h]=req[h] && addr[h]>=32768;
   wire en=req[h] && !ext[h] && !done && !reset;
   always_ff @(posedge clk) done<=en;
   assign ready[h]=done || (busy && owner==h);
   assign fault[h]=!done && err;
   local_ram #(.IMAGE(IMAGE)) ram(clk,fetch,en,pc[14:2],addr[h][14:2],be[h],wd[h],iq,dq);
   rv32_core #(.HART(h)) cpu(clk,reset,fetch,pc,iq,req[h],addr[h],wd[h],be[h],
     ready[h],fault[h],done ? dq : (from_ram ? shared_q : reply),pending[h],timer_irq[h]);
 end
endmodule

module board(input wire I_sysclk,I_rstn, input wire uart_rx, output wire uart_tx,
             output wire [3:0] O_led);
 (* ASYNC_REG="TRUE" *) logic [2:0] sync=3'b111;
 always_ff @(posedge I_sysclk) sync<={sync[1:0],!I_rstn};
 soc dut(I_sysclk,sync[2],1'b0,O_led,uart_rx,uart_tx);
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
