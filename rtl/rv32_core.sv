// IF: synchronous instruction RAM, EX: decode/execute, WB: blocking data port.
// Hold fetch address pipeline and RAM output when the WB transaction stalls.
module rv32_core #(parameter integer HART=0)(
 input logic clk, reset,
 output logic fetch, output logic [31:0] pc, input logic [31:0] insn,
 output logic req, output logic [31:0] addr, wdata, output logic [3:0] strb,
 input logic ready, fault, input logic [31:0] rdata,
 input logic msip, mtip
);
 logic [31:0] regs[0:31];
 logic [31:0] epc, cause, tval, tvec, scratch, status, mie;
 wire [31:0] mip={24'b0,mtip,3'b0,msip,3'b0};
 wire software_irq=msip && mie[3];
 wire irq=status[3] && (software_irq || (mtip && mie[7]));
 logic ex, wb, we;
 logic [31:0] xpc, wpc, result;
 logic [4:0] rd;
 logic [2:0] width;
 wire [4:0] rs1=insn[19:15], rs2=insn[24:20];
 wire [2:0] f=insn[14:12];
 wire [6:0] op=insn[6:0];
 wire [31:0] imm={{20{insn[31]}},insn[31:20]};
 wire [31:0] simm={{20{insn[31]}},insn[31:25],insn[11:7]};
 wire [31:0] bimm={{19{insn[31]}},insn[31],insn[7],insn[30:25],insn[11:8],1'b0};
 wire [31:0] jimm={{11{insn[31]}},insn[31],insn[19:12],insn[20],insn[30:21],1'b0};
 wire [31:0] upper={insn[31:12],12'b0};
 wire [31:0] shifted=rdata >> {addr[1:0],3'b0};
 logic [31:0] value;
 always_comb begin
   value=result;
   if(req) case(width)
    0: value={{24{shifted[7]}},shifted[7:0]};
    1: value={{16{shifted[15]}},shifted[15:0]};
    4: value={24'b0,shifted[7:0]};
    5: value={16'b0,shifted[15:0]};
    default: value=rdata;
   endcase
 end
 wire advance=!req || ready;
 wire dtrap=req && ready && fault;
 wire writeback=wb && we && rd!=0 && advance && !dtrap && !reset;
 wire [31:0] a=rs1==0 ? 0 : (writeback && rd==rs1 ? value : regs[rs1]);
 wire [31:0] b=rs2==0 ? 0 : (writeback && rd==rs2 ? value : regs[rs2]);
 wire [31:0] rhs=op[5] ? b : imm;
 wire store=op==7'h23;
 wire [31:0] ea=a+(store ? simm : imm);
 wire [11:0] csr=insn[31:20];
 wire [31:0] src=f[2] ? {27'b0,rs1} : a;
 logic [31:0] old, updated;
 logic known;
 always_comb begin
   known=1;
   case(csr)
    12'h300:old=status;
    12'h304:old=mie;
    12'h305:old=tvec;
    12'h340:old=scratch;
    12'h341:old=epc;
    12'h342:old=cause;
    12'h343:old=tval;
    12'h344:old=mip; // both pending bits are controlled by MMIO
    12'hf14:old=HART;
    default:begin old=0; known=0; end
   endcase
   case(f[1:0])
    2:updated=old|src;
    3:updated=old&~src;
    default:updated=src;
   endcase
 end
 logic [31:0] y,target,why,bad;
 logic jump, illegal, trap, mem, wr, cw, ret;
 logic [3:0] mask;
 always_comb begin
   y=0; target=xpc+bimm; jump=0; illegal=0; trap=0; why=0; bad=0;
   mem=0; wr=1; cw=0; ret=0; mask=0;
   case(op)
    7'h37:y=upper;
    7'h17:y=xpc+upper;
    7'h6f:begin jump=1; target=xpc+jimm; y=xpc+4; end
    7'h67:begin jump=1; target=(a+imm)&32'hfffffffe; y=xpc+4; illegal=f!=0; end
    7'h63:begin
     wr=0;
     case(f)
      0:jump=a==b;
      1:jump=a!=b;
      4:jump=$signed(a)<$signed(b);
      5:jump=$signed(a)>=$signed(b);
      6:jump=a<b;
      7:jump=a>=b;
      default:illegal=1;
     endcase
    end
    7'h13,7'h33:begin
     if(op[5] || f==1 || f==5)
       illegal=insn[31:25]!=0 && !(insn[31:25]==7'h20 && (f==5 || (op[5] && f==0)));
     case(f)
      0:y=(op[5] && insn[30]) ? a-b : a+rhs;
      1:y=a<<rhs[4:0];
      2:y={31'b0,$signed(a)<$signed(rhs)};
      3:y={31'b0,a<rhs};
      4:y=a^rhs;
      5:if(insn[30]) y=$signed(a)>>>rhs[4:0]; else y=a>>rhs[4:0];
      6:y=a|rhs;
      7:y=a&rhs;
     endcase
    end
    7'h03,7'h23:begin
     mem=1; wr=!store;
     illegal=f[2] && (store || f[1]);
     case(f[1:0])
      0:mask=4'b0001<<ea[1:0];
      1:begin mask=4'b0011<<ea[1:0]; trap=ea[0]; end
      2:begin mask=15; trap=|ea[1:0]; end
      default:illegal=1;
     endcase
     why=store ? 6 : 4; bad=ea;
    end
    7'h0f:begin wr=0; illegal=f!=0; end // FENCE: all stores already completed
    7'h73:begin
     if(f==0) begin
      wr=0;
      case(insn)
       32'h30200073:begin jump=1; target=epc; ret=1; end
       32'h00000073:begin trap=1; why=11; end
       32'h00100073:begin trap=1; why=3; bad=xpc; end
       default:illegal=1;
      endcase
     end else begin
      y=old; cw=f[1:0]==1 || rs1!=0;
      illegal=!known || f==4 || (cw && csr[11:10]==3);
     end
    end
    default:illegal=1;
   endcase
   if(jump && target[1]) begin trap=1; why=0; bad=target; end
   if(illegal) begin trap=1; why=2; bad=insn; end
   if(xpc>=32768) begin trap=1; why=1; bad=xpc; end
 end
 assign fetch=advance && !reset;
 always_ff @(posedge clk) begin
   if(writeback) regs[rd]<=value;
   if(reset) begin
    ex<=0; wb<=0; req<=0; pc<=0; strb<=0;
    epc<=0; cause<=0; tval<=0; tvec<=0; scratch<=0; status<=32'h1800; mie<=0;
   end else if(advance) begin
    ex<=1; xpc<=pc; pc<=pc+4;
    wb<=ex; wpc<=xpc; we<=wr; rd<=insn[11:7]; result<=y;
    req<=ex && mem; addr<=ea; width<=f;
    strb<=store ? mask : 0; wdata<=b<<{ea[1:0],3'b0};
    // Retire WB first. An interrupt cancels EX and resumes at that instruction.
    if(dtrap || (ex && (irq || trap))) begin
     pc<=tvec; ex<=0; req<=0; wb<=0;
     epc<=dtrap ? wpc : xpc;
     cause<=dtrap ? (|strb ? 7 : 5) :
            irq ? (software_irq ? 32'h80000003 : 32'h80000007) : why;
     tval<=dtrap ? addr : irq ? 0 : bad;
     status[7]<=status[3]; status[3]<=0;
    end else if(ex) begin
     if(jump) begin pc<=target; ex<=0; end
     if(ret) begin status[3]<=status[7]; status[7]<=1; end
     if(cw) case(csr)
      12'h300:status<=32'h1800 | (updated & 32'h88);
      12'h304:mie<=updated & 32'h88;
      12'h305:tvec<=updated & ~3;
      12'h340:scratch<=updated;
      12'h341:epc<=updated & ~3;
      12'h342:cause<=updated;
      12'h343:tval<=updated;
     endcase
    end
   end
 end
endmodule
