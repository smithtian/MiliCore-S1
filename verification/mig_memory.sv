// 2 MiB model of the x16 MIG native application port. Stall the command
// and write FIFOs independently. Read data returns without a ready signal.
module mig_memory #(parameter bit PRIVATE_DDR=0)(input wire clk,reset,input wire [64:0] req,output wire [34:0] rsp);
 logic ui=0;
 always #5 ui=~ui;
 logic [127:0] memory[0:135167];
 logic [15:0] lfsr=16'hcafe;
 logic pending,rvalid;
 logic [127:0] rdata;
 wire [27:0] addr;
 // Model the top 64 KiB separately from low DDR, without a 256 MiB array.
 wire top_window=PRIVATE_DDR && addr[27:15]==13'h0fff;
 wire [17:0] index=top_window ? {1'b1,5'b0,addr[14:3]} : {1'b0,addr[19:3]};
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
       if((addr[27:20]!=0 && !top_window) || addr[2:0]!=0 || pending || rvalid)
         $fatal(1,"MIG address or outstanding request %h",addr);
       if(cmd==0 && wren && wready) begin
         for(integer i=0;i<16;i++) if(!mask[i]) memory[index][8*i+:8]<=wdata[8*i+:8];
         writes<=writes+1;
       end else if(cmd==1) begin
         rdata<=memory[index]; pending<=1; reads<=reads+1;
       end else $fatal(1,"invalid command");
     end
   end
 end
endmodule
