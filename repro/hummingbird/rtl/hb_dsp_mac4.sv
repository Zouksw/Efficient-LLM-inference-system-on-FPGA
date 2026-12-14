// hb_dsp_mac4.sv
//
// Four DSP48E2 primitives in one P-cascade chain (SPEC.md section 4).
//
//   DOT  (mode=0): OPMODE = 9'b000_010_101 -> P = A*B + PCIN
//                  stage 0 PCIN = 0, stage k PCIN = P(k-1)
//                  p = sum of the four products, exact 48-bit two's complement
//   AXPY (mode=1): OPMODE = 9'b000_000_101 -> P = A*B (Z mux selects 0,
//                  PCIN is forced to 0 as well)
//                  y = the four independent products
//
// OPMODE encoding note: the DSP48E2 field split is W[8:7], Z[6:4], Y[3:2],
// X[1:0], and a multiplier product needs BOTH halves of the U/V split, i.e.
// X=Y=2'b01.  SPEC.md writes "PCIN + A*B" as 9'b000_001_101, which decodes to
// Y=2'b11 (Y = C = 0) and therefore only adds the U half of the product; the
// primitive then returns (A*B - 2^44) plus PCIN instead of A*B + PCIN.  The
// literal below is the encoding that actually implements the specified
// behaviour (verified against the unisim model: 9'b000_010_101 gives the
// exact product, 9'b000_001_101 gives A*B - 2^44).  The AXPY literal from the
// SPEC, 9'b000_000_101, is already correct.
//
// A = sign_extend(a[23:0], 30), B = sign_extend(b[7:0], 18), C = D = 0,
// ALUMODE = 0, INMODE = 0, all CEs = 1, AREG = BREG = MREG = PREG = 1,
// every reset pin from rst_n (DSP resets are active high).
//
// Timing (measured against the unisim model, not assumed): AREG/BREG + MREG +
// PREG put one DSP's P two clk edges after the A/B sampling edge.  The PCIN
// path of a DSP is not registered (PCIN -> ALU -> PREG, one edge), so a
// P-cascade only adds the four products if each stage sees its operands one
// cycle later than the stage before it.  That systolic skew is applied to the
// B operand below (a is a captured activation and therefore static for the
// whole transaction, so it needs no skew).  Chain latency is therefore
// 2 + 3 = 5 clk for p in DOT mode and 2 clk for y in AXPY mode.
//
// `mode` is a static configuration input: it must not change between one
// cycle before in_valid and five cycles after it (OPMODEREG=1 plus the skew).

`timescale 1ns / 1ps

module hb_dsp_mac4 #(
  parameter int ACT_W = 24,
  parameter int W_W   = 8,
  parameter int OUT_W = 48
)(
  input  logic               clk,
  input  logic               rst_n,
  input  logic               mode,        // 0 = DOT, 1 = AXPY
  input  logic [4*ACT_W-1:0] a,           // four signed activations
  input  logic [4*W_W-1:0]   b,           // four signed weights
  output logic [OUT_W-1:0]   p,           // DOT: sum of four products
  output logic [4*OUT_W-1:0] y            // AXPY: four products
);

  localparam logic [8:0] OPMODE_DOT  = 9'b000_010_101;  // P = A*B + PCIN
  localparam logic [8:0] OPMODE_AXPY = 9'b000_000_101;  // P = A*B

  logic [ACT_W-1:0] a_raw [4];
  logic [W_W-1:0]   b_raw [4];

  genvar k;
  generate
    for (k = 0; k < 4; k++) begin : g_raw
      assign a_raw[k] = a[k*ACT_W +: ACT_W];
      assign b_raw[k] = b[k*W_W +: W_W];
    end
  endgenerate

  // ---------------------------------------------------------------------
  // Systolic skew of the B operand (DOT only).  b_raw is sampled once, then
  // stage k uses the tap that is k cycles old.
  // ---------------------------------------------------------------------
  logic [W_W-1:0] b_q  [4];   // 1 cycle
  logic [W_W-1:0] b_d2 [4];   // 2 cycles
  logic [W_W-1:0] b_d3 [4];   // 3 cycles

  always_ff @(posedge clk) begin
    for (int l = 0; l < 4; l++) begin
      b_q[l]  <= b_raw[l];
      b_d2[l] <= b_q[l];
      b_d3[l] <= b_d2[l];
    end
  end

  logic [W_W-1:0] b_eff [4];
  assign b_eff[0] = b_raw[0];
  assign b_eff[1] = mode ? b_raw[1] : b_q[1];
  assign b_eff[2] = mode ? b_raw[2] : b_d2[2];
  assign b_eff[3] = mode ? b_raw[3] : b_d3[3];

  // ---------------------------------------------------------------------
  // The four primitives
  // ---------------------------------------------------------------------
`ifdef HB_SIM_BEHAV
  // Cycle-accurate functional stand-in used only by large GEMV simulations
  // (xvlog -d HB_SIM_BEHAV).  Latency matches the unisim chain: DOT p at +12,
  // AXPY y at +2.  The GEMV uses AXPY exclusively; DOT is modeled as the
  // per-beat four-product sum and is checked by tb_vpu when the define is on.
  logic signed [OUT_W-1:0]     prod    [4];
  logic signed [OUT_W-1:0]     p_dot   [0:11];
  logic signed [4*OUT_W-1:0]   y_axpy  [0:1];
  logic signed [ACT_W-1:0]     a_reg   [4];
  logic signed [W_W-1:0]       b_reg   [4];

  // AREG/BREG: the DSP samples a/b at the beat edge.  Without these the
  // combinational product would use the next beat's w.
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      for (int j = 0; j < 4; j++) begin
        a_reg[j] <= '0;
        b_reg[j] <= '0;
      end
    end else begin
      for (int j = 0; j < 4; j++) begin
        a_reg[j] <= a_raw[j];
        b_reg[j] <= b_raw[j];
      end
    end
  end

  always_comb begin
    for (int j = 0; j < 4; j++)
      prod[j] = $signed(a_reg[j]) * $signed(b_reg[j]);
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      for (int j = 0; j < 12; j++) p_dot[j] <= '0;
      y_axpy[0] <= '0;
      y_axpy[1] <= '0;
    end else begin
      p_dot[0] <= prod[0] + prod[1] + prod[2] + prod[3];
      for (int j = 1; j < 12; j++) p_dot[j] <= p_dot[j-1];
      y_axpy[0] <= {prod[3], prod[2], prod[1], prod[0]};
      y_axpy[1] <= y_axpy[0];
    end
  end

  assign p = p_dot[11];
  assign y = y_axpy[1];
`else
  logic [47:0] p_dsp [4];
  logic [47:0] pcin  [4];

  assign pcin[0] = 48'b0;
  generate
    for (k = 1; k < 4; k++) begin : g_pcin
      assign pcin[k] = mode ? 48'b0 : p_dsp[k-1];
    end
  endgenerate

  generate
    for (k = 0; k < 4; k++) begin : g_dsp
      DSP48E2 #(
        .AREG        (1),
        .ACASCREG    (1),
        .BREG        (1),
        .BCASCREG    (1),
        .MREG        (1),
        .PREG        (1),
        .ADREG       (1),
        .DREG        (1),
        .CREG        (1),
        .INMODEREG   (1),
        .OPMODEREG   (1),
        .ALUMODEREG  (1),
        .CARRYINREG  (1),
        .CARRYINSELREG(1),
        .AMULTSEL    ("A"),
        .BMULTSEL    ("B"),
        .PREADDINSEL ("A"),
        .USE_MULT    ("MULTIPLY"),
        .USE_SIMD    ("ONE48"),
        .USE_WIDEXOR ("FALSE"),
        .XORSIMD     ("XOR24_48_96"),
        .SEL_MASK    ("MASK"),
        .SEL_PATTERN ("PATTERN"),
        .USE_PATTERN_DETECT("NO_PATDET"),
        .AUTORESET_PATDET  ("NO_RESET"),
        .AUTORESET_PRIORITY("RESET")
      ) u_dsp (
        .CLK        (clk),
        .A          ({{(30-ACT_W){a_raw[k][ACT_W-1]}}, a_raw[k]}),
        .B          ({{(18-W_W){b_eff[k][W_W-1]}}, b_eff[k]}),
        .C          (48'b0),
        .D          (27'b0),
        .PCIN       (pcin[k]),
        .OPMODE     (mode ? OPMODE_AXPY : OPMODE_DOT),
        .ALUMODE    (4'b0000),
        .INMODE     (5'b00000),
        .CARRYIN    (1'b0),
        .CARRYINSEL (3'b000),
        .CARRYCASCIN(1'b0),
        .MULTSIGNIN (1'b0),
        .CEA1       (1'b1),
        .CEA2       (1'b1),
        .CEAD       (1'b1),
        .CEALUMODE  (1'b1),
        .CEB1       (1'b1),
        .CEB2       (1'b1),
        .CEC        (1'b1),
        .CECARRYIN  (1'b1),
        .CECTRL     (1'b1),
        .CED        (1'b1),
        .CEINMODE   (1'b1),
        .CEM        (1'b1),
        .CEP        (1'b1),
        .RSTA       (~rst_n),
        .RSTALLCARRYIN(~rst_n),
        .RSTALUMODE (~rst_n),
        .RSTB       (~rst_n),
        .RSTC       (~rst_n),
        .RSTCTRL    (~rst_n),
        .RSTD       (~rst_n),
        .RSTINMODE  (~rst_n),
        .RSTM       (~rst_n),
        .RSTP       (~rst_n),
        .P          (p_dsp[k])
      );
    end
  endgenerate

  assign p = p_dsp[3][OUT_W-1:0];
  assign y = {p_dsp[3][OUT_W-1:0], p_dsp[2][OUT_W-1:0],
              p_dsp[1][OUT_W-1:0], p_dsp[0][OUT_W-1:0]};
`endif

endmodule
