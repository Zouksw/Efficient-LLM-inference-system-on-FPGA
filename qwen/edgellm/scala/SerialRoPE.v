// Generator : SpinalHDL v1.11.0    git head : 63852c61e498798f4e293594ce53fcb02c45eb6b
// Component : SerialRoPE
// Git hash  : 625755d83617077044a08fd053b39ffb44e0e9de

`timescale 1ns/1ps

module SerialRoPE (
  input  wire [15:0]   io_pos,
  input  wire          io_input_0_valid,
  input  wire [15:0]   io_input_0_tdata,
  input  wire [5:0]    io_input_0_tuser,
  output wire          output_tvalid,
  output wire [15:0]   output_tdata,
  output wire [5:0]    output_tuser,
  input  wire          clk,
  input  wire          resetn
);

  wire                indexGen_pos_valid;
  wire                rotator_io_output_valid;
  wire       [15:0]   rotator_io_output_payload_A;
  wire       [15:0]   rotator_io_output_payload_B;
  wire                indexGen_index_tvalid;
  wire       [15:0]   indexGen_index_tdata;
  wire                cosSinGen_1_index_tready;
  wire                cosSinGen_1_sinCos_tvalid;
  wire       [31:0]   cosSinGen_1_sinCos_tdata;
  wire                qkFlow_mul_ip_m_axis_result_tvalid;
  wire       [15:0]   qkFlow_mul_ip_m_axis_result_tdata;
  wire                qkRotateFlow_mul_ip_m_axis_result_tvalid;
  wire       [15:0]   qkRotateFlow_mul_ip_m_axis_result_tdata;
  wire                m_axis_result_add_ip_m_axis_result_tvalid;
  wire       [15:0]   m_axis_result_add_ip_m_axis_result_tdata;
  wire                ropeErr;
  wire                ropeTgM_valid;
  wire       [15:0]   ropeTgM_tdata;
  wire       [5:0]    ropeTgM_tuser;
  reg                 ropeIn_tvalid;
  reg        [15:0]   ropeIn_tdata;
  reg        [5:0]    ropeIn_tuser;
  reg        [6:0]    inCnt;
  wire                inCntOvf;
  wire                inCntZero;
  wire                usrStream_valid;
  reg                 usrStream_ready;
  wire       [5:0]    usrStream_payload;
  wire                usrStream_m2sPipe_valid;
  reg                 usrStream_m2sPipe_ready;
  wire       [5:0]    usrStream_m2sPipe_payload;
  reg                 usrStream_rValid;
  reg        [5:0]    usrStream_rData;
  wire                when_Stream_l393;
  wire                usrStreamPipe_valid;
  wire                usrStreamPipe_ready;
  wire       [5:0]    usrStreamPipe_payload;
  reg                 usrStream_m2sPipe_rValid;
  reg        [5:0]    usrStream_m2sPipe_rData;
  wire                when_Stream_l393_1;
  wire                indexMon_tvalid;
  wire       [15:0]   indexMon_tdata;
  wire                index_fire;
  wire                joinEvent_valid;
  wire                qkFlow_valid;
  wire       [15:0]   qkFlow_payload;
  wire                cosFlow_tvalid;
  wire       [15:0]   cosFlow_tdata;
  wire                qkRotateFlow_valid;
  wire       [15:0]   qkRotateFlow_payload;
  wire                sinFlow_tvalid;
  wire       [15:0]   sinFlow_tdata;
  reg        [6:0]    outCnt;
  wire                outCntOvf;

  RoPERotate rotator (
    .io_input_valid      (ropeIn_tvalid                    ), //i
    .io_input_payload    (ropeIn_tdata[15:0]               ), //i
    .io_output_valid     (rotator_io_output_valid          ), //o
    .io_output_payload_A (rotator_io_output_payload_A[15:0]), //o
    .io_output_payload_B (rotator_io_output_payload_B[15:0]), //o
    .cfg_dim             (7'h7f                            ), //i
    .clk                 (clk                              ), //i
    .resetn              (resetn                           )  //i
  );
  CosSinIndexGen indexGen (
    .pos_valid    (indexGen_pos_valid        ), //i
    .pos_payload  (io_pos[15:0]              ), //i
    .index_tvalid (indexGen_index_tvalid     ), //o
    .index_tready (cosSinGen_1_index_tready  ), //i
    .index_tdata  (indexGen_index_tdata[15:0]), //o
    .clk          (clk                       ), //i
    .resetn       (resetn                    )  //i
  );
  CosSinGen cosSinGen_1 (
    .index_tvalid  (indexGen_index_tvalid         ), //i
    .index_tready  (cosSinGen_1_index_tready      ), //o
    .index_tdata   (indexGen_index_tdata[15:0]    ), //i
    .sinCos_tvalid (cosSinGen_1_sinCos_tvalid     ), //o
    .sinCos_tready (rotator_io_output_valid       ), //i
    .sinCos_tdata  (cosSinGen_1_sinCos_tdata[31:0]), //o
    .clk           (clk                           ), //i
    .resetn        (resetn                        )  //i
  );
  fp16mul6 qkFlow_mul_ip (
    .aclk                 (clk                                    ), //i
    .s_axis_a_tvalid      (qkFlow_valid                           ), //i
    .s_axis_a_tdata       (qkFlow_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (cosFlow_tvalid                         ), //i
    .s_axis_b_tdata       (cosFlow_tdata[15:0]                    ), //i
    .m_axis_result_tvalid (qkFlow_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (qkFlow_mul_ip_m_axis_result_tdata[15:0])  //o
  );
  fp16mul6 qkRotateFlow_mul_ip (
    .aclk                 (clk                                          ), //i
    .s_axis_a_tvalid      (qkRotateFlow_valid                           ), //i
    .s_axis_a_tdata       (qkRotateFlow_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (sinFlow_tvalid                               ), //i
    .s_axis_b_tdata       (sinFlow_tdata[15:0]                          ), //i
    .m_axis_result_tvalid (qkRotateFlow_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (qkRotateFlow_mul_ip_m_axis_result_tdata[15:0])  //o
  );
  fp16add8 m_axis_result_add_ip (
    .aclk                 (clk                                           ), //i
    .s_axis_a_tvalid      (qkFlow_mul_ip_m_axis_result_tvalid            ), //i
    .s_axis_a_tdata       (qkFlow_mul_ip_m_axis_result_tdata[15:0]       ), //i
    .s_axis_b_tvalid      (qkRotateFlow_mul_ip_m_axis_result_tvalid      ), //i
    .s_axis_b_tdata       (qkRotateFlow_mul_ip_m_axis_result_tdata[15:0] ), //i
    .m_axis_result_tvalid (m_axis_result_add_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (m_axis_result_add_ip_m_axis_result_tdata[15:0])  //o
  );
  assign ropeErr = 1'b0;
  assign ropeTgM_valid = (|(io_input_0_valid && (io_input_0_tuser == 6'h05)));
  assign ropeTgM_tdata = io_input_0_tdata;
  assign ropeTgM_tuser = 6'h05;
  assign inCntOvf = (inCnt == 7'h7f);
  assign inCntZero = (inCnt == 7'h0);
  always @(*) begin
    usrStream_ready = usrStream_m2sPipe_ready;
    if(when_Stream_l393) begin
      usrStream_ready = 1'b1;
    end
  end

  assign when_Stream_l393 = (! usrStream_m2sPipe_valid);
  assign usrStream_m2sPipe_valid = usrStream_rValid;
  assign usrStream_m2sPipe_payload = usrStream_rData;
  always @(*) begin
    usrStream_m2sPipe_ready = usrStreamPipe_ready;
    if(when_Stream_l393_1) begin
      usrStream_m2sPipe_ready = 1'b1;
    end
  end

  assign when_Stream_l393_1 = (! usrStreamPipe_valid);
  assign usrStreamPipe_valid = usrStream_m2sPipe_rValid;
  assign usrStreamPipe_payload = usrStream_m2sPipe_rData;
  assign usrStream_valid = (inCntZero && ropeIn_tvalid);
  assign usrStream_payload = ropeIn_tuser;
  assign index_fire = (indexGen_index_tvalid && cosSinGen_1_index_tready);
  assign indexMon_tvalid = index_fire;
  assign indexMon_tdata = indexGen_index_tdata;
  assign indexGen_pos_valid = (ropeIn_tvalid && inCntZero);
  assign joinEvent_valid = rotator_io_output_valid;
  assign qkFlow_valid = joinEvent_valid;
  assign qkFlow_payload = rotator_io_output_payload_A;
  assign cosFlow_tvalid = joinEvent_valid;
  assign cosFlow_tdata = cosSinGen_1_sinCos_tdata[15 : 0];
  assign qkRotateFlow_valid = joinEvent_valid;
  assign qkRotateFlow_payload = rotator_io_output_payload_B;
  assign sinFlow_tvalid = joinEvent_valid;
  assign sinFlow_tdata = cosSinGen_1_sinCos_tdata[31 : 16];
  assign output_tvalid = m_axis_result_add_ip_m_axis_result_tvalid;
  assign output_tdata = m_axis_result_add_ip_m_axis_result_tdata;
  assign output_tuser = usrStreamPipe_payload;
  assign outCntOvf = (outCnt == 7'h7f);
  assign usrStreamPipe_ready = (m_axis_result_add_ip_m_axis_result_tvalid && outCntOvf);
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      ropeIn_tvalid <= 1'b0;
      inCnt <= 7'h0;
      usrStream_rValid <= 1'b0;
      usrStream_m2sPipe_rValid <= 1'b0;
      outCnt <= 7'h0;
    end else begin
      ropeIn_tvalid <= ropeTgM_valid;
      if(usrStream_ready) begin
        usrStream_rValid <= usrStream_valid;
      end
      if(usrStream_m2sPipe_ready) begin
        usrStream_m2sPipe_rValid <= usrStream_m2sPipe_valid;
      end
      if(ropeIn_tvalid) begin
        inCnt <= (inCnt + 7'h01);
        if(inCntOvf) begin
          inCnt <= 7'h0;
        end
      end
      if(m_axis_result_add_ip_m_axis_result_tvalid) begin
        outCnt <= (outCnt + 7'h01);
        if(outCntOvf) begin
          outCnt <= 7'h0;
        end
      end
    end
  end

  always @(posedge clk) begin
    ropeIn_tdata <= ropeTgM_tdata;
    ropeIn_tuser <= ropeTgM_tuser;
    if(usrStream_ready) begin
      usrStream_rData <= usrStream_payload;
    end
    if(usrStream_m2sPipe_ready) begin
      usrStream_m2sPipe_rData <= usrStream_m2sPipe_payload;
    end
  end


endmodule

module CosSinGen (
  input  wire          index_tvalid,
  output wire          index_tready,
  input  wire [15:0]   index_tdata,
  output wire          sinCos_tvalid,
  input  wire          sinCos_tready,
  output wire [31:0]   sinCos_tdata,
  input  wire          clk,
  input  wire          resetn
);

  reg        [15:0]   rom_spinal_port0;
  reg        [15:0]   rom_spinal_port1;
  wire       [11:0]   _zz_sinAddr;
  wire       [11:0]   _zz_cosAddr;
  wire                popPre_valid;
  reg                 popPre_ready;
  wire       [13:0]   index;
  wire       [12:0]   lowHalf;
  wire       [0:0]    highHalf;
  wire       [11:0]   lowQuarter;
  wire       [0:0]    highQuarter;
  wire                sinFlip;
  wire                sinNeg;
  reg                 sinNegDly;
  wire       [11:0]   sinAddr;
  wire       [15:0]   sinRdOut;
  wire       [15:0]   negSinRdOut;
  wire       [15:0]   sinVal;
  wire                cosFlip;
  wire                cosNeg;
  reg                 cosNegDly;
  wire       [11:0]   cosAddr;
  wire                popPre_fire;
  wire       [15:0]   cosRdOut;
  wire       [15:0]   negCosRdOut;
  wire       [15:0]   cosVal;
  wire                popPre_m2sPipe_valid;
  wire                popPre_m2sPipe_ready;
  reg                 popPre_rValid;
  wire                when_Stream_l393;
  reg [15:0] rom [0:4095];

  assign _zz_sinAddr = (12'hfff - lowQuarter);
  assign _zz_cosAddr = (12'hfff - lowQuarter);
  initial begin
    $readmemb("SerialRoPE.v_toplevel_cosSinGen_1_rom.bin",rom);
  end
  always @(posedge clk) begin
    if(popPre_ready) begin
      rom_spinal_port0 <= rom[sinAddr];
    end
  end

  always @(posedge clk) begin
    if(popPre_fire) begin
      rom_spinal_port1 <= rom[cosAddr];
    end
  end

  assign popPre_valid = index_tvalid;
  assign index_tready = popPre_ready;
  assign index = index_tdata[13:0];
  assign lowHalf = index[12 : 0];
  assign highHalf = index[13 : 13];
  assign lowQuarter = lowHalf[11 : 0];
  assign highQuarter = lowHalf[12 : 12];
  assign sinFlip = (|highQuarter);
  assign sinNeg = (|highHalf);
  assign sinAddr = (sinFlip ? _zz_sinAddr : lowQuarter);
  assign sinRdOut = rom_spinal_port0;
  assign negSinRdOut = {1'b1,sinRdOut[14 : 0]};
  assign sinVal = (sinNegDly ? negSinRdOut : sinRdOut);
  assign cosFlip = (((! (|highHalf)) && (! (|highQuarter))) || ((|highHalf) && (! (|highQuarter))));
  assign cosNeg = (((! (|highHalf)) && (|highQuarter)) || ((|highHalf) && (! (|highQuarter))));
  assign cosAddr = (cosFlip ? _zz_cosAddr : lowQuarter);
  assign popPre_fire = (popPre_valid && popPre_ready);
  assign cosRdOut = rom_spinal_port1;
  assign negCosRdOut = {1'b1,cosRdOut[14 : 0]};
  assign cosVal = (cosNegDly ? negCosRdOut : cosRdOut);
  assign sinCos_tdata = {sinVal,cosVal};
  always @(*) begin
    popPre_ready = popPre_m2sPipe_ready;
    if(when_Stream_l393) begin
      popPre_ready = 1'b1;
    end
  end

  assign when_Stream_l393 = (! popPre_m2sPipe_valid);
  assign popPre_m2sPipe_valid = popPre_rValid;
  assign sinCos_tvalid = popPre_m2sPipe_valid;
  assign popPre_m2sPipe_ready = sinCos_tready;
  always @(posedge clk) begin
    if(popPre_ready) begin
      sinNegDly <= sinNeg;
    end
    if(popPre_ready) begin
      cosNegDly <= cosNeg;
    end
  end

  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      popPre_rValid <= 1'b0;
    end else begin
      if(popPre_ready) begin
        popPre_rValid <= popPre_valid;
      end
    end
  end


endmodule

module CosSinIndexGen (
  input  wire          pos_valid,
  input  wire [15:0]   pos_payload,
  output wire          index_tvalid,
  input  wire          index_tready,
  output wire [15:0]   index_tdata,
  input  wire          clk,
  input  wire          resetn
);

  wire       [13:0]   pipe_io_push_payload;
  reg                 pipe_io_pop_ready;
  wire                rom_io_invFreq_valid;
  wire       [31:0]   rom_io_invFreq_payload;
  wire                posIn_from_ip_m_axis_result_tvalid;
  wire       [31:0]   posIn_from_ip_m_axis_result_tdata;
  wire                posIn_from_ip_m_axis_result_mul_ip_m_axis_result_tvalid;
  wire       [31:0]   posIn_from_ip_m_axis_result_mul_ip_m_axis_result_tdata;
  wire                posIn_from_ip_m_axis_result_mul_ip_m_axis_result_to_ip_m_axis_result_tvalid;
  wire       [31:0]   posIn_from_ip_m_axis_result_mul_ip_m_axis_result_to_ip_m_axis_result_tdata;
  wire                pipe_io_push_ready;
  wire                pipe_io_pop_valid;
  wire       [13:0]   pipe_io_pop_payload;
  wire       [7:0]    pipe_io_occupancy;
  wire       [7:0]    pipe_io_availability;
  wire       [15:0]   _zz_index_tdata;
  reg                 flag;
  reg        [6:0]    posCnt;
  wire                when_CosSinIndexGen_l35;
  wire                posIn_valid;
  wire       [15:0]   posIn_payload;
  wire                invFreqFlow_valid;
  wire       [31:0]   invFreqFlow_payload;
  wire                pipeOut_valid;
  wire                pipeOut_ready;
  wire       [13:0]   pipeOut_payload;
  reg                 pipe_io_pop_rValid;
  reg        [13:0]   pipe_io_pop_rData;
  wire                when_Stream_l393;

  assign _zz_index_tdata = {2'd0, pipeOut_payload};
  InvFreqRom rom (
    .io_invFreq_valid   (rom_io_invFreq_valid              ), //o
    .io_invFreq_ready   (posIn_from_ip_m_axis_result_tvalid), //i
    .io_invFreq_payload (rom_io_invFreq_payload[31:0]      ), //o
    .clk                (clk                               ), //i
    .resetn             (resetn                            )  //i
  );
  fp32int16d4 posIn_from_ip (
    .aclk                 (clk                                    ), //i
    .s_axis_a_tvalid      (posIn_valid                            ), //i
    .s_axis_a_tdata       (posIn_payload[15:0]                    ), //i
    .m_axis_result_tvalid (posIn_from_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (posIn_from_ip_m_axis_result_tdata[31:0])  //o
  );
  fp32mul8 posIn_from_ip_m_axis_result_mul_ip (
    .aclk                 (clk                                                         ), //i
    .s_axis_a_tvalid      (posIn_from_ip_m_axis_result_tvalid                          ), //i
    .s_axis_a_tdata       (posIn_from_ip_m_axis_result_tdata[31:0]                     ), //i
    .s_axis_b_tvalid      (invFreqFlow_valid                                           ), //i
    .s_axis_b_tdata       (invFreqFlow_payload[31:0]                                   ), //i
    .m_axis_result_tvalid (posIn_from_ip_m_axis_result_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (posIn_from_ip_m_axis_result_mul_ip_m_axis_result_tdata[31:0])  //o
  );
  fp32toint32d6 posIn_from_ip_m_axis_result_mul_ip_m_axis_result_to_ip (
    .aclk                 (clk                                                                             ), //i
    .s_axis_a_tvalid      (posIn_from_ip_m_axis_result_mul_ip_m_axis_result_tvalid                         ), //i
    .s_axis_a_tdata       (posIn_from_ip_m_axis_result_mul_ip_m_axis_result_tdata[31:0]                    ), //i
    .m_axis_result_tvalid (posIn_from_ip_m_axis_result_mul_ip_m_axis_result_to_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (posIn_from_ip_m_axis_result_mul_ip_m_axis_result_to_ip_m_axis_result_tdata[31:0])  //o
  );
  StreamFifo_2 pipe (
    .io_push_valid   (posIn_from_ip_m_axis_result_mul_ip_m_axis_result_to_ip_m_axis_result_tvalid), //i
    .io_push_ready   (pipe_io_push_ready                                                         ), //o
    .io_push_payload (pipe_io_push_payload[13:0]                                                 ), //i
    .io_pop_valid    (pipe_io_pop_valid                                                          ), //o
    .io_pop_ready    (pipe_io_pop_ready                                                          ), //i
    .io_pop_payload  (pipe_io_pop_payload[13:0]                                                  ), //o
    .io_flush        (1'b0                                                                       ), //i
    .io_occupancy    (pipe_io_occupancy[7:0]                                                     ), //o
    .io_availability (pipe_io_availability[7:0]                                                  ), //o
    .clk             (clk                                                                        ), //i
    .resetn          (resetn                                                                     )  //i
  );
  assign when_CosSinIndexGen_l35 = (posCnt == 7'h7f);
  assign posIn_valid = flag;
  assign posIn_payload = pos_payload;
  assign invFreqFlow_valid = posIn_from_ip_m_axis_result_tvalid;
  assign invFreqFlow_payload = rom_io_invFreq_payload;
  assign pipe_io_push_payload = posIn_from_ip_m_axis_result_mul_ip_m_axis_result_to_ip_m_axis_result_tdata[13 : 0];
  always @(*) begin
    pipe_io_pop_ready = pipeOut_ready;
    if(when_Stream_l393) begin
      pipe_io_pop_ready = 1'b1;
    end
  end

  assign when_Stream_l393 = (! pipeOut_valid);
  assign pipeOut_valid = pipe_io_pop_rValid;
  assign pipeOut_payload = pipe_io_pop_rData;
  assign index_tvalid = pipeOut_valid;
  assign pipeOut_ready = index_tready;
  assign index_tdata = _zz_index_tdata;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      flag <= 1'b0;
      posCnt <= 7'h0;
      pipe_io_pop_rValid <= 1'b0;
    end else begin
      if(pos_valid) begin
        flag <= 1'b1;
      end
      if(flag) begin
        posCnt <= (posCnt + 7'h01);
        if(when_CosSinIndexGen_l35) begin
          posCnt <= 7'h0;
          flag <= 1'b0;
        end
      end
      if(pipe_io_pop_ready) begin
        pipe_io_pop_rValid <= pipe_io_pop_valid;
      end
    end
  end

  always @(posedge clk) begin
    if(pipe_io_pop_ready) begin
      pipe_io_pop_rData <= pipe_io_pop_payload;
    end
  end


endmodule

module RoPERotate (
  input  wire          io_input_valid,
  input  wire [15:0]   io_input_payload,
  output wire          io_output_valid,
  output wire [15:0]   io_output_payload_A,
  output wire [15:0]   io_output_payload_B,
  input  wire [6:0]    cfg_dim,
  input  wire          clk,
  input  wire          resetn
);

  wire                rotateFifo_io_push_valid;
  reg                 rotateFifo_io_pop_ready;
  reg                 bypassFifo_io_pop_ready;
  wire                rotateFifo_io_push_ready;
  wire                rotateFifo_io_pop_valid;
  wire       [15:0]   rotateFifo_io_pop_payload;
  wire       [6:0]    rotateFifo_io_occupancy;
  wire       [6:0]    rotateFifo_io_availability;
  wire                bypassFifo_io_push_ready;
  wire                bypassFifo_io_pop_valid;
  wire       [15:0]   bypassFifo_io_pop_payload;
  wire       [6:0]    bypassFifo_io_occupancy;
  wire       [6:0]    bypassFifo_io_availability;
  wire       [5:0]    halfDim;
  reg        [5:0]    inCnt;
  wire                inCntOvf;
  reg                 inputSecondHalf;
  wire                rotateFifoPop_valid;
  wire                rotateFifoPop_ready;
  wire       [15:0]   rotateFifoPop_payload;
  reg                 rotateFifo_io_pop_rValid;
  reg        [15:0]   rotateFifo_io_pop_rData;
  wire                when_Stream_l393;
  wire                bypassFifoPop_valid;
  wire                bypassFifoPop_ready;
  wire       [15:0]   bypassFifoPop_payload;
  reg                 bypassFifo_io_pop_rValid;
  reg        [15:0]   bypassFifo_io_pop_rData;
  wire                when_Stream_l393_1;
  wire                rotateOut_valid;
  wire       [15:0]   rotateOut_payload;
  reg        [5:0]    rotateOutCnt;
  wire                rotateOutCntOvf;
  reg                 rotateSecondHalf;
  wire                in2Rotate_valid;
  wire       [15:0]   in2Rotate_payload;
  wire       [15:0]   r;
  wire                rotateFifoPop_toFlow_valid;
  wire       [15:0]   rotateFifoPop_toFlow_payload;

  StreamFifo rotateFifo (
    .io_push_valid   (rotateFifo_io_push_valid       ), //i
    .io_push_ready   (rotateFifo_io_push_ready       ), //o
    .io_push_payload (io_input_payload[15:0]         ), //i
    .io_pop_valid    (rotateFifo_io_pop_valid        ), //o
    .io_pop_ready    (rotateFifo_io_pop_ready        ), //i
    .io_pop_payload  (rotateFifo_io_pop_payload[15:0]), //o
    .io_flush        (1'b0                           ), //i
    .io_occupancy    (rotateFifo_io_occupancy[6:0]   ), //o
    .io_availability (rotateFifo_io_availability[6:0]), //o
    .clk             (clk                            ), //i
    .resetn          (resetn                         )  //i
  );
  StreamFifo bypassFifo (
    .io_push_valid   (io_input_valid                 ), //i
    .io_push_ready   (bypassFifo_io_push_ready       ), //o
    .io_push_payload (io_input_payload[15:0]         ), //i
    .io_pop_valid    (bypassFifo_io_pop_valid        ), //o
    .io_pop_ready    (bypassFifo_io_pop_ready        ), //i
    .io_pop_payload  (bypassFifo_io_pop_payload[15:0]), //o
    .io_flush        (1'b0                           ), //i
    .io_occupancy    (bypassFifo_io_occupancy[6:0]   ), //o
    .io_availability (bypassFifo_io_availability[6:0]), //o
    .clk             (clk                            ), //i
    .resetn          (resetn                         )  //i
  );
  assign halfDim = cfg_dim[6 : 1];
  assign inCntOvf = (inCnt == halfDim);
  always @(*) begin
    rotateFifo_io_pop_ready = rotateFifoPop_ready;
    if(when_Stream_l393) begin
      rotateFifo_io_pop_ready = 1'b1;
    end
  end

  assign when_Stream_l393 = (! rotateFifoPop_valid);
  assign rotateFifoPop_valid = rotateFifo_io_pop_rValid;
  assign rotateFifoPop_payload = rotateFifo_io_pop_rData;
  assign rotateFifo_io_push_valid = (io_input_valid && (! inputSecondHalf));
  always @(*) begin
    bypassFifo_io_pop_ready = bypassFifoPop_ready;
    if(when_Stream_l393_1) begin
      bypassFifo_io_pop_ready = 1'b1;
    end
  end

  assign when_Stream_l393_1 = (! bypassFifoPop_valid);
  assign bypassFifoPop_valid = bypassFifo_io_pop_rValid;
  assign bypassFifoPop_payload = bypassFifo_io_pop_rData;
  assign rotateOutCntOvf = (rotateOutCnt == halfDim);
  assign r = io_input_payload;
  assign in2Rotate_valid = (io_input_valid && inputSecondHalf);
  assign in2Rotate_payload = {(! r[15]),r[14 : 0]};
  assign rotateFifoPop_toFlow_valid = rotateFifoPop_valid;
  assign rotateFifoPop_toFlow_payload = rotateFifoPop_payload;
  assign rotateOut_valid = (rotateSecondHalf ? rotateFifoPop_toFlow_valid : in2Rotate_valid);
  assign rotateOut_payload = (rotateSecondHalf ? rotateFifoPop_toFlow_payload : in2Rotate_payload);
  assign rotateFifoPop_ready = rotateSecondHalf;
  assign io_output_valid = rotateOut_valid;
  assign io_output_payload_A = bypassFifoPop_payload;
  assign io_output_payload_B = rotateOut_payload;
  assign bypassFifoPop_ready = rotateOut_valid;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      inCnt <= 6'h0;
      inputSecondHalf <= 1'b0;
      rotateFifo_io_pop_rValid <= 1'b0;
      bypassFifo_io_pop_rValid <= 1'b0;
      rotateOutCnt <= 6'h0;
      rotateSecondHalf <= 1'b0;
    end else begin
      if(io_input_valid) begin
        inCnt <= (inCnt + 6'h01);
        if(inCntOvf) begin
          inCnt <= 6'h0;
          inputSecondHalf <= (! inputSecondHalf);
        end
      end
      if(rotateFifo_io_pop_ready) begin
        rotateFifo_io_pop_rValid <= rotateFifo_io_pop_valid;
      end
      if(bypassFifo_io_pop_ready) begin
        bypassFifo_io_pop_rValid <= bypassFifo_io_pop_valid;
      end
      if(rotateOut_valid) begin
        rotateOutCnt <= (rotateOutCnt + 6'h01);
        if(rotateOutCntOvf) begin
          rotateOutCnt <= 6'h0;
          rotateSecondHalf <= (! rotateSecondHalf);
        end
      end
    end
  end

  always @(posedge clk) begin
    if(rotateFifo_io_pop_ready) begin
      rotateFifo_io_pop_rData <= rotateFifo_io_pop_payload;
    end
    if(bypassFifo_io_pop_ready) begin
      bypassFifo_io_pop_rData <= bypassFifo_io_pop_payload;
    end
  end


endmodule

module StreamFifo_2 (
  input  wire          io_push_valid,
  output wire          io_push_ready,
  input  wire [13:0]   io_push_payload,
  output wire          io_pop_valid,
  input  wire          io_pop_ready,
  output wire [13:0]   io_pop_payload,
  input  wire          io_flush,
  output wire [7:0]    io_occupancy,
  output wire [7:0]    io_availability,
  input  wire          clk,
  input  wire          resetn
);

  reg        [13:0]   logic_ram_spinal_port1;
  wire       [13:0]   _zz_logic_ram_port;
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
  wire       [13:0]   logic_push_onRam_write_payload_data;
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
  wire       [13:0]   logic_pop_sync_readPort_rsp;
  wire                logic_pop_addressGen_toFlowFire_valid;
  wire       [6:0]    logic_pop_addressGen_toFlowFire_payload;
  wire                logic_pop_sync_readArbitation_translated_valid;
  wire                logic_pop_sync_readArbitation_translated_ready;
  wire       [13:0]   logic_pop_sync_readArbitation_translated_payload;
  wire                logic_pop_sync_readArbitation_fire;
  reg        [7:0]    logic_pop_sync_popReg;
  reg [13:0] logic_ram [0:127];

  assign _zz_logic_ram_port = logic_push_onRam_write_payload_data;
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

module InvFreqRom (
  output wire          io_invFreq_valid,
  input  wire          io_invFreq_ready,
  output wire [31:0]   io_invFreq_payload,
  input  wire          clk,
  input  wire          resetn
);

  reg        [31:0]   rom_spinal_port0;
  wire                popPre_valid;
  reg                 popPre_ready;
  reg        [5:0]    addr;
  wire                popPre_fire;
  wire       [31:0]   rdOut;
  wire                popPre_m2sPipe_valid;
  wire                popPre_m2sPipe_ready;
  reg                 popPre_rValid;
  wire                when_Stream_l393;
  reg [31:0] rom [0:63];

  initial begin
    $readmemb("SerialRoPE.v_toplevel_indexGen_rom_rom.bin",rom);
  end
  always @(posedge clk) begin
    if(popPre_ready) begin
      rom_spinal_port0 <= rom[addr];
    end
  end

  assign popPre_fire = (popPre_valid && popPre_ready);
  assign rdOut = rom_spinal_port0;
  assign popPre_valid = 1'b1;
  assign io_invFreq_payload = rdOut;
  always @(*) begin
    popPre_ready = popPre_m2sPipe_ready;
    if(when_Stream_l393) begin
      popPre_ready = 1'b1;
    end
  end

  assign when_Stream_l393 = (! popPre_m2sPipe_valid);
  assign popPre_m2sPipe_valid = popPre_rValid;
  assign io_invFreq_valid = popPre_m2sPipe_valid;
  assign popPre_m2sPipe_ready = io_invFreq_ready;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      addr <= 6'h0;
      popPre_rValid <= 1'b0;
    end else begin
      if(popPre_fire) begin
        addr <= (addr + 6'h01);
      end
      if(popPre_ready) begin
        popPre_rValid <= popPre_valid;
      end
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
  output wire [6:0]    io_occupancy,
  output wire [6:0]    io_availability,
  input  wire          clk,
  input  wire          resetn
);

  reg        [15:0]   logic_ram_spinal_port1;
  reg                 _zz_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [6:0]    logic_ptr_push;
  reg        [6:0]    logic_ptr_pop;
  wire       [6:0]    logic_ptr_occupancy;
  wire       [6:0]    logic_ptr_popOnIo;
  wire                when_Stream_l1273;
  reg                 logic_ptr_wentUp;
  wire                io_push_fire;
  wire                logic_push_onRam_write_valid;
  wire       [5:0]    logic_push_onRam_write_payload_address;
  wire       [15:0]   logic_push_onRam_write_payload_data;
  wire                logic_pop_addressGen_valid;
  reg                 logic_pop_addressGen_ready;
  wire       [5:0]    logic_pop_addressGen_payload;
  wire                logic_pop_addressGen_fire;
  wire                logic_pop_sync_readArbitation_valid;
  wire                logic_pop_sync_readArbitation_ready;
  wire       [5:0]    logic_pop_sync_readArbitation_payload;
  reg                 logic_pop_addressGen_rValid;
  reg        [5:0]    logic_pop_addressGen_rData;
  wire                when_Stream_l393;
  wire                logic_pop_sync_readPort_cmd_valid;
  wire       [5:0]    logic_pop_sync_readPort_cmd_payload;
  wire       [15:0]   logic_pop_sync_readPort_rsp;
  wire                logic_pop_addressGen_toFlowFire_valid;
  wire       [5:0]    logic_pop_addressGen_toFlowFire_payload;
  wire                logic_pop_sync_readArbitation_translated_valid;
  wire                logic_pop_sync_readArbitation_translated_ready;
  wire       [15:0]   logic_pop_sync_readArbitation_translated_payload;
  wire                logic_pop_sync_readArbitation_fire;
  reg        [6:0]    logic_pop_sync_popReg;
  reg [15:0] logic_ram [0:63];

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
  assign logic_ptr_full = (((logic_ptr_push ^ logic_ptr_popOnIo) ^ 7'h40) == 7'h0);
  assign logic_ptr_empty = (logic_ptr_push == logic_ptr_pop);
  assign logic_ptr_occupancy = (logic_ptr_push - logic_ptr_popOnIo);
  assign io_push_ready = (! logic_ptr_full);
  assign io_push_fire = (io_push_valid && io_push_ready);
  assign logic_ptr_doPush = io_push_fire;
  assign logic_push_onRam_write_valid = io_push_fire;
  assign logic_push_onRam_write_payload_address = logic_ptr_push[5:0];
  assign logic_push_onRam_write_payload_data = io_push_payload;
  assign logic_pop_addressGen_valid = (! logic_ptr_empty);
  assign logic_pop_addressGen_payload = logic_ptr_pop[5:0];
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
  assign io_availability = (7'h40 - logic_ptr_occupancy);
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      logic_ptr_push <= 7'h0;
      logic_ptr_pop <= 7'h0;
      logic_ptr_wentUp <= 1'b0;
      logic_pop_addressGen_rValid <= 1'b0;
      logic_pop_sync_popReg <= 7'h0;
    end else begin
      if(when_Stream_l1273) begin
        logic_ptr_wentUp <= logic_ptr_doPush;
      end
      if(io_flush) begin
        logic_ptr_wentUp <= 1'b0;
      end
      if(logic_ptr_doPush) begin
        logic_ptr_push <= (logic_ptr_push + 7'h01);
      end
      if(logic_ptr_doPop) begin
        logic_ptr_pop <= (logic_ptr_pop + 7'h01);
      end
      if(io_flush) begin
        logic_ptr_push <= 7'h0;
        logic_ptr_pop <= 7'h0;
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
        logic_pop_sync_popReg <= 7'h0;
      end
    end
  end

  always @(posedge clk) begin
    if(logic_pop_addressGen_ready) begin
      logic_pop_addressGen_rData <= logic_pop_addressGen_payload;
    end
  end


endmodule
