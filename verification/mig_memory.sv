// 1 MiB model of the x16 MIG native application port. Stall the command
// and write FIFOs independently. Read data returns without a ready signal.
module mig_memory(input wire clk,reset,input wire [64:0] req,output wire [34:0] rsp);
 logic ui=0;
 always #5 ui=~ui;
 logic [127:0] memory[0:65535];
 logic [15:0] lfsr=16'hcafe;
 logic pending,rvalid;
 logic [127:0] rdata;
 wire [27:0] addr;
 wire [127:0] wdata;
 wire [15:0] mask;
 wire [2:0] cmd;
 wire en,wren;
 wire ready=lfsr[1],wready=lfsr[5];
 integer reads,writes;
 ddr_bridge bridge(clk,reset,req[64],req[63:0],rsp[34],rsp[33],rsp[32],rsp[31:0],
    ui,reset,1'b1,addr,wdata,mask,cmd,en,wren,ready,wready,rvalid,1'b1,rdata);
 always @(posedge ui) begin
   lfsr<={lfsr[14:0],lfsr[15]^lfsr[13]^lfsr[12]^lfsr[10]};
   if(reset) begin
     pending<=0; rvalid<=0; reads<=0; writes<=0;
   end else begin
     rvalid<=pending && lfsr[6];
     if(pending && lfsr[6]) pending<=0;
     if(wren && !(en && cmd==0 && ready && wready)) $fatal(1,"orphan write data");
     if(en && ready) begin
       if(addr[27:19]!=0 || addr[2:0]!=0 || pending || rvalid)
         $fatal(1,"MIG address or outstanding request %h",addr);
       if(cmd==0 && wren && wready) begin
         for(integer i=0;i<16;i++) if(!mask[i]) memory[addr[18:3]][8*i+:8]<=wdata[8*i+:8];
         writes<=writes+1;
       end else if(cmd==1) begin
         rdata<=memory[addr[18:3]]; pending<=1; reads<=reads+1;
       end else $fatal(1,"invalid command");
     end
   end
 end
endmodule
