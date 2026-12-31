`timescale 1ns/1ps
module shell_tb;
 localparam DIV=48;
 gdb_tb #(.DIV(DIV)) sim();
 logic [7:0] img[0:2047];
 string line="",lines[0:63];
 integer sent=0,taken=0,acks=0,asked=0;
 always @(negedge sim.clk) if(sim.loaded && sim.dut.accept && sim.dut.address==32'h20001000 && |sim.dut.mask) begin
    $write("%c",sim.dut.data[7:0]);
    case(sim.dut.data[7:0])
      43:acks++;
      10:begin lines[sent]=line; sent++; line=""; end
      13:;
      default:line={line,sim.dut.data[7:0]};
    endcase
 end
 task automatic check_line(input string expected);
   wait(sent>taken);
   if(lines[taken]!=expected) $fatal(1,"expected %s, got %s",expected,lines[taken]);
   taken++;
 endtask
 task automatic send(input logic [7:0] c);
   logic [9:0] frame;
   frame={1'b1,c,1'b0};
   for(integer i=0;i<10;i++) begin
     sim.rx=frame[i]; repeat(DIV) @(negedge sim.clk);
   end
 endtask
 task automatic command(input string name);
   for(integer i=0;i<name.len();i++) send(name[i]);
   send(10);
 endtask
 task automatic install(input integer base,input string name,input bit bad);
    integer n;
    n={img[base+5],img[base+4]};
    command({"put ",name});
    check_line("MX HEADER");
    for(integer i=0;i<12;i++) send(img[base+i]);
    for(integer i=0;i<n;i++) begin
       if(i%16==0) begin wait(acks>asked); asked++; end
       send(img[base+12+i]^(bad && i==0));
    end
    if(bad) check_line("ERR CRC");
    else check_line($sformatf("OK PUT %s %0d",name,n));
 endtask
 initial begin
    $readmemh("modules.hex",img);
    wait(sim.loaded);
    @(negedge sim.clk); sim.command=48'h2f0000000000;
    @(negedge sim.clk); sim.command=0;
    wait(sent>0); taken=1; // DDR EXEC from the SMP port
    check_line("MX01 READY");
    install(0,"hi",0);
    install(1024,"led",0);
    install(0,"hi",1);
    command("ls"); wait(sent>=taken+3); taken+=2; check_line("OK LS");
    command("run hi"); check_line("OK RUN hi"); check_line("APP Hello from MX01"); check_line("EXIT hi 0");
    command("run led"); check_line("OK RUN led"); check_line("APP Blinking LED0");
    command("run hi"); check_line("ERR BUSY");
    command("stop"); check_line("OK STOP"); check_line("EXIT led 0");
    command("run hi"); check_line("OK RUN hi"); check_line("APP Hello from MX01"); check_line("EXIT hi 0");
    command("rm hi"); check_line("OK RM");
    command("run hi"); check_line("ERR MISSING");
    $display("PASS MX01 upload CRC rollback ls run stop reload rm");
    $finish;
 end
 initial begin repeat(10000000) @(negedge sim.clk); $fatal(1,"timeout sent=%d acks=%d",sent,acks); end
endmodule
