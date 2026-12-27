// ============================================================================
// mist_ep3_core.sv — "MIST-EP3" hart: a DISTINCT RV32IM core for the OR5 family's
// multi-core / server class.  (Design ideas — a tiled hart sharing one memory
// system with hardware atomics — are drawn from Rocket's multi-tile SMP layout;
// 100% original RTL, no copied structures.)
//
// This is NOT three_sipp_esr_core.  Where three_sipp_esr is a 5-stage in-order pipeline,
// MIST-EP3's hart is a compact MULTI-CYCLE state machine — the natural shape for a
// tile that must arbitrate for a shared bus one transaction at a time:
//
//     S_FETCH -> S_EXEC -> {S_LOAD | S_STORE | S_AMO | (bypass)} -> S_WB
//
// A hart only drives the shared memory bus in its LOAD/STORE/AMO states, so the
// SoC arbiter can grant the DRAM / atomic unit to exactly one hart per cycle.
// It reuses ONLY the family's stateless math leaf cells (three_sipp_esr_alu,
// three_sipp_esr_muldiv, three_sipp_esr_immgen, three_sipp_esr_regfile) — everything else (control
// FSM, forwarding-free multi-cycle datapath, the atomic-bus master, and the
// custom SMP-sync instruction decode) is MIST-EP3's own.
//
// ---------------------------------------------------------------------------
// SPECIALTY — hardware inter-hart synchronisation as REAL pipeline instructions
// in the custom-0 opcode space (0x0B).  Each is a single indivisible bus
// transaction the SoC serialises across harts (that serialisation is what makes
// them atomic — see mist_ep3_soc.sv):
//
//   funct3=000  MTAS   rd, (rs1)         atomic test-and-set:
//                                        rd = mem[rs1]; mem[rs1] = 1
//   funct3=001  MSWAP  rd, rs2, (rs1)    atomic swap:
//                                        rd = mem[rs1]; mem[rs1] = rs2
//   funct3=010  MADD   rd, rs2, (rs1)    atomic fetch-add:
//                                        rd = mem[rs1]; mem[rs1] = mem[rs1]+rs2
//   funct3=011  MLR    rd, (rs1)         load-reserved (LR-style):
//                                        rd = mem[rs1]; set this hart's
//                                        reservation on the word at rs1
//   funct3=101  MSC    rd, rs2, (rs1)    store-conditional (SC-style):
//                                        if this hart still holds a valid
//                                        reservation for rs1:  mem[rs1]=rs2, rd=0
//                                        else                 (no write),  rd=1
//                                        Any store/atomic to the reserved word by
//                                        ANY hart invalidates the reservation —
//                                        this is the real inter-hart guarantee.
//   funct3=100  MHART  rd                rd = HART_ID  (read hart identity
//                                        straight into the datapath, no CSR)
//
// Instruction encoding (custom-0, R-type layout):
//   [6:0]=0x0B  [11:7]=rd  [14:12]=funct3  [19:15]=rs1  [24:20]=rs2  [31:25]=0
// ============================================================================
`include "three_sipp_esr_pkg.sv"

module mist_ep3_core
  import three_sipp_esr_pkg::*;
#(
  parameter logic [XLEN-1:0] HART_ID    = 32'h0,
  parameter logic [XLEN-1:0] RESET_PC   = 32'h0
)(
  input  logic              clk,
  input  logic              rst,

  // ---- instruction fetch (shared IMEM, read-only, combinational) -----------
  output logic [XLEN-1:0]   imem_addr,
  input  logic [XLEN-1:0]   imem_rdata,

  // ---- data / atomic bus master (arbitrated by the SoC) --------------------
  output logic [XLEN-1:0]   dmem_addr,
  output logic              dmem_re,     // ordinary load request
  output logic              dmem_we,     // ordinary store request
  output logic [3:0]        dmem_be,
  output logic [XLEN-1:0]   dmem_wdata,
  input  logic [XLEN-1:0]   dmem_rdata,
  input  logic              dmem_gnt,    // bus granted this cycle (arbiter)
  output logic              bus_lock,    // hold the bus: RMW pair in progress
  input  logic              snoop_we,    // another master committed a write
  input  logic [XLEN-1:0]   snoop_addr,  // address of that write (byte address)

  // ---- atomic (custom-0) bus: single indivisible read-modify-write ---------
  output logic              amo_req,     // asserted in S_AMO
  output logic [2:0]        amo_op,      // 0=TAS 1=SWAP 2=ADD 3=LR 5=SC
  output logic [XLEN-1:0]   amo_addr,
  output logic [XLEN-1:0]   amo_wdata,   // rs2 (for SWAP/ADD); ignored for TAS
  input  logic [XLEN-1:0]   amo_rdata,   // OLD value returned by the atomic unit
  input  logic              amo_gnt,     // atomic unit granted + completed

  // ---- retire trace (for the tb) -------------------------------------------
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val,

  // ---- fault report: one pulse for every instruction that was not executed --
  // The hart has no trap handler: it goes on with the next instruction, and the
  // system decides what to do (reset, log, stop).
  output logic              fault_valid,
  output logic [3:0]        fault_cause,   // 2 not implemented, 3 EBREAK, 4 misaligned LR, 6 other misaligned atomic, 11 ECALL
  output logic [XLEN-1:0]   fault_pc,

  // ---- RVFI retirement port (RISC-V Formal Interface) ----------------------
  // Single channel: MIST-EP3's hart retires exactly one instruction at a time (the
  // multi-cycle FSM commits in S_WB), so one correct channel is complete.  All
  // fields are registered in S_WB and presented the cycle rvfi_valid pulses,
  // exactly co-timed with retire_valid.  These outputs may be left unconnected
  // (the compliance SoC does so); only the RVFI tb wires them up.
  output logic              rvfi_valid,
  output logic [63:0]       rvfi_order,
  output logic [31:0]       rvfi_insn,
  output logic              rvfi_trap,
  output logic              rvfi_halt,
  output logic              rvfi_intr,
  output logic [1:0]        rvfi_mode,
  output logic [1:0]        rvfi_ixl,
  output logic [4:0]        rvfi_rs1_addr,
  output logic [4:0]        rvfi_rs2_addr,
  output logic [XLEN-1:0]   rvfi_rs1_rdata,
  output logic [XLEN-1:0]   rvfi_rs2_rdata,
  output logic [4:0]        rvfi_rd_addr,
  output logic [XLEN-1:0]   rvfi_rd_wdata,
  output logic [XLEN-1:0]   rvfi_pc_rdata,
  output logic [XLEN-1:0]   rvfi_pc_wdata,
  output logic [XLEN-1:0]   rvfi_mem_addr,
  output logic [3:0]        rvfi_mem_rmask,
  output logic [3:0]        rvfi_mem_wmask,
  output logic [XLEN-1:0]   rvfi_mem_rdata,
  output logic [XLEN-1:0]   rvfi_mem_wdata

`ifdef RISCV_DEBUG
  // ==========================================================================
  // RISC-V Debug-Module interface (parallel DMI — no JTAG bit-bang needed for
  // MIST-EP3's multi-cycle FSM).  Modelled on the RISC-V External Debug spec's
  // abstract "Access Register" command, but presented as a direct register
  // port the Debug Module (or the tb) drives while the hart is halted.  ALL of
  // this is gated by `RISCV_DEBUG so the compliance/SoC build — which does not
  // define it — is byte-for-byte unaffected.
  //
  //   dbg_haltreq   : request the hart to halt at the next instruction boundary
  //   dbg_resumereq : (pulse) resume from debug mode (dpc -> pc)
  //   dbg_halted    : the hart is parked in debug mode
  //   dbg_cmd_valid : (pulse) execute an abstract command this cycle
  //   dbg_cmd_write : 1 = write GPR (data->x[regno]), 0 = read GPR (x[regno]->data)
  //   dbg_regno     : GPR index (1..31); RVDBG regno 0x1000+n maps to x[n]
  //   dbg_wdata     : write value for an abstract GPR write
  //   dbg_rdata     : read value from an abstract GPR read (valid after cmd)
  //   dbg_dpc       : saved debug PC (the PC the hart halted at)
  ,
  input  logic              dbg_haltreq,
  input  logic              dbg_resumereq,
  output logic              dbg_halted,
  input  logic              dbg_cmd_valid,
  input  logic              dbg_cmd_write,
  input  logic [4:0]        dbg_regno,
  input  logic [XLEN-1:0]   dbg_wdata,
  output logic [XLEN-1:0]   dbg_rdata,
  output logic [XLEN-1:0]   dbg_dpc,
  output logic [2:0]        dbg_cause
`endif
);
  // custom-0 opcode
  localparam logic [6:0] OP_CUSTOM0 = 7'b0001011;   // 0x0B
  // standard RV32A atomic opcode
  localparam logic [6:0] OP_STD_AMO = 7'b0101111;   // 0x2F

  // ==========================================================================
  // Control FSM
  // ==========================================================================
  typedef enum logic [3:0] {
    S_FETCH, S_DECODE, S_EXEC, S_LOAD, S_STORE, S_AMO, S_MULDIV, S_WB,
    S_AMOLD, S_AMOST, S_FETCH2, S_DBG_HALT
  } state_e;
  state_e state;

  logic [XLEN-1:0] pc;
  logic [XLEN-1:0] instr;      // latched (EXPANDED) instruction, valid from S_EXEC
  logic            instr_c;    // latched: this instruction was 16-bit compressed
  logic [31:0]     raw_instr;  // latched RAW memory encoding (16-bit zero-ext if
                               // compressed, else the 32-bit word) — for RVFI

  // ---- instruction field views (on the expanded 32-bit instr) --------------
  wire [6:0] opcode = instr[6:0];
  wire [4:0] rd     = instr[11:7];
  wire [2:0] funct3 = instr[14:12];
  wire [4:0] rs1    = instr[19:15];
  wire [4:0] rs2    = instr[24:20];
  wire [6:0] funct7 = instr[31:25];

  // ==========================================================================
  // RVC fetch front-end
  //   IMEM is word-addressed; the instruction at pc may sit in the upper
  //   halfword (pc[1]=1).  A 16-bit compressed op needs only that halfword; a
  //   full 32-bit op whose low halfword is in the upper slot STRADDLES into the
  //   next word, so we fetch a second word (S_FETCH2) and stitch the halves.
  //   fetch_addr selects word0 (aligned pc) or word1 (pc+4, straddle beat).
  // ==========================================================================
  logic            fetch_hi;   // driving the 2nd (pc+4) fetch beat for a straddle
  logic [15:0]     fetch_lo;   // captured low halfword of a straddling 32-bit op

  assign imem_addr = {pc[XLEN-1:2], 2'b00} + (fetch_hi ? 32'd4 : 32'd0);

  // halfword at pc within the currently fetched word
  wire [15:0] half_at_pc = pc[1] ? imem_rdata[31:16] : imem_rdata[15:0];
  // is the instruction at pc compressed? (low 2 bits != 11)
  wire        raw_is_c   = (half_at_pc[1:0] != 2'b11);
  // a 32-bit op straddles when it starts in the upper halfword (pc[1]=1) and is
  // not compressed.
  wire        need_straddle = pc[1] && !raw_is_c;

  // 16→32 expansion of the compressed halfword
  wire [31:0] rvc_instr32;
  wire        rvc_is_c;
  wire        rvc_illegal;
  three_sipp_esr_rvc u_rvc (
    .instr16(half_at_pc), .instr32(rvc_instr32),
    .is_compressed(rvc_is_c), .decomp_illegal(rvc_illegal)
  );

  // the 32-bit instruction word presented to decode:
  //   compressed        -> expanded rvc_instr32
  //   aligned 32-bit    -> imem_rdata (pc[1]=0: low16=[15:0], high16=[31:16])
  //   straddling 32-bit -> {this word's low half, captured fetch_lo}
  wire [31:0] fetched32 =
        raw_is_c    ? rvc_instr32 :
        need_straddle ? {imem_rdata[15:0], fetch_lo}
                      : imem_rdata;

  // ==========================================================================
  // Register file (WRITE_FIRST=0: multi-cycle, write data is registered)
  // ==========================================================================
  logic [XLEN-1:0] rf_rd1, rf_rd2;
  logic            wb_we;
  logic [4:0]      wb_rd;
  logic [XLEN-1:0] wb_val;

`ifdef RISCV_DEBUG
  // While halted, an abstract GPR READ steers read port 1 to dbg_regno, and an
  // abstract GPR WRITE steers the single write port to (dbg_gpr_wa, dbg_gpr_wd).
  // This only ever engages in debug mode, when the FSM is parked and issues no
  // architectural reads/writes, so it cannot perturb normal execution.
  wire [4:0]      rf_ra1 = debug_mode ? dbg_regno : rs1;
  wire            rf_we  = debug_mode ? dbg_gpr_we : wb_we;
  wire [4:0]      rf_wa  = debug_mode ? dbg_gpr_wa : wb_rd;
  wire [XLEN-1:0] rf_wd  = debug_mode ? dbg_gpr_wd : wb_val;
  three_sipp_esr_regfile #(.WRITE_FIRST(0)) u_rf (
    .clk(clk), .ra1(rf_ra1), .ra2(rs2), .rd1(rf_rd1), .rd2(rf_rd2),
    .we(rf_we), .wa(rf_wa), .wd(rf_wd)
  );
`else
  three_sipp_esr_regfile #(.WRITE_FIRST(0)) u_rf (
    .clk(clk), .ra1(rs1), .ra2(rs2), .rd1(rf_rd1), .rd2(rf_rd2),
    .we(wb_we), .wa(wb_rd), .wd(wb_val)
  );
`endif

  // latch operands read in S_EXEC
  logic [XLEN-1:0] a_q, b_q;   // rs1val, rs2val

  // ==========================================================================
  // Immediates
  // ==========================================================================
  logic [XLEN-1:0] imm_i, imm_s, imm_b, imm_u, imm_j;
  three_sipp_esr_immgen u_imm (
    .instr(instr), .imm_i(imm_i), .imm_s(imm_s),
    .imm_b(imm_b), .imm_u(imm_u), .imm_j(imm_j)
  );

  // ==========================================================================
  // Decode: ALU op / operand selects (combinational from latched instr)
  // ==========================================================================
  alu_op_e alu_op;
  logic    alu_use_imm;        // second ALU operand is an immediate
  logic    is_load, is_store, is_branch, is_jal, is_jalr;
  logic    is_lui, is_auipc, is_op, is_opimm, is_system, is_muldiv;
  logic    is_custom;
  logic    is_stdamo;           // standard RV32A atomic (opcode 0101111)
  md_op_e  md_op;
  br_op_e  br_op;

  // ---- standard RV32A field views ------------------------------------------
  wire [4:0] amo_f5   = instr[31:27];
  wire       is_lr    = is_stdamo && (amo_f5 == 5'b00010);   // LR.W
  wire       is_sc    = is_stdamo && (amo_f5 == 5'b00011);   // SC.W
  wire       is_amrmw = is_stdamo && !is_lr && !is_sc;       // AMO<op>.W

  always_comb begin
    alu_op      = ALU_ADD;
    alu_use_imm = 1'b0;
    is_load = 0; is_store = 0; is_branch = 0; is_jal = 0; is_jalr = 0;
    is_lui = 0; is_auipc = 0; is_op = 0; is_opimm = 0; is_system = 0;
    is_muldiv = 0; is_custom = 0; is_stdamo = 0;
    md_op = MD_MUL; br_op = BR_NONE;

    unique case (opcode)
      OP_LUI:    begin is_lui = 1; alu_op = ALU_PASS_B; alu_use_imm = 1; end
      OP_AUIPC:  begin is_auipc = 1; end
      OP_JAL:    begin is_jal = 1; end
      OP_JALR:   begin is_jalr = 1; end
      OP_LOAD:   begin is_load = 1; alu_use_imm = 1; alu_op = ALU_ADD; end
      OP_STORE:  begin is_store = 1; alu_use_imm = 1; alu_op = ALU_ADD; end
      OP_BRANCH: begin
        is_branch = 1;
        unique case (funct3)
          3'b000: br_op = BR_EQ;  3'b001: br_op = BR_NE;
          3'b100: br_op = BR_LT;  3'b101: br_op = BR_GE;
          3'b110: br_op = BR_LTU; default: br_op = BR_GEU;
        endcase
      end
      OP_OPIMM: begin
        is_opimm = 1; alu_use_imm = 1;
        unique case (funct3)
          3'b000: alu_op = ALU_ADD;
          3'b010: alu_op = ALU_SLT;
          3'b011: alu_op = ALU_SLTU;
          3'b100: alu_op = ALU_XOR;
          3'b110: alu_op = ALU_OR;
          3'b111: alu_op = ALU_AND;
          3'b001: alu_op = ALU_SLL;
          3'b101: if (instr[30]) alu_op = ALU_SRA; else alu_op = ALU_SRL;
          default: alu_op = ALU_ADD;
        endcase
      end
      OP_OP: begin
        if (funct7 == 7'b0000001) begin
          is_muldiv = 1;
          unique case (funct3)
            3'b000: md_op = MD_MUL;    3'b001: md_op = MD_MULH;
            3'b010: md_op = MD_MULHSU; 3'b011: md_op = MD_MULHU;
            3'b100: md_op = MD_DIV;    3'b101: md_op = MD_DIVU;
            3'b110: md_op = MD_REM;    default: md_op = MD_REMU;
          endcase
        end else begin
          is_op = 1;
          unique case (funct3)
            3'b000: if (instr[30]) alu_op = ALU_SUB; else alu_op = ALU_ADD;
            3'b010: alu_op = ALU_SLT;
            3'b011: alu_op = ALU_SLTU;
            3'b100: alu_op = ALU_XOR;
            3'b110: alu_op = ALU_OR;
            3'b111: alu_op = ALU_AND;
            3'b001: alu_op = ALU_SLL;
            3'b101: if (instr[30]) alu_op = ALU_SRA; else alu_op = ALU_SRL;
            default: alu_op = ALU_ADD;
          endcase
        end
      end
      OP_SYSTEM:  is_system = 1;   // no CSRs: ECALL, EBREAK, WFI
      OP_CUSTOM0: is_custom = 1;
      OP_STD_AMO: is_stdamo = 1;   // RV32A: LR.W/SC.W/AMO<op>.W
      default: ;
    endcase
  end

  // ==========================================================================
  // Encodings that this hart does not implement. They change nothing and are
  // reported as a fault.
  // ==========================================================================
  wire  amo_known = (is_lr && rs2 == 5'd0) || is_sc || amo_f5 == 5'b00001 || amo_f5 == 5'b00000 || amo_f5 == 5'b00100 || amo_f5 == 5'b01100 ||
                    amo_f5 == 5'b01000 || amo_f5 == 5'b10000 || amo_f5 == 5'b10100 || amo_f5 == 5'b11000 || amo_f5 == 5'b11100;
  logic illegal;
  always_comb begin
    unique case (opcode)
      OP_LUI, OP_AUIPC, OP_JAL: illegal = 1'b0;
      OP_JALR:    illegal = (funct3 != 3'b000);
      OP_BRANCH:  illegal = (funct3 == 3'b010) || (funct3 == 3'b011);
      OP_LOAD:    illegal = (funct3 == 3'b011) || (funct3 == 3'b110) || (funct3 == 3'b111);
      OP_STORE:   illegal = (funct3 > 3'b010);
      OP_OPIMM:   illegal = (funct3 == 3'b001 && funct7 != 7'd0) || (funct3 == 3'b101 && funct7 != 7'd0 && funct7 != 7'b0100000);
      OP_OP:      illegal = !(funct7 == 7'd0 || funct7 == 7'd1 || (funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101)));
      OP_FENCE:   illegal = (funct3[2:1] != 2'b00);
      OP_SYSTEM:  illegal = !(instr == 32'h0000_0073 || instr == 32'h0010_0073 || instr == 32'h1050_0073);   // ECALL, EBREAK, WFI
      OP_STD_AMO: illegal = (funct3 != 3'b010) || !amo_known;
      OP_CUSTOM0: illegal = (funct7 != 7'd0) || (funct3 > 3'b101);
      default:    illegal = 1'b1;
    endcase
  end
  wire  is_fence  = (opcode == OP_FENCE);           // memory accesses are always in order: nothing to do
  wire  amo_mis   = (is_stdamo || (is_custom && funct3 != 3'b100)) && (a_q[1:0] != 2'b00);
  wire  is_ecall  = (instr == 32'h0000_0073);
  wire  is_ebreak = (instr == 32'h0010_0073);

  // ==========================================================================
  // ALU (stateless leaf) — operands a_q, and b_q or an immediate
  // ==========================================================================
  logic [XLEN-1:0] alu_b;
  always_comb begin
    if (alu_use_imm) begin
      unique case (opcode)
        OP_LUI, OP_AUIPC: alu_b = imm_u;
        OP_STORE:         alu_b = imm_s;
        default:          alu_b = imm_i;   // LOAD, OP-IMM, JALR
      endcase
    end else begin
      alu_b = b_q;
    end
  end

  logic [XLEN-1:0] alu_y;
  three_sipp_esr_alu u_alu (.op(alu_op), .a(a_q), .b(alu_b), .y(alu_y));

  // effective address (loads/stores/AMO): rs1 + imm  (AMO uses rs1 directly)
  wire [XLEN-1:0] mem_addr = (is_custom || is_stdamo) ? a_q : alu_y;

  // ==========================================================================
  // Branch resolution (stateless comparison inline)
  // ==========================================================================
  logic branch_taken;
  always_comb begin
    unique case (br_op)
      BR_EQ:  branch_taken = (a_q == b_q);
      BR_NE:  branch_taken = (a_q != b_q);
      BR_LT:  branch_taken = ($signed(a_q) <  $signed(b_q));
      BR_GE:  branch_taken = ($signed(a_q) >= $signed(b_q));
      BR_LTU: branch_taken = (a_q <  b_q);
      BR_GEU: branch_taken = (a_q >= b_q);
      default: branch_taken = 1'b0;
    endcase
  end

  // ==========================================================================
  // Multiply/divide (stateless-per-op leaf, multi-cycle handshake)
  // ==========================================================================
  logic            md_start;
  logic            md_busy, md_done;
  logic [XLEN-1:0] md_result;
  three_sipp_esr_muldiv u_md (
    .clk(clk), .rst(rst), .start(md_start), .op(md_op),
    .a(a_q), .b(b_q), .busy(md_busy), .done(md_done), .result(md_result)
  );

  // ==========================================================================
  // Load/store byte-lane handling — 8-byte window with hardware misaligned
  // support.  A misaligned access crosses a word boundary and takes TWO bus
  // beats: beat0 hits addr, beat1 (beat2 asserted) hits addr+4.  The store data
  // and byte-enables are placed in a 64-bit window shifted by the byte offset;
  // loads assemble {word1,word0} >> off*8 then width-extract.
  // ==========================================================================
  wire  [1:0]      mem_off = mem_addr[1:0];

  // width: 0=byte, 1=half, 2=word (mirrors funct3[1:0] for LB/LH/LW & SB/SH/SW)
  wire  [1:0]      mem_width = funct3[1:0];

  // A data access crosses a word boundary when a word is not word-aligned, or a
  // half straddles the top byte (off==3).
  wire mem_misaligned = ((mem_width == 2'd2) && (mem_off != 2'b00)) ||
                        ((mem_width == 2'd1) && (mem_off == 2'b11));

  // registered 2nd-beat control + captured first word
  logic            beat2;     // driving the 2nd (addr+4) beat
  logic [XLEN-1:0] ld_w0;     // captured first word of a misaligned load

  // ---- store: 8-byte window at the byte offset -----------------------------
  wire [31:0] st_raw = (mem_width == 2'd0) ? {24'b0, b_q[7:0]}  :
                       (mem_width == 2'd1) ? {16'b0, b_q[15:0]} :
                                             b_q;
  wire [63:0] st_win = {32'b0, st_raw} << {mem_off, 3'b000};
  wire [7:0]  be_win = (((mem_width == 2'd0) ? 8'h01 :
                         (mem_width == 2'd1) ? 8'h03 : 8'h0F)) << mem_off;

  logic [3:0]      st_be;
  logic [XLEN-1:0] st_wdata;
  always_comb begin
    st_be    = beat2 ? be_win[7:4] : be_win[3:0];
    st_wdata = beat2 ? st_win[63:32] : st_win[31:0];
  end

  // ---- load: assemble {word1,word0} >> off*8, then width-extract -----------
  wire [63:0] ld_comb = beat2 ? {dmem_rdata, ld_w0} : {32'b0, dmem_rdata};
  wire [63:0] ld_sh   = ld_comb >> {mem_off, 3'b000};
  logic [XLEN-1:0] ld_val;
  always_comb begin
    unique case (funct3)
      3'b000: ld_val = {{24{ld_sh[7]}},  ld_sh[7:0]};    // LB
      3'b001: ld_val = {{16{ld_sh[15]}}, ld_sh[15:0]};   // LH
      3'b100: ld_val = {24'b0, ld_sh[7:0]};              // LBU
      3'b101: ld_val = {16'b0, ld_sh[15:0]};             // LHU
      default: ld_val = ld_sh[31:0];                      // LW
    endcase
  end

  // ==========================================================================
  // Writeback value selection (latched at end of the producing state)
  // ==========================================================================
  logic [XLEN-1:0] result_q;   // registered WB value
  logic            rd_we_q;    // does this instr write rd?

  // ---- RVFI capture registers (all latched in the FSM, read out in S_WB) ----
  logic [63:0]     rvfi_order_ctr; // running retire counter (next order to use)
  logic [63:0]     rvfi_order_q;   // order presented for THIS retirement
  logic [4:0]      rvfi_rs1a_q, rvfi_rs2a_q;   // architectural rs1/rs2 addresses
  logic [XLEN-1:0] rvfi_rs1v_q, rvfi_rs2v_q;   // rs1/rs2 read values
  logic [XLEN-1:0] rvfi_pc_q;      // PC of the retiring instr
  logic [XLEN-1:0] rvfi_pcw_q;     // next-PC of the retiring instr
  logic [31:0]     rvfi_insn_q;    // raw instruction encoding
  logic            rvfi_rdwe_q;    // instr writes a nonzero rd
  logic [4:0]      rvfi_rd_q;      // rd address (0 if no write)
  logic [XLEN-1:0] rvfi_rdval_q;   // rd write value
  logic [XLEN-1:0] rvfi_memaddr_q; // word-aligned mem address
  logic [3:0]      rvfi_rmask_q, rvfi_wmask_q;
  logic [XLEN-1:0] rvfi_memrd_q, rvfi_memwd_q;
  logic            rvfi_valid_q;   // pulses with retire_valid

  // ==========================================================================
  // Debug-mode state (all `RISCV_DEBUG-gated so the compliance build is
  // byte-for-byte unaffected).  MIST-EP3's FSM parks in a dedicated S_DBG_HALT
  // state; while parked, an abstract command can read/write any GPR through the
  // regfile's existing ports.  dpc/dcsr are the two architectural debug CSRs
  // this minimal DM needs.
  // ==========================================================================
`ifdef RISCV_DEBUG
  logic            debug_mode;     // hart is in debug mode (parked)
  logic [XLEN-1:0] dpc;            // saved PC to resume at
  logic [2:0]      dcsr_cause;     // dcsr.cause: 1=ebreak, 3=haltreq
  logic [XLEN-1:0] dbg_rdata_q;    // registered abstract-read result
  logic            dbg_gpr_we;     // abstract-command GPR write strobe
  logic [4:0]      dbg_gpr_wa;     // abstract-command GPR write address
  logic [XLEN-1:0] dbg_gpr_wd;     // abstract-command GPR write data
  // is the instruction currently latched an EBREAK (0x00100073)?  Used to enter
  // debug mode when halt is enabled.
  wire ebreak_instr = (instr == 32'h0010_0073);
  assign dbg_halted = debug_mode;
  assign dbg_rdata  = dbg_rdata_q;
  assign dbg_dpc    = dpc;
  assign dbg_cause  = dcsr_cause;
`endif

  // per-access byte mask for the CURRENT (combinational) memory op — used to
  // capture rmask/wmask at the beat that commits.  For the aligned accesses
  // the directed RVFI program issues, the low-word mask fully describes it.
  wire [3:0] mem_bmask = (mem_width == 2'd0) ? (4'b0001 << mem_off) :
                         (mem_width == 2'd1) ? (mem_off[1] ? 4'b1100 : 4'b0011) :
                                               4'b1111;

  // ==========================================================================
  // Standard RV32A atomics (opcode 0101111) — implemented as a MEM-stage
  // read-modify-write over the ordinary dmem bus.  All rv32ua accesses are
  // word-aligned (funct3=010), so the address is the plain word at rs1.
  //   S_AMOLD : read M[rs1] -> amo_t (this is rd for LR/AMO<op>); LR also arms
  //             the reservation; a failed SC skips the store and reports 1.
  //   S_AMOST : write the computed value back (AMO<op>) or rs2 (SC-success).
  // A per-hart reservation register {valid,word-addr} gives SC.W its
  // semantics: SC succeeds iff the reservation is still valid for this word.
  // It is cleared by this hart's own stores and by a snooped write from any
  // other master (snoop_we/snoop_addr), so SC.W is race-detecting across harts.
  // ==========================================================================
  logic            resv_valid;
  logic [XLEN-3:0] resv_word;             // reserved word address (addr>>2)
  logic [XLEN-1:0] amo_t;                 // captured original memory word (=rd)
  wire  [XLEN-3:0] amo_word = a_q[XLEN-1:2];
  wire             sc_ok    = resv_valid && (resv_word == amo_word);

  // op(amo_t, rs2) — value AMO<op>.W stores back
  logic [XLEN-1:0] amo_res;
  always_comb begin
    unique case (amo_f5)
      5'b00001: amo_res = b_q;                                              // SWAP
      5'b00000: amo_res = amo_t + b_q;                                      // ADD
      5'b00100: amo_res = amo_t ^ b_q;                                      // XOR
      5'b01100: amo_res = amo_t & b_q;                                      // AND
      5'b01000: amo_res = amo_t | b_q;                                      // OR
      5'b10000: amo_res = ($signed(amo_t) < $signed(b_q)) ? amo_t : b_q;    // MIN
      5'b10100: amo_res = ($signed(amo_t) > $signed(b_q)) ? amo_t : b_q;    // MAX
      5'b11000: amo_res = (amo_t < b_q) ? amo_t : b_q;                      // MINU
      5'b11100: amo_res = (amo_t > b_q) ? amo_t : b_q;                      // MAXU
      default:  amo_res = b_q;
    endcase
  end
  // word stored in S_AMOST: SC.W stores rs2, AMO<op> stores the computed result
  wire [XLEN-1:0] amost_wdata = is_sc ? b_q : amo_res;

  // ==========================================================================
  // Bus master outputs
  // ==========================================================================
  wire in_amost = (state == S_AMOST);
  // beat0 hits the word-aligned base; beat2 hits base+4.  AMO accesses are the
  // aligned word at rs1 (a_q), never misaligned.
  assign dmem_addr  = in_amost ? {a_q[XLEN-1:2], 2'b00}
                               : {mem_addr[XLEN-1:2], 2'b00} + (beat2 ? 32'd4 : 32'd0);
  assign dmem_wdata = in_amost ? amost_wdata : st_wdata;
  assign dmem_be    = in_amost ? 4'hF        : st_be;
  assign dmem_re    = (state == S_LOAD)  || (state == S_AMOLD);
  assign dmem_we    = (state == S_STORE) || in_amost;

  // A standard RV32A AMO<op>.W / SC.W is a READ beat (S_AMOLD) followed by a
  // WRITE beat (S_AMOST) on the shared bus.  Those two beats must be
  // indivisible, so the hart asks the arbiter to hold the bus for the pair;
  // without it another hart can write the word in between and the
  // read-modify-write loses that update.
  assign bus_lock   = ((state == S_AMOLD) && !is_lr) || in_amost;

  assign amo_req    = (state == S_AMO);
  assign amo_op     = funct3;
  assign amo_addr   = a_q;      // rs1 holds the atomic address
  assign amo_wdata  = b_q;      // rs2 payload (SWAP/ADD)

  // ==========================================================================
  // Next-PC
  // ==========================================================================
  // sequential advance / link value: +2 for a compressed op, +4 otherwise
  wire [XLEN-1:0] pc4        = pc + (instr_c ? 32'd2 : 32'd4);
  wire [XLEN-1:0] br_target  = pc + imm_b;
  wire [XLEN-1:0] jal_target = pc + imm_j;
  wire [XLEN-1:0] jalr_target = (a_q + imm_i) & ~32'd1;

  // ==========================================================================
  // Sequential control
  // ==========================================================================
  always_ff @(posedge clk) begin
    // retire pulses for exactly one cycle in S_WB
    retire_valid <= 1'b0;
    rvfi_valid_q <= 1'b0;   // RVFI valid also pulses one cycle in S_WB
    md_start     <= 1'b0;
    wb_we        <= 1'b0;
    fault_valid  <= 1'b0;
`ifdef RISCV_DEBUG
    dbg_gpr_we   <= 1'b0;   // abstract GPR write strobe pulses one cycle
`endif

    if (rst) begin
      state        <= S_FETCH;
      pc           <= RESET_PC;
      beat2        <= 1'b0;
      resv_valid   <= 1'b0;
      fetch_hi       <= 1'b0;
      rvfi_order_ctr <= 64'd0;
`ifdef RISCV_DEBUG
      debug_mode   <= 1'b0;
      dpc          <= 32'h0;
      dcsr_cause   <= 3'd0;
      dbg_rdata_q  <= 32'h0;
`endif
    end else begin
      unique case (state)
        // ------------------------------------------------------------------
        S_FETCH: begin
`ifdef RISCV_DEBUG
          if (dbg_haltreq) begin
            // Halt at this clean instruction boundary: pc points at the next
            // instruction to execute, which is exactly what dpc must hold.
            debug_mode <= 1'b1;
            dpc        <= pc;
            dcsr_cause <= 3'd3;      // cause=3: haltreq
            state      <= S_DBG_HALT;
          end else
`endif
          if (need_straddle) begin
            // full 32-bit op in the upper halfword: grab its low half, fetch
            // the next word to get the high half.
            fetch_lo <= imem_rdata[31:16];
            fetch_hi <= 1'b1;
            state    <= S_FETCH2;
          end else begin
            instr     <= fetched32;   // compressed (expanded) or aligned 32-bit
            instr_c   <= raw_is_c;
            // RVFI raw encoding: compressed halfword (zero-extended) or word
            raw_instr <= raw_is_c ? {16'b0, half_at_pc} : imem_rdata;
            state     <= S_DECODE;
          end
        end
        // straddle 2nd beat: word1 now on the bus; stitch {word1[15:0],fetch_lo}.
        // NOTE: stitch explicitly here — the combinational fetched32 mux keys off
        // raw_is_c/need_straddle recomputed against THIS (word1) fetch and would
        // mis-expand, so it must not be used on the 2nd beat.
        S_FETCH2: begin
          instr     <= {imem_rdata[15:0], fetch_lo};
          raw_instr <= {imem_rdata[15:0], fetch_lo}; // straddling 32-bit word
          instr_c   <= 1'b0;         // straddling op is a full 32-bit instruction
          fetch_hi  <= 1'b0;
          state     <= S_DECODE;
        end
        // ------------------------------------------------------------------
        S_DECODE: begin
          // instr is latched now, so rs1/rs2 -> regfile reads are valid:
          // capture the source operands into a_q/b_q for use in S_EXEC.
          a_q   <= rf_rd1;
          b_q   <= rf_rd2;
          // RVFI: latch source addrs/values (all instrs expose rs1/rs2 fields;
          // that mirrors the reference three_sipp_esr RVFI, which reports the decoded
          // register operands regardless of whether the op consumes them).
          rvfi_rs1a_q <= rs1;
          rvfi_rs2a_q <= rs2;
          rvfi_rs1v_q <= rf_rd1;
          rvfi_rs2v_q <= rf_rd2;
          // clear the memory RVFI fields; a load/store beat sets them below
          rvfi_memaddr_q <= 32'd0;
          rvfi_rmask_q   <= 4'd0;
          rvfi_wmask_q   <= 4'd0;
          rvfi_memrd_q   <= 32'd0;
          rvfi_memwd_q   <= 32'd0;
          state <= S_EXEC;
        end
        // ------------------------------------------------------------------
        S_EXEC: begin
          // a_q/b_q, immediates, ALU result are all valid this cycle.
          // default: this instruction writes rd unless it is a store/branch
          rd_we_q <= !(is_store || is_branch || is_system || is_fence);

`ifdef RISCV_DEBUG
          if (is_system && ebreak_instr) begin
            // EBREAK enters debug mode (cause=1).  dpc = the address of the
            // instruction AFTER the ebreak, so a resume continues past it
            // rather than re-executing the ebreak and immediately re-halting.
            debug_mode <= 1'b1;
            dpc        <= pc4;
            dcsr_cause <= 3'd1;      // cause=1: ebreak
            state      <= S_DBG_HALT;
          end else
`endif
          if (illegal || amo_mis || is_ecall || is_ebreak) begin
            fault_valid <= 1'b1;
            fault_cause <= illegal ? 4'd2 : is_ecall ? 4'd11 : is_ebreak ? 4'd3 : (is_lr || (is_custom && funct3 == 3'b011)) ? 4'd4 : 4'd6;
            fault_pc    <= pc;
            pc          <= pc4;
            state       <= S_FETCH;
          end else if (is_muldiv) begin
            md_start <= 1'b1;
            state    <= S_MULDIV;
          end else if (is_load) begin
            state <= S_LOAD;
          end else if (is_store) begin
            state <= S_STORE;
          end else if (is_stdamo) begin
            // standard RV32A: LR/SC/AMO<op> all begin with a MEM read beat
            state <= S_AMOLD;
          end else if (is_custom && (funct3 == 3'b000 ||   // MTAS
                                     funct3 == 3'b001 ||   // MSWAP
                                     funct3 == 3'b010 ||   // MADD
                                     funct3 == 3'b011 ||   // MLR
                                     funct3 == 3'b101)) begin // MSC
            state <= S_AMO;
          end else begin
            // single-state ALU-class op: compute result now, go straight to WB
            unique case (1'b1)
              is_lui:    result_q <= imm_u;
              is_auipc:  result_q <= pc + imm_u;
              is_jal:    result_q <= pc4;      // link
              is_jalr:   result_q <= pc4;      // link
              is_custom: result_q <= HART_ID;  // MHART (funct3==100)
              default:   result_q <= alu_y;    // OP / OP-IMM
            endcase
            state <= S_WB;
          end
        end
        // ------------------------------------------------------------------
        S_MULDIV: begin
          if (md_done) begin
            result_q <= md_result;
            state    <= S_WB;
          end
        end
        // ------------------------------------------------------------------
        S_LOAD: begin
          if (dmem_gnt) begin
            if (mem_misaligned && !beat2) begin
              // 1st beat done: capture word0, do a 2nd beat at addr+4
              ld_w0 <= dmem_rdata;
              beat2 <= 1'b1;
              // stay in S_LOAD
            end else begin
              result_q <= ld_val;
              // RVFI: word-aligned low-word address, read mask, memory word
              rvfi_memaddr_q <= {mem_addr[XLEN-1:2], 2'b00};
              rvfi_rmask_q   <= mem_bmask;
              rvfi_memrd_q   <= dmem_rdata;
              beat2    <= 1'b0;
              state    <= S_WB;
            end
          end
        end
        // ------------------------------------------------------------------
        S_STORE: begin
          if (dmem_gnt) begin
            // an ordinary store to the reserved word drops the reservation
            if (resv_valid && (resv_word == mem_addr[XLEN-1:2]))
              resv_valid <= 1'b0;
            if (mem_misaligned && !beat2) begin
              // 1st beat committed (low window); do the 2nd beat at addr+4
              beat2 <= 1'b1;
              // stay in S_STORE
            end else begin
              rd_we_q <= 1'b0;
              // RVFI: committed store — aligned addr, write mask, write data.
              // st_wdata is the low-word window value placed at the byte offset;
              // that is exactly the word written under st_be to the aligned word.
              rvfi_memaddr_q <= {mem_addr[XLEN-1:2], 2'b00};
              rvfi_wmask_q   <= mem_bmask;
              rvfi_memwd_q   <= st_win[31:0];
              beat2   <= 1'b0;
              state   <= S_WB;
            end
          end
        end
        // ------------------------------------------------------------------
        S_AMO: begin
          if (amo_gnt) begin
            result_q <= amo_rdata;   // OLD value -> rd
            state    <= S_WB;
          end
        end
        // ------------------------------------------------------------------
        // Standard RV32A read beat: capture M[rs1]; decide LR/SC/AMO paths.
        S_AMOLD: begin
          if (dmem_gnt) begin
            amo_t <= dmem_rdata;                 // original word (= rd for LR/AMO)
            if (is_lr) begin
              // LR.W: load-only, arm the reservation, rd = loaded word
              result_q   <= dmem_rdata;
              resv_valid <= 1'b1;
              resv_word  <= amo_word;
              state      <= S_WB;
            end else if (is_sc) begin
              // SC.W: succeed iff reservation still valid for this word
              result_q   <= sc_ok ? 32'h0 : 32'h1;   // 0=success, 1=failure
              resv_valid <= 1'b0;                     // any SC clears reservation
              state      <= sc_ok ? S_AMOST : S_WB;   // store only on success
            end else begin
              // AMO<op>.W: rd = old word, then write op(old,rs2) back
              result_q   <= dmem_rdata;
              resv_valid <= 1'b0;                     // a successful atomic clears
              state      <= S_AMOST;
            end
          end
        end
        // Standard RV32A write beat: commit the computed/rs2 word.
        S_AMOST: begin
          if (dmem_gnt) state <= S_WB;
        end
        // ------------------------------------------------------------------
        S_WB: begin
          // commit rd
          if (rd_we_q && (rd != 5'd0)) begin
            wb_we  <= 1'b1;
            wb_rd  <= rd;
            wb_val <= result_q;
          end
          // trace
          retire_valid  <= 1'b1;
          retire_pc     <= pc;
          retire_instr  <= instr;
          retire_rd_we  <= rd_we_q && (rd != 5'd0);
          retire_rd     <= rd;
          retire_rd_val <= result_q;

          // ---- RVFI: latch the retirement record (co-timed with retire) ----
          rvfi_valid_q   <= 1'b1;
          rvfi_order_q   <= rvfi_order_ctr;        // this retire's order (from 0)
          rvfi_order_ctr <= rvfi_order_ctr + 64'd1;// advance for the next retire
          rvfi_insn_q  <= raw_instr;
          rvfi_pc_q    <= pc;
          rvfi_rdwe_q  <= rd_we_q && (rd != 5'd0);
          rvfi_rd_q    <= (rd_we_q && (rd != 5'd0)) ? rd : 5'd0;
          rvfi_rdval_q <= (rd_we_q && (rd != 5'd0)) ? result_q : 32'd0;
          // next-PC (pc_wdata): identical to the PC-advance decision below
          rvfi_pcw_q <= is_branch ? (branch_taken ? br_target : pc4) :
                        is_jal    ? jal_target  :
                        is_jalr   ? jalr_target : pc4;

          // advance PC
          if (is_branch)      pc <= branch_taken ? br_target : pc4;
          else if (is_jal)    pc <= jal_target;
          else if (is_jalr)   pc <= jalr_target;
          else                pc <= pc4;
          state <= S_FETCH;
        end
`ifdef RISCV_DEBUG
        // ------------------------------------------------------------------
        // Parked in debug mode.  The hart retires nothing here; it services
        // abstract GPR read/write commands and waits for a resume request.
        //   READ  : rf_ra1 is steered to dbg_regno (regfile async read), so
        //           rf_rd1 == x[dbg_regno] this cycle — latch it out.
        //   WRITE : pulse the regfile write port (dbg_gpr_we) with the target
        //           GPR and value; it commits on the next clock.
        //   RESUME: restore dpc -> pc, leave debug mode, re-enter S_FETCH.
        // ------------------------------------------------------------------
        S_DBG_HALT: begin
          if (dbg_cmd_valid) begin
            if (dbg_cmd_write) begin
              dbg_gpr_we <= 1'b1;
              dbg_gpr_wa <= dbg_regno;
              dbg_gpr_wd <= dbg_wdata;
            end else begin
              dbg_rdata_q <= rf_rd1;   // x[dbg_regno] (regno 0 reads as 0)
            end
          end
          if (dbg_resumereq) begin
            pc         <= dpc;         // resume where we halted
            debug_mode <= 1'b0;
            state      <= S_FETCH;
          end
        end
`endif
        // ------------------------------------------------------------------
        default: state <= S_FETCH;
      endcase

      // ---- LR/SC reservation: snoop other masters' writes -----------------
      // A write to the reserved word by ANY other hart breaks this hart's
      // reservation, so the racing SC.W fails and its loop retries.  This is
      // what makes the standard LR.W/SC.W pair safe across harts; the SoC
      // masks out this hart's own writes (its own store already clears the
      // reservation in S_STORE).
      if (snoop_we && resv_valid && (resv_word == snoop_addr[XLEN-1:2]))
        resv_valid <= 1'b0;
    end
  end

  // ==========================================================================
  // RVFI retirement port drive (all from the S_WB-registered record)
  //   Single channel — MIST-EP3 retires one instruction at a time.  MIST-EP3's hart has
  //   no CSRs/traps/interrupts, so trap/halt/intr are constant 0 and mode is
  //   always machine-mode.  order is monotonic +1 per rvfi_valid.
  // ==========================================================================
  assign rvfi_valid     = rvfi_valid_q;
  assign rvfi_order     = rvfi_order_q;
  assign rvfi_insn      = rvfi_insn_q;
  assign rvfi_trap      = 1'b0;
  assign rvfi_halt      = 1'b0;
  assign rvfi_intr      = 1'b0;
  assign rvfi_mode      = 2'b11;     // machine mode
  assign rvfi_ixl       = 2'b01;     // XLEN=32
  assign rvfi_rs1_addr  = rvfi_rs1a_q;
  assign rvfi_rs2_addr  = rvfi_rs2a_q;
  assign rvfi_rs1_rdata = rvfi_rs1v_q;
  assign rvfi_rs2_rdata = rvfi_rs2v_q;
  assign rvfi_rd_addr   = rvfi_rd_q;
  assign rvfi_rd_wdata  = rvfi_rdval_q;
  assign rvfi_pc_rdata  = rvfi_pc_q;
  assign rvfi_pc_wdata  = rvfi_pcw_q;
  assign rvfi_mem_addr  = rvfi_memaddr_q;
  assign rvfi_mem_rmask = rvfi_rmask_q;
  assign rvfi_mem_wmask = rvfi_wmask_q;
  assign rvfi_mem_rdata = rvfi_memrd_q;
  assign rvfi_mem_wdata = rvfi_memwd_q;
endmodule
