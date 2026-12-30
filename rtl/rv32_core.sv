// IF: synchronous instruction RAM, EX: decode/execute, WB: blocking data port.
// Hold fetch address pipeline and RAM output when the WB transaction stalls.
module rv32_core #(parameter integer HART=0,parameter bit COMPACT=0)(
 input logic clk, reset,
 output logic fetch, output logic [31:0] pc, input logic [31:0] imem,
 output logic req, output logic [31:0] addr, wdata, output logic [3:0] strb,
 input logic ready, fault, input logic [31:0] rdata,
 input logic msip, mtip, meip, output logic [5:0] atomic_op,
 input wire [3:0] debug_op, input wire [4:0] debug_reg, input wire [31:0] debug_data,
 output logic halted, output logic [1:0] reason, output wire [31:0] debug_out, input wire debug_invalidate
);
 logic [31:0] insn,ip;
 logic prefetched;
 logic [31:0] regs[0:31];
 logic [31:0] epc, cause, tval, tvec, scratch, status, mie;
 wire [31:0] mip={20'b0,meip,3'b0,mtip,3'b0,msip,3'b0};
 wire software_irq=msip && mie[3];
 wire external_irq=meip && mie[11];
 // Commands are one-cycle strobes. Only a stopped hart accepts edits.
 logic debug_dirty;
 logic halt_pending,stepping,stepped;
 logic [1:0] bp_enable;
 logic [29:0] bp[0:1];
 wire irq=!stepping && status[3] && (external_irq || software_irq || (mtip && mie[7]));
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
 // Per-hart 8 KiB direct-mapped I-cache. The same blocking WB port
 // refills eight words. No speculative bus transactions on a wrong path.
 (* ram_style="block" *) logic [31:0] ic_data[0:2047];
 (* ram_style="block" *) logic [16:0] ic_tags[0:255];
 logic [31:0] ic_word;
 logic [16:0] ic_tag;
 logic [8:0] scrub;
 logic filling,miss;
 wire external_pc=xpc[31:28]==4;
 // Keep logical PCs for branches and fault reports. Bit 30 in the tag
 // distinguishes a private refill from DDR code at the same low offset.
 wire private_ip=COMPACT && ip[31:15]==0 && (ip[14] ^ (&ip[13:12]));
 wire external_ip=ip[31:28]==4 || private_ip;
 wire flush=scrub[8];
 wire advance=!flush && (!req || ready);
 wire refill=filling && ready && !fault && !reset;
 always @(posedge clk) begin
   if(fetch) begin
     ic_word<=ic_data[pc[12:2]];
     ic_tag<=ic_tags[pc[12:5]];
   end
   if(refill) ic_data[addr[12:2]]<=rdata;
   // The first beat invalidates the victim even if a later beat fails.
   if(flush || refill)
     ic_tags[flush ? scrub[7:0] : addr[12:5]]<=flush ? 17'b0 : {&addr[4:2],addr[30],addr[27:13]};
 end
 wire dtrap=req && ready && fault;
 // Stop before EX, after WB. A fault in the older instruction wins.
 // Compare in fetch to keep the second trigger off the EX stall path.
 logic hit_q;
 always_ff @(posedge clk) if(fetch)
   hit_q<=(bp_enable[0] && bp[0]==ip[31:2]) || (bp_enable[1] && bp[1]==ip[31:2]);
 wire hit=hit_q && !stepping;
 wire stopping=ex && (halt_pending || hit || stepped) && !dtrap;
 // Reuse the second GPR read port during debug.
 wire [31:0] rb=regs[halted ? debug_reg : rs2];
 assign debug_out=debug_op==8 ? pc : (debug_reg==0 ? 0 : rb);
 wire writeback=wb && we && rd!=0 && advance && !dtrap && !reset;
 wire [31:0] a=rs1==0 ? 0 : (writeback && rd==rs1 ? value : regs[rs1]);
 wire [31:0] b=rs2==0 ? 0 : (writeback && rd==rs2 ? value : rb);
 // A long operation holds EX but drains the previous WB exactly once.
 wire is_m=op==7'h33 && insn[31:25]==7'h01;
 wire md_done;
 wire [31:0] md_value;
 wire md_wait=ex && is_m && !md_done && !dtrap && !irq && (xpc<32768 || external_pc) && !miss;
 rv32_muldiv md(clk,reset || (advance && (!md_wait || stopping)),advance && md_wait,
                f,a,b,md_done,md_value);
 logic [63:0] cycles,retired;
 wire commit=wb && advance && !dtrap;
 logic wrote_instret;
 // Drain the preceding WB before reading a counter. No adder-to-CSR bypass.
 wire counter_wait=wb && ex && !miss && op==7'h73 && insn[31] && !dtrap && !irq;
 wire hold_ex=md_wait || counter_wait;
 wire incr=commit && !wrote_instret;
 wire [31:0] rhs=op[5] ? b : imm;
 wire store=op==7'h23;
 wire atom=op==7'h2f;
 wire lr=insn[31:27]==5'b00010;
 // Share address adders and compare hardware across mutually exclusive ops.
 wire [31:0] ea=atom ? a : a+(store ? simm : imm);
 wire [31:0] relative=xpc+(op==7'h17 ? upper : op==7'h6f ? jimm : bimm);
 wire less_u=a<rhs;
 wire less_s=(a[31]^rhs[31]) ? a[31] : less_u;
 // A single sign-extended right shifter. Bit reversal turns SLL into SRL.
 function automatic [31:0] reverse_bits(input logic [31:0] v);
   for(integer k=0;k<32;k++) reverse_bits[k]=v[31-k];
 endfunction
 wire left=f==1;
 wire signed [32:0] shift_in={(!left && insn[30] && a[31]),left ? reverse_bits(a) : a};
 wire [31:0] shift_out=shift_in >>> rhs[4:0];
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
    12'h344:old=mip; // pending bits are controlled by MMIO
    12'hb00,12'hc00:old=cycles[31:0];
    12'hb80,12'hc80:old=cycles[63:32];
    12'hb02,12'hc02:old=retired[31:0];
    12'hb82,12'hc82:old=retired[63:32];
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
   y=0; target=relative; jump=0; illegal=0; trap=0; why=0; bad=0;
   mem=0; wr=1; cw=0; ret=0; mask=0;
   case(op)
    7'h37:y=upper;
    7'h17:y=relative;
    7'h6f:begin jump=1; y=xpc+4; end
    7'h67:begin jump=1; target=ea&32'hfffffffe; y=xpc+4; illegal=f!=0; end
    7'h63:begin
     wr=0;
     case(f)
      0:jump=a==b;
      1:jump=a!=b;
      4:jump=less_s;
      5:jump=!less_s;
      6:jump=less_u;
      7:jump=!less_u;
      default:illegal=1;
     endcase
    end
    7'h13,7'h33:if(is_m) y=md_value; else begin
     if(op[5] || f==1 || f==5)
       illegal=insn[31:25]!=0 && !(insn[31:25]==7'h20 && (f==5 || (op[5] && f==0)));
     case(f)
      0:y=(op[5] && insn[30]) ? a-b : a+rhs;
      1:y=reverse_bits(shift_out);
      2:y={31'b0,less_s};
      3:y={31'b0,less_u};
      4:y=a^rhs;
      5:y=shift_out;
      6:y=a|rhs;
      7:y=a&rhs;
     endcase
    end
    7'h2f:begin
     // Shared RAM is the sole atomic region. All accesses are blocking
     // and ordered, including aq/rl operations. No speculative stores.
     mem=1; mask=lr ? 0 : 15; bad=a;
     illegal=f!=2 || (lr && rs2!=0);
     case(insn[31:27])
       0,1,2,3,4,8,12,16,20,24,28:;
       default:illegal=1;
     endcase
     if(|a[1:0]) begin trap=1; why=lr ? 4 : 6; end
     else if(a[31:15]!=17'h2000) begin trap=1; why=lr ? 5 : 7; end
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
    7'h0f:begin wr=0; illegal=f>1; end // FENCE and local FENCE.I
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
   if(xpc>=32768 && !external_pc) begin trap=1; why=1; bad=xpc; end
 end
 assign fetch=!halted && !stopping && !filling && advance && !hold_ex && !reset;
 // CSR writes to minstret replace that instruction's own increment.
 wire csr_write=fetch && ex && !miss && cw && !trap && !irq && !dtrap;
 always_ff @(posedge clk) begin
   if(reset) begin cycles<=0; retired<=0; wrote_instret<=0; end
   else if(!halted) begin
     cycles[31:0]<=cycles[31:0]+1;
     if(&cycles[31:0]) cycles[63:32]<=cycles[63:32]+1;
     if(incr) retired[31:0]<=retired[31:0]+1;
     if(incr && &retired[31:0]) retired[63:32]<=retired[63:32]+1;
     if(advance) wrote_instret<=csr_write && (csr==12'hb02 || csr==12'hb82);
     if(csr_write) case(csr)
       12'hb00:cycles<={cycles[63:32],updated};
       12'hb80:cycles<={updated,cycles[31:0]};
       12'hb02:retired[31:0]<=updated;
       12'hb82:retired[63:32]<=updated;
     endcase
   end
 end
 always_ff @(posedge clk) begin
   if(writeback) regs[rd]<=value;
   else if(halted && debug_op==7 && debug_reg!=0) regs[debug_reg]<=debug_data;
   if(!halted && debug_op==1) halt_pending<=1;
   if(reset) begin
    debug_dirty<=0; halted<=0; reason<=0; halt_pending<=0; stepping<=0; stepped<=0; bp_enable<=0;
    scrub<=9'h100; filling<=0; miss<=0;
    ex<=0; wb<=0; req<=0; pc<=0; strb<=0; prefetched<=0; atomic_op<=0;
    epc<=0; cause<=0; tval<=0; tvec<=0; scratch<=0; status<=32'h1800; mie<=0;
   end else if(halted) begin
    // Debug uses the normal blocking data port, without retiring an
    // instruction or changing exception CSRs. A stalled command owns WB.
    if(debug_invalidate) debug_dirty<=1;
    if(req) begin
      if(ready) req<=0;
    end else case(debug_op)
     10:wdata<=debug_data;
     11,12:begin
       req<=1; addr<=debug_data; atomic_op<=0;
       strb<=debug_op==12 ? debug_reg[3:0] : 0;
     end
     2,3:begin
       halted<=0; stepping<=debug_op==3; reason<=0;
       if(debug_dirty) scrub<=9'h100;
       debug_dirty<=0;
     end
     4:begin bp[debug_reg[0]]<=debug_data[31:2]; bp_enable[debug_reg[0]]<=1; end
     5:if(debug_reg[1]) bp_enable[debug_reg[0]]<=0; else bp_enable<=0;
     9:pc<={debug_data[31:2],2'b0};
     default:;
    endcase
   end else if(flush) begin
    scrub<=scrub+1;
   end else if(refill) begin
    addr[4:2]<=addr[4:2]+1;
    if(&addr[4:2]) begin filling<=0; req<=0; end
   end else if(advance && stopping) begin
    halted<=1; reason<=stepped ? 3 : hit ? 2 : 1;
    halt_pending<=0; stepping<=0; stepped<=0;
    pc<=xpc; ex<=0; prefetched<=0; wb<=0; req<=0;
   end else if(advance && hold_ex) begin
    wb<=0; req<=0;
   end else if(advance) begin
    prefetched<=1; ip<=pc; pc<=pc+4;
    miss<=external_ip && ic_tag!={1'b1,ip[30],ip[27:13]};
    insn<=external_ip ? ic_word : imem; ex<=prefetched; xpc<=ip;
    wb<=ex; wpc<=xpc; we<=wr; rd<=insn[11:7]; result<=y;
    req<=ex && mem; addr<=ea; width<=f;
    atomic_op<={atom,insn[31:27]};
    strb<=(store || atom) ? mask : 0; wdata<=b<<{ea[1:0],3'b0};
    // Retire WB first. An interrupt cancels EX and resumes at that instruction.
    if(ex && miss && !irq && !dtrap) begin
     // Replay from the exact PC after publication of a complete line.
     pc<=xpc; ex<=0; prefetched<=0; wb<=0;
     req<=1; filling<=1; addr<={xpc[31:5],5'b0}; strb<=0; atomic_op<=0;
    end else if(dtrap || (ex && (irq || trap))) begin
     if(stepping) stepped<=1;
     filling<=0;
     pc<=tvec; ex<=0; prefetched<=0; req<=0; wb<=0;
     epc<=dtrap ? wpc : xpc;
     cause<=dtrap ? (filling ? 1 : (|strb ? 7 : 5)) :
            irq ? (external_irq ? 32'h8000000b : software_irq ? 32'h80000003 : 32'h80000007) : why;
     tval<=dtrap ? (filling ? wpc : addr) : irq ? 0 : bad;
     status[7]<=status[3]; status[3]<=0;
    end else if(ex) begin
     if(stepping) stepped<=1;
     if(op==7'h0f && f==1) begin
       scrub<=9'h100; pc<=xpc+4; ex<=0; prefetched<=0;
     end
     if(jump) begin pc<=target; ex<=0; prefetched<=0; end
     if(ret) begin status[3]<=status[7]; status[7]<=1; end
     if(cw) case(csr)
      12'h300:status<=32'h1800 | (updated & 32'h88);
      12'h304:mie<=updated & 32'h888;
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

// Registered DSP input, product and output. Division uses 32 quotient bits.
// Killing an in-flight operation on interrupt is safe: mepc points at EX.
module rv32_muldiv(
 input wire clk,clear,start,input wire [2:0] fn,input wire [31:0] a,b,
 output wire done,output logic [31:0] value);
 localparam IDLE=0,MULT=1,PRODUCT=2,DIVIDE=3,SIGN_FIX=4,FINISH=5,PIPE=6;
 logic [2:0] state;
 logic signed [32:0] ma,mb;
 // Four independent 17x17 products fit DSP48E1 multipliers. Keep the
 // unsigned low limbs positive and sign-extend only the upper limbs.
 wire signed [16:0] al={1'b0,ma[15:0]},ah=ma[32:16];
 wire signed [16:0] bl={1'b0,mb[15:0]},bh=mb[32:16];
 (* use_dsp="yes" *) logic signed [33:0] ll,lh,hl,hh;
 logic signed [33:0] ll_q,lh_q,hl_q,hh_q;
 wire signed [34:0] cross_sum=lh_q+hl_q;
 wire [63:0] product_q={hh_q[31:0],ll_q[31:0]}+
     {{13{cross_sum[34]}},cross_sum,16'b0};
 logic [31:0] divisor,quotient,rem;
 logic [4:0] step;
 logic negate;
 wire neg_a=!fn[0] && a[31];
 wire neg_b=!fn[0] && b[31];
 wire [32:0] trial={rem,quotient[31]}-{1'b0,divisor};
 wire [31:0] magnitude=fn[1] ? rem : quotient;
 assign done=state==FINISH;
 always_ff @(posedge clk) begin
   ll<=al*bl; lh<=al*bh; hl<=ah*bl; hh<=ah*bh;
   ll_q<=ll; lh_q<=lh; hl_q<=hl; hh_q<=hh;
   if(clear) state<=IDLE;
   else case(state)
     IDLE:if(start) begin
       if(!fn[2]) begin
         ma<={(fn==1 || fn==2) && a[31],a};
         mb<={fn==1 && b[31],b};
         state<=MULT;
       end else if(b==0) begin
         value<=fn[1] ? a : 32'hffffffff;
         state<=FINISH;
       end else begin
         quotient<=neg_a ? -a : a;
         divisor<=neg_b ? -b : b;
         negate<=fn[1] ? neg_a : (neg_a^neg_b);
         rem<=0; step<=0; state<=DIVIDE;
       end
     end
     MULT:state<=PIPE;
     PIPE:state<=PRODUCT;
     PRODUCT:begin value<=fn==0 ? product_q[31:0] : product_q[63:32]; state<=FINISH; end
     DIVIDE:begin
       rem<=trial[32] ? {rem[30:0],quotient[31]} : trial[31:0];
       quotient<={quotient[30:0],!trial[32]};
       step<=step+1;
       if(step==31) state<=SIGN_FIX;
     end
     SIGN_FIX:begin value<=negate ? -magnitude : magnitude; state<=FINISH; end
     default:state<=IDLE;
   endcase
 end
endmodule
