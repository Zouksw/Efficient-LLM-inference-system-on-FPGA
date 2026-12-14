// hb_vpu.sv
//
// 128-lane INT24 x INT8 DOT / AXPY engine (SPEC.md section 5).
//
//   32 chains x 4 lanes, one hb_dsp_mac4 (four DSP48E2) per chain.
//
//   DOT  : 32 chain sums -> 31-add pipelined binary tree -> 4-entry ring
//          accumulator selected by acc_sel; dot = tree_sum + acc[acc_sel].
//          out_valid is asserted 17 cycles after in_valid.
//   AXPY : 128 independent products -> 128 accumulators cleared by acc_clear;
//          every accepted w adds s*w[i], y is the cumulative vector.
//          out_valid is asserted 5 cycles after in_valid.
//
// Latency (measured against the unisim DSP48E2, see tb_vpu.sv/probe3):
//   DOT : 12 (systolic P-cascade, see hb_dsp_mac4.sv) + 5 adder-tree stages
//         (the ring-accumulator add folds into the last one) = 17.
//   AXPY: 2 (parallel DSP products) + 3 (product registers, accumulate) = 5.
//
// mode must be stable around every transaction (it is a static configuration
// input, not a per-beat signal).  x/s are captured by load_x/load_s and must
// stay constant while a transaction that uses them is in flight.

`timescale 1ns / 1ps

module hb_vpu #(
  parameter int LANES = 128,
  parameter int CHAIN = 4,
  parameter int ACT_W = 24,
  parameter int W_W   = 8,
  parameter int OUT_W = 48
)(
  input  logic clk,
  input  logic rst_n,
  input  logic mode,                    // 0 = DOT, 1 = AXPY
  input  logic load_x,                  // capture x
  input  logic [LANES*ACT_W-1:0] x,
  input  logic load_s,                  // capture s
  input  logic [ACT_W-1:0] s,
  input  logic acc_clear,               // synchronous clear of the AXPY bank
  input  logic [1:0] acc_sel,           // DOT ring accumulator select
  input  logic in_valid,
  input  logic [LANES*W_W-1:0] w,
  output logic out_valid,
  output logic [OUT_W-1:0] dot,
  output logic [LANES*OUT_W-1:0] y
);

  localparam int NCHAIN = LANES / CHAIN;

  // Measured against the unisim DSP48E2 chain (probe3): the four-stage
  // P-cascade plus the B-operand skew makes the final chain sum valid 12 clk
  // after the in_valid edge.  The adder tree then needs five more stages.
  localparam int MAC_DOT_LAT  = 12;  // in_valid -> p of hb_dsp_mac4
  localparam int MAC_AXPY_LAT = 2;   // in_valid -> y of hb_dsp_mac4
  localparam int TREE_STAGES  = 5;   // 32 -> 1, 31 adds, 5 pipeline stages
  localparam int LAT_DOT      = MAC_DOT_LAT + TREE_STAGES;  // 17
  localparam int LAT_AXPY     = 5;

  // ---------------------------------------------------------------------
  // Operand capture
  // ---------------------------------------------------------------------
  logic [LANES*ACT_W-1:0] x_q;
  logic [ACT_W-1:0]       s_q;

  always_ff @(posedge clk) begin
    if (load_x) x_q <= x;
    if (load_s) s_q <= s;
  end

  // DOT multiplies the whole 128-lane activation vector, AXPY multiplies the
  // scalar s by the weight vector.
  logic [LANES*ACT_W-1:0] a_bus;
  generate
    for (genvar gl = 0; gl < LANES; gl++) begin : g_abus
      assign a_bus[gl*ACT_W +: ACT_W] = mode ? s_q : x_q[gl*ACT_W +: ACT_W];
    end
  endgenerate

  // ---------------------------------------------------------------------
  // 32 DSP chains
  // ---------------------------------------------------------------------
  logic [47:0]            chain_p    [NCHAIN];
  logic [4*OUT_W-1:0]     chain_y    [NCHAIN];
  logic [LANES*OUT_W-1:0] chain_y_flat;

  generate
    for (genvar gc = 0; gc < NCHAIN; gc++) begin : g_chain
      hb_dsp_mac4 #(.ACT_W(ACT_W), .W_W(W_W), .OUT_W(48)) u_mac (
        .clk   (clk),
        .rst_n (rst_n),
        .mode  (mode),
        .a     (a_bus[gc*CHAIN*ACT_W +: CHAIN*ACT_W]),
        .b     (w[gc*CHAIN*W_W +: CHAIN*W_W]),
        .p     (chain_p[gc]),
        .y     (chain_y[gc])
      );
      assign chain_y_flat[gc*CHAIN*OUT_W +: CHAIN*OUT_W] = chain_y[gc];
    end
  endgenerate

  // ---------------------------------------------------------------------
  // Valid pipelines.  dq[k] is high k cycles after the in_valid edge, i.e.
  // exactly the pre-edge value an enable needs to fire one edge later.
  // ---------------------------------------------------------------------
  logic [LAT_DOT:0]  dq;
  logic [LAT_AXPY:0] aq;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      dq <= '0;
      aq <= '0;
    end else begin
      dq <= {dq[LAT_DOT-1:0],  in_valid & ~mode};
      aq <= {aq[LAT_AXPY-1:0], in_valid &  mode};
    end
  end

  // acc_sel travels with the DOT transaction, aligned with the ring add at
  // edge E+LAT_DOT, so it must be the pre-edge value at E+LAT_DOT.
  localparam int SEL_DELAY = LAT_DOT;   
  logic [1:0] sel_q [SEL_DELAY];

  always_ff @(posedge clk) begin
    sel_q[0] <= acc_sel;
    for (int i = 1; i < SEL_DELAY; i++) sel_q[i] <= sel_q[i-1];
  end

  // ---------------------------------------------------------------------
  // DOT : 31-add binary tree, one level per stage, ring accumulator in the
  //       last stage (two add levels there).
  //   stage 1 (edge E+6) : 32 -> 16
  //   stage 2 (edge E+7) : 16 ->  8
  //   stage 3 (edge E+8) :  8 ->  4
  //   stage 4 (edge E+9) :  4 ->  2
  //   stage 5 (edge E+10):  2 ->  1 + acc[acc_sel]  -> dot, acc[acc_sel]
  // ---------------------------------------------------------------------
  logic signed [OUT_W-1:0] t1 [16];
  logic signed [OUT_W-1:0] t2 [8];
  logic signed [OUT_W-1:0] t3 [4];
  logic signed [OUT_W-1:0] t4 [2];
  logic signed [OUT_W-1:0] racc [4];        // ring accumulator
  logic signed [OUT_W-1:0] l5_sum;
  logic signed [OUT_W-1:0] ring_sum;

  assign l5_sum   = t4[0] + t4[1];
  assign ring_sum = l5_sum + racc[sel_q[SEL_DELAY-1]];

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      for (int i = 0; i < 4; i++) racc[i] <= '0;
    end else begin
      if (acc_clear) begin
        for (int i = 0; i < 4; i++) racc[i] <= '0;
      end
      if (dq[MAC_DOT_LAT+0]) begin                        // 32 -> 16
        for (int i = 0; i < 16; i++) t1[i] <= chain_p[2*i] + chain_p[2*i+1];
      end
      if (dq[MAC_DOT_LAT+1]) begin                        // 16 -> 8
        for (int i = 0; i < 8; i++) t2[i] <= t1[2*i] + t1[2*i+1];
      end
      if (dq[MAC_DOT_LAT+2]) begin                        // 8 -> 4
        for (int i = 0; i < 4; i++) t3[i] <= t2[2*i] + t2[2*i+1];
      end
      if (dq[MAC_DOT_LAT+3]) begin                        // 4 -> 2
        t4[0] <= t3[0] + t3[1];
        t4[1] <= t3[2] + t3[3];
      end
      if (dq[MAC_DOT_LAT+4]) begin                        // 2 -> 1 + ring
        racc[sel_q[SEL_DELAY-1]] <= ring_sum;
      end
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      dot <= '0;
    end else if (dq[MAC_DOT_LAT+4]) begin
      dot <= ring_sum;
    end
  end

  // ---------------------------------------------------------------------
  // AXPY : 128 product registers (two deep) + 128 accumulators
  //   products valid at E+2, E+3 into prod_q, E+4 into prod_q2, accumulate
  //   at E+5 together with out_valid.
  // ---------------------------------------------------------------------
  logic signed [OUT_W-1:0] prod_q  [LANES];
  logic signed [OUT_W-1:0] prod_q2 [LANES];
  logic signed [OUT_W-1:0] yacc    [LANES];

  always_ff @(posedge clk) begin
    if (aq[MAC_AXPY_LAT]) begin
      for (int l = 0; l < LANES; l++)
        prod_q[l] <= chain_y_flat[l*OUT_W +: OUT_W];
    end
    if (aq[MAC_AXPY_LAT+1]) begin
      for (int l = 0; l < LANES; l++) prod_q2[l] <= prod_q[l];
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n || acc_clear) begin
      for (int l = 0; l < LANES; l++) yacc[l] <= '0;
    end else if (aq[MAC_AXPY_LAT+2]) begin
      for (int l = 0; l < LANES; l++) yacc[l] <= yacc[l] + prod_q2[l];
    end
  end

  generate
    for (genvar gl = 0; gl < LANES; gl++) begin : g_y
      assign y[gl*OUT_W +: OUT_W] = yacc[gl];
    end
  endgenerate

  assign out_valid = dq[LAT_DOT] | aq[LAT_AXPY];

  // synopsys translate_off
  initial begin
    if (TREE_STAGES != 5) $error("hb_vpu: 32-chain tree needs 5 stages");
  end
  // synopsys translate_on

endmodule
