// Behavioral 1 MiB AXI slave for the FreeRTOS history buffer.
// Independent clocks, channel backpressure and split AW/W acceptance.
module axi_memory(input wire clk,reset,input wire [64:0] req,output wire [34:0] rsp);
 logic ui=0;
 always #5 ui=~ui;
 logic [127:0] memory[0:65535];
 logic [15:0] lfsr=16'hcafe;
 logic got_addr,got_data,bvalid,rvalid;
 logic [15:0] dest,mask;
 logic [127:0] data,rdata;
 wire [27:0] addr;
 wire [127:0] wdata;
 wire [15:0] strb;
 wire aw,w,ar,bready,rready;
 wire awready=!got_addr && lfsr[1];
 wire wready=!got_data && lfsr[5];
 wire arready=!rvalid && lfsr[9];
 integer reads,writes;
 ddr_bridge bridge(clk,reset,req[64],req[63:0],rsp[34],rsp[33],rsp[32],rsp[31:0],
    ui,reset,1'b1,addr,wdata,strb,aw,w,ar,awready,wready,arready,bready,rready,
    bvalid,rvalid,1'b1,2'b0,2'b0,rdata);
 always @(posedge ui) begin
   lfsr<={lfsr[14:0],lfsr[15]^lfsr[13]^lfsr[12]^lfsr[10]};
   if(reset) begin
     got_addr<=0; got_data<=0; rvalid<=0; bvalid<=0; reads<=0; writes<=0;
   end else begin
     if((aw || ar) && (addr[27:20]!=0 || addr[3:0]!=0)) $fatal(1,"bad AXI address %h",addr);
     if(aw && awready) begin dest<=addr[19:4]; got_addr<=1; end
     if(w && wready) begin data<=wdata; mask<=strb; got_data<=1; end
     if(got_addr && got_data && !bvalid && lfsr[6]) begin
       for(integer i=0;i<16;i++) if(mask[i]) memory[dest][8*i+:8]<=data[8*i+:8];
       bvalid<=1; got_addr<=0; got_data<=0; writes<=writes+1;
     end
     if(bvalid && bready) bvalid<=0;
     if(ar && arready) begin
       rdata<=memory[addr[19:4]]; rvalid<=1; reads<=reads+1;
     end
     if(rvalid && rready) rvalid<=0;
   end
 end
endmodule
