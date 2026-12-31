`timescale 1ns/1ps
module video_tb;
 bit ui,pix,rst=1;
 always #5 ui=~ui;
 always #20 pix=~pix;
 logic [1:0] mode=2;
 wire [3:0] state;
 wire [15:0] rgb;
 wire de,hs,vs,en,cr,cv;
 wire [27:0] addr;
 wire [2:0] cmd;
 bit valid,req,pending;
 bit [127:0] data;
 bit [15:0] seq=1;
 wire ready=seq[0] || seq[4];
 integer reads=0,beats=0;
 mc_video dut(ui,rst,!rst,pix,rst,mode,state,28'd0,3'd1,req,cr,cv,
              addr,cmd,en,ready,valid,1'b1,data,rgb,de,hs,vs);
 always @(posedge ui) if(!rst) begin
   seq<={seq[14:0],seq[15]^seq[13]^seq[12]^seq[10]};
   valid<=en && ready;
   if(!req && !pending && seq[3:0]==3) req<=1;
   if(req && cr) begin req<=0; pending<=1; end
   if(cv) begin
     if(!pending || data!==128'habcdef) $fatal(1,"CPU response");
     pending<=0; reads<=reads+1;
   end
   if(en && ready) begin
     if(cmd!==1) $fatal(1,"command");
     if(addr==0) data<=128'habcdef;
     else begin
       if(addr!==28'h7e00000+(beats/38400)*524288+(beats%38400)*8) $fatal(1,"address %h",addr);
       beats<=beats+1;
       for(integer j=0;j<8;j++) data[16*j+:16]<=addr[18:3]^(j<<12)^(addr[19]?16'h55aa:0);
     end
   end
 end
 wire [9:0] code;
 logic [7:0] sample;
 bit active;
 mc_tmds enc(pix,rst,active,2'b00,sample,code);
 initial begin
   #80 rst=0;
   @(negedge pix);
   if(code!==10'b1101010100) $fatal(1,"blank");
   active=1;
   for(integer i=0;i<256;i++) begin
     sample=i;
     @(negedge pix);
     if((code[0]^code[9])!==sample[0]) $fatal(1,"TMDS LSB");
     for(integer j=1;j<8;j++)
       if((code[j]^code[j-1]^~code[8])!==sample[j]) $fatal(1,"TMDS");
   end
 end
 integer x,y,f;
 logic [15:0] expected;
 initial begin
   wait(!rst);
   @(negedge pix);
   for(f=0;f<3;f++) for(y=0;y<525;y++) for(x=0;x<800;x++) begin
     @(negedge pix);
     if(de!==(x<640 && y<480) || hs!==!(x>=656 && x<752) || vs!==!(y>=490 && y<492))
       $fatal(1,"sync %d %d",x,y);
     if(f==1 && y==100) mode=3;
     if(de && f==0 && x==0 && rgb!==16'hffff) $fatal(1,"bars");
     if(de && f>0) begin
       expected=(80*y+x/8)^((x%8)<<12)^(f==2?16'h55aa:0);
       if(rgb!==expected || state[2]) $fatal(1,"pixel %d %d got %h want %h",x,y,rgb,expected);
     end
     if(f==2 && y==480) begin
       if(beats!=76800 || reads<1000) $fatal(1,"traffic");
       $display("PASS video RGB565 beats=%d CPU reads=%d",beats,reads);
       $finish;
     end
   end
 end
endmodule
