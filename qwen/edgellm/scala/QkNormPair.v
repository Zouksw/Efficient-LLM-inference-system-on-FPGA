// Generator : SpinalHDL v1.11.0    git head : 63852c61e498798f4e293594ce53fcb02c45eb6b
// Component : QkNormPair
// Git hash  : 625755d83617077044a08fd053b39ffb44e0e9de

`timescale 1ns/1ps

module QkNormPair (
  input  wire          io_input_valid,
  input  wire [15:0]   io_input_tdata,
  input  wire [5:0]    io_input_tuser,
  input  wire          io_qWeight_valid,
  output wire          io_qWeight_ready,
  input  wire [15:0]   io_qWeight_payload,
  input  wire          io_kWeight_valid,
  output wire          io_kWeight_ready,
  input  wire [15:0]   io_kWeight_payload,
  output wire          io_output_valid,
  output wire [15:0]   io_output_tdata,
  output wire [5:0]    io_output_tuser,
  input  wire          clk,
  input  wire          resetn
);

  wire                qNorm_io_input_valid;
  wire                kNorm_io_input_valid;
  wire                kOut_io_pop_ready;
  wire                qNorm_io_weight_ready;
  wire                qNorm_io_output_valid;
  wire                qNorm_io_output_payload_last;
  wire       [15:0]   qNorm_io_output_payload_tdata;
  wire       [5:0]    qNorm_io_output_payload_tuser;
  wire                kNorm_io_weight_ready;
  wire                kNorm_io_output_valid;
  wire                kNorm_io_output_payload_last;
  wire       [15:0]   kNorm_io_output_payload_tdata;
  wire       [5:0]    kNorm_io_output_payload_tuser;
  wire                qOut_io_push_ready;
  wire                qOut_io_pop_valid;
  wire       [15:0]   qOut_io_pop_tdata;
  wire       [5:0]    qOut_io_pop_tuser;
  wire       [8:0]    qOut_io_occupancy;
  wire       [8:0]    qOut_io_availability;
  wire                kOut_io_push_ready;
  wire                kOut_io_pop_valid;
  wire       [15:0]   kOut_io_pop_tdata;
  wire       [5:0]    kOut_io_pop_tuser;
  wire       [8:0]    kOut_io_occupancy;
  wire       [8:0]    kOut_io_availability;
  reg                 preferQ;
  wire                bothVld;
  wire                takeQ;

  QkNormHead qNorm (
    .io_input_valid          (qNorm_io_input_valid               ), //i
    .io_input_tdata          (io_input_tdata[15:0]               ), //i
    .io_input_tuser          (io_input_tuser[5:0]                ), //i
    .io_weight_valid         (io_qWeight_valid                   ), //i
    .io_weight_ready         (qNorm_io_weight_ready              ), //o
    .io_weight_payload       (io_qWeight_payload[15:0]           ), //i
    .io_output_valid         (qNorm_io_output_valid              ), //o
    .io_output_payload_last  (qNorm_io_output_payload_last       ), //o
    .io_output_payload_tdata (qNorm_io_output_payload_tdata[15:0]), //o
    .io_output_payload_tuser (qNorm_io_output_payload_tuser[5:0] ), //o
    .clk                     (clk                                ), //i
    .resetn                  (resetn                             )  //i
  );
  QkNormHead_1 kNorm (
    .io_input_valid          (kNorm_io_input_valid               ), //i
    .io_input_tdata          (io_input_tdata[15:0]               ), //i
    .io_input_tuser          (io_input_tuser[5:0]                ), //i
    .io_weight_valid         (io_kWeight_valid                   ), //i
    .io_weight_ready         (kNorm_io_weight_ready              ), //o
    .io_weight_payload       (io_kWeight_payload[15:0]           ), //i
    .io_output_valid         (kNorm_io_output_valid              ), //o
    .io_output_payload_last  (kNorm_io_output_payload_last       ), //o
    .io_output_payload_tdata (kNorm_io_output_payload_tdata[15:0]), //o
    .io_output_payload_tuser (kNorm_io_output_payload_tuser[5:0] ), //o
    .clk                     (clk                                ), //i
    .resetn                  (resetn                             )  //i
  );
  StreamFifo_4 qOut (
    .io_push_valid   (qNorm_io_output_valid              ), //i
    .io_push_ready   (qOut_io_push_ready                 ), //o
    .io_push_tdata   (qNorm_io_output_payload_tdata[15:0]), //i
    .io_push_tuser   (qNorm_io_output_payload_tuser[5:0] ), //i
    .io_pop_valid    (qOut_io_pop_valid                  ), //o
    .io_pop_ready    (takeQ                              ), //i
    .io_pop_tdata    (qOut_io_pop_tdata[15:0]            ), //o
    .io_pop_tuser    (qOut_io_pop_tuser[5:0]             ), //o
    .io_flush        (1'b0                               ), //i
    .io_occupancy    (qOut_io_occupancy[8:0]             ), //o
    .io_availability (qOut_io_availability[8:0]          ), //o
    .clk             (clk                                ), //i
    .resetn          (resetn                             )  //i
  );
  StreamFifo_4 kOut (
    .io_push_valid   (kNorm_io_output_valid              ), //i
    .io_push_ready   (kOut_io_push_ready                 ), //o
    .io_push_tdata   (kNorm_io_output_payload_tdata[15:0]), //i
    .io_push_tuser   (kNorm_io_output_payload_tuser[5:0] ), //i
    .io_pop_valid    (kOut_io_pop_valid                  ), //o
    .io_pop_ready    (kOut_io_pop_ready                  ), //i
    .io_pop_tdata    (kOut_io_pop_tdata[15:0]            ), //o
    .io_pop_tuser    (kOut_io_pop_tuser[5:0]             ), //o
    .io_flush        (1'b0                               ), //i
    .io_occupancy    (kOut_io_occupancy[8:0]             ), //o
    .io_availability (kOut_io_availability[8:0]          ), //o
    .clk             (clk                                ), //i
    .resetn          (resetn                             )  //i
  );
  assign qNorm_io_input_valid = (io_input_valid && (io_input_tuser == 6'h05));
  assign kNorm_io_input_valid = (io_input_valid && (io_input_tuser == 6'h06));
  assign io_qWeight_ready = qNorm_io_weight_ready;
  assign io_kWeight_ready = kNorm_io_weight_ready;
  assign bothVld = (qOut_io_pop_valid && kOut_io_pop_valid);
  assign takeQ = (qOut_io_pop_valid && ((! kOut_io_pop_valid) || preferQ));
  assign io_output_valid = (qOut_io_pop_valid || kOut_io_pop_valid);
  assign io_output_tdata = (takeQ ? qOut_io_pop_tdata : kOut_io_pop_tdata);
  assign io_output_tuser = (takeQ ? qOut_io_pop_tuser : kOut_io_pop_tuser);
  assign kOut_io_pop_ready = ((! takeQ) && kOut_io_pop_valid);
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      preferQ <= 1'b1;
    end else begin
      if(bothVld) begin
        preferQ <= (! preferQ);
      end
    end
  end


endmodule

//StreamFifo_5 replaced by StreamFifo_4

module StreamFifo_4 (
  input  wire          io_push_valid,
  output wire          io_push_ready,
  input  wire [15:0]   io_push_tdata,
  input  wire [5:0]    io_push_tuser,
  output wire          io_pop_valid,
  input  wire          io_pop_ready,
  output wire [15:0]   io_pop_tdata,
  output wire [5:0]    io_pop_tuser,
  input  wire          io_flush,
  output wire [8:0]    io_occupancy,
  output wire [8:0]    io_availability,
  input  wire          clk,
  input  wire          resetn
);

  reg        [21:0]   logic_ram_spinal_port1;
  wire       [21:0]   _zz_logic_ram_port;
  reg                 _zz_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [8:0]    logic_ptr_push;
  reg        [8:0]    logic_ptr_pop;
  wire       [8:0]    logic_ptr_occupancy;
  wire       [8:0]    logic_ptr_popOnIo;
  wire                when_Stream_l1273;
  reg                 logic_ptr_wentUp;
  wire                io_push_fire;
  wire                logic_push_onRam_write_valid;
  wire       [7:0]    logic_push_onRam_write_payload_address;
  wire       [15:0]   logic_push_onRam_write_payload_tdata;
  wire       [5:0]    logic_push_onRam_write_payload_tuser;
  wire                logic_pop_addressGen_valid;
  reg                 logic_pop_addressGen_ready;
  wire       [7:0]    logic_pop_addressGen_payload;
  wire                logic_pop_addressGen_fire;
  wire                logic_pop_sync_readArbitation_valid;
  wire                logic_pop_sync_readArbitation_ready;
  wire       [7:0]    logic_pop_sync_readArbitation_payload;
  reg                 logic_pop_addressGen_rValid;
  reg        [7:0]    logic_pop_addressGen_rData;
  wire                when_Stream_l393;
  wire                logic_pop_sync_readPort_cmd_valid;
  wire       [7:0]    logic_pop_sync_readPort_cmd_payload;
  wire       [15:0]   logic_pop_sync_readPort_tdata;
  wire       [5:0]    logic_pop_sync_readPort_tuser;
  wire       [21:0]   _zz_logic_pop_sync_readPort_tdata;
  wire                logic_pop_addressGen_toFlowFire_valid;
  wire       [7:0]    logic_pop_addressGen_toFlowFire_payload;
  wire                logic_pop_sync_readArbitation_translated_valid;
  wire                logic_pop_sync_readArbitation_translated_ready;
  wire       [15:0]   logic_pop_sync_readArbitation_translated_tdata;
  wire       [5:0]    logic_pop_sync_readArbitation_translated_tuser;
  wire                logic_pop_sync_readArbitation_fire;
  reg        [8:0]    logic_pop_sync_popReg;
  reg [21:0] logic_ram [0:255];

  assign _zz_logic_ram_port = {logic_push_onRam_write_payload_tuser,logic_push_onRam_write_payload_tdata};
  always @(posedge clk) begin
    if(_zz_1) begin
      logic_ram[logic_push_onRam_write_payload_address] <= _zz_logic_ram_port;
    end
  end

  always @(posedge clk) begin
    if(logic_pop_sync_readPort_cmd_valid) begin
      logic_ram_spinal_port1 <= logic_ram[logic_pop_sync_readPort_cmd_payload];
    end
  end

  always @(*) begin
    _zz_1 = 1'b0;
    if(logic_push_onRam_write_valid) begin
      _zz_1 = 1'b1;
    end
  end

  assign when_Stream_l1273 = (logic_ptr_doPush != logic_ptr_doPop);
  assign logic_ptr_full = (((logic_ptr_push ^ logic_ptr_popOnIo) ^ 9'h100) == 9'h0);
  assign logic_ptr_empty = (logic_ptr_push == logic_ptr_pop);
  assign logic_ptr_occupancy = (logic_ptr_push - logic_ptr_popOnIo);
  assign io_push_ready = (! logic_ptr_full);
  assign io_push_fire = (io_push_valid && io_push_ready);
  assign logic_ptr_doPush = io_push_fire;
  assign logic_push_onRam_write_valid = io_push_fire;
  assign logic_push_onRam_write_payload_address = logic_ptr_push[7:0];
  assign logic_push_onRam_write_payload_tdata = io_push_tdata;
  assign logic_push_onRam_write_payload_tuser = io_push_tuser;
  assign logic_pop_addressGen_valid = (! logic_ptr_empty);
  assign logic_pop_addressGen_payload = logic_ptr_pop[7:0];
  assign logic_pop_addressGen_fire = (logic_pop_addressGen_valid && logic_pop_addressGen_ready);
  assign logic_ptr_doPop = logic_pop_addressGen_fire;
  always @(*) begin
    logic_pop_addressGen_ready = logic_pop_sync_readArbitation_ready;
    if(when_Stream_l393) begin
      logic_pop_addressGen_ready = 1'b1;
    end
  end

  assign when_Stream_l393 = (! logic_pop_sync_readArbitation_valid);
  assign logic_pop_sync_readArbitation_valid = logic_pop_addressGen_rValid;
  assign logic_pop_sync_readArbitation_payload = logic_pop_addressGen_rData;
  assign _zz_logic_pop_sync_readPort_tdata = logic_ram_spinal_port1;
  assign logic_pop_sync_readPort_tdata = _zz_logic_pop_sync_readPort_tdata[15 : 0];
  assign logic_pop_sync_readPort_tuser = _zz_logic_pop_sync_readPort_tdata[21 : 16];
  assign logic_pop_addressGen_toFlowFire_valid = logic_pop_addressGen_fire;
  assign logic_pop_addressGen_toFlowFire_payload = logic_pop_addressGen_payload;
  assign logic_pop_sync_readPort_cmd_valid = logic_pop_addressGen_toFlowFire_valid;
  assign logic_pop_sync_readPort_cmd_payload = logic_pop_addressGen_toFlowFire_payload;
  assign logic_pop_sync_readArbitation_translated_valid = logic_pop_sync_readArbitation_valid;
  assign logic_pop_sync_readArbitation_ready = logic_pop_sync_readArbitation_translated_ready;
  assign logic_pop_sync_readArbitation_translated_tdata = logic_pop_sync_readPort_tdata;
  assign logic_pop_sync_readArbitation_translated_tuser = logic_pop_sync_readPort_tuser;
  assign io_pop_valid = logic_pop_sync_readArbitation_translated_valid;
  assign logic_pop_sync_readArbitation_translated_ready = io_pop_ready;
  assign io_pop_tdata = logic_pop_sync_readArbitation_translated_tdata;
  assign io_pop_tuser = logic_pop_sync_readArbitation_translated_tuser;
  assign logic_pop_sync_readArbitation_fire = (logic_pop_sync_readArbitation_valid && logic_pop_sync_readArbitation_ready);
  assign logic_ptr_popOnIo = logic_pop_sync_popReg;
  assign io_occupancy = logic_ptr_occupancy;
  assign io_availability = (9'h100 - logic_ptr_occupancy);
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      logic_ptr_push <= 9'h0;
      logic_ptr_pop <= 9'h0;
      logic_ptr_wentUp <= 1'b0;
      logic_pop_addressGen_rValid <= 1'b0;
      logic_pop_sync_popReg <= 9'h0;
    end else begin
      if(when_Stream_l1273) begin
        logic_ptr_wentUp <= logic_ptr_doPush;
      end
      if(io_flush) begin
        logic_ptr_wentUp <= 1'b0;
      end
      if(logic_ptr_doPush) begin
        logic_ptr_push <= (logic_ptr_push + 9'h001);
      end
      if(logic_ptr_doPop) begin
        logic_ptr_pop <= (logic_ptr_pop + 9'h001);
      end
      if(io_flush) begin
        logic_ptr_push <= 9'h0;
        logic_ptr_pop <= 9'h0;
      end
      if(logic_pop_addressGen_ready) begin
        logic_pop_addressGen_rValid <= logic_pop_addressGen_valid;
      end
      if(io_flush) begin
        logic_pop_addressGen_rValid <= 1'b0;
      end
      if(logic_pop_sync_readArbitation_fire) begin
        logic_pop_sync_popReg <= logic_ptr_pop;
      end
      if(io_flush) begin
        logic_pop_sync_popReg <= 9'h0;
      end
    end
  end

  always @(posedge clk) begin
    if(logic_pop_addressGen_ready) begin
      logic_pop_addressGen_rData <= logic_pop_addressGen_payload;
    end
  end


endmodule

module QkNormHead_1 (
  input  wire          io_input_valid,
  input  wire [15:0]   io_input_tdata,
  input  wire [5:0]    io_input_tuser,
  input  wire          io_weight_valid,
  output wire          io_weight_ready,
  input  wire [15:0]   io_weight_payload,
  output wire          io_output_valid,
  output wire          io_output_payload_last,
  output wire [15:0]   io_output_payload_tdata,
  output wire [5:0]    io_output_payload_tuser,
  input  wire          clk,
  input  wire          resetn
);

  wire                sqr_sqrSum_tvalid;
  wire       [15:0]   sqr_sqrSum_tdata;
  wire       [5:0]    sqr_sqrSum_tuser;
  wire                ln_io_scale_ready;
  wire                ln_io_output_valid;
  wire                ln_io_output_payload_last;
  wire       [15:0]   ln_io_output_payload_tdata;
  wire       [5:0]    ln_io_output_payload_tuser;

  SquareSum_1 sqr (
    .input_0_valid (io_input_valid        ), //i
    .input_0_tdata (io_input_tdata[15:0]  ), //i
    .input_0_tuser (io_input_tuser[5:0]   ), //i
    .sqrSum_tvalid (sqr_sqrSum_tvalid     ), //o
    .sqrSum_tdata  (sqr_sqrSum_tdata[15:0]), //o
    .sqrSum_tuser  (sqr_sqrSum_tuser[5:0] ), //o
    .clk           (clk                   ), //i
    .resetn        (resetn                )  //i
  );
  RMSLayerNorm_1 ln (
    .io_input_0_valid        (io_input_valid                  ), //i
    .io_input_0_tdata        (io_input_tdata[15:0]            ), //i
    .io_input_0_tuser        (io_input_tuser[5:0]             ), //i
    .io_squareSum_0_valid    (sqr_sqrSum_tvalid               ), //i
    .io_squareSum_0_tdata    (sqr_sqrSum_tdata[15:0]          ), //i
    .io_squareSum_0_tuser    (sqr_sqrSum_tuser[5:0]           ), //i
    .io_scale_valid          (io_weight_valid                 ), //i
    .io_scale_ready          (ln_io_scale_ready               ), //o
    .io_scale_payload        (io_weight_payload[15:0]         ), //i
    .io_output_valid         (ln_io_output_valid              ), //o
    .io_output_payload_last  (ln_io_output_payload_last       ), //o
    .io_output_payload_tdata (ln_io_output_payload_tdata[15:0]), //o
    .io_output_payload_tuser (ln_io_output_payload_tuser[5:0] ), //o
    .clk                     (clk                             ), //i
    .resetn                  (resetn                          )  //i
  );
  assign io_weight_ready = ln_io_scale_ready;
  assign io_output_valid = ln_io_output_valid;
  assign io_output_payload_last = ln_io_output_payload_last;
  assign io_output_payload_tdata = ln_io_output_payload_tdata;
  assign io_output_payload_tuser = ln_io_output_payload_tuser;

endmodule

module QkNormHead (
  input  wire          io_input_valid,
  input  wire [15:0]   io_input_tdata,
  input  wire [5:0]    io_input_tuser,
  input  wire          io_weight_valid,
  output wire          io_weight_ready,
  input  wire [15:0]   io_weight_payload,
  output wire          io_output_valid,
  output wire          io_output_payload_last,
  output wire [15:0]   io_output_payload_tdata,
  output wire [5:0]    io_output_payload_tuser,
  input  wire          clk,
  input  wire          resetn
);

  wire                sqr_sqrSum_tvalid;
  wire       [15:0]   sqr_sqrSum_tdata;
  wire       [5:0]    sqr_sqrSum_tuser;
  wire                ln_io_scale_ready;
  wire                ln_io_output_valid;
  wire                ln_io_output_payload_last;
  wire       [15:0]   ln_io_output_payload_tdata;
  wire       [5:0]    ln_io_output_payload_tuser;

  SquareSum sqr (
    .input_0_valid (io_input_valid        ), //i
    .input_0_tdata (io_input_tdata[15:0]  ), //i
    .input_0_tuser (io_input_tuser[5:0]   ), //i
    .sqrSum_tvalid (sqr_sqrSum_tvalid     ), //o
    .sqrSum_tdata  (sqr_sqrSum_tdata[15:0]), //o
    .sqrSum_tuser  (sqr_sqrSum_tuser[5:0] ), //o
    .clk           (clk                   ), //i
    .resetn        (resetn                )  //i
  );
  RMSLayerNorm ln (
    .io_input_0_valid        (io_input_valid                  ), //i
    .io_input_0_tdata        (io_input_tdata[15:0]            ), //i
    .io_input_0_tuser        (io_input_tuser[5:0]             ), //i
    .io_squareSum_0_valid    (sqr_sqrSum_tvalid               ), //i
    .io_squareSum_0_tdata    (sqr_sqrSum_tdata[15:0]          ), //i
    .io_squareSum_0_tuser    (sqr_sqrSum_tuser[5:0]           ), //i
    .io_scale_valid          (io_weight_valid                 ), //i
    .io_scale_ready          (ln_io_scale_ready               ), //o
    .io_scale_payload        (io_weight_payload[15:0]         ), //i
    .io_output_valid         (ln_io_output_valid              ), //o
    .io_output_payload_last  (ln_io_output_payload_last       ), //o
    .io_output_payload_tdata (ln_io_output_payload_tdata[15:0]), //o
    .io_output_payload_tuser (ln_io_output_payload_tuser[5:0] ), //o
    .clk                     (clk                             ), //i
    .resetn                  (resetn                          )  //i
  );
  assign io_weight_ready = ln_io_scale_ready;
  assign io_output_valid = ln_io_output_valid;
  assign io_output_payload_last = ln_io_output_payload_last;
  assign io_output_payload_tdata = ln_io_output_payload_tdata;
  assign io_output_payload_tuser = ln_io_output_payload_tuser;

endmodule

module RMSLayerNorm_1 (
  input  wire          io_input_0_valid,
  input  wire [15:0]   io_input_0_tdata,
  input  wire [5:0]    io_input_0_tuser,
  input  wire          io_squareSum_0_valid,
  input  wire [15:0]   io_squareSum_0_tdata,
  input  wire [5:0]    io_squareSum_0_tuser,
  input  wire          io_scale_valid,
  output wire          io_scale_ready,
  input  wire [15:0]   io_scale_payload,
  output wire          io_output_valid,
  output wire          io_output_payload_last,
  output wire [15:0]   io_output_payload_tdata,
  output wire [5:0]    io_output_payload_tuser,
  input  wire          clk,
  input  wire          resetn
);

  wire                squareSumInFlow_mul_ip_m_axis_result_tvalid;
  wire       [15:0]   squareSumInFlow_mul_ip_m_axis_result_tdata;
  wire                fifo_io_push_ready;
  wire                fifo_io_pop_valid;
  wire       [15:0]   fifo_io_pop_payload;
  wire       [7:0]    fifo_io_occupancy;
  wire       [7:0]    fifo_io_availability;
  wire                squareSum_rsqrt_ip_m_axis_result_tvalid;
  wire       [15:0]   squareSum_rsqrt_ip_m_axis_result_tdata;
  wire                scaleFifo_io_push_ready;
  wire                scaleFifo_io_pop_valid;
  wire       [15:0]   scaleFifo_io_pop_payload;
  wire       [7:0]    scaleFifo_io_occupancy;
  wire       [7:0]    scaleFifo_io_availability;
  wire                aJoint_mul_ip_s_axis_a_tready;
  wire                aJoint_mul_ip_s_axis_b_tready;
  wire                aJoint_mul_ip_m_axis_result_tvalid;
  wire       [15:0]   aJoint_mul_ip_m_axis_result_tdata;
  wire                scaledOutFlow_mul_ip_m_axis_result_tvalid;
  wire       [15:0]   scaledOutFlow_mul_ip_m_axis_result_tdata;
  wire       [15:0]   _zz_rsqrtCntOvf;
  wire                sqrSumScale_valid;
  wire       [15:0]   sqrSumScale_payload;
  wire                inErr;
  wire                inTgM_valid;
  wire       [15:0]   inTgM_tdata;
  wire       [5:0]    inTgM_tuser;
  reg                 input_valid;
  reg        [15:0]   input_tdata;
  reg        [5:0]    input_tuser;
  wire                sqrErr;
  wire                sqrTgM_valid;
  wire       [15:0]   sqrTgM_tdata;
  wire       [5:0]    sqrTgM_tuser;
  reg                 squareSumIn_valid;
  reg        [15:0]   squareSumIn_tdata;
  reg        [5:0]    squareSumIn_tuser;
  wire                squareSumInFlow_valid;
  wire       [15:0]   squareSumInFlow_payload;
  wire                squareSum_tvalid;
  wire       [15:0]   squareSum_tdata;
  wire       [6:0]    cntBound;
  reg        [6:0]    inCnt;
  wire                inCntOvf;
  wire                inCntZero;
  reg        [6:0]    outCnt;
  wire                outCntOvf;
  wire                userStream_valid;
  reg                 userStream_ready;
  wire       [5:0]    userStream_payload;
  wire                userStreamPipe_valid;
  wire                userStreamPipe_ready;
  wire       [5:0]    userStreamPipe_payload;
  reg                 userStream_rValid;
  reg        [5:0]    userStream_rData;
  wire                when_Stream_l393;
  reg                 rsqrtOutLock_valid;
  reg        [15:0]   rsqrtOutLock_payload;
  wire                enRsqrtCnt;
  reg        [15:0]   rsqrtCnt;
  wire                rsqrtCntOvf;
  wire                lastRsqrtFire;
  reg                 lastRsqrtFire_delay_1;
  reg                 lastRsqrtFire_delay_2;
  reg                 lastRsqrtFire_delay_3;
  reg                 lastRsqrtFire_delay_4;
  reg                 lastRsqrtFire_delay_5;
  reg                 lastRsqrtFire_delay_6;
  reg                 rsqrtLockClear;
  wire                aJoint_valid;
  wire                aJoint_ready;
  wire       [15:0]   aJoint_payload;
  wire                bJoint_valid;
  wire                bJoint_ready;
  wire       [15:0]   bJoint_payload;
  wire                bothValid;
  wire                jointFire;
  wire                scaledOutFlow_valid;
  wire       [15:0]   scaledOutFlow_payload;
  wire                rsqrtBeat_valid;
  wire       [15:0]   rsqrtBeat_payload;
  wire                scaledOutFire;

  assign _zz_rsqrtCntOvf = {9'd0, cntBound};
  fp16mul6 squareSumInFlow_mul_ip (
    .aclk                 (clk                                             ), //i
    .s_axis_a_tvalid      (squareSumInFlow_valid                           ), //i
    .s_axis_a_tdata       (squareSumInFlow_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (sqrSumScale_valid                               ), //i
    .s_axis_b_tdata       (sqrSumScale_payload[15:0]                       ), //i
    .m_axis_result_tvalid (squareSumInFlow_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (squareSumInFlow_mul_ip_m_axis_result_tdata[15:0])  //o
  );
  StreamFifo fifo (
    .io_push_valid   (input_valid              ), //i
    .io_push_ready   (fifo_io_push_ready       ), //o
    .io_push_payload (input_tdata[15:0]        ), //i
    .io_pop_valid    (fifo_io_pop_valid        ), //o
    .io_pop_ready    (jointFire                ), //i
    .io_pop_payload  (fifo_io_pop_payload[15:0]), //o
    .io_flush        (1'b0                     ), //i
    .io_occupancy    (fifo_io_occupancy[7:0]   ), //o
    .io_availability (fifo_io_availability[7:0]), //o
    .clk             (clk                      ), //i
    .resetn          (resetn                   )  //i
  );
  fp16rsqrt4 squareSum_rsqrt_ip (
    .aclk                 (clk                                         ), //i
    .s_axis_a_tvalid      (squareSum_tvalid                            ), //i
    .s_axis_a_tdata       (squareSum_tdata[15:0]                       ), //i
    .m_axis_result_tvalid (squareSum_rsqrt_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (squareSum_rsqrt_ip_m_axis_result_tdata[15:0])  //o
  );
  StreamFifo scaleFifo (
    .io_push_valid   (io_scale_valid                ), //i
    .io_push_ready   (scaleFifo_io_push_ready       ), //o
    .io_push_payload (io_scale_payload[15:0]        ), //i
    .io_pop_valid    (scaleFifo_io_pop_valid        ), //o
    .io_pop_ready    (jointFire                     ), //i
    .io_pop_payload  (scaleFifo_io_pop_payload[15:0]), //o
    .io_flush        (1'b0                          ), //i
    .io_occupancy    (scaleFifo_io_occupancy[7:0]   ), //o
    .io_availability (scaleFifo_io_availability[7:0]), //o
    .clk             (clk                           ), //i
    .resetn          (resetn                        )  //i
  );
  fp16mul7s aJoint_mul_ip (
    .aclk                 (clk                                    ), //i
    .s_axis_a_tvalid      (aJoint_valid                           ), //i
    .s_axis_a_tready      (aJoint_mul_ip_s_axis_a_tready          ), //o
    .s_axis_a_tdata       (aJoint_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (bJoint_valid                           ), //i
    .s_axis_b_tready      (aJoint_mul_ip_s_axis_b_tready          ), //o
    .s_axis_b_tdata       (bJoint_payload[15:0]                   ), //i
    .m_axis_result_tvalid (aJoint_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tready (rsqrtOutLock_valid                     ), //i
    .m_axis_result_tdata  (aJoint_mul_ip_m_axis_result_tdata[15:0])  //o
  );
  fp16mul6 scaledOutFlow_mul_ip (
    .aclk                 (clk                                           ), //i
    .s_axis_a_tvalid      (scaledOutFlow_valid                           ), //i
    .s_axis_a_tdata       (scaledOutFlow_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (rsqrtBeat_valid                               ), //i
    .s_axis_b_tdata       (rsqrtBeat_payload[15:0]                       ), //i
    .m_axis_result_tvalid (scaledOutFlow_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (scaledOutFlow_mul_ip_m_axis_result_tdata[15:0])  //o
  );
  assign sqrSumScale_valid = 1'b1;
  assign sqrSumScale_payload = 16'h2000;
  assign inErr = 1'b0;
  assign inTgM_valid = (|(io_input_0_valid && (io_input_0_tuser == 6'h06)));
  assign inTgM_tdata = io_input_0_tdata;
  assign inTgM_tuser = 6'h06;
  assign sqrErr = 1'b0;
  assign sqrTgM_valid = (|(io_squareSum_0_valid && (io_squareSum_0_tuser == 6'h06)));
  assign sqrTgM_tdata = io_squareSum_0_tdata;
  assign sqrTgM_tuser = 6'h06;
  assign squareSumInFlow_valid = squareSumIn_valid;
  assign squareSumInFlow_payload = squareSumIn_tdata;
  assign squareSum_tvalid = squareSumInFlow_mul_ip_m_axis_result_tvalid;
  assign squareSum_tdata = squareSumInFlow_mul_ip_m_axis_result_tdata;
  assign cntBound = 7'h7f;
  assign inCntOvf = (inCnt == cntBound);
  assign inCntZero = (inCnt == 7'h0);
  assign outCntOvf = (outCnt == cntBound);
  always @(*) begin
    userStream_ready = userStreamPipe_ready;
    if(when_Stream_l393) begin
      userStream_ready = 1'b1;
    end
  end

  assign when_Stream_l393 = (! userStreamPipe_valid);
  assign userStreamPipe_valid = userStream_rValid;
  assign userStreamPipe_payload = userStream_rData;
  assign userStream_valid = (inCntZero && input_valid);
  assign userStream_payload = input_tuser;
  assign userStreamPipe_ready = (outCntOvf && io_output_valid);
  assign io_output_payload_tuser = userStreamPipe_payload;
  assign rsqrtCntOvf = (rsqrtCnt == _zz_rsqrtCntOvf);
  assign lastRsqrtFire = (enRsqrtCnt && rsqrtCntOvf);
  assign io_scale_ready = scaleFifo_io_push_ready;
  assign bothValid = (fifo_io_pop_valid && scaleFifo_io_pop_valid);
  assign aJoint_valid = (bothValid && bJoint_ready);
  assign aJoint_payload = fifo_io_pop_payload;
  assign bJoint_valid = (bothValid && aJoint_ready);
  assign bJoint_payload = scaleFifo_io_pop_payload;
  assign jointFire = ((bothValid && aJoint_ready) && bJoint_ready);
  assign aJoint_ready = aJoint_mul_ip_s_axis_a_tready;
  assign bJoint_ready = aJoint_mul_ip_s_axis_b_tready;
  assign scaledOutFire = (aJoint_mul_ip_m_axis_result_tvalid && rsqrtOutLock_valid);
  assign rsqrtBeat_valid = scaledOutFire;
  assign rsqrtBeat_payload = rsqrtOutLock_payload;
  assign scaledOutFlow_valid = scaledOutFire;
  assign scaledOutFlow_payload = aJoint_mul_ip_m_axis_result_tdata;
  assign enRsqrtCnt = scaledOutFire;
  assign io_output_valid = scaledOutFlow_mul_ip_m_axis_result_tvalid;
  assign io_output_payload_tdata = scaledOutFlow_mul_ip_m_axis_result_tdata;
  assign io_output_payload_last = outCntOvf;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      input_valid <= 1'b0;
      squareSumIn_valid <= 1'b0;
      inCnt <= 7'h0;
      outCnt <= 7'h0;
      userStream_rValid <= 1'b0;
      rsqrtOutLock_valid <= 1'b0;
      rsqrtCnt <= 16'h0;
      lastRsqrtFire_delay_1 <= 1'b0;
      lastRsqrtFire_delay_2 <= 1'b0;
      lastRsqrtFire_delay_3 <= 1'b0;
      lastRsqrtFire_delay_4 <= 1'b0;
      lastRsqrtFire_delay_5 <= 1'b0;
      lastRsqrtFire_delay_6 <= 1'b0;
      rsqrtLockClear <= 1'b0;
    end else begin
      input_valid <= inTgM_valid;
      squareSumIn_valid <= sqrTgM_valid;
      if(input_valid) begin
        inCnt <= (inCnt + 7'h01);
        if(inCntOvf) begin
          inCnt <= 7'h0;
        end
      end
      if(io_output_valid) begin
        outCnt <= (outCnt + 7'h01);
        if(outCntOvf) begin
          outCnt <= 7'h0;
        end
      end
      if(userStream_ready) begin
        userStream_rValid <= userStream_valid;
      end
      if(squareSum_rsqrt_ip_m_axis_result_tvalid) begin
        rsqrtOutLock_valid <= 1'b1;
      end
      if(enRsqrtCnt) begin
        rsqrtCnt <= (rsqrtCnt + 16'h0001);
        if(rsqrtCntOvf) begin
          rsqrtCnt <= 16'h0;
        end
      end
      lastRsqrtFire_delay_1 <= lastRsqrtFire;
      lastRsqrtFire_delay_2 <= lastRsqrtFire_delay_1;
      lastRsqrtFire_delay_3 <= lastRsqrtFire_delay_2;
      lastRsqrtFire_delay_4 <= lastRsqrtFire_delay_3;
      lastRsqrtFire_delay_5 <= lastRsqrtFire_delay_4;
      lastRsqrtFire_delay_6 <= lastRsqrtFire_delay_5;
      rsqrtLockClear <= lastRsqrtFire_delay_6;
      if(rsqrtLockClear) begin
        rsqrtOutLock_valid <= 1'b0;
      end
    end
  end

  always @(posedge clk) begin
    input_tdata <= inTgM_tdata;
    input_tuser <= inTgM_tuser;
    squareSumIn_tdata <= sqrTgM_tdata;
    squareSumIn_tuser <= sqrTgM_tuser;
    if(userStream_ready) begin
      userStream_rData <= userStream_payload;
    end
    if(squareSum_rsqrt_ip_m_axis_result_tvalid) begin
      rsqrtOutLock_payload <= squareSum_rsqrt_ip_m_axis_result_tdata;
    end
  end


endmodule

module SquareSum_1 (
  input  wire          input_0_valid,
  input  wire [15:0]   input_0_tdata,
  input  wire [5:0]    input_0_tuser,
  output wire          sqrSum_tvalid,
  output wire [15:0]   sqrSum_tdata,
  output wire [5:0]    sqrSum_tuser,
  input  wire          clk,
  input  wire          resetn
);

  wire                inFlow_mul_ip_m_axis_result_tvalid;
  wire       [15:0]   inFlow_mul_ip_m_axis_result_tdata;
  wire                accIn_acc_ip_m_axis_result_tvalid;
  wire                accIn_acc_ip_m_axis_result_tlast;
  wire       [15:0]   accIn_acc_ip_m_axis_result_tdata;
  wire       [5:0]    _zz__zz_inFlow_payload;
  wire       [4:0]    _zz_inFlow_payload_1;
  wire                inErr;
  wire                inTgM_valid;
  wire       [15:0]   inTgM_tdata;
  wire       [5:0]    inTgM_tuser;
  reg                 input_valid;
  reg        [15:0]   input_tdata;
  reg        [5:0]    input_tuser;
  reg        [6:0]    inCnt;
  wire                inCntOvf;
  wire                inCntZero;
  wire                usrStream_valid;
  reg                 usrStream_ready;
  wire       [5:0]    usrStream_payload;
  wire                usrStreamPipe_valid;
  wire                usrStreamPipe_ready;
  wire       [5:0]    usrStreamPipe_payload;
  reg                 usrStream_rValid;
  reg        [5:0]    usrStream_rData;
  wire                when_Stream_l393;
  wire       [4:0]    _zz_inFlow_payload;
  wire                inFlow_valid;
  wire       [15:0]   inFlow_payload;
  reg        [15:0]   sqrCnt;
  wire                sqrCntOvf;
  wire                accIn_valid;
  wire                accIn_payload_last;
  wire       [15:0]   accIn_payload_fragment;

  assign _zz__zz_inFlow_payload = input_tdata[15 : 10];
  assign _zz_inFlow_payload_1 = (_zz_inFlow_payload - 5'h0);
  fp16mul6 inFlow_mul_ip (
    .aclk                 (clk                                    ), //i
    .s_axis_a_tvalid      (inFlow_valid                           ), //i
    .s_axis_a_tdata       (inFlow_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (inFlow_valid                           ), //i
    .s_axis_b_tdata       (inFlow_payload[15:0]                   ), //i
    .m_axis_result_tvalid (inFlow_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (inFlow_mul_ip_m_axis_result_tdata[15:0])  //o
  );
  fp16acc16 accIn_acc_ip (
    .aclk                 (clk                                   ), //i
    .aresetn              (resetn                                ), //i
    .s_axis_a_tvalid      (accIn_valid                           ), //i
    .s_axis_a_tlast       (accIn_payload_last                    ), //i
    .s_axis_a_tdata       (accIn_payload_fragment[15:0]          ), //i
    .m_axis_result_tvalid (accIn_acc_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tlast  (accIn_acc_ip_m_axis_result_tlast      ), //o
    .m_axis_result_tdata  (accIn_acc_ip_m_axis_result_tdata[15:0])  //o
  );
  assign inErr = 1'b0;
  assign inTgM_valid = (|(input_0_valid && (input_0_tuser == 6'h06)));
  assign inTgM_tdata = input_0_tdata;
  assign inTgM_tuser = 6'h06;
  assign inCntOvf = (inCnt == 7'h7f);
  assign inCntZero = (inCnt == 7'h0);
  always @(*) begin
    usrStream_ready = usrStreamPipe_ready;
    if(when_Stream_l393) begin
      usrStream_ready = 1'b1;
    end
  end

  assign when_Stream_l393 = (! usrStreamPipe_valid);
  assign usrStreamPipe_valid = usrStream_rValid;
  assign usrStreamPipe_payload = usrStream_rData;
  assign usrStream_valid = (inCntZero && input_valid);
  assign usrStream_payload = input_tuser;
  assign _zz_inFlow_payload = _zz__zz_inFlow_payload[4 : 0];
  assign inFlow_valid = input_valid;
  assign inFlow_payload = {{input_tdata[15],((5'h0 < _zz_inFlow_payload) ? _zz_inFlow_payload_1 : 5'h0)},input_tdata[9 : 0]};
  assign sqrCntOvf = (sqrCnt == 16'h007f);
  assign accIn_valid = inFlow_mul_ip_m_axis_result_tvalid;
  assign accIn_payload_last = sqrCntOvf;
  assign accIn_payload_fragment = inFlow_mul_ip_m_axis_result_tdata;
  assign sqrSum_tvalid = (accIn_acc_ip_m_axis_result_tvalid && accIn_acc_ip_m_axis_result_tlast);
  assign sqrSum_tdata = accIn_acc_ip_m_axis_result_tdata;
  assign sqrSum_tuser = usrStreamPipe_payload;
  assign usrStreamPipe_ready = (accIn_acc_ip_m_axis_result_tvalid && accIn_acc_ip_m_axis_result_tlast);
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      input_valid <= 1'b0;
      inCnt <= 7'h0;
      usrStream_rValid <= 1'b0;
      sqrCnt <= 16'h0;
    end else begin
      input_valid <= inTgM_valid;
      if(usrStream_ready) begin
        usrStream_rValid <= usrStream_valid;
      end
      if(input_valid) begin
        inCnt <= (inCnt + 7'h01);
        if(inCntOvf) begin
          inCnt <= 7'h0;
        end
      end
      if(inFlow_mul_ip_m_axis_result_tvalid) begin
        sqrCnt <= (sqrCnt + 16'h0001);
        if(sqrCntOvf) begin
          sqrCnt <= 16'h0;
        end
      end
    end
  end

  always @(posedge clk) begin
    input_tdata <= inTgM_tdata;
    input_tuser <= inTgM_tuser;
    if(usrStream_ready) begin
      usrStream_rData <= usrStream_payload;
    end
  end


endmodule

module RMSLayerNorm (
  input  wire          io_input_0_valid,
  input  wire [15:0]   io_input_0_tdata,
  input  wire [5:0]    io_input_0_tuser,
  input  wire          io_squareSum_0_valid,
  input  wire [15:0]   io_squareSum_0_tdata,
  input  wire [5:0]    io_squareSum_0_tuser,
  input  wire          io_scale_valid,
  output wire          io_scale_ready,
  input  wire [15:0]   io_scale_payload,
  output wire          io_output_valid,
  output wire          io_output_payload_last,
  output wire [15:0]   io_output_payload_tdata,
  output wire [5:0]    io_output_payload_tuser,
  input  wire          clk,
  input  wire          resetn
);

  wire                squareSumInFlow_mul_ip_m_axis_result_tvalid;
  wire       [15:0]   squareSumInFlow_mul_ip_m_axis_result_tdata;
  wire                fifo_io_push_ready;
  wire                fifo_io_pop_valid;
  wire       [15:0]   fifo_io_pop_payload;
  wire       [7:0]    fifo_io_occupancy;
  wire       [7:0]    fifo_io_availability;
  wire                squareSum_rsqrt_ip_m_axis_result_tvalid;
  wire       [15:0]   squareSum_rsqrt_ip_m_axis_result_tdata;
  wire                scaleFifo_io_push_ready;
  wire                scaleFifo_io_pop_valid;
  wire       [15:0]   scaleFifo_io_pop_payload;
  wire       [7:0]    scaleFifo_io_occupancy;
  wire       [7:0]    scaleFifo_io_availability;
  wire                aJoint_mul_ip_s_axis_a_tready;
  wire                aJoint_mul_ip_s_axis_b_tready;
  wire                aJoint_mul_ip_m_axis_result_tvalid;
  wire       [15:0]   aJoint_mul_ip_m_axis_result_tdata;
  wire                scaledOutFlow_mul_ip_m_axis_result_tvalid;
  wire       [15:0]   scaledOutFlow_mul_ip_m_axis_result_tdata;
  wire       [15:0]   _zz_rsqrtCntOvf;
  wire                sqrSumScale_valid;
  wire       [15:0]   sqrSumScale_payload;
  wire                inErr;
  wire                inTgM_valid;
  wire       [15:0]   inTgM_tdata;
  wire       [5:0]    inTgM_tuser;
  reg                 input_valid;
  reg        [15:0]   input_tdata;
  reg        [5:0]    input_tuser;
  wire                sqrErr;
  wire                sqrTgM_valid;
  wire       [15:0]   sqrTgM_tdata;
  wire       [5:0]    sqrTgM_tuser;
  reg                 squareSumIn_valid;
  reg        [15:0]   squareSumIn_tdata;
  reg        [5:0]    squareSumIn_tuser;
  wire                squareSumInFlow_valid;
  wire       [15:0]   squareSumInFlow_payload;
  wire                squareSum_tvalid;
  wire       [15:0]   squareSum_tdata;
  wire       [6:0]    cntBound;
  reg        [6:0]    inCnt;
  wire                inCntOvf;
  wire                inCntZero;
  reg        [6:0]    outCnt;
  wire                outCntOvf;
  wire                userStream_valid;
  reg                 userStream_ready;
  wire       [5:0]    userStream_payload;
  wire                userStreamPipe_valid;
  wire                userStreamPipe_ready;
  wire       [5:0]    userStreamPipe_payload;
  reg                 userStream_rValid;
  reg        [5:0]    userStream_rData;
  wire                when_Stream_l393;
  reg                 rsqrtOutLock_valid;
  reg        [15:0]   rsqrtOutLock_payload;
  wire                enRsqrtCnt;
  reg        [15:0]   rsqrtCnt;
  wire                rsqrtCntOvf;
  wire                lastRsqrtFire;
  reg                 lastRsqrtFire_delay_1;
  reg                 lastRsqrtFire_delay_2;
  reg                 lastRsqrtFire_delay_3;
  reg                 lastRsqrtFire_delay_4;
  reg                 lastRsqrtFire_delay_5;
  reg                 lastRsqrtFire_delay_6;
  reg                 rsqrtLockClear;
  wire                aJoint_valid;
  wire                aJoint_ready;
  wire       [15:0]   aJoint_payload;
  wire                bJoint_valid;
  wire                bJoint_ready;
  wire       [15:0]   bJoint_payload;
  wire                bothValid;
  wire                jointFire;
  wire                scaledOutFlow_valid;
  wire       [15:0]   scaledOutFlow_payload;
  wire                rsqrtBeat_valid;
  wire       [15:0]   rsqrtBeat_payload;
  wire                scaledOutFire;

  assign _zz_rsqrtCntOvf = {9'd0, cntBound};
  fp16mul6 squareSumInFlow_mul_ip (
    .aclk                 (clk                                             ), //i
    .s_axis_a_tvalid      (squareSumInFlow_valid                           ), //i
    .s_axis_a_tdata       (squareSumInFlow_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (sqrSumScale_valid                               ), //i
    .s_axis_b_tdata       (sqrSumScale_payload[15:0]                       ), //i
    .m_axis_result_tvalid (squareSumInFlow_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (squareSumInFlow_mul_ip_m_axis_result_tdata[15:0])  //o
  );
  StreamFifo fifo (
    .io_push_valid   (input_valid              ), //i
    .io_push_ready   (fifo_io_push_ready       ), //o
    .io_push_payload (input_tdata[15:0]        ), //i
    .io_pop_valid    (fifo_io_pop_valid        ), //o
    .io_pop_ready    (jointFire                ), //i
    .io_pop_payload  (fifo_io_pop_payload[15:0]), //o
    .io_flush        (1'b0                     ), //i
    .io_occupancy    (fifo_io_occupancy[7:0]   ), //o
    .io_availability (fifo_io_availability[7:0]), //o
    .clk             (clk                      ), //i
    .resetn          (resetn                   )  //i
  );
  fp16rsqrt4 squareSum_rsqrt_ip (
    .aclk                 (clk                                         ), //i
    .s_axis_a_tvalid      (squareSum_tvalid                            ), //i
    .s_axis_a_tdata       (squareSum_tdata[15:0]                       ), //i
    .m_axis_result_tvalid (squareSum_rsqrt_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (squareSum_rsqrt_ip_m_axis_result_tdata[15:0])  //o
  );
  StreamFifo scaleFifo (
    .io_push_valid   (io_scale_valid                ), //i
    .io_push_ready   (scaleFifo_io_push_ready       ), //o
    .io_push_payload (io_scale_payload[15:0]        ), //i
    .io_pop_valid    (scaleFifo_io_pop_valid        ), //o
    .io_pop_ready    (jointFire                     ), //i
    .io_pop_payload  (scaleFifo_io_pop_payload[15:0]), //o
    .io_flush        (1'b0                          ), //i
    .io_occupancy    (scaleFifo_io_occupancy[7:0]   ), //o
    .io_availability (scaleFifo_io_availability[7:0]), //o
    .clk             (clk                           ), //i
    .resetn          (resetn                        )  //i
  );
  fp16mul7s aJoint_mul_ip (
    .aclk                 (clk                                    ), //i
    .s_axis_a_tvalid      (aJoint_valid                           ), //i
    .s_axis_a_tready      (aJoint_mul_ip_s_axis_a_tready          ), //o
    .s_axis_a_tdata       (aJoint_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (bJoint_valid                           ), //i
    .s_axis_b_tready      (aJoint_mul_ip_s_axis_b_tready          ), //o
    .s_axis_b_tdata       (bJoint_payload[15:0]                   ), //i
    .m_axis_result_tvalid (aJoint_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tready (rsqrtOutLock_valid                     ), //i
    .m_axis_result_tdata  (aJoint_mul_ip_m_axis_result_tdata[15:0])  //o
  );
  fp16mul6 scaledOutFlow_mul_ip (
    .aclk                 (clk                                           ), //i
    .s_axis_a_tvalid      (scaledOutFlow_valid                           ), //i
    .s_axis_a_tdata       (scaledOutFlow_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (rsqrtBeat_valid                               ), //i
    .s_axis_b_tdata       (rsqrtBeat_payload[15:0]                       ), //i
    .m_axis_result_tvalid (scaledOutFlow_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (scaledOutFlow_mul_ip_m_axis_result_tdata[15:0])  //o
  );
  assign sqrSumScale_valid = 1'b1;
  assign sqrSumScale_payload = 16'h2000;
  assign inErr = 1'b0;
  assign inTgM_valid = (|(io_input_0_valid && (io_input_0_tuser == 6'h05)));
  assign inTgM_tdata = io_input_0_tdata;
  assign inTgM_tuser = 6'h05;
  assign sqrErr = 1'b0;
  assign sqrTgM_valid = (|(io_squareSum_0_valid && (io_squareSum_0_tuser == 6'h05)));
  assign sqrTgM_tdata = io_squareSum_0_tdata;
  assign sqrTgM_tuser = 6'h05;
  assign squareSumInFlow_valid = squareSumIn_valid;
  assign squareSumInFlow_payload = squareSumIn_tdata;
  assign squareSum_tvalid = squareSumInFlow_mul_ip_m_axis_result_tvalid;
  assign squareSum_tdata = squareSumInFlow_mul_ip_m_axis_result_tdata;
  assign cntBound = 7'h7f;
  assign inCntOvf = (inCnt == cntBound);
  assign inCntZero = (inCnt == 7'h0);
  assign outCntOvf = (outCnt == cntBound);
  always @(*) begin
    userStream_ready = userStreamPipe_ready;
    if(when_Stream_l393) begin
      userStream_ready = 1'b1;
    end
  end

  assign when_Stream_l393 = (! userStreamPipe_valid);
  assign userStreamPipe_valid = userStream_rValid;
  assign userStreamPipe_payload = userStream_rData;
  assign userStream_valid = (inCntZero && input_valid);
  assign userStream_payload = input_tuser;
  assign userStreamPipe_ready = (outCntOvf && io_output_valid);
  assign io_output_payload_tuser = userStreamPipe_payload;
  assign rsqrtCntOvf = (rsqrtCnt == _zz_rsqrtCntOvf);
  assign lastRsqrtFire = (enRsqrtCnt && rsqrtCntOvf);
  assign io_scale_ready = scaleFifo_io_push_ready;
  assign bothValid = (fifo_io_pop_valid && scaleFifo_io_pop_valid);
  assign aJoint_valid = (bothValid && bJoint_ready);
  assign aJoint_payload = fifo_io_pop_payload;
  assign bJoint_valid = (bothValid && aJoint_ready);
  assign bJoint_payload = scaleFifo_io_pop_payload;
  assign jointFire = ((bothValid && aJoint_ready) && bJoint_ready);
  assign aJoint_ready = aJoint_mul_ip_s_axis_a_tready;
  assign bJoint_ready = aJoint_mul_ip_s_axis_b_tready;
  assign scaledOutFire = (aJoint_mul_ip_m_axis_result_tvalid && rsqrtOutLock_valid);
  assign rsqrtBeat_valid = scaledOutFire;
  assign rsqrtBeat_payload = rsqrtOutLock_payload;
  assign scaledOutFlow_valid = scaledOutFire;
  assign scaledOutFlow_payload = aJoint_mul_ip_m_axis_result_tdata;
  assign enRsqrtCnt = scaledOutFire;
  assign io_output_valid = scaledOutFlow_mul_ip_m_axis_result_tvalid;
  assign io_output_payload_tdata = scaledOutFlow_mul_ip_m_axis_result_tdata;
  assign io_output_payload_last = outCntOvf;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      input_valid <= 1'b0;
      squareSumIn_valid <= 1'b0;
      inCnt <= 7'h0;
      outCnt <= 7'h0;
      userStream_rValid <= 1'b0;
      rsqrtOutLock_valid <= 1'b0;
      rsqrtCnt <= 16'h0;
      lastRsqrtFire_delay_1 <= 1'b0;
      lastRsqrtFire_delay_2 <= 1'b0;
      lastRsqrtFire_delay_3 <= 1'b0;
      lastRsqrtFire_delay_4 <= 1'b0;
      lastRsqrtFire_delay_5 <= 1'b0;
      lastRsqrtFire_delay_6 <= 1'b0;
      rsqrtLockClear <= 1'b0;
    end else begin
      input_valid <= inTgM_valid;
      squareSumIn_valid <= sqrTgM_valid;
      if(input_valid) begin
        inCnt <= (inCnt + 7'h01);
        if(inCntOvf) begin
          inCnt <= 7'h0;
        end
      end
      if(io_output_valid) begin
        outCnt <= (outCnt + 7'h01);
        if(outCntOvf) begin
          outCnt <= 7'h0;
        end
      end
      if(userStream_ready) begin
        userStream_rValid <= userStream_valid;
      end
      if(squareSum_rsqrt_ip_m_axis_result_tvalid) begin
        rsqrtOutLock_valid <= 1'b1;
      end
      if(enRsqrtCnt) begin
        rsqrtCnt <= (rsqrtCnt + 16'h0001);
        if(rsqrtCntOvf) begin
          rsqrtCnt <= 16'h0;
        end
      end
      lastRsqrtFire_delay_1 <= lastRsqrtFire;
      lastRsqrtFire_delay_2 <= lastRsqrtFire_delay_1;
      lastRsqrtFire_delay_3 <= lastRsqrtFire_delay_2;
      lastRsqrtFire_delay_4 <= lastRsqrtFire_delay_3;
      lastRsqrtFire_delay_5 <= lastRsqrtFire_delay_4;
      lastRsqrtFire_delay_6 <= lastRsqrtFire_delay_5;
      rsqrtLockClear <= lastRsqrtFire_delay_6;
      if(rsqrtLockClear) begin
        rsqrtOutLock_valid <= 1'b0;
      end
    end
  end

  always @(posedge clk) begin
    input_tdata <= inTgM_tdata;
    input_tuser <= inTgM_tuser;
    squareSumIn_tdata <= sqrTgM_tdata;
    squareSumIn_tuser <= sqrTgM_tuser;
    if(userStream_ready) begin
      userStream_rData <= userStream_payload;
    end
    if(squareSum_rsqrt_ip_m_axis_result_tvalid) begin
      rsqrtOutLock_payload <= squareSum_rsqrt_ip_m_axis_result_tdata;
    end
  end


endmodule

module SquareSum (
  input  wire          input_0_valid,
  input  wire [15:0]   input_0_tdata,
  input  wire [5:0]    input_0_tuser,
  output wire          sqrSum_tvalid,
  output wire [15:0]   sqrSum_tdata,
  output wire [5:0]    sqrSum_tuser,
  input  wire          clk,
  input  wire          resetn
);

  wire                inFlow_mul_ip_m_axis_result_tvalid;
  wire       [15:0]   inFlow_mul_ip_m_axis_result_tdata;
  wire                accIn_acc_ip_m_axis_result_tvalid;
  wire                accIn_acc_ip_m_axis_result_tlast;
  wire       [15:0]   accIn_acc_ip_m_axis_result_tdata;
  wire       [5:0]    _zz__zz_inFlow_payload;
  wire       [4:0]    _zz_inFlow_payload_1;
  wire                inErr;
  wire                inTgM_valid;
  wire       [15:0]   inTgM_tdata;
  wire       [5:0]    inTgM_tuser;
  reg                 input_valid;
  reg        [15:0]   input_tdata;
  reg        [5:0]    input_tuser;
  reg        [6:0]    inCnt;
  wire                inCntOvf;
  wire                inCntZero;
  wire                usrStream_valid;
  reg                 usrStream_ready;
  wire       [5:0]    usrStream_payload;
  wire                usrStreamPipe_valid;
  wire                usrStreamPipe_ready;
  wire       [5:0]    usrStreamPipe_payload;
  reg                 usrStream_rValid;
  reg        [5:0]    usrStream_rData;
  wire                when_Stream_l393;
  wire       [4:0]    _zz_inFlow_payload;
  wire                inFlow_valid;
  wire       [15:0]   inFlow_payload;
  reg        [15:0]   sqrCnt;
  wire                sqrCntOvf;
  wire                accIn_valid;
  wire                accIn_payload_last;
  wire       [15:0]   accIn_payload_fragment;

  assign _zz__zz_inFlow_payload = input_tdata[15 : 10];
  assign _zz_inFlow_payload_1 = (_zz_inFlow_payload - 5'h0);
  fp16mul6 inFlow_mul_ip (
    .aclk                 (clk                                    ), //i
    .s_axis_a_tvalid      (inFlow_valid                           ), //i
    .s_axis_a_tdata       (inFlow_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (inFlow_valid                           ), //i
    .s_axis_b_tdata       (inFlow_payload[15:0]                   ), //i
    .m_axis_result_tvalid (inFlow_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (inFlow_mul_ip_m_axis_result_tdata[15:0])  //o
  );
  fp16acc16 accIn_acc_ip (
    .aclk                 (clk                                   ), //i
    .aresetn              (resetn                                ), //i
    .s_axis_a_tvalid      (accIn_valid                           ), //i
    .s_axis_a_tlast       (accIn_payload_last                    ), //i
    .s_axis_a_tdata       (accIn_payload_fragment[15:0]          ), //i
    .m_axis_result_tvalid (accIn_acc_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tlast  (accIn_acc_ip_m_axis_result_tlast      ), //o
    .m_axis_result_tdata  (accIn_acc_ip_m_axis_result_tdata[15:0])  //o
  );
  assign inErr = 1'b0;
  assign inTgM_valid = (|(input_0_valid && (input_0_tuser == 6'h05)));
  assign inTgM_tdata = input_0_tdata;
  assign inTgM_tuser = 6'h05;
  assign inCntOvf = (inCnt == 7'h7f);
  assign inCntZero = (inCnt == 7'h0);
  always @(*) begin
    usrStream_ready = usrStreamPipe_ready;
    if(when_Stream_l393) begin
      usrStream_ready = 1'b1;
    end
  end

  assign when_Stream_l393 = (! usrStreamPipe_valid);
  assign usrStreamPipe_valid = usrStream_rValid;
  assign usrStreamPipe_payload = usrStream_rData;
  assign usrStream_valid = (inCntZero && input_valid);
  assign usrStream_payload = input_tuser;
  assign _zz_inFlow_payload = _zz__zz_inFlow_payload[4 : 0];
  assign inFlow_valid = input_valid;
  assign inFlow_payload = {{input_tdata[15],((5'h0 < _zz_inFlow_payload) ? _zz_inFlow_payload_1 : 5'h0)},input_tdata[9 : 0]};
  assign sqrCntOvf = (sqrCnt == 16'h007f);
  assign accIn_valid = inFlow_mul_ip_m_axis_result_tvalid;
  assign accIn_payload_last = sqrCntOvf;
  assign accIn_payload_fragment = inFlow_mul_ip_m_axis_result_tdata;
  assign sqrSum_tvalid = (accIn_acc_ip_m_axis_result_tvalid && accIn_acc_ip_m_axis_result_tlast);
  assign sqrSum_tdata = accIn_acc_ip_m_axis_result_tdata;
  assign sqrSum_tuser = usrStreamPipe_payload;
  assign usrStreamPipe_ready = (accIn_acc_ip_m_axis_result_tvalid && accIn_acc_ip_m_axis_result_tlast);
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      input_valid <= 1'b0;
      inCnt <= 7'h0;
      usrStream_rValid <= 1'b0;
      sqrCnt <= 16'h0;
    end else begin
      input_valid <= inTgM_valid;
      if(usrStream_ready) begin
        usrStream_rValid <= usrStream_valid;
      end
      if(input_valid) begin
        inCnt <= (inCnt + 7'h01);
        if(inCntOvf) begin
          inCnt <= 7'h0;
        end
      end
      if(inFlow_mul_ip_m_axis_result_tvalid) begin
        sqrCnt <= (sqrCnt + 16'h0001);
        if(sqrCntOvf) begin
          sqrCnt <= 16'h0;
        end
      end
    end
  end

  always @(posedge clk) begin
    input_tdata <= inTgM_tdata;
    input_tuser <= inTgM_tuser;
    if(usrStream_ready) begin
      usrStream_rData <= usrStream_payload;
    end
  end


endmodule

//StreamFifo_3 replaced by StreamFifo

//StreamFifo_2 replaced by StreamFifo

//StreamFifo_1 replaced by StreamFifo

module StreamFifo (
  input  wire          io_push_valid,
  output wire          io_push_ready,
  input  wire [15:0]   io_push_payload,
  output wire          io_pop_valid,
  input  wire          io_pop_ready,
  output wire [15:0]   io_pop_payload,
  input  wire          io_flush,
  output wire [7:0]    io_occupancy,
  output wire [7:0]    io_availability,
  input  wire          clk,
  input  wire          resetn
);

  reg        [15:0]   logic_ram_spinal_port1;
  reg                 _zz_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [7:0]    logic_ptr_push;
  reg        [7:0]    logic_ptr_pop;
  wire       [7:0]    logic_ptr_occupancy;
  wire       [7:0]    logic_ptr_popOnIo;
  wire                when_Stream_l1273;
  reg                 logic_ptr_wentUp;
  wire                io_push_fire;
  wire                logic_push_onRam_write_valid;
  wire       [6:0]    logic_push_onRam_write_payload_address;
  wire       [15:0]   logic_push_onRam_write_payload_data;
  wire                logic_pop_addressGen_valid;
  reg                 logic_pop_addressGen_ready;
  wire       [6:0]    logic_pop_addressGen_payload;
  wire                logic_pop_addressGen_fire;
  wire                logic_pop_sync_readArbitation_valid;
  wire                logic_pop_sync_readArbitation_ready;
  wire       [6:0]    logic_pop_sync_readArbitation_payload;
  reg                 logic_pop_addressGen_rValid;
  reg        [6:0]    logic_pop_addressGen_rData;
  wire                when_Stream_l393;
  wire                logic_pop_sync_readPort_cmd_valid;
  wire       [6:0]    logic_pop_sync_readPort_cmd_payload;
  wire       [15:0]   logic_pop_sync_readPort_rsp;
  wire                logic_pop_addressGen_toFlowFire_valid;
  wire       [6:0]    logic_pop_addressGen_toFlowFire_payload;
  wire                logic_pop_sync_readArbitation_translated_valid;
  wire                logic_pop_sync_readArbitation_translated_ready;
  wire       [15:0]   logic_pop_sync_readArbitation_translated_payload;
  wire                logic_pop_sync_readArbitation_fire;
  reg        [7:0]    logic_pop_sync_popReg;
  reg [15:0] logic_ram [0:127];

  always @(posedge clk) begin
    if(_zz_1) begin
      logic_ram[logic_push_onRam_write_payload_address] <= logic_push_onRam_write_payload_data;
    end
  end

  always @(posedge clk) begin
    if(logic_pop_sync_readPort_cmd_valid) begin
      logic_ram_spinal_port1 <= logic_ram[logic_pop_sync_readPort_cmd_payload];
    end
  end

  always @(*) begin
    _zz_1 = 1'b0;
    if(logic_push_onRam_write_valid) begin
      _zz_1 = 1'b1;
    end
  end

  assign when_Stream_l1273 = (logic_ptr_doPush != logic_ptr_doPop);
  assign logic_ptr_full = (((logic_ptr_push ^ logic_ptr_popOnIo) ^ 8'h80) == 8'h0);
  assign logic_ptr_empty = (logic_ptr_push == logic_ptr_pop);
  assign logic_ptr_occupancy = (logic_ptr_push - logic_ptr_popOnIo);
  assign io_push_ready = (! logic_ptr_full);
  assign io_push_fire = (io_push_valid && io_push_ready);
  assign logic_ptr_doPush = io_push_fire;
  assign logic_push_onRam_write_valid = io_push_fire;
  assign logic_push_onRam_write_payload_address = logic_ptr_push[6:0];
  assign logic_push_onRam_write_payload_data = io_push_payload;
  assign logic_pop_addressGen_valid = (! logic_ptr_empty);
  assign logic_pop_addressGen_payload = logic_ptr_pop[6:0];
  assign logic_pop_addressGen_fire = (logic_pop_addressGen_valid && logic_pop_addressGen_ready);
  assign logic_ptr_doPop = logic_pop_addressGen_fire;
  always @(*) begin
    logic_pop_addressGen_ready = logic_pop_sync_readArbitation_ready;
    if(when_Stream_l393) begin
      logic_pop_addressGen_ready = 1'b1;
    end
  end

  assign when_Stream_l393 = (! logic_pop_sync_readArbitation_valid);
  assign logic_pop_sync_readArbitation_valid = logic_pop_addressGen_rValid;
  assign logic_pop_sync_readArbitation_payload = logic_pop_addressGen_rData;
  assign logic_pop_sync_readPort_rsp = logic_ram_spinal_port1;
  assign logic_pop_addressGen_toFlowFire_valid = logic_pop_addressGen_fire;
  assign logic_pop_addressGen_toFlowFire_payload = logic_pop_addressGen_payload;
  assign logic_pop_sync_readPort_cmd_valid = logic_pop_addressGen_toFlowFire_valid;
  assign logic_pop_sync_readPort_cmd_payload = logic_pop_addressGen_toFlowFire_payload;
  assign logic_pop_sync_readArbitation_translated_valid = logic_pop_sync_readArbitation_valid;
  assign logic_pop_sync_readArbitation_ready = logic_pop_sync_readArbitation_translated_ready;
  assign logic_pop_sync_readArbitation_translated_payload = logic_pop_sync_readPort_rsp;
  assign io_pop_valid = logic_pop_sync_readArbitation_translated_valid;
  assign logic_pop_sync_readArbitation_translated_ready = io_pop_ready;
  assign io_pop_payload = logic_pop_sync_readArbitation_translated_payload;
  assign logic_pop_sync_readArbitation_fire = (logic_pop_sync_readArbitation_valid && logic_pop_sync_readArbitation_ready);
  assign logic_ptr_popOnIo = logic_pop_sync_popReg;
  assign io_occupancy = logic_ptr_occupancy;
  assign io_availability = (8'h80 - logic_ptr_occupancy);
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      logic_ptr_push <= 8'h0;
      logic_ptr_pop <= 8'h0;
      logic_ptr_wentUp <= 1'b0;
      logic_pop_addressGen_rValid <= 1'b0;
      logic_pop_sync_popReg <= 8'h0;
    end else begin
      if(when_Stream_l1273) begin
        logic_ptr_wentUp <= logic_ptr_doPush;
      end
      if(io_flush) begin
        logic_ptr_wentUp <= 1'b0;
      end
      if(logic_ptr_doPush) begin
        logic_ptr_push <= (logic_ptr_push + 8'h01);
      end
      if(logic_ptr_doPop) begin
        logic_ptr_pop <= (logic_ptr_pop + 8'h01);
      end
      if(io_flush) begin
        logic_ptr_push <= 8'h0;
        logic_ptr_pop <= 8'h0;
      end
      if(logic_pop_addressGen_ready) begin
        logic_pop_addressGen_rValid <= logic_pop_addressGen_valid;
      end
      if(io_flush) begin
        logic_pop_addressGen_rValid <= 1'b0;
      end
      if(logic_pop_sync_readArbitation_fire) begin
        logic_pop_sync_popReg <= logic_ptr_pop;
      end
      if(io_flush) begin
        logic_pop_sync_popReg <= 8'h0;
      end
    end
  end

  always @(posedge clk) begin
    if(logic_pop_addressGen_ready) begin
      logic_pop_addressGen_rData <= logic_pop_addressGen_payload;
    end
  end


endmodule
