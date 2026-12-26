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

module soc #(parameter IMAGE="demo.hex")(
 input logic clk, reset, pause_bus, output logic [3:0] leds);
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
   end else begin
     busy<=accept;
     if(accept) begin
       owner<=sel; last<=sel; err<=0; reply<=0; from_ram<=shared_hit;
       if(!shared_hit) case(address)
         32'h20000000:begin reply<={28'b0,leds}; if(mask[0]) leds<=leds|data[3:0]; end
         32'h20000004:if(mask[0]) leds<=leds & ~data[3:0];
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
     ready[h],fault[h],done ? dq : (from_ram ? shared_q : reply));
 end
endmodule

module board(input wire I_sysclk,I_rstn, output wire [3:0] O_led);
 (* ASYNC_REG="TRUE" *) logic [2:0] sync=3'b111;
 always_ff @(posedge I_sysclk) sync<={sync[1:0],!I_rstn};
 soc dut(I_sysclk,sync[2],1'b0,O_led);
endmodule
