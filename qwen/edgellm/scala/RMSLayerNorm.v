// Generator : SpinalHDL v1.11.0    git head : 63852c61e498798f4e293594ce53fcb02c45eb6b
// Component : RMSLayerNorm
// Git hash  : 625755d83617077044a08fd053b39ffb44e0e9de

`timescale 1ns/1ps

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
  wire       [12:0]   fifo_io_occupancy;
  wire       [12:0]   fifo_io_availability;
  wire                squareSum_rsqrt_ip_m_axis_result_tvalid;
  wire       [15:0]   squareSum_rsqrt_ip_m_axis_result_tdata;
  wire                scaleFifo_io_push_ready;
  wire                scaleFifo_io_pop_valid;
  wire       [15:0]   scaleFifo_io_pop_payload;
  wire       [12:0]   scaleFifo_io_occupancy;
  wire       [12:0]   scaleFifo_io_availability;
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
  wire       [11:0]   cntBound;
  reg        [11:0]   inCnt;
  wire                inCntOvf;
  wire                inCntZero;
  reg        [11:0]   outCnt;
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

  assign _zz_rsqrtCntOvf = {4'd0, cntBound};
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
    .io_push_valid   (input_valid               ), //i
    .io_push_ready   (fifo_io_push_ready        ), //o
    .io_push_payload (input_tdata[15:0]         ), //i
    .io_pop_valid    (fifo_io_pop_valid         ), //o
    .io_pop_ready    (jointFire                 ), //i
    .io_pop_payload  (fifo_io_pop_payload[15:0] ), //o
    .io_flush        (1'b0                      ), //i
    .io_occupancy    (fifo_io_occupancy[12:0]   ), //o
    .io_availability (fifo_io_availability[12:0]), //o
    .clk             (clk                       ), //i
    .resetn          (resetn                    )  //i
  );
  fp16rsqrt4 squareSum_rsqrt_ip (
    .aclk                 (clk                                         ), //i
    .s_axis_a_tvalid      (squareSum_tvalid                            ), //i
    .s_axis_a_tdata       (squareSum_tdata[15:0]                       ), //i
    .m_axis_result_tvalid (squareSum_rsqrt_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (squareSum_rsqrt_ip_m_axis_result_tdata[15:0])  //o
  );
  StreamFifo scaleFifo (
    .io_push_valid   (io_scale_valid                 ), //i
    .io_push_ready   (scaleFifo_io_push_ready        ), //o
    .io_push_payload (io_scale_payload[15:0]         ), //i
    .io_pop_valid    (scaleFifo_io_pop_valid         ), //o
    .io_pop_ready    (jointFire                      ), //i
    .io_pop_payload  (scaleFifo_io_pop_payload[15:0] ), //o
    .io_flush        (1'b0                           ), //i
    .io_occupancy    (scaleFifo_io_occupancy[12:0]   ), //o
    .io_availability (scaleFifo_io_availability[12:0]), //o
    .clk             (clk                            ), //i
    .resetn          (resetn                         )  //i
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
  assign sqrSumScale_payload = 16'h2400;
  assign inErr = 1'b0;
  assign inTgM_valid = (|(io_input_0_valid && (io_input_0_tuser == 6'h01)));
  assign inTgM_tdata = io_input_0_tdata;
  assign inTgM_tuser = 6'h01;
  assign sqrErr = 1'b0;
  assign sqrTgM_valid = (|(io_squareSum_0_valid && (io_squareSum_0_tuser == 6'h01)));
  assign sqrTgM_tdata = io_squareSum_0_tdata;
  assign sqrTgM_tuser = 6'h01;
  assign squareSumInFlow_valid = squareSumIn_valid;
  assign squareSumInFlow_payload = squareSumIn_tdata;
  assign squareSum_tvalid = squareSumInFlow_mul_ip_m_axis_result_tvalid;
  assign squareSum_tdata = squareSumInFlow_mul_ip_m_axis_result_tdata;
  assign cntBound = 12'hfff;
  assign inCntOvf = (inCnt == cntBound);
  assign inCntZero = (inCnt == 12'h0);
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
      inCnt <= 12'h0;
      outCnt <= 12'h0;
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
        inCnt <= (inCnt + 12'h001);
        if(inCntOvf) begin
          inCnt <= 12'h0;
        end
      end
      if(io_output_valid) begin
        outCnt <= (outCnt + 12'h001);
        if(outCntOvf) begin
          outCnt <= 12'h0;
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

//StreamFifo_1 replaced by StreamFifo

module StreamFifo (
  input  wire          io_push_valid,
  output wire          io_push_ready,
  input  wire [15:0]   io_push_payload,
  output wire          io_pop_valid,
  input  wire          io_pop_ready,
  output wire [15:0]   io_pop_payload,
  input  wire          io_flush,
  output wire [12:0]   io_occupancy,
  output wire [12:0]   io_availability,
  input  wire          clk,
  input  wire          resetn
);

  reg        [15:0]   logic_ram_spinal_port1;
  reg                 _zz_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [12:0]   logic_ptr_push;
  reg        [12:0]   logic_ptr_pop;
  wire       [12:0]   logic_ptr_occupancy;
  wire       [12:0]   logic_ptr_popOnIo;
  wire                when_Stream_l1273;
  reg                 logic_ptr_wentUp;
  wire                io_push_fire;
  wire                logic_push_onRam_write_valid;
  wire       [11:0]   logic_push_onRam_write_payload_address;
  wire       [15:0]   logic_push_onRam_write_payload_data;
  wire                logic_pop_addressGen_valid;
  reg                 logic_pop_addressGen_ready;
  wire       [11:0]   logic_pop_addressGen_payload;
  wire                logic_pop_addressGen_fire;
  wire                logic_pop_sync_readArbitation_valid;
  wire                logic_pop_sync_readArbitation_ready;
  wire       [11:0]   logic_pop_sync_readArbitation_payload;
  reg                 logic_pop_addressGen_rValid;
  reg        [11:0]   logic_pop_addressGen_rData;
  wire                when_Stream_l393;
  wire                logic_pop_sync_readPort_cmd_valid;
  wire       [11:0]   logic_pop_sync_readPort_cmd_payload;
  wire       [15:0]   logic_pop_sync_readPort_rsp;
  wire                logic_pop_addressGen_toFlowFire_valid;
  wire       [11:0]   logic_pop_addressGen_toFlowFire_payload;
  wire                logic_pop_sync_readArbitation_translated_valid;
  wire                logic_pop_sync_readArbitation_translated_ready;
  wire       [15:0]   logic_pop_sync_readArbitation_translated_payload;
  wire                logic_pop_sync_readArbitation_fire;
  reg        [12:0]   logic_pop_sync_popReg;
  reg [15:0] logic_ram [0:4095];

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
  assign logic_ptr_full = (((logic_ptr_push ^ logic_ptr_popOnIo) ^ 13'h1000) == 13'h0);
  assign logic_ptr_empty = (logic_ptr_push == logic_ptr_pop);
  assign logic_ptr_occupancy = (logic_ptr_push - logic_ptr_popOnIo);
  assign io_push_ready = (! logic_ptr_full);
  assign io_push_fire = (io_push_valid && io_push_ready);
  assign logic_ptr_doPush = io_push_fire;
  assign logic_push_onRam_write_valid = io_push_fire;
  assign logic_push_onRam_write_payload_address = logic_ptr_push[11:0];
  assign logic_push_onRam_write_payload_data = io_push_payload;
  assign logic_pop_addressGen_valid = (! logic_ptr_empty);
  assign logic_pop_addressGen_payload = logic_ptr_pop[11:0];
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
  assign io_availability = (13'h1000 - logic_ptr_occupancy);
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      logic_ptr_push <= 13'h0;
      logic_ptr_pop <= 13'h0;
      logic_ptr_wentUp <= 1'b0;
      logic_pop_addressGen_rValid <= 1'b0;
      logic_pop_sync_popReg <= 13'h0;
    end else begin
      if(when_Stream_l1273) begin
        logic_ptr_wentUp <= logic_ptr_doPush;
      end
      if(io_flush) begin
        logic_ptr_wentUp <= 1'b0;
      end
      if(logic_ptr_doPush) begin
        logic_ptr_push <= (logic_ptr_push + 13'h0001);
      end
      if(logic_ptr_doPop) begin
        logic_ptr_pop <= (logic_ptr_pop + 13'h0001);
      end
      if(io_flush) begin
        logic_ptr_push <= 13'h0;
        logic_ptr_pop <= 13'h0;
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
        logic_pop_sync_popReg <= 13'h0;
      end
    end
  end

  always @(posedge clk) begin
    if(logic_pop_addressGen_ready) begin
      logic_pop_addressGen_rData <= logic_pop_addressGen_payload;
    end
  end


endmodule
