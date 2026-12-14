// Generator : SpinalHDL v1.11.0    git head : 63852c61e498798f4e293594ce53fcb02c45eb6b
// Component : SquareSumLegacy
// Git hash  : 625755d83617077044a08fd053b39ffb44e0e9de

`timescale 1ns/1ps

module SquareSumLegacy (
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
  reg        [11:0]   inCnt;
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
  assign _zz_inFlow_payload_1 = (_zz_inFlow_payload - 5'h06);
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
  assign inTgM_valid = (|(input_0_valid && (input_0_tuser == 6'h01)));
  assign inTgM_tdata = input_0_tdata;
  assign inTgM_tuser = 6'h01;
  assign inCntOvf = (inCnt == 12'hfff);
  assign inCntZero = (inCnt == 12'h0);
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
  assign inFlow_payload = {{input_tdata[15],((5'h06 < _zz_inFlow_payload) ? _zz_inFlow_payload_1 : 5'h0)},input_tdata[9 : 0]};
  assign sqrCntOvf = (sqrCnt == 16'h0fff);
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
      inCnt <= 12'h0;
      usrStream_rValid <= 1'b0;
      sqrCnt <= 16'h0;
    end else begin
      input_valid <= inTgM_valid;
      if(usrStream_ready) begin
        usrStream_rValid <= usrStream_valid;
      end
      if(input_valid) begin
        inCnt <= (inCnt + 12'h001);
        if(inCntOvf) begin
          inCnt <= 12'h0;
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
