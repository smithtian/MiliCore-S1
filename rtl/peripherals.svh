// v0.6: buffered console and expansion peripherals, all synchronous to clk.
module fifo16(input wire clk,rst,put,get,input wire [7:0] din,
              output wire [7:0] dout, output logic [4:0] count);
 logic [7:0] mem[0:15];
 logic [3:0] r,w;
 wire push=put && count<16, pop=get && count!=0;
 assign dout=mem[r];
 always_ff @(posedge clk) begin
   if(rst) begin r<=0; w<=0; count<=0; end
   else begin
     if(push) begin mem[w]<=din; w<=w+1; end
     if(pop) r<=r+1;
     count<=count+push-pop;
   end
 end
endmodule

module serial_fifo #(parameter DIV=651)(
 input wire clk,rst,rx,output wire tx,input wire wr,rd,
 input wire [7:0] data, output wire [7:0] received,output wire [31:0] status,
 output wire event_rx);
 wire [7:0] txbyte,rxbyte;
 wire [4:0] nt,nr;
 wire busy,valid,over,framing;
 logic drop,bad;
 wire take=nt!=0 && !busy;
 fifo16 tf(clk,rst,wr,take,data,txbyte,nt);
 fifo16 rf(clk,rst,valid,rd,rxbyte,received,nr);
 uart8n1 #(.DIV(DIV)) phy(clk,rst,rx,tx,take,txbyte,busy,1'b1,rxbyte,valid,over,framing);
 always_ff @(posedge clk) begin
   if(rst) begin drop<=0; bad<=0; end
   else begin
     drop<=(drop && !rd) || over || (valid && nr==16);
     bad<=(bad && !rd) || framing;
   end
 end
 assign event_rx=valid || framing;
 assign status={11'b0,nt,3'b0,nr,3'b0,busy || (nt!=0),bad,drop,nr!=0,nt<16};
endmodule

// SPI mode 0, MSB first, clock = clk/32. Bit 8 holds chip select between bytes.
module spi_byte(input wire clk,rst,go,input wire [8:0] cmd,input wire miso,
                output logic cs,sck,output wire mosi,output logic busy,done,
                output logic [7:0] received);
 logic [7:0] sh;
 logic [3:0] div;
 logic [2:0] n;
 logic hold_cs;
 assign mosi=sh[7];
 always_ff @(posedge clk) begin
   done<=0;
   if(rst) begin cs<=1; sck<=0; busy<=0; received<=0; sh<=0; end
   else if(!busy) begin
     if(go) begin busy<=1; cs<=0; hold_cs<=cmd[8]; sh<=cmd[7:0]; n<=7; div<=15; end
   end else if(div!=0) div<=div-1;
   else begin
     div<=15; sck<=!sck;
     if(!sck) received<={received[6:0],miso};
     else begin
       sh<={sh[6:0],1'b0}; n<=n-1;
       if(n==0) begin busy<=0; done<=1; cs<=!hold_cs; end
     end
   end
 end
endmodule

// Open-drain I2C byte master. Commands [11:8] = NACK, READ, STOP, START.
// A command without STOP holds SCL low. SCL is sampled for clock stretching.
module i2c_byte #(parameter Q=188)(
 input wire clk,rst,go,input wire [11:0] cmd,input wire scl,sda,
 output logic scl_low,sda_low,busy,done,nack,timeout_err,output logic [7:0] received);
 localparam PRE=0,START=1,LOW=2,SETUP=3,RISE=4,SAMPLE=5,FALL=6,
            STOP_LOW=7,STOP_RISE=8,STOP_RELEASE=9,FIN=10;
 logic [3:0] state,n;
 logic [7:0] tx;
 logic reading,last_nack,send_stop;
 logic [7:0] div;
 logic [11:0] stretch;
 wire high_phase=state==PRE || state==SAMPLE || state==STOP_RELEASE;
 always_ff @(posedge clk) begin
   done<=0;
   if(rst) begin
     busy<=0; scl_low<=0; sda_low<=0; nack<=0; timeout_err<=0; received<=0;
   end else if(!busy) begin
     if(go) begin
       busy<=1; div<=Q-1; stretch<=0; nack<=0; timeout_err<=0;
       tx<=cmd[7:0]; reading<=cmd[10]; last_nack<=cmd[11]; send_stop<=cmd[9]; n<=0;
       if(!cmd[8]) scl_low<=1;
       sda_low<=0; state<=cmd[8] ? LOW : SETUP;
     end
   end else if(div!=0) div<=div-1;
   else begin
     div<=Q-1;
     if(high_phase && !scl) begin
       stretch<=stretch+1;
       if(&stretch) begin
         timeout_err<=1; busy<=0; done<=1; scl_low<=0; sda_low<=0;
       end
     end else begin
       stretch<=0;
       case(state)
         LOW:begin scl_low<=0; state<=PRE; end
         PRE:begin sda_low<=1; state<=START; end
         START:begin scl_low<=1; state<=SETUP; end
         SETUP:begin
           sda_low<=n==8 ? reading && !last_nack : !reading && !tx[7];
           state<=RISE;
         end
         RISE:begin scl_low<=0; state<=SAMPLE; end
         SAMPLE:begin
           if(n==8) nack<=!reading && sda;
             else received<={received[6:0],sda};
           state<=FALL;
         end
         FALL:begin
           scl_low<=1; tx<={tx[6:0],1'b0}; n<=n+1;
           if(n==8) state<=(send_stop || nack) ? STOP_LOW : FIN;
           else state<=SETUP;
         end
         STOP_LOW:begin sda_low<=1; state<=STOP_RISE; end
         STOP_RISE:begin scl_low<=0; state<=STOP_RELEASE; end
         STOP_RELEASE:begin sda_low<=0; state<=FIN; end
         FIN:begin busy<=0; done<=1; sda_low<=0; end
       endcase
     end
   end
 end
endmodule
module peripherals #(parameter DIV=651)(
 input wire clk,rst,hit,input wire [11:0] off,input wire [3:0] mask,
 input wire [31:0] data,output logic [31:0] result,output logic error,
 input wire rx,output wire tx,input wire [31:0] pins,
 output logic [31:0] drive,enable,output wire [3:0] irq,output logic trip,input wire freeze_wd);
 wire wr=hit && &mask, rd=hit && !(|mask);
 logic [31:0] gpio,dir,alt,edge_mask,previous;
 logic diagnostic;
 (* ASYNC_REG="TRUE" *) logic [31:0] sync1,sync2;
 wire [31:0] sense=diagnostic ? gpio : sync2;
 always_ff @(posedge clk) begin
   sync1<=pins; sync2<=sync1; previous<=sense;
   if(rst) begin gpio<=0; dir<=0; alt<=0; edge_mask<=0; diagnostic<=0; end
   else if(wr) case(off)
     'h000:gpio<=data;
     'h004:dir<=data;
     'h00c:alt<=data;
     'h010:gpio<=gpio|data;
     'h014:gpio<=gpio & ~data;
     'h018:edge_mask<=data;
     'h01c:diagnostic<=data[0];
   endcase
 end

 wire [7:0] rxdata[0:1],spi_data[0:1],i2c_data[0:1];
 wire [31:0] ustat[0:1];
 wire [1:0] utx,urx,uevent,cs,sck,mosi,sbusy,sdone;
 wire [1:0] scl_low,sda_low,ibusy,idone,nack,timeout_err;
 assign urx[0]=rx;
 assign urx[1]=diagnostic ? utx[1] : (alt[9] ? sync2[9] : 1'b1);
 assign tx=utx[0];
 for(genvar j=0;j<2;j=j+1) begin: serial
   localparam U=256+j*16, S=512+j*16, I=768+j*16;
   serial_fifo #(.DIV(DIV)) uart(clk,rst,urx[j],utx[j],wr && off==U,rd && off==U,
       data[7:0],rxdata[j],ustat[j],uevent[j]);
   spi_byte spi(clk,rst,wr && off==S,data[8:0],
       diagnostic ? mosi[j] : sync2[13+4*j],cs[j],sck[j],mosi[j],sbusy[j],sdone[j],spi_data[j]);
   i2c_byte i2c(clk,rst,wr && off==I,data[11:0],
       diagnostic ? !scl_low[j] : sync2[18+2*j],diagnostic ? !sda_low[j] : sync2[19+2*j],
       scl_low[j],sda_low[j],ibusy[j],idone[j],nack[j],timeout_err[j],i2c_data[j]);
 end
 logic [31:0] pwm_cfg[0:7];
 wire [7:0] pwm;
 for(genvar j=0;j<8;j=j+1) begin: wave
   logic [15:0] phase;
   wire [15:0] period=pwm_cfg[j][31:16];
   assign pwm[j]=period!=0 && phase<pwm_cfg[j][15:0];
   always_ff @(posedge clk) begin
     if(rst) begin pwm_cfg[j]<=0; phase<=0; end
     else if(wr && off==1024+4*j) begin pwm_cfg[j]<=data; phase<=0; end
     else if(period==0 || phase>=period-1'b1) phase<=0;
     else phase<=phase+1;
   end
 end
 // ALT bits override GPIO direction. I2C outputs can only sink current.
 wire [31:0] func_data={10'b0,4'b0,1'b0,mosi[1],sck[1],cs[1],
                        1'b0,mosi[0],sck[0],cs[0],1'b0,utx[1],pwm};
 wire [31:0] func_oe={10'b0,sda_low[1],scl_low[1],sda_low[0],scl_low[0],
                      4'b0111,4'b0111,2'b01,8'hff};
 always_comb begin
   drive=(func_data & alt) | (gpio & ~alt);
   enable=(rst || diagnostic) ? 0 : (func_oe & alt) | (dir & ~alt);
 end
 logic [31:0] reload[0:3],counter[0:3];
 logic [1:0] ctrl[0:3];
 wire [3:0] expire;
 for(genvar j=0;j<4;j=j+1) begin: timers
   assign expire[j]=ctrl[j][0] && counter[j]==1;
   always_ff @(posedge clk) begin
     if(rst) begin reload[j]<=0; ctrl[j]<=0; counter[j]<=0; end
     else begin
       if(wr && off==1280+16*j) reload[j]<=data;
       if(wr && off==1284+16*j) begin
         ctrl[j]<=reload[j]==0 ? 0 : data[1:0]; counter[j]<=reload[j];
       end else if(expire[j]) begin
         if(ctrl[j][1] && reload[j]!=0) counter[j]<=reload[j];
         else begin ctrl[j]<=0; counter[j]<=0; end
       end else if(ctrl[j][0]) counter[j]<=counter[j]-1;
     end
   end
 end
 logic [31:0] wd,wd_limit;
 always_ff @(posedge clk) begin
   trip<=0;
   if(rst) begin wd<=0; wd_limit<=0; end
   else if(wr && off=='h600) begin wd<=data; wd_limit<=data; end
   else if(wr && off=='h604 && data==32'h5a5acafe) wd<=wd_limit;
   else if(!freeze_wd && wd!=0) begin wd<=wd-1; trip<=wd==1; end
 end
 logic [10:0] pending,routes[0:3];
 wire [10:0] events={|((previous^sense)&edge_mask),idone,sdone,uevent,expire};
 wire [10:0] clear_bits=wr && off=='h700 ? data[10:0] : 0;
 always_ff @(posedge clk) pending<=rst ? 0 : (pending & ~clear_bits) | events;
 for(genvar j=0;j<4;j=j+1) begin: route
   assign irq[j]=|(pending & routes[j]);
   always_ff @(posedge clk)
     if(rst) routes[j]<=0;
     else if(wr && off==1808+4*j) routes[j]<=data[10:0];
 end
 // Aligned 32-bit MMIO only. Unknown addresses and busy writes fault.
 always_comb begin
   result=0; error=0;
   case(off)
     'h000:result=gpio;
     'h004:result=dir;
     'h008:result=sense;
     'h00c:result=alt;
     'h010,'h014:result=0;
     'h018:result=edge_mask;
     'h01c:result=diagnostic;
     'h420:result=pwm;
     'h600:result=wd_limit;
     'h604:result=wd;
     'h700:result=pending;
     default:begin
       error=1;
       for(integer j=0;j<2;j=j+1) begin
         if(off==256+j*16) begin result=rxdata[j]; error=wr && !ustat[j][0]; end
         if(off==260+j*16) begin result=ustat[j]; error=0; end
         if(off==512+j*16) begin result=spi_data[j]; error=wr && sbusy[j]; end
         if(off==516+j*16) begin result=sbusy[j]; error=0; end
         if(off==768+j*16) begin result=i2c_data[j]; error=wr && ibusy[j]; end
         if(off==772+j*16) begin result={timeout_err[j],nack[j],ibusy[j]}; error=0; end
       end
       for(integer j=0;j<8;j=j+1)
         if(off==1024+j*4) begin result=pwm_cfg[j]; error=0; end
       for(integer j=0;j<4;j=j+1) begin
         if(off==1280+j*16) begin result=reload[j]; error=0; end
         if(off==1284+j*16) begin result=ctrl[j]; error=0; end
         if(off==1288+j*16) begin result=counter[j]; error=0; end
         if(off==1808+j*4) begin result=routes[j]; error=0; end
       end
     end
   endcase
   if((|mask) && !(&mask)) error=1;
 end
endmodule
