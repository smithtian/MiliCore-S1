`timescale 1ns/1ps
module blit_tb;
 bit pix,clk,ui,rst=1,req,rv;
 always #20 pix=~pix;
 always #7 clk=~clk;
 always #5 ui=~ui;
 logic [63:0] payload;
 wire online,done,failed,en,we;
 wire [31:0] result;
 wire [27:0] addr;
 wire [127:0] wd;
 wire [15:0] mask;
 wire [2:0] cmd;
 logic [127:0] rd;
 integer ticks=0,writes=0,reads=0;
 wire ready=ticks%3!=1,wr=ticks%5!=0;
 logic [127:0] page[0:159];
 wire cr,cv,ce;
 wire [27:0] ca;
 wire [2:0] cc;
 wire [3:0] status;
 wire [15:0] rgb;
 wire de,hs,vs;
 integer scan=0;
 mc_video display(ui,rst,!rst,pix,rst,2'd2,status,ca,cc,ce,cr,cv,
                  addr,cmd,en,ready,rv,1'b1,rd,rgb,de,hs,vs);
 ddr_bridge #(.VIDEO(1)) dut(clk,rst,req,payload,online,done,failed,result,
    ui,rst,!rst,ca,wd,mask,cc,ce,we,cr,wr,cv,1'b1,rd);
 wire [15:0] index=addr[18:3];
 always @(posedge ui) begin
    ticks<=ticks+1; rv<=0;
    if(ticks>1800000) $fatal(1,"timeout");
    if(we && !(en && ready && wr)) $fatal(1,"stray data");
    if(display.loading && en && ready) begin
       if(we || cmd!==1 || addr!==(28'h7e00000+8*scan)) $fatal(1,"scanout arbitration");
       scan<=scan+1; rd<={8{16'hbeef}}; rv<=1;
    end else if(en && ready) begin
       if(addr[27:20]!==8'h7e || index>=80 || addr[2:0]!=0) $fatal(1,"addr");
       if(cmd==1) begin
          reads<=reads+1; rd<=page[index+80*addr[19]]; rv<=1;
       end else begin
          if(!we || mask!=0) $fatal(1,"write");
          writes<=writes+1; page[index+80*addr[19]]<=wd;
       end
    end
 end
 task automatic run(input [31:0] control,input [27:0] dest);
   @(negedge clk); payload={4'hf,control,dest}; req=1;
   wait(done); if(failed) $fatal(1,"bridge");
   @(negedge clk); req=0; wait(!done); repeat(5) @(posedge clk);
 endtask
 initial begin
    #100 rst=0; wait(online);
    wait(display.loading);
    run(32'h004f1234,28'hfe00000);
    for(integer i=0;i<80;i++) begin
       if(page[i]!=={8{16'h1234}}) $fatal(1,"fill");
       page[i]=i;
    end
    run(32'hc04f0000,28'hfe00000);
    run(32'h4000abcd,28'hfe00030);
    for(integer i=0;i<80;i++)
       if(page[80+i]!==(i==3?{8{16'habcd}}:i)) $fatal(1,"copy");
    if(writes!=161 || reads!=80) $fatal(1,"count");
    wait(scan>=160);
    if(status[2] || !de || rgb!==16'hbeef) $fatal(1,"shared bus video");
    $display("PASS blit RGB565 and concurrent scanout"); $finish;
 end
endmodule
