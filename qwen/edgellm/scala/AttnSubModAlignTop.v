// Generator : SpinalHDL v1.11.0    git head : 63852c61e498798f4e293594ce53fcb02c45eb6b
// Component : AttnSubModAlignTop
// Git hash  : 625755d83617077044a08fd053b39ffb44e0e9de

`timescale 1ns/1ps

module AttnSubModAlignTop (
  input  wire          clk,
  input  wire          resetn,
  input  wire          io_dotOut_valid,
  input  wire [15:0]   io_dotOut_tdata,
  input  wire [5:0]    io_dotOut_tuser,
  input  wire          io_qkNorm_valid,
  output wire          io_qkNorm_ready,
  input  wire [15:0]   io_qkNorm_payload,
  output wire          io_ropeOut_valid,
  output wire [15:0]   io_ropeOut_tdata,
  output wire [5:0]    io_ropeOut_tuser,
  output wire          io_softmaxOut_valid,
  output wire          io_softmaxOut_payload_last,
  output wire [15:0]   io_softmaxOut_payload_tdata,
  output wire [5:0]    io_softmaxOut_payload_tuser,
  output wire          io_quantZero_valid,
  output wire [7:0]    io_quantZero_payload,
  output wire          io_quantScale_valid,
  output wire [15:0]   io_quantScale_payload,
  output wire          io_afterQuant_valid,
  output wire          io_afterQuant_payload_last,
  output wire [7:0]    io_afterQuant_payload_fragment,
  input  wire [9:0]    io_token
);

  wire                u_exp_from_valid;
  wire       [15:0]   u_exp_from_payload;
  wire                u_io_qkNorm_ready;
  wire                u_io_ropeOut_valid;
  wire       [15:0]   u_io_ropeOut_tdata;
  wire       [5:0]    u_io_ropeOut_tuser;
  wire                u_io_softmaxOut_valid;
  wire                u_io_softmaxOut_payload_last;
  wire       [15:0]   u_io_softmaxOut_payload_tdata;
  wire       [5:0]    u_io_softmaxOut_payload_tuser;
  wire                u_io_quantZero_valid;
  wire       [7:0]    u_io_quantZero_payload;
  wire                u_io_quantScale_valid;
  wire       [15:0]   u_io_quantScale_payload;
  wire                u_io_afterQuant_valid;
  wire                u_io_afterQuant_payload_last;
  wire       [7:0]    u_io_afterQuant_payload_fragment;
  wire                u_exp_to_valid;
  wire       [15:0]   u_exp_to_payload;

  AttnSubMod u (
    .io_dotOut_valid                (io_dotOut_valid                      ), //i
    .io_dotOut_tdata                (io_dotOut_tdata[15:0]                ), //i
    .io_dotOut_tuser                (io_dotOut_tuser[5:0]                 ), //i
    .io_qkNorm_valid                (io_qkNorm_valid                      ), //i
    .io_qkNorm_ready                (u_io_qkNorm_ready                    ), //o
    .io_qkNorm_payload              (io_qkNorm_payload[15:0]              ), //i
    .io_ropeOut_valid               (u_io_ropeOut_valid                   ), //o
    .io_ropeOut_tdata               (u_io_ropeOut_tdata[15:0]             ), //o
    .io_ropeOut_tuser               (u_io_ropeOut_tuser[5:0]              ), //o
    .io_softmaxOut_valid            (u_io_softmaxOut_valid                ), //o
    .io_softmaxOut_payload_last     (u_io_softmaxOut_payload_last         ), //o
    .io_softmaxOut_payload_tdata    (u_io_softmaxOut_payload_tdata[15:0]  ), //o
    .io_softmaxOut_payload_tuser    (u_io_softmaxOut_payload_tuser[5:0]   ), //o
    .io_quantZero_valid             (u_io_quantZero_valid                 ), //o
    .io_quantZero_payload           (u_io_quantZero_payload[7:0]          ), //o
    .io_quantScale_valid            (u_io_quantScale_valid                ), //o
    .io_quantScale_payload          (u_io_quantScale_payload[15:0]        ), //o
    .io_afterQuant_valid            (u_io_afterQuant_valid                ), //o
    .io_afterQuant_payload_last     (u_io_afterQuant_payload_last         ), //o
    .io_afterQuant_payload_fragment (u_io_afterQuant_payload_fragment[7:0]), //o
    .status_token                   (io_token[9:0]                        ), //i
    .exp_to_valid                   (u_exp_to_valid                       ), //o
    .exp_to_payload                 (u_exp_to_payload[15:0]               ), //o
    .exp_from_valid                 (u_exp_from_valid                     ), //i
    .exp_from_payload               (u_exp_from_payload[15:0]             ), //i
    .clk                            (clk                                  ), //i
    .resetn                         (resetn                               )  //i
  );
  assign io_qkNorm_ready = u_io_qkNorm_ready;
  assign io_ropeOut_valid = u_io_ropeOut_valid;
  assign io_ropeOut_tdata = u_io_ropeOut_tdata;
  assign io_ropeOut_tuser = u_io_ropeOut_tuser;
  assign io_softmaxOut_valid = u_io_softmaxOut_valid;
  assign io_softmaxOut_payload_last = u_io_softmaxOut_payload_last;
  assign io_softmaxOut_payload_tdata = u_io_softmaxOut_payload_tdata;
  assign io_softmaxOut_payload_tuser = u_io_softmaxOut_payload_tuser;
  assign io_quantZero_valid = u_io_quantZero_valid;
  assign io_quantZero_payload = u_io_quantZero_payload;
  assign io_quantScale_valid = u_io_quantScale_valid;
  assign io_quantScale_payload = u_io_quantScale_payload;
  assign io_afterQuant_valid = u_io_afterQuant_valid;
  assign io_afterQuant_payload_last = u_io_afterQuant_payload_last;
  assign io_afterQuant_payload_fragment = u_io_afterQuant_payload_fragment;

endmodule

module AttnSubMod (
  input  wire          io_dotOut_valid,
  input  wire [15:0]   io_dotOut_tdata,
  input  wire [5:0]    io_dotOut_tuser,
  input  wire          io_qkNorm_valid,
  output wire          io_qkNorm_ready,
  input  wire [15:0]   io_qkNorm_payload,
  output wire          io_ropeOut_valid,
  output wire [15:0]   io_ropeOut_tdata,
  output wire [5:0]    io_ropeOut_tuser,
  output wire          io_softmaxOut_valid,
  output wire          io_softmaxOut_payload_last,
  output wire [15:0]   io_softmaxOut_payload_tdata,
  output wire [5:0]    io_softmaxOut_payload_tuser,
  output wire          io_quantZero_valid,
  output wire [7:0]    io_quantZero_payload,
  output wire          io_quantScale_valid,
  output wire [15:0]   io_quantScale_payload,
  output wire          io_afterQuant_valid,
  output wire          io_afterQuant_payload_last,
  output wire [7:0]    io_afterQuant_payload_fragment,
  input  wire [9:0]    status_token,
  output wire          exp_to_valid,
  output wire [15:0]   exp_to_payload,
  input  wire          exp_from_valid,
  input  wire [15:0]   exp_from_payload,
  input  wire          clk,
  input  wire          resetn
);

  wire       [15:0]   rope_io_pos;
  wire       [9:0]    softmax_io_seqLen_payload;
  wire       [15:0]   streamFifo_17_io_push_payload;
  wire       [15:0]   streamFifo_18_io_push_payload;
  wire       [15:0]   t_3_spinal_port1;
  wire       [15:0]   t_4_spinal_port1;
  wire                rope_output_tvalid;
  wire       [15:0]   rope_output_tdata;
  wire       [5:0]    rope_output_tuser;
  wire                quant_io_quantZero_valid;
  wire       [7:0]    quant_io_quantZero_payload;
  wire                quant_io_quantScale_valid;
  wire       [15:0]   quant_io_quantScale_payload;
  wire                quant_io_afterQuant_valid;
  wire                quant_io_afterQuant_payload_last;
  wire       [7:0]    quant_io_afterQuant_payload_fragment;
  wire                qk_io_output_valid;
  wire       [15:0]   qk_io_output_tdata;
  wire       [5:0]    qk_io_output_tuser;
  wire                qk_qProbe_valid;
  wire       [15:0]   qk_qProbe_payload;
  wire                softmax_io_output_valid;
  wire                softmax_io_output_payload_last;
  wire       [15:0]   softmax_io_output_payload_tdata;
  wire       [5:0]    softmax_io_output_payload_tuser;
  wire                softmax_io_seqLen_ready;
  wire                streamFifo_17_io_push_ready;
  wire                streamFifo_17_io_pop_valid;
  wire       [15:0]   streamFifo_17_io_pop_payload;
  wire       [7:0]    streamFifo_17_io_occupancy;
  wire       [7:0]    streamFifo_17_io_availability;
  wire                streamFifo_18_io_push_ready;
  wire                streamFifo_18_io_pop_valid;
  wire       [15:0]   streamFifo_18_io_pop_payload;
  wire       [7:0]    streamFifo_18_io_occupancy;
  wire       [7:0]    streamFifo_18_io_availability;
  wire                qkNormPair_1_io_qWeight_ready;
  wire                qkNormPair_1_io_kWeight_ready;
  wire                qkNormPair_1_io_output_valid;
  wire       [15:0]   qkNormPair_1_io_output_tdata;
  wire       [5:0]    qkNormPair_1_io_output_tuser;
  wire                t_when;
  wire       [6:0]    t_t_4_port;
  wire       [6:0]    t_t_3_port;
  wire       [15:0]   t_io_pos;
  reg                 t_1;
  reg                 t_2;
  reg                 io_dotOut_valid_delay_1;
  reg                 io_dotOut_valid_delay_2;
  reg                 io_dotOut_valid_delay_3;
  reg                 io_dotOut_valid_delay_4;
  reg                 io_dotOut_valid_delay_5;
  reg                 io_dotOut_valid_delay_6;
  reg                 io_dotOut_valid_delay_7;
  reg                 io_dotOut_valid_delay_8;
  reg                 io_dotOut_valid_delay_9;
  reg                 io_dotOut_valid_delay_10;
  reg                 io_dotOut_valid_delay_11;
  reg                 io_dotOut_valid_delay_12;
  reg                 io_dotOut_valid_delay_13;
  reg                 io_dotOut_valid_delay_14;
  reg                 io_dotOut_valid_delay_15;
  reg                 io_dotOut_valid_delay_16;
  reg                 io_dotOut_valid_delay_17;
  reg                 io_dotOut_valid_delay_18;
  reg                 io_dotOut_valid_delay_19;
  reg                 io_dotOut_valid_delay_20;
  reg                 io_dotOut_valid_delay_21;
  reg                 io_dotOut_valid_delay_22;
  reg                 io_dotOut_valid_delay_23;
  reg                 io_dotOut_valid_delay_24;
  reg                 io_dotOut_valid_delay_25;
  reg                 io_dotOut_valid_delay_26;
  reg                 io_dotOut_valid_delay_27;
  reg                 io_dotOut_valid_delay_28;
  reg                 io_dotOut_valid_delay_29;
  reg                 io_dotOut_valid_delay_30;
  reg                 io_dotOut_valid_delay_31;
  reg                 io_dotOut_valid_delay_32;
  reg                 io_dotOut_valid_delay_33;
  reg                 io_dotOut_valid_delay_34;
  reg                 io_dotOut_valid_delay_35;
  reg                 io_dotOut_valid_delay_36;
  reg                 io_dotOut_valid_delay_37;
  reg                 io_dotOut_valid_delay_38;
  reg                 io_dotOut_valid_delay_39;
  reg                 io_dotOut_valid_delay_40;
  reg                 io_dotOut_valid_delay_41;
  reg                 io_dotOut_valid_delay_42;
  reg                 io_dotOut_valid_delay_43;
  reg                 io_dotOut_valid_delay_44;
  reg                 io_dotOut_valid_delay_45;
  reg                 io_dotOut_valid_delay_46;
  reg                 io_dotOut_valid_delay_47;
  reg                 io_dotOut_valid_delay_48;
  reg                 io_dotOut_valid_delay_49;
  reg                 io_dotOut_valid_delay_50;
  reg                 io_dotOut_valid_delay_51;
  reg                 io_dotOut_valid_delay_52;
  reg                 io_dotOut_valid_delay_53;
  reg                 io_dotOut_valid_delay_54;
  reg                 io_dotOut_valid_delay_55;
  reg                 io_dotOut_valid_delay_56;
  reg                 io_dotOut_valid_delay_57;
  reg                 io_dotOut_valid_delay_58;
  reg                 io_dotOut_valid_delay_59;
  reg                 io_dotOut_valid_delay_60;
  reg                 io_dotOut_valid_delay_61;
  reg                 io_dotOut_valid_delay_62;
  reg                 io_dotOut_valid_delay_63;
  reg                 io_dotOut_valid_delay_64;
  reg                 io_dotOut_valid_delay_65;
  reg                 io_dotOut_valid_delay_66;
  reg                 io_dotOut_valid_delay_67;
  reg                 io_dotOut_valid_delay_68;
  reg                 io_dotOut_valid_delay_69;
  reg                 io_dotOut_valid_delay_70;
  reg                 io_dotOut_valid_delay_71;
  reg                 io_dotOut_valid_delay_72;
  reg                 io_dotOut_valid_delay_73;
  reg                 io_dotOut_valid_delay_74;
  reg                 io_dotOut_valid_delay_75;
  reg                 io_dotOut_valid_delay_76;
  reg                 io_dotOut_valid_delay_77;
  reg                 io_dotOut_valid_delay_78;
  reg                 io_dotOut_valid_delay_79;
  reg                 io_dotOut_valid_delay_80;
  reg                 io_dotOut_valid_delay_81;
  reg                 io_dotOut_valid_delay_82;
  reg                 io_dotOut_valid_delay_83;
  reg                 io_dotOut_valid_delay_84;
  reg                 io_dotOut_valid_delay_85;
  reg                 io_dotOut_valid_delay_86;
  reg                 io_dotOut_valid_delay_87;
  reg                 io_dotOut_valid_delay_88;
  reg                 io_dotOut_valid_delay_89;
  reg                 io_dotOut_valid_delay_90;
  reg                 io_dotOut_valid_delay_91;
  reg                 io_dotOut_valid_delay_92;
  reg                 io_dotOut_valid_delay_93;
  reg                 io_dotOut_valid_delay_94;
  reg                 io_dotOut_valid_delay_95;
  reg                 io_dotOut_valid_delay_96;
  reg                 io_dotOut_valid_delay_97;
  reg                 io_dotOut_valid_delay_98;
  reg                 io_dotOut_valid_delay_99;
  reg                 io_dotOut_valid_delay_100;
  reg                 io_dotOut_valid_delay_101;
  reg                 io_dotOut_valid_delay_102;
  reg                 io_dotOut_valid_delay_103;
  reg                 io_dotOut_valid_delay_104;
  reg                 io_dotOut_valid_delay_105;
  reg                 io_dotOut_valid_delay_106;
  reg                 io_dotOut_valid_delay_107;
  reg                 io_dotOut_valid_delay_108;
  reg                 io_dotOut_valid_delay_109;
  reg                 io_dotOut_valid_delay_110;
  reg                 io_dotOut_valid_delay_111;
  reg                 io_dotOut_valid_delay_112;
  reg                 io_dotOut_valid_delay_113;
  reg                 io_dotOut_valid_delay_114;
  reg                 io_dotOut_valid_delay_115;
  reg                 io_dotOut_valid_delay_116;
  reg                 io_dotOut_valid_delay_117;
  reg                 io_dotOut_valid_delay_118;
  reg                 io_dotOut_valid_delay_119;
  reg                 io_dotOut_valid_delay_120;
  reg                 io_dotOut_valid_delay_121;
  reg                 io_dotOut_valid_delay_122;
  reg                 io_dotOut_valid_delay_123;
  reg                 io_dotOut_valid_delay_124;
  reg                 io_dotOut_valid_delay_125;
  reg                 io_dotOut_valid_delay_126;
  reg                 io_dotOut_valid_delay_127;
  reg                 io_dotOut_valid_delay_128;
  reg                 io_dotOut_valid_delay_129;
  reg                 io_dotOut_valid_delay_130;
  reg                 io_dotOut_valid_delay_131;
  reg                 io_dotOut_valid_delay_132;
  reg                 io_dotOut_valid_delay_133;
  reg                 io_dotOut_valid_delay_134;
  reg                 io_dotOut_valid_delay_135;
  reg                 io_dotOut_valid_delay_136;
  reg                 io_dotOut_valid_delay_137;
  reg                 io_dotOut_valid_delay_138;
  reg                 io_dotOut_valid_delay_139;
  reg                 io_dotOut_valid_delay_140;
  reg                 io_dotOut_valid_delay_141;
  reg                 io_dotOut_valid_delay_142;
  reg                 io_dotOut_valid_delay_143;
  reg                 io_dotOut_valid_delay_144;
  reg                 io_dotOut_valid_delay_145;
  reg                 io_dotOut_valid_delay_146;
  reg                 io_dotOut_valid_delay_147;
  reg                 io_dotOut_valid_delay_148;
  reg                 io_dotOut_valid_delay_149;
  reg                 io_dotOut_valid_delay_150;
  reg                 io_dotOut_valid_delay_151;
  reg                 io_dotOut_valid_delay_152;
  reg                 io_dotOut_valid_delay_153;
  reg                 io_dotOut_valid_delay_154;
  reg                 io_dotOut_valid_delay_155;
  reg                 io_dotOut_valid_delay_156;
  reg                 io_dotOut_valid_delay_157;
  reg                 io_dotOut_valid_delay_158;
  reg                 io_dotOut_valid_delay_159;
  reg                 io_dotOut_valid_delay_160;
  reg                 io_dotOut_valid_delay_161;
  reg                 io_dotOut_valid_delay_162;
  reg                 io_dotOut_valid_delay_163;
  reg                 io_dotOut_valid_delay_164;
  reg                 io_dotOut_valid_delay_165;
  reg                 io_dotOut_valid_delay_166;
  reg                 io_dotOut_valid_delay_167;
  reg                 io_dotOut_valid_delay_168;
  reg                 io_dotOut_valid_delay_169;
  reg                 io_dotOut_valid_delay_170;
  reg                 io_dotOut_valid_delay_171;
  reg                 io_dotOut_valid_delay_172;
  reg                 io_dotOut_valid_delay_173;
  reg                 io_dotOut_valid_delay_174;
  reg                 io_dotOut_valid_delay_175;
  reg                 io_dotOut_valid_delay_176;
  reg                 io_dotOut_valid_delay_177;
  reg                 io_dotOut_valid_delay_178;
  reg                 io_dotOut_valid_delay_179;
  reg                 io_dotOut_valid_delay_180;
  reg                 io_dotOut_valid_delay_181;
  reg                 io_dotOut_valid_delay_182;
  reg                 io_dotOut_valid_delay_183;
  reg                 io_dotOut_valid_delay_184;
  reg                 io_dotOut_valid_delay_185;
  reg                 io_dotOut_valid_delay_186;
  reg                 io_dotOut_valid_delay_187;
  reg                 io_dotOut_valid_delay_188;
  reg                 io_dotOut_valid_delay_189;
  reg                 io_dotOut_valid_delay_190;
  reg                 io_dotOut_valid_delay_191;
  reg                 io_dotOut_valid_delay_192;
  reg                 io_dotOut_valid_delay_193;
  reg                 io_dotOut_valid_delay_194;
  reg                 io_dotOut_valid_delay_195;
  reg                 io_dotOut_valid_delay_196;
  reg                 io_dotOut_valid_delay_197;
  reg                 io_dotOut_valid_delay_198;
  reg                 io_dotOut_valid_delay_199;
  reg                 io_dotOut_valid_delay_200;
  reg                 io_dotOut_valid_delay_201;
  reg                 io_dotOut_valid_delay_202;
  reg                 io_dotOut_valid_delay_203;
  reg                 io_dotOut_valid_delay_204;
  reg                 io_dotOut_valid_delay_205;
  reg                 io_dotOut_valid_delay_206;
  reg                 io_dotOut_valid_delay_207;
  reg                 io_dotOut_valid_delay_208;
  reg                 io_dotOut_valid_delay_209;
  reg                 io_dotOut_valid_delay_210;
  reg                 io_dotOut_valid_delay_211;
  reg                 io_dotOut_valid_delay_212;
  reg                 io_dotOut_valid_delay_213;
  reg                 io_dotOut_valid_delay_214;
  reg                 io_dotOut_valid_delay_215;
  reg                 io_dotOut_valid_delay_216;
  reg                 io_dotOut_valid_delay_217;
  reg                 io_dotOut_valid_delay_218;
  reg                 io_dotOut_valid_delay_219;
  reg                 io_dotOut_valid_delay_220;
  reg                 io_dotOut_valid_delay_221;
  reg                 io_dotOut_valid_delay_222;
  reg                 io_dotOut_valid_delay_223;
  reg                 io_dotOut_valid_delay_224;
  reg                 io_dotOut_valid_delay_225;
  reg                 io_dotOut_valid_delay_226;
  reg                 io_dotOut_valid_delay_227;
  reg                 io_dotOut_valid_delay_228;
  reg                 io_dotOut_valid_delay_229;
  reg                 io_dotOut_valid_delay_230;
  reg                 io_dotOut_valid_delay_231;
  reg                 io_dotOut_valid_delay_232;
  reg                 io_dotOut_valid_delay_233;
  reg                 io_dotOut_valid_delay_234;
  reg                 io_dotOut_valid_delay_235;
  reg                 io_dotOut_valid_delay_236;
  reg                 io_dotOut_valid_delay_237;
  reg                 io_dotOut_valid_delay_238;
  reg                 io_dotOut_valid_delay_239;
  reg                 io_dotOut_valid_delay_240;
  reg                 io_dotOut_valid_delay_241;
  reg                 io_dotOut_valid_delay_242;
  reg                 io_dotOut_valid_delay_243;
  reg                 io_dotOut_valid_delay_244;
  reg                 io_dotOut_valid_delay_245;
  reg                 io_dotOut_valid_delay_246;
  reg                 dotOutVldDly;
  reg        [15:0]   io_dotOut_delay_1_tdata;
  reg        [5:0]    io_dotOut_delay_1_tuser;
  reg        [15:0]   io_dotOut_delay_2_tdata;
  reg        [5:0]    io_dotOut_delay_2_tuser;
  reg        [15:0]   io_dotOut_delay_3_tdata;
  reg        [5:0]    io_dotOut_delay_3_tuser;
  reg        [15:0]   io_dotOut_delay_4_tdata;
  reg        [5:0]    io_dotOut_delay_4_tuser;
  reg        [15:0]   io_dotOut_delay_5_tdata;
  reg        [5:0]    io_dotOut_delay_5_tuser;
  reg        [15:0]   io_dotOut_delay_6_tdata;
  reg        [5:0]    io_dotOut_delay_6_tuser;
  reg        [15:0]   io_dotOut_delay_7_tdata;
  reg        [5:0]    io_dotOut_delay_7_tuser;
  reg        [15:0]   io_dotOut_delay_8_tdata;
  reg        [5:0]    io_dotOut_delay_8_tuser;
  reg        [15:0]   io_dotOut_delay_9_tdata;
  reg        [5:0]    io_dotOut_delay_9_tuser;
  reg        [15:0]   io_dotOut_delay_10_tdata;
  reg        [5:0]    io_dotOut_delay_10_tuser;
  reg        [15:0]   io_dotOut_delay_11_tdata;
  reg        [5:0]    io_dotOut_delay_11_tuser;
  reg        [15:0]   io_dotOut_delay_12_tdata;
  reg        [5:0]    io_dotOut_delay_12_tuser;
  reg        [15:0]   io_dotOut_delay_13_tdata;
  reg        [5:0]    io_dotOut_delay_13_tuser;
  reg        [15:0]   io_dotOut_delay_14_tdata;
  reg        [5:0]    io_dotOut_delay_14_tuser;
  reg        [15:0]   io_dotOut_delay_15_tdata;
  reg        [5:0]    io_dotOut_delay_15_tuser;
  reg        [15:0]   io_dotOut_delay_16_tdata;
  reg        [5:0]    io_dotOut_delay_16_tuser;
  reg        [15:0]   io_dotOut_delay_17_tdata;
  reg        [5:0]    io_dotOut_delay_17_tuser;
  reg        [15:0]   io_dotOut_delay_18_tdata;
  reg        [5:0]    io_dotOut_delay_18_tuser;
  reg        [15:0]   io_dotOut_delay_19_tdata;
  reg        [5:0]    io_dotOut_delay_19_tuser;
  reg        [15:0]   io_dotOut_delay_20_tdata;
  reg        [5:0]    io_dotOut_delay_20_tuser;
  reg        [15:0]   io_dotOut_delay_21_tdata;
  reg        [5:0]    io_dotOut_delay_21_tuser;
  reg        [15:0]   io_dotOut_delay_22_tdata;
  reg        [5:0]    io_dotOut_delay_22_tuser;
  reg        [15:0]   io_dotOut_delay_23_tdata;
  reg        [5:0]    io_dotOut_delay_23_tuser;
  reg        [15:0]   io_dotOut_delay_24_tdata;
  reg        [5:0]    io_dotOut_delay_24_tuser;
  reg        [15:0]   io_dotOut_delay_25_tdata;
  reg        [5:0]    io_dotOut_delay_25_tuser;
  reg        [15:0]   io_dotOut_delay_26_tdata;
  reg        [5:0]    io_dotOut_delay_26_tuser;
  reg        [15:0]   io_dotOut_delay_27_tdata;
  reg        [5:0]    io_dotOut_delay_27_tuser;
  reg        [15:0]   io_dotOut_delay_28_tdata;
  reg        [5:0]    io_dotOut_delay_28_tuser;
  reg        [15:0]   io_dotOut_delay_29_tdata;
  reg        [5:0]    io_dotOut_delay_29_tuser;
  reg        [15:0]   io_dotOut_delay_30_tdata;
  reg        [5:0]    io_dotOut_delay_30_tuser;
  reg        [15:0]   io_dotOut_delay_31_tdata;
  reg        [5:0]    io_dotOut_delay_31_tuser;
  reg        [15:0]   io_dotOut_delay_32_tdata;
  reg        [5:0]    io_dotOut_delay_32_tuser;
  reg        [15:0]   io_dotOut_delay_33_tdata;
  reg        [5:0]    io_dotOut_delay_33_tuser;
  reg        [15:0]   io_dotOut_delay_34_tdata;
  reg        [5:0]    io_dotOut_delay_34_tuser;
  reg        [15:0]   io_dotOut_delay_35_tdata;
  reg        [5:0]    io_dotOut_delay_35_tuser;
  reg        [15:0]   io_dotOut_delay_36_tdata;
  reg        [5:0]    io_dotOut_delay_36_tuser;
  reg        [15:0]   io_dotOut_delay_37_tdata;
  reg        [5:0]    io_dotOut_delay_37_tuser;
  reg        [15:0]   io_dotOut_delay_38_tdata;
  reg        [5:0]    io_dotOut_delay_38_tuser;
  reg        [15:0]   io_dotOut_delay_39_tdata;
  reg        [5:0]    io_dotOut_delay_39_tuser;
  reg        [15:0]   io_dotOut_delay_40_tdata;
  reg        [5:0]    io_dotOut_delay_40_tuser;
  reg        [15:0]   io_dotOut_delay_41_tdata;
  reg        [5:0]    io_dotOut_delay_41_tuser;
  reg        [15:0]   io_dotOut_delay_42_tdata;
  reg        [5:0]    io_dotOut_delay_42_tuser;
  reg        [15:0]   io_dotOut_delay_43_tdata;
  reg        [5:0]    io_dotOut_delay_43_tuser;
  reg        [15:0]   io_dotOut_delay_44_tdata;
  reg        [5:0]    io_dotOut_delay_44_tuser;
  reg        [15:0]   io_dotOut_delay_45_tdata;
  reg        [5:0]    io_dotOut_delay_45_tuser;
  reg        [15:0]   io_dotOut_delay_46_tdata;
  reg        [5:0]    io_dotOut_delay_46_tuser;
  reg        [15:0]   io_dotOut_delay_47_tdata;
  reg        [5:0]    io_dotOut_delay_47_tuser;
  reg        [15:0]   io_dotOut_delay_48_tdata;
  reg        [5:0]    io_dotOut_delay_48_tuser;
  reg        [15:0]   io_dotOut_delay_49_tdata;
  reg        [5:0]    io_dotOut_delay_49_tuser;
  reg        [15:0]   io_dotOut_delay_50_tdata;
  reg        [5:0]    io_dotOut_delay_50_tuser;
  reg        [15:0]   io_dotOut_delay_51_tdata;
  reg        [5:0]    io_dotOut_delay_51_tuser;
  reg        [15:0]   io_dotOut_delay_52_tdata;
  reg        [5:0]    io_dotOut_delay_52_tuser;
  reg        [15:0]   io_dotOut_delay_53_tdata;
  reg        [5:0]    io_dotOut_delay_53_tuser;
  reg        [15:0]   io_dotOut_delay_54_tdata;
  reg        [5:0]    io_dotOut_delay_54_tuser;
  reg        [15:0]   io_dotOut_delay_55_tdata;
  reg        [5:0]    io_dotOut_delay_55_tuser;
  reg        [15:0]   io_dotOut_delay_56_tdata;
  reg        [5:0]    io_dotOut_delay_56_tuser;
  reg        [15:0]   io_dotOut_delay_57_tdata;
  reg        [5:0]    io_dotOut_delay_57_tuser;
  reg        [15:0]   io_dotOut_delay_58_tdata;
  reg        [5:0]    io_dotOut_delay_58_tuser;
  reg        [15:0]   io_dotOut_delay_59_tdata;
  reg        [5:0]    io_dotOut_delay_59_tuser;
  reg        [15:0]   io_dotOut_delay_60_tdata;
  reg        [5:0]    io_dotOut_delay_60_tuser;
  reg        [15:0]   io_dotOut_delay_61_tdata;
  reg        [5:0]    io_dotOut_delay_61_tuser;
  reg        [15:0]   io_dotOut_delay_62_tdata;
  reg        [5:0]    io_dotOut_delay_62_tuser;
  reg        [15:0]   io_dotOut_delay_63_tdata;
  reg        [5:0]    io_dotOut_delay_63_tuser;
  reg        [15:0]   io_dotOut_delay_64_tdata;
  reg        [5:0]    io_dotOut_delay_64_tuser;
  reg        [15:0]   io_dotOut_delay_65_tdata;
  reg        [5:0]    io_dotOut_delay_65_tuser;
  reg        [15:0]   io_dotOut_delay_66_tdata;
  reg        [5:0]    io_dotOut_delay_66_tuser;
  reg        [15:0]   io_dotOut_delay_67_tdata;
  reg        [5:0]    io_dotOut_delay_67_tuser;
  reg        [15:0]   io_dotOut_delay_68_tdata;
  reg        [5:0]    io_dotOut_delay_68_tuser;
  reg        [15:0]   io_dotOut_delay_69_tdata;
  reg        [5:0]    io_dotOut_delay_69_tuser;
  reg        [15:0]   io_dotOut_delay_70_tdata;
  reg        [5:0]    io_dotOut_delay_70_tuser;
  reg        [15:0]   io_dotOut_delay_71_tdata;
  reg        [5:0]    io_dotOut_delay_71_tuser;
  reg        [15:0]   io_dotOut_delay_72_tdata;
  reg        [5:0]    io_dotOut_delay_72_tuser;
  reg        [15:0]   io_dotOut_delay_73_tdata;
  reg        [5:0]    io_dotOut_delay_73_tuser;
  reg        [15:0]   io_dotOut_delay_74_tdata;
  reg        [5:0]    io_dotOut_delay_74_tuser;
  reg        [15:0]   io_dotOut_delay_75_tdata;
  reg        [5:0]    io_dotOut_delay_75_tuser;
  reg        [15:0]   io_dotOut_delay_76_tdata;
  reg        [5:0]    io_dotOut_delay_76_tuser;
  reg        [15:0]   io_dotOut_delay_77_tdata;
  reg        [5:0]    io_dotOut_delay_77_tuser;
  reg        [15:0]   io_dotOut_delay_78_tdata;
  reg        [5:0]    io_dotOut_delay_78_tuser;
  reg        [15:0]   io_dotOut_delay_79_tdata;
  reg        [5:0]    io_dotOut_delay_79_tuser;
  reg        [15:0]   io_dotOut_delay_80_tdata;
  reg        [5:0]    io_dotOut_delay_80_tuser;
  reg        [15:0]   io_dotOut_delay_81_tdata;
  reg        [5:0]    io_dotOut_delay_81_tuser;
  reg        [15:0]   io_dotOut_delay_82_tdata;
  reg        [5:0]    io_dotOut_delay_82_tuser;
  reg        [15:0]   io_dotOut_delay_83_tdata;
  reg        [5:0]    io_dotOut_delay_83_tuser;
  reg        [15:0]   io_dotOut_delay_84_tdata;
  reg        [5:0]    io_dotOut_delay_84_tuser;
  reg        [15:0]   io_dotOut_delay_85_tdata;
  reg        [5:0]    io_dotOut_delay_85_tuser;
  reg        [15:0]   io_dotOut_delay_86_tdata;
  reg        [5:0]    io_dotOut_delay_86_tuser;
  reg        [15:0]   io_dotOut_delay_87_tdata;
  reg        [5:0]    io_dotOut_delay_87_tuser;
  reg        [15:0]   io_dotOut_delay_88_tdata;
  reg        [5:0]    io_dotOut_delay_88_tuser;
  reg        [15:0]   io_dotOut_delay_89_tdata;
  reg        [5:0]    io_dotOut_delay_89_tuser;
  reg        [15:0]   io_dotOut_delay_90_tdata;
  reg        [5:0]    io_dotOut_delay_90_tuser;
  reg        [15:0]   io_dotOut_delay_91_tdata;
  reg        [5:0]    io_dotOut_delay_91_tuser;
  reg        [15:0]   io_dotOut_delay_92_tdata;
  reg        [5:0]    io_dotOut_delay_92_tuser;
  reg        [15:0]   io_dotOut_delay_93_tdata;
  reg        [5:0]    io_dotOut_delay_93_tuser;
  reg        [15:0]   io_dotOut_delay_94_tdata;
  reg        [5:0]    io_dotOut_delay_94_tuser;
  reg        [15:0]   io_dotOut_delay_95_tdata;
  reg        [5:0]    io_dotOut_delay_95_tuser;
  reg        [15:0]   io_dotOut_delay_96_tdata;
  reg        [5:0]    io_dotOut_delay_96_tuser;
  reg        [15:0]   io_dotOut_delay_97_tdata;
  reg        [5:0]    io_dotOut_delay_97_tuser;
  reg        [15:0]   io_dotOut_delay_98_tdata;
  reg        [5:0]    io_dotOut_delay_98_tuser;
  reg        [15:0]   io_dotOut_delay_99_tdata;
  reg        [5:0]    io_dotOut_delay_99_tuser;
  reg        [15:0]   io_dotOut_delay_100_tdata;
  reg        [5:0]    io_dotOut_delay_100_tuser;
  reg        [15:0]   io_dotOut_delay_101_tdata;
  reg        [5:0]    io_dotOut_delay_101_tuser;
  reg        [15:0]   io_dotOut_delay_102_tdata;
  reg        [5:0]    io_dotOut_delay_102_tuser;
  reg        [15:0]   io_dotOut_delay_103_tdata;
  reg        [5:0]    io_dotOut_delay_103_tuser;
  reg        [15:0]   io_dotOut_delay_104_tdata;
  reg        [5:0]    io_dotOut_delay_104_tuser;
  reg        [15:0]   io_dotOut_delay_105_tdata;
  reg        [5:0]    io_dotOut_delay_105_tuser;
  reg        [15:0]   io_dotOut_delay_106_tdata;
  reg        [5:0]    io_dotOut_delay_106_tuser;
  reg        [15:0]   io_dotOut_delay_107_tdata;
  reg        [5:0]    io_dotOut_delay_107_tuser;
  reg        [15:0]   io_dotOut_delay_108_tdata;
  reg        [5:0]    io_dotOut_delay_108_tuser;
  reg        [15:0]   io_dotOut_delay_109_tdata;
  reg        [5:0]    io_dotOut_delay_109_tuser;
  reg        [15:0]   io_dotOut_delay_110_tdata;
  reg        [5:0]    io_dotOut_delay_110_tuser;
  reg        [15:0]   io_dotOut_delay_111_tdata;
  reg        [5:0]    io_dotOut_delay_111_tuser;
  reg        [15:0]   io_dotOut_delay_112_tdata;
  reg        [5:0]    io_dotOut_delay_112_tuser;
  reg        [15:0]   io_dotOut_delay_113_tdata;
  reg        [5:0]    io_dotOut_delay_113_tuser;
  reg        [15:0]   io_dotOut_delay_114_tdata;
  reg        [5:0]    io_dotOut_delay_114_tuser;
  reg        [15:0]   io_dotOut_delay_115_tdata;
  reg        [5:0]    io_dotOut_delay_115_tuser;
  reg        [15:0]   io_dotOut_delay_116_tdata;
  reg        [5:0]    io_dotOut_delay_116_tuser;
  reg        [15:0]   io_dotOut_delay_117_tdata;
  reg        [5:0]    io_dotOut_delay_117_tuser;
  reg        [15:0]   io_dotOut_delay_118_tdata;
  reg        [5:0]    io_dotOut_delay_118_tuser;
  reg        [15:0]   io_dotOut_delay_119_tdata;
  reg        [5:0]    io_dotOut_delay_119_tuser;
  reg        [15:0]   io_dotOut_delay_120_tdata;
  reg        [5:0]    io_dotOut_delay_120_tuser;
  reg        [15:0]   io_dotOut_delay_121_tdata;
  reg        [5:0]    io_dotOut_delay_121_tuser;
  reg        [15:0]   io_dotOut_delay_122_tdata;
  reg        [5:0]    io_dotOut_delay_122_tuser;
  reg        [15:0]   io_dotOut_delay_123_tdata;
  reg        [5:0]    io_dotOut_delay_123_tuser;
  reg        [15:0]   io_dotOut_delay_124_tdata;
  reg        [5:0]    io_dotOut_delay_124_tuser;
  reg        [15:0]   io_dotOut_delay_125_tdata;
  reg        [5:0]    io_dotOut_delay_125_tuser;
  reg        [15:0]   io_dotOut_delay_126_tdata;
  reg        [5:0]    io_dotOut_delay_126_tuser;
  reg        [15:0]   io_dotOut_delay_127_tdata;
  reg        [5:0]    io_dotOut_delay_127_tuser;
  reg        [15:0]   io_dotOut_delay_128_tdata;
  reg        [5:0]    io_dotOut_delay_128_tuser;
  reg        [15:0]   io_dotOut_delay_129_tdata;
  reg        [5:0]    io_dotOut_delay_129_tuser;
  reg        [15:0]   io_dotOut_delay_130_tdata;
  reg        [5:0]    io_dotOut_delay_130_tuser;
  reg        [15:0]   io_dotOut_delay_131_tdata;
  reg        [5:0]    io_dotOut_delay_131_tuser;
  reg        [15:0]   io_dotOut_delay_132_tdata;
  reg        [5:0]    io_dotOut_delay_132_tuser;
  reg        [15:0]   io_dotOut_delay_133_tdata;
  reg        [5:0]    io_dotOut_delay_133_tuser;
  reg        [15:0]   io_dotOut_delay_134_tdata;
  reg        [5:0]    io_dotOut_delay_134_tuser;
  reg        [15:0]   io_dotOut_delay_135_tdata;
  reg        [5:0]    io_dotOut_delay_135_tuser;
  reg        [15:0]   io_dotOut_delay_136_tdata;
  reg        [5:0]    io_dotOut_delay_136_tuser;
  reg        [15:0]   io_dotOut_delay_137_tdata;
  reg        [5:0]    io_dotOut_delay_137_tuser;
  reg        [15:0]   io_dotOut_delay_138_tdata;
  reg        [5:0]    io_dotOut_delay_138_tuser;
  reg        [15:0]   io_dotOut_delay_139_tdata;
  reg        [5:0]    io_dotOut_delay_139_tuser;
  reg        [15:0]   io_dotOut_delay_140_tdata;
  reg        [5:0]    io_dotOut_delay_140_tuser;
  reg        [15:0]   io_dotOut_delay_141_tdata;
  reg        [5:0]    io_dotOut_delay_141_tuser;
  reg        [15:0]   io_dotOut_delay_142_tdata;
  reg        [5:0]    io_dotOut_delay_142_tuser;
  reg        [15:0]   io_dotOut_delay_143_tdata;
  reg        [5:0]    io_dotOut_delay_143_tuser;
  reg        [15:0]   io_dotOut_delay_144_tdata;
  reg        [5:0]    io_dotOut_delay_144_tuser;
  reg        [15:0]   io_dotOut_delay_145_tdata;
  reg        [5:0]    io_dotOut_delay_145_tuser;
  reg        [15:0]   io_dotOut_delay_146_tdata;
  reg        [5:0]    io_dotOut_delay_146_tuser;
  reg        [15:0]   io_dotOut_delay_147_tdata;
  reg        [5:0]    io_dotOut_delay_147_tuser;
  reg        [15:0]   io_dotOut_delay_148_tdata;
  reg        [5:0]    io_dotOut_delay_148_tuser;
  reg        [15:0]   io_dotOut_delay_149_tdata;
  reg        [5:0]    io_dotOut_delay_149_tuser;
  reg        [15:0]   io_dotOut_delay_150_tdata;
  reg        [5:0]    io_dotOut_delay_150_tuser;
  reg        [15:0]   io_dotOut_delay_151_tdata;
  reg        [5:0]    io_dotOut_delay_151_tuser;
  reg        [15:0]   io_dotOut_delay_152_tdata;
  reg        [5:0]    io_dotOut_delay_152_tuser;
  reg        [15:0]   io_dotOut_delay_153_tdata;
  reg        [5:0]    io_dotOut_delay_153_tuser;
  reg        [15:0]   io_dotOut_delay_154_tdata;
  reg        [5:0]    io_dotOut_delay_154_tuser;
  reg        [15:0]   io_dotOut_delay_155_tdata;
  reg        [5:0]    io_dotOut_delay_155_tuser;
  reg        [15:0]   io_dotOut_delay_156_tdata;
  reg        [5:0]    io_dotOut_delay_156_tuser;
  reg        [15:0]   io_dotOut_delay_157_tdata;
  reg        [5:0]    io_dotOut_delay_157_tuser;
  reg        [15:0]   io_dotOut_delay_158_tdata;
  reg        [5:0]    io_dotOut_delay_158_tuser;
  reg        [15:0]   io_dotOut_delay_159_tdata;
  reg        [5:0]    io_dotOut_delay_159_tuser;
  reg        [15:0]   io_dotOut_delay_160_tdata;
  reg        [5:0]    io_dotOut_delay_160_tuser;
  reg        [15:0]   io_dotOut_delay_161_tdata;
  reg        [5:0]    io_dotOut_delay_161_tuser;
  reg        [15:0]   io_dotOut_delay_162_tdata;
  reg        [5:0]    io_dotOut_delay_162_tuser;
  reg        [15:0]   io_dotOut_delay_163_tdata;
  reg        [5:0]    io_dotOut_delay_163_tuser;
  reg        [15:0]   io_dotOut_delay_164_tdata;
  reg        [5:0]    io_dotOut_delay_164_tuser;
  reg        [15:0]   io_dotOut_delay_165_tdata;
  reg        [5:0]    io_dotOut_delay_165_tuser;
  reg        [15:0]   io_dotOut_delay_166_tdata;
  reg        [5:0]    io_dotOut_delay_166_tuser;
  reg        [15:0]   io_dotOut_delay_167_tdata;
  reg        [5:0]    io_dotOut_delay_167_tuser;
  reg        [15:0]   io_dotOut_delay_168_tdata;
  reg        [5:0]    io_dotOut_delay_168_tuser;
  reg        [15:0]   io_dotOut_delay_169_tdata;
  reg        [5:0]    io_dotOut_delay_169_tuser;
  reg        [15:0]   io_dotOut_delay_170_tdata;
  reg        [5:0]    io_dotOut_delay_170_tuser;
  reg        [15:0]   io_dotOut_delay_171_tdata;
  reg        [5:0]    io_dotOut_delay_171_tuser;
  reg        [15:0]   io_dotOut_delay_172_tdata;
  reg        [5:0]    io_dotOut_delay_172_tuser;
  reg        [15:0]   io_dotOut_delay_173_tdata;
  reg        [5:0]    io_dotOut_delay_173_tuser;
  reg        [15:0]   io_dotOut_delay_174_tdata;
  reg        [5:0]    io_dotOut_delay_174_tuser;
  reg        [15:0]   io_dotOut_delay_175_tdata;
  reg        [5:0]    io_dotOut_delay_175_tuser;
  reg        [15:0]   io_dotOut_delay_176_tdata;
  reg        [5:0]    io_dotOut_delay_176_tuser;
  reg        [15:0]   io_dotOut_delay_177_tdata;
  reg        [5:0]    io_dotOut_delay_177_tuser;
  reg        [15:0]   io_dotOut_delay_178_tdata;
  reg        [5:0]    io_dotOut_delay_178_tuser;
  reg        [15:0]   io_dotOut_delay_179_tdata;
  reg        [5:0]    io_dotOut_delay_179_tuser;
  reg        [15:0]   io_dotOut_delay_180_tdata;
  reg        [5:0]    io_dotOut_delay_180_tuser;
  reg        [15:0]   io_dotOut_delay_181_tdata;
  reg        [5:0]    io_dotOut_delay_181_tuser;
  reg        [15:0]   io_dotOut_delay_182_tdata;
  reg        [5:0]    io_dotOut_delay_182_tuser;
  reg        [15:0]   io_dotOut_delay_183_tdata;
  reg        [5:0]    io_dotOut_delay_183_tuser;
  reg        [15:0]   io_dotOut_delay_184_tdata;
  reg        [5:0]    io_dotOut_delay_184_tuser;
  reg        [15:0]   io_dotOut_delay_185_tdata;
  reg        [5:0]    io_dotOut_delay_185_tuser;
  reg        [15:0]   io_dotOut_delay_186_tdata;
  reg        [5:0]    io_dotOut_delay_186_tuser;
  reg        [15:0]   io_dotOut_delay_187_tdata;
  reg        [5:0]    io_dotOut_delay_187_tuser;
  reg        [15:0]   io_dotOut_delay_188_tdata;
  reg        [5:0]    io_dotOut_delay_188_tuser;
  reg        [15:0]   io_dotOut_delay_189_tdata;
  reg        [5:0]    io_dotOut_delay_189_tuser;
  reg        [15:0]   io_dotOut_delay_190_tdata;
  reg        [5:0]    io_dotOut_delay_190_tuser;
  reg        [15:0]   io_dotOut_delay_191_tdata;
  reg        [5:0]    io_dotOut_delay_191_tuser;
  reg        [15:0]   io_dotOut_delay_192_tdata;
  reg        [5:0]    io_dotOut_delay_192_tuser;
  reg        [15:0]   io_dotOut_delay_193_tdata;
  reg        [5:0]    io_dotOut_delay_193_tuser;
  reg        [15:0]   io_dotOut_delay_194_tdata;
  reg        [5:0]    io_dotOut_delay_194_tuser;
  reg        [15:0]   io_dotOut_delay_195_tdata;
  reg        [5:0]    io_dotOut_delay_195_tuser;
  reg        [15:0]   io_dotOut_delay_196_tdata;
  reg        [5:0]    io_dotOut_delay_196_tuser;
  reg        [15:0]   io_dotOut_delay_197_tdata;
  reg        [5:0]    io_dotOut_delay_197_tuser;
  reg        [15:0]   io_dotOut_delay_198_tdata;
  reg        [5:0]    io_dotOut_delay_198_tuser;
  reg        [15:0]   io_dotOut_delay_199_tdata;
  reg        [5:0]    io_dotOut_delay_199_tuser;
  reg        [15:0]   io_dotOut_delay_200_tdata;
  reg        [5:0]    io_dotOut_delay_200_tuser;
  reg        [15:0]   io_dotOut_delay_201_tdata;
  reg        [5:0]    io_dotOut_delay_201_tuser;
  reg        [15:0]   io_dotOut_delay_202_tdata;
  reg        [5:0]    io_dotOut_delay_202_tuser;
  reg        [15:0]   io_dotOut_delay_203_tdata;
  reg        [5:0]    io_dotOut_delay_203_tuser;
  reg        [15:0]   io_dotOut_delay_204_tdata;
  reg        [5:0]    io_dotOut_delay_204_tuser;
  reg        [15:0]   io_dotOut_delay_205_tdata;
  reg        [5:0]    io_dotOut_delay_205_tuser;
  reg        [15:0]   io_dotOut_delay_206_tdata;
  reg        [5:0]    io_dotOut_delay_206_tuser;
  reg        [15:0]   io_dotOut_delay_207_tdata;
  reg        [5:0]    io_dotOut_delay_207_tuser;
  reg        [15:0]   io_dotOut_delay_208_tdata;
  reg        [5:0]    io_dotOut_delay_208_tuser;
  reg        [15:0]   io_dotOut_delay_209_tdata;
  reg        [5:0]    io_dotOut_delay_209_tuser;
  reg        [15:0]   io_dotOut_delay_210_tdata;
  reg        [5:0]    io_dotOut_delay_210_tuser;
  reg        [15:0]   io_dotOut_delay_211_tdata;
  reg        [5:0]    io_dotOut_delay_211_tuser;
  reg        [15:0]   io_dotOut_delay_212_tdata;
  reg        [5:0]    io_dotOut_delay_212_tuser;
  reg        [15:0]   io_dotOut_delay_213_tdata;
  reg        [5:0]    io_dotOut_delay_213_tuser;
  reg        [15:0]   io_dotOut_delay_214_tdata;
  reg        [5:0]    io_dotOut_delay_214_tuser;
  reg        [15:0]   io_dotOut_delay_215_tdata;
  reg        [5:0]    io_dotOut_delay_215_tuser;
  reg        [15:0]   io_dotOut_delay_216_tdata;
  reg        [5:0]    io_dotOut_delay_216_tuser;
  reg        [15:0]   io_dotOut_delay_217_tdata;
  reg        [5:0]    io_dotOut_delay_217_tuser;
  reg        [15:0]   io_dotOut_delay_218_tdata;
  reg        [5:0]    io_dotOut_delay_218_tuser;
  reg        [15:0]   io_dotOut_delay_219_tdata;
  reg        [5:0]    io_dotOut_delay_219_tuser;
  reg        [15:0]   io_dotOut_delay_220_tdata;
  reg        [5:0]    io_dotOut_delay_220_tuser;
  reg        [15:0]   io_dotOut_delay_221_tdata;
  reg        [5:0]    io_dotOut_delay_221_tuser;
  reg        [15:0]   io_dotOut_delay_222_tdata;
  reg        [5:0]    io_dotOut_delay_222_tuser;
  reg        [15:0]   io_dotOut_delay_223_tdata;
  reg        [5:0]    io_dotOut_delay_223_tuser;
  reg        [15:0]   io_dotOut_delay_224_tdata;
  reg        [5:0]    io_dotOut_delay_224_tuser;
  reg        [15:0]   io_dotOut_delay_225_tdata;
  reg        [5:0]    io_dotOut_delay_225_tuser;
  reg        [15:0]   io_dotOut_delay_226_tdata;
  reg        [5:0]    io_dotOut_delay_226_tuser;
  reg        [15:0]   io_dotOut_delay_227_tdata;
  reg        [5:0]    io_dotOut_delay_227_tuser;
  reg        [15:0]   io_dotOut_delay_228_tdata;
  reg        [5:0]    io_dotOut_delay_228_tuser;
  reg        [15:0]   io_dotOut_delay_229_tdata;
  reg        [5:0]    io_dotOut_delay_229_tuser;
  reg        [15:0]   io_dotOut_delay_230_tdata;
  reg        [5:0]    io_dotOut_delay_230_tuser;
  reg        [15:0]   io_dotOut_delay_231_tdata;
  reg        [5:0]    io_dotOut_delay_231_tuser;
  reg        [15:0]   io_dotOut_delay_232_tdata;
  reg        [5:0]    io_dotOut_delay_232_tuser;
  reg        [15:0]   io_dotOut_delay_233_tdata;
  reg        [5:0]    io_dotOut_delay_233_tuser;
  reg        [15:0]   io_dotOut_delay_234_tdata;
  reg        [5:0]    io_dotOut_delay_234_tuser;
  reg        [15:0]   io_dotOut_delay_235_tdata;
  reg        [5:0]    io_dotOut_delay_235_tuser;
  reg        [15:0]   io_dotOut_delay_236_tdata;
  reg        [5:0]    io_dotOut_delay_236_tuser;
  reg        [15:0]   io_dotOut_delay_237_tdata;
  reg        [5:0]    io_dotOut_delay_237_tuser;
  reg        [15:0]   io_dotOut_delay_238_tdata;
  reg        [5:0]    io_dotOut_delay_238_tuser;
  reg        [15:0]   io_dotOut_delay_239_tdata;
  reg        [5:0]    io_dotOut_delay_239_tuser;
  reg        [15:0]   io_dotOut_delay_240_tdata;
  reg        [5:0]    io_dotOut_delay_240_tuser;
  reg        [15:0]   io_dotOut_delay_241_tdata;
  reg        [5:0]    io_dotOut_delay_241_tuser;
  reg        [15:0]   io_dotOut_delay_242_tdata;
  reg        [5:0]    io_dotOut_delay_242_tuser;
  reg        [15:0]   io_dotOut_delay_243_tdata;
  reg        [5:0]    io_dotOut_delay_243_tuser;
  reg        [15:0]   io_dotOut_delay_244_tdata;
  reg        [5:0]    io_dotOut_delay_244_tuser;
  reg        [15:0]   io_dotOut_delay_245_tdata;
  reg        [5:0]    io_dotOut_delay_245_tuser;
  reg        [15:0]   io_dotOut_delay_246_tdata;
  reg        [5:0]    io_dotOut_delay_246_tuser;
  reg        [15:0]   dotOutDly_tdata;
  reg        [5:0]    dotOutDly_tuser;
  reg                 dotOutVldDly_delay_1;
  reg                 dotOutVldDly_delay_2;
  reg                 dotOutVldDly_delay_3;
  reg                 dotOutVldDly_delay_4;
  reg                 dotOutVldDly_delay_5;
  reg                 dotOutVldDly_delay_6;
  reg                 dotOutVldDly_delay_7;
  reg                 dotOutVldDly_delay_8;
  reg                 dotOutVldDly_delay_9;
  reg                 dotOutVldDly_delay_10;
  reg                 dotOutVldDly_delay_11;
  reg                 dotOutVldDly_delay_12;
  reg                 dotOutVldDly_delay_13;
  reg                 dotOutVldDly_delay_14;
  reg                 dotOutVldDly_delay_15;
  reg                 dotOutVldDly_delay_16;
  reg                 dotOutVldDly_delay_17;
  reg                 dotOutVldDly_delay_18;
  reg                 dotOutVldDly_delay_19;
  reg                 dotOutVldDly_delay_20;
  reg                 dotOutVldDly_delay_21;
  reg                 dotOutVldDly_delay_22;
  reg                 dotOutVldDly_delay_23;
  reg                 dotOutVldDly_delay_24;
  reg                 dotOutVldDly_delay_25;
  reg                 dotOutVldDly_delay_26;
  reg                 dotOutVldDly_delay_27;
  reg                 dotOutVldDly_delay_28;
  reg                 dotOutVldDly_delay_29;
  reg                 dotOutVldDly_delay_30;
  reg                 dotOutVldDly_delay_31;
  reg                 dotOutVldDly_delay_32;
  reg                 dotOutVldDly_delay_33;
  reg                 dotOutVldDly_delay_34;
  reg                 dotOutVldDly_delay_35;
  reg                 dotOutVldDly_delay_36;
  reg                 dotOutVldDly_delay_37;
  reg                 dotOutVldDly_delay_38;
  reg                 dotOutVldDly_delay_39;
  reg                 dotOutVldDly_delay_40;
  reg                 dotOutVldDly_delay_41;
  reg                 dotOutVldDly_delay_42;
  reg                 dotOutVldDly_delay_43;
  reg                 dotOutVldDly_delay_44;
  reg                 dotOutVldDly_delay_45;
  reg                 dotOutVldDly_delay_46;
  reg                 dotOutVldDly_delay_47;
  reg                 dotOutVldDly_delay_48;
  reg                 dotOutVldDly_delay_49;
  reg                 dotOutVldDly_delay_50;
  reg                 dotOutVldDly_delay_51;
  reg                 dotOutVldDly_delay_52;
  reg                 dotOutVldDly_delay_53;
  reg                 dotOutVldDly_delay_54;
  reg                 dotOutVldDly_delay_55;
  reg                 dotOutVldDly_delay_56;
  reg                 dotOutVldDly_delay_57;
  reg                 dotOutVldDly_delay_58;
  reg                 dotOutVldDly_delay_59;
  reg                 dotOutVldDly_delay_60;
  reg                 dotOutVldDly_delay_61;
  reg                 dotOutVldDly_delay_62;
  reg                 dotOutVldDly_delay_63;
  reg                 dotOutVldDly2;
  reg        [15:0]   dotOutDly_delay_1_tdata;
  reg        [5:0]    dotOutDly_delay_1_tuser;
  reg        [15:0]   dotOutDly_delay_2_tdata;
  reg        [5:0]    dotOutDly_delay_2_tuser;
  reg        [15:0]   dotOutDly_delay_3_tdata;
  reg        [5:0]    dotOutDly_delay_3_tuser;
  reg        [15:0]   dotOutDly_delay_4_tdata;
  reg        [5:0]    dotOutDly_delay_4_tuser;
  reg        [15:0]   dotOutDly_delay_5_tdata;
  reg        [5:0]    dotOutDly_delay_5_tuser;
  reg        [15:0]   dotOutDly_delay_6_tdata;
  reg        [5:0]    dotOutDly_delay_6_tuser;
  reg        [15:0]   dotOutDly_delay_7_tdata;
  reg        [5:0]    dotOutDly_delay_7_tuser;
  reg        [15:0]   dotOutDly_delay_8_tdata;
  reg        [5:0]    dotOutDly_delay_8_tuser;
  reg        [15:0]   dotOutDly_delay_9_tdata;
  reg        [5:0]    dotOutDly_delay_9_tuser;
  reg        [15:0]   dotOutDly_delay_10_tdata;
  reg        [5:0]    dotOutDly_delay_10_tuser;
  reg        [15:0]   dotOutDly_delay_11_tdata;
  reg        [5:0]    dotOutDly_delay_11_tuser;
  reg        [15:0]   dotOutDly_delay_12_tdata;
  reg        [5:0]    dotOutDly_delay_12_tuser;
  reg        [15:0]   dotOutDly_delay_13_tdata;
  reg        [5:0]    dotOutDly_delay_13_tuser;
  reg        [15:0]   dotOutDly_delay_14_tdata;
  reg        [5:0]    dotOutDly_delay_14_tuser;
  reg        [15:0]   dotOutDly_delay_15_tdata;
  reg        [5:0]    dotOutDly_delay_15_tuser;
  reg        [15:0]   dotOutDly_delay_16_tdata;
  reg        [5:0]    dotOutDly_delay_16_tuser;
  reg        [15:0]   dotOutDly_delay_17_tdata;
  reg        [5:0]    dotOutDly_delay_17_tuser;
  reg        [15:0]   dotOutDly_delay_18_tdata;
  reg        [5:0]    dotOutDly_delay_18_tuser;
  reg        [15:0]   dotOutDly_delay_19_tdata;
  reg        [5:0]    dotOutDly_delay_19_tuser;
  reg        [15:0]   dotOutDly_delay_20_tdata;
  reg        [5:0]    dotOutDly_delay_20_tuser;
  reg        [15:0]   dotOutDly_delay_21_tdata;
  reg        [5:0]    dotOutDly_delay_21_tuser;
  reg        [15:0]   dotOutDly_delay_22_tdata;
  reg        [5:0]    dotOutDly_delay_22_tuser;
  reg        [15:0]   dotOutDly_delay_23_tdata;
  reg        [5:0]    dotOutDly_delay_23_tuser;
  reg        [15:0]   dotOutDly_delay_24_tdata;
  reg        [5:0]    dotOutDly_delay_24_tuser;
  reg        [15:0]   dotOutDly_delay_25_tdata;
  reg        [5:0]    dotOutDly_delay_25_tuser;
  reg        [15:0]   dotOutDly_delay_26_tdata;
  reg        [5:0]    dotOutDly_delay_26_tuser;
  reg        [15:0]   dotOutDly_delay_27_tdata;
  reg        [5:0]    dotOutDly_delay_27_tuser;
  reg        [15:0]   dotOutDly_delay_28_tdata;
  reg        [5:0]    dotOutDly_delay_28_tuser;
  reg        [15:0]   dotOutDly_delay_29_tdata;
  reg        [5:0]    dotOutDly_delay_29_tuser;
  reg        [15:0]   dotOutDly_delay_30_tdata;
  reg        [5:0]    dotOutDly_delay_30_tuser;
  reg        [15:0]   dotOutDly_delay_31_tdata;
  reg        [5:0]    dotOutDly_delay_31_tuser;
  reg        [15:0]   dotOutDly_delay_32_tdata;
  reg        [5:0]    dotOutDly_delay_32_tuser;
  reg        [15:0]   dotOutDly_delay_33_tdata;
  reg        [5:0]    dotOutDly_delay_33_tuser;
  reg        [15:0]   dotOutDly_delay_34_tdata;
  reg        [5:0]    dotOutDly_delay_34_tuser;
  reg        [15:0]   dotOutDly_delay_35_tdata;
  reg        [5:0]    dotOutDly_delay_35_tuser;
  reg        [15:0]   dotOutDly_delay_36_tdata;
  reg        [5:0]    dotOutDly_delay_36_tuser;
  reg        [15:0]   dotOutDly_delay_37_tdata;
  reg        [5:0]    dotOutDly_delay_37_tuser;
  reg        [15:0]   dotOutDly_delay_38_tdata;
  reg        [5:0]    dotOutDly_delay_38_tuser;
  reg        [15:0]   dotOutDly_delay_39_tdata;
  reg        [5:0]    dotOutDly_delay_39_tuser;
  reg        [15:0]   dotOutDly_delay_40_tdata;
  reg        [5:0]    dotOutDly_delay_40_tuser;
  reg        [15:0]   dotOutDly_delay_41_tdata;
  reg        [5:0]    dotOutDly_delay_41_tuser;
  reg        [15:0]   dotOutDly_delay_42_tdata;
  reg        [5:0]    dotOutDly_delay_42_tuser;
  reg        [15:0]   dotOutDly_delay_43_tdata;
  reg        [5:0]    dotOutDly_delay_43_tuser;
  reg        [15:0]   dotOutDly_delay_44_tdata;
  reg        [5:0]    dotOutDly_delay_44_tuser;
  reg        [15:0]   dotOutDly_delay_45_tdata;
  reg        [5:0]    dotOutDly_delay_45_tuser;
  reg        [15:0]   dotOutDly_delay_46_tdata;
  reg        [5:0]    dotOutDly_delay_46_tuser;
  reg        [15:0]   dotOutDly_delay_47_tdata;
  reg        [5:0]    dotOutDly_delay_47_tuser;
  reg        [15:0]   dotOutDly_delay_48_tdata;
  reg        [5:0]    dotOutDly_delay_48_tuser;
  reg        [15:0]   dotOutDly_delay_49_tdata;
  reg        [5:0]    dotOutDly_delay_49_tuser;
  reg        [15:0]   dotOutDly_delay_50_tdata;
  reg        [5:0]    dotOutDly_delay_50_tuser;
  reg        [15:0]   dotOutDly_delay_51_tdata;
  reg        [5:0]    dotOutDly_delay_51_tuser;
  reg        [15:0]   dotOutDly_delay_52_tdata;
  reg        [5:0]    dotOutDly_delay_52_tuser;
  reg        [15:0]   dotOutDly_delay_53_tdata;
  reg        [5:0]    dotOutDly_delay_53_tuser;
  reg        [15:0]   dotOutDly_delay_54_tdata;
  reg        [5:0]    dotOutDly_delay_54_tuser;
  reg        [15:0]   dotOutDly_delay_55_tdata;
  reg        [5:0]    dotOutDly_delay_55_tuser;
  reg        [15:0]   dotOutDly_delay_56_tdata;
  reg        [5:0]    dotOutDly_delay_56_tuser;
  reg        [15:0]   dotOutDly_delay_57_tdata;
  reg        [5:0]    dotOutDly_delay_57_tuser;
  reg        [15:0]   dotOutDly_delay_58_tdata;
  reg        [5:0]    dotOutDly_delay_58_tuser;
  reg        [15:0]   dotOutDly_delay_59_tdata;
  reg        [5:0]    dotOutDly_delay_59_tuser;
  reg        [15:0]   dotOutDly_delay_60_tdata;
  reg        [5:0]    dotOutDly_delay_60_tuser;
  reg        [15:0]   dotOutDly_delay_61_tdata;
  reg        [5:0]    dotOutDly_delay_61_tuser;
  reg        [15:0]   dotOutDly_delay_62_tdata;
  reg        [5:0]    dotOutDly_delay_62_tuser;
  reg        [15:0]   dotOutDly_delay_63_tdata;
  reg        [5:0]    dotOutDly_delay_63_tuser;
  reg        [15:0]   dotOutDly2_tdata;
  reg        [5:0]    dotOutDly2_tuser;
  wire                normOut_valid;
  wire       [15:0]   normOut_tdata;
  wire       [5:0]    normOut_tuser;
  reg        [7:0]    t_5;
  wire                io_qkNorm_fire;
  reg        [6:0]    t_8;
  reg                 t_io_push_valid;
  reg        [6:0]    t_io_push_payload;
  reg        [6:0]    t_10;
  reg                 t_io_push_valid_1;
  reg        [6:0]    t_io_push_payload_1;
  (* ram_style = "distributed" *) reg [15:0] t_3 [0:127];
  (* ram_style = "distributed" *) reg [15:0] t_4 [0:127];

  assign t_when = t_5[7];
  assign t_t_4_port = t_5[6:0];
  assign t_t_3_port = t_5[6:0];
  assign t_io_pos = {6'd0, status_token};
  always @(posedge clk) begin
    if(t_1) begin
      t_3[t_t_3_port] <= io_qkNorm_payload;
    end
  end

  assign t_3_spinal_port1 = t_3[t_io_push_payload];
  always @(posedge clk) begin
    if(t_2) begin
      t_4[t_t_4_port] <= io_qkNorm_payload;
    end
  end

  assign t_4_spinal_port1 = t_4[t_io_push_payload_1];
  SerialRoPE rope (
    .io_pos           (rope_io_pos[15:0]      ), //i
    .io_input_0_valid (normOut_valid          ), //i
    .io_input_0_tdata (normOut_tdata[15:0]    ), //i
    .io_input_0_tuser (normOut_tuser[5:0]     ), //i
    .output_tvalid    (rope_output_tvalid     ), //o
    .output_tdata     (rope_output_tdata[15:0]), //o
    .output_tuser     (rope_output_tuser[5:0] ), //o
    .clk              (clk                    ), //i
    .resetn           (resetn                 )  //i
  );
  QuantWrapper quant (
    .io_toBeQuant_0_valid           (rope_output_tvalid                       ), //i
    .io_toBeQuant_0_tdata           (rope_output_tdata[15:0]                  ), //i
    .io_toBeQuant_0_tuser           (rope_output_tuser[5:0]                   ), //i
    .io_toBeQuant_1_valid           (dotOutVldDly                             ), //i
    .io_toBeQuant_1_tdata           (dotOutDly_tdata[15:0]                    ), //i
    .io_toBeQuant_1_tuser           (dotOutDly_tuser[5:0]                     ), //i
    .io_quantZero_valid             (quant_io_quantZero_valid                 ), //o
    .io_quantZero_payload           (quant_io_quantZero_payload[7:0]          ), //o
    .io_quantScale_valid            (quant_io_quantScale_valid                ), //o
    .io_quantScale_payload          (quant_io_quantScale_payload[15:0]        ), //o
    .io_afterQuant_valid            (quant_io_afterQuant_valid                ), //o
    .io_afterQuant_payload_last     (quant_io_afterQuant_payload_last         ), //o
    .io_afterQuant_payload_fragment (quant_io_afterQuant_payload_fragment[7:0]), //o
    .clk                            (clk                                      ), //i
    .resetn                         (resetn                                   )  //i
  );
  QKMul qk (
    .io_input_valid  (rope_output_tvalid      ), //i
    .io_input_tdata  (rope_output_tdata[15:0] ), //i
    .io_input_tuser  (rope_output_tuser[5:0]  ), //i
    .io_output_valid (qk_io_output_valid      ), //o
    .io_output_tdata (qk_io_output_tdata[15:0]), //o
    .io_output_tuser (qk_io_output_tuser[5:0] ), //o
    .qProbe_valid    (qk_qProbe_valid         ), //o
    .qProbe_payload  (qk_qProbe_payload[15:0] ), //o
    .clk             (clk                     ), //i
    .resetn          (resetn                  )  //i
  );
  SerialSafeSoftmax softmax (
    .io_input_0_valid        (dotOutVldDly2                        ), //i
    .io_input_0_tdata        (dotOutDly2_tdata[15:0]               ), //i
    .io_input_0_tuser        (dotOutDly2_tuser[5:0]                ), //i
    .io_input_1_valid        (qk_io_output_valid                   ), //i
    .io_input_1_tdata        (qk_io_output_tdata[15:0]             ), //i
    .io_input_1_tuser        (qk_io_output_tuser[5:0]              ), //i
    .io_output_valid         (softmax_io_output_valid              ), //o
    .io_output_payload_last  (softmax_io_output_payload_last       ), //o
    .io_output_payload_tdata (softmax_io_output_payload_tdata[15:0]), //o
    .io_output_payload_tuser (softmax_io_output_payload_tuser[5:0] ), //o
    .io_seqLen_valid         (1'b1                                 ), //i
    .io_seqLen_ready         (softmax_io_seqLen_ready              ), //o
    .io_seqLen_payload       (softmax_io_seqLen_payload[9:0]       ), //i
    .clk                     (clk                                  ), //i
    .resetn                  (resetn                               )  //i
  );
  StreamFifo_9 streamFifo_17 (
    .io_push_valid   (t_io_push_valid                    ), //i
    .io_push_ready   (streamFifo_17_io_push_ready        ), //o
    .io_push_payload (streamFifo_17_io_push_payload[15:0]), //i
    .io_pop_valid    (streamFifo_17_io_pop_valid         ), //o
    .io_pop_ready    (qkNormPair_1_io_qWeight_ready      ), //i
    .io_pop_payload  (streamFifo_17_io_pop_payload[15:0] ), //o
    .io_flush        (1'b0                               ), //i
    .io_occupancy    (streamFifo_17_io_occupancy[7:0]    ), //o
    .io_availability (streamFifo_17_io_availability[7:0] ), //o
    .clk             (clk                                ), //i
    .resetn          (resetn                             )  //i
  );
  StreamFifo_9 streamFifo_18 (
    .io_push_valid   (t_io_push_valid_1                  ), //i
    .io_push_ready   (streamFifo_18_io_push_ready        ), //o
    .io_push_payload (streamFifo_18_io_push_payload[15:0]), //i
    .io_pop_valid    (streamFifo_18_io_pop_valid         ), //o
    .io_pop_ready    (qkNormPair_1_io_kWeight_ready      ), //i
    .io_pop_payload  (streamFifo_18_io_pop_payload[15:0] ), //o
    .io_flush        (1'b0                               ), //i
    .io_occupancy    (streamFifo_18_io_occupancy[7:0]    ), //o
    .io_availability (streamFifo_18_io_availability[7:0] ), //o
    .clk             (clk                                ), //i
    .resetn          (resetn                             )  //i
  );
  QkNormPair qkNormPair_1 (
    .io_input_valid     (io_dotOut_valid                   ), //i
    .io_input_tdata     (io_dotOut_tdata[15:0]             ), //i
    .io_input_tuser     (io_dotOut_tuser[5:0]              ), //i
    .io_qWeight_valid   (streamFifo_17_io_pop_valid        ), //i
    .io_qWeight_ready   (qkNormPair_1_io_qWeight_ready     ), //o
    .io_qWeight_payload (streamFifo_17_io_pop_payload[15:0]), //i
    .io_kWeight_valid   (streamFifo_18_io_pop_valid        ), //i
    .io_kWeight_ready   (qkNormPair_1_io_kWeight_ready     ), //o
    .io_kWeight_payload (streamFifo_18_io_pop_payload[15:0]), //i
    .io_output_valid    (qkNormPair_1_io_output_valid      ), //o
    .io_output_tdata    (qkNormPair_1_io_output_tdata[15:0]), //o
    .io_output_tuser    (qkNormPair_1_io_output_tuser[5:0] ), //o
    .clk                (clk                               ), //i
    .resetn             (resetn                            )  //i
  );
  always @(*) begin
    t_1 = 1'b0;
    if(io_qkNorm_fire) begin
      if(!t_when) begin
        t_1 = 1'b1;
      end
    end
  end

  always @(*) begin
    t_2 = 1'b0;
    if(io_qkNorm_fire) begin
      if(t_when) begin
        t_2 = 1'b1;
      end
    end
  end

  assign io_qkNorm_ready = 1'b1;
  assign io_quantZero_valid = quant_io_quantZero_valid;
  assign io_quantZero_payload = quant_io_quantZero_payload;
  assign io_quantScale_valid = quant_io_quantScale_valid;
  assign io_quantScale_payload = quant_io_quantScale_payload;
  assign io_afterQuant_valid = quant_io_afterQuant_valid;
  assign io_afterQuant_payload_last = quant_io_afterQuant_payload_last;
  assign io_afterQuant_payload_fragment = quant_io_afterQuant_payload_fragment;
  assign softmax_io_seqLen_payload = status_token;
  assign io_softmaxOut_valid = softmax_io_output_valid;
  assign io_softmaxOut_payload_last = softmax_io_output_payload_last;
  assign io_softmaxOut_payload_tdata = softmax_io_output_payload_tdata;
  assign io_softmaxOut_payload_tuser = softmax_io_output_payload_tuser;
  assign io_qkNorm_fire = (io_qkNorm_valid && io_qkNorm_ready);
  assign streamFifo_17_io_push_payload = t_3_spinal_port1;
  assign streamFifo_18_io_push_payload = t_4_spinal_port1;
  assign normOut_valid = qkNormPair_1_io_output_valid;
  assign normOut_tdata = qkNormPair_1_io_output_tdata;
  assign normOut_tuser = qkNormPair_1_io_output_tuser;
  assign rope_io_pos = t_io_pos;
  assign io_ropeOut_valid = rope_output_tvalid;
  assign io_ropeOut_tdata = rope_output_tdata;
  assign io_ropeOut_tuser = rope_output_tuser;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      io_dotOut_valid_delay_1 <= 1'b0;
      io_dotOut_valid_delay_2 <= 1'b0;
      io_dotOut_valid_delay_3 <= 1'b0;
      io_dotOut_valid_delay_4 <= 1'b0;
      io_dotOut_valid_delay_5 <= 1'b0;
      io_dotOut_valid_delay_6 <= 1'b0;
      io_dotOut_valid_delay_7 <= 1'b0;
      io_dotOut_valid_delay_8 <= 1'b0;
      io_dotOut_valid_delay_9 <= 1'b0;
      io_dotOut_valid_delay_10 <= 1'b0;
      io_dotOut_valid_delay_11 <= 1'b0;
      io_dotOut_valid_delay_12 <= 1'b0;
      io_dotOut_valid_delay_13 <= 1'b0;
      io_dotOut_valid_delay_14 <= 1'b0;
      io_dotOut_valid_delay_15 <= 1'b0;
      io_dotOut_valid_delay_16 <= 1'b0;
      io_dotOut_valid_delay_17 <= 1'b0;
      io_dotOut_valid_delay_18 <= 1'b0;
      io_dotOut_valid_delay_19 <= 1'b0;
      io_dotOut_valid_delay_20 <= 1'b0;
      io_dotOut_valid_delay_21 <= 1'b0;
      io_dotOut_valid_delay_22 <= 1'b0;
      io_dotOut_valid_delay_23 <= 1'b0;
      io_dotOut_valid_delay_24 <= 1'b0;
      io_dotOut_valid_delay_25 <= 1'b0;
      io_dotOut_valid_delay_26 <= 1'b0;
      io_dotOut_valid_delay_27 <= 1'b0;
      io_dotOut_valid_delay_28 <= 1'b0;
      io_dotOut_valid_delay_29 <= 1'b0;
      io_dotOut_valid_delay_30 <= 1'b0;
      io_dotOut_valid_delay_31 <= 1'b0;
      io_dotOut_valid_delay_32 <= 1'b0;
      io_dotOut_valid_delay_33 <= 1'b0;
      io_dotOut_valid_delay_34 <= 1'b0;
      io_dotOut_valid_delay_35 <= 1'b0;
      io_dotOut_valid_delay_36 <= 1'b0;
      io_dotOut_valid_delay_37 <= 1'b0;
      io_dotOut_valid_delay_38 <= 1'b0;
      io_dotOut_valid_delay_39 <= 1'b0;
      io_dotOut_valid_delay_40 <= 1'b0;
      io_dotOut_valid_delay_41 <= 1'b0;
      io_dotOut_valid_delay_42 <= 1'b0;
      io_dotOut_valid_delay_43 <= 1'b0;
      io_dotOut_valid_delay_44 <= 1'b0;
      io_dotOut_valid_delay_45 <= 1'b0;
      io_dotOut_valid_delay_46 <= 1'b0;
      io_dotOut_valid_delay_47 <= 1'b0;
      io_dotOut_valid_delay_48 <= 1'b0;
      io_dotOut_valid_delay_49 <= 1'b0;
      io_dotOut_valid_delay_50 <= 1'b0;
      io_dotOut_valid_delay_51 <= 1'b0;
      io_dotOut_valid_delay_52 <= 1'b0;
      io_dotOut_valid_delay_53 <= 1'b0;
      io_dotOut_valid_delay_54 <= 1'b0;
      io_dotOut_valid_delay_55 <= 1'b0;
      io_dotOut_valid_delay_56 <= 1'b0;
      io_dotOut_valid_delay_57 <= 1'b0;
      io_dotOut_valid_delay_58 <= 1'b0;
      io_dotOut_valid_delay_59 <= 1'b0;
      io_dotOut_valid_delay_60 <= 1'b0;
      io_dotOut_valid_delay_61 <= 1'b0;
      io_dotOut_valid_delay_62 <= 1'b0;
      io_dotOut_valid_delay_63 <= 1'b0;
      io_dotOut_valid_delay_64 <= 1'b0;
      io_dotOut_valid_delay_65 <= 1'b0;
      io_dotOut_valid_delay_66 <= 1'b0;
      io_dotOut_valid_delay_67 <= 1'b0;
      io_dotOut_valid_delay_68 <= 1'b0;
      io_dotOut_valid_delay_69 <= 1'b0;
      io_dotOut_valid_delay_70 <= 1'b0;
      io_dotOut_valid_delay_71 <= 1'b0;
      io_dotOut_valid_delay_72 <= 1'b0;
      io_dotOut_valid_delay_73 <= 1'b0;
      io_dotOut_valid_delay_74 <= 1'b0;
      io_dotOut_valid_delay_75 <= 1'b0;
      io_dotOut_valid_delay_76 <= 1'b0;
      io_dotOut_valid_delay_77 <= 1'b0;
      io_dotOut_valid_delay_78 <= 1'b0;
      io_dotOut_valid_delay_79 <= 1'b0;
      io_dotOut_valid_delay_80 <= 1'b0;
      io_dotOut_valid_delay_81 <= 1'b0;
      io_dotOut_valid_delay_82 <= 1'b0;
      io_dotOut_valid_delay_83 <= 1'b0;
      io_dotOut_valid_delay_84 <= 1'b0;
      io_dotOut_valid_delay_85 <= 1'b0;
      io_dotOut_valid_delay_86 <= 1'b0;
      io_dotOut_valid_delay_87 <= 1'b0;
      io_dotOut_valid_delay_88 <= 1'b0;
      io_dotOut_valid_delay_89 <= 1'b0;
      io_dotOut_valid_delay_90 <= 1'b0;
      io_dotOut_valid_delay_91 <= 1'b0;
      io_dotOut_valid_delay_92 <= 1'b0;
      io_dotOut_valid_delay_93 <= 1'b0;
      io_dotOut_valid_delay_94 <= 1'b0;
      io_dotOut_valid_delay_95 <= 1'b0;
      io_dotOut_valid_delay_96 <= 1'b0;
      io_dotOut_valid_delay_97 <= 1'b0;
      io_dotOut_valid_delay_98 <= 1'b0;
      io_dotOut_valid_delay_99 <= 1'b0;
      io_dotOut_valid_delay_100 <= 1'b0;
      io_dotOut_valid_delay_101 <= 1'b0;
      io_dotOut_valid_delay_102 <= 1'b0;
      io_dotOut_valid_delay_103 <= 1'b0;
      io_dotOut_valid_delay_104 <= 1'b0;
      io_dotOut_valid_delay_105 <= 1'b0;
      io_dotOut_valid_delay_106 <= 1'b0;
      io_dotOut_valid_delay_107 <= 1'b0;
      io_dotOut_valid_delay_108 <= 1'b0;
      io_dotOut_valid_delay_109 <= 1'b0;
      io_dotOut_valid_delay_110 <= 1'b0;
      io_dotOut_valid_delay_111 <= 1'b0;
      io_dotOut_valid_delay_112 <= 1'b0;
      io_dotOut_valid_delay_113 <= 1'b0;
      io_dotOut_valid_delay_114 <= 1'b0;
      io_dotOut_valid_delay_115 <= 1'b0;
      io_dotOut_valid_delay_116 <= 1'b0;
      io_dotOut_valid_delay_117 <= 1'b0;
      io_dotOut_valid_delay_118 <= 1'b0;
      io_dotOut_valid_delay_119 <= 1'b0;
      io_dotOut_valid_delay_120 <= 1'b0;
      io_dotOut_valid_delay_121 <= 1'b0;
      io_dotOut_valid_delay_122 <= 1'b0;
      io_dotOut_valid_delay_123 <= 1'b0;
      io_dotOut_valid_delay_124 <= 1'b0;
      io_dotOut_valid_delay_125 <= 1'b0;
      io_dotOut_valid_delay_126 <= 1'b0;
      io_dotOut_valid_delay_127 <= 1'b0;
      io_dotOut_valid_delay_128 <= 1'b0;
      io_dotOut_valid_delay_129 <= 1'b0;
      io_dotOut_valid_delay_130 <= 1'b0;
      io_dotOut_valid_delay_131 <= 1'b0;
      io_dotOut_valid_delay_132 <= 1'b0;
      io_dotOut_valid_delay_133 <= 1'b0;
      io_dotOut_valid_delay_134 <= 1'b0;
      io_dotOut_valid_delay_135 <= 1'b0;
      io_dotOut_valid_delay_136 <= 1'b0;
      io_dotOut_valid_delay_137 <= 1'b0;
      io_dotOut_valid_delay_138 <= 1'b0;
      io_dotOut_valid_delay_139 <= 1'b0;
      io_dotOut_valid_delay_140 <= 1'b0;
      io_dotOut_valid_delay_141 <= 1'b0;
      io_dotOut_valid_delay_142 <= 1'b0;
      io_dotOut_valid_delay_143 <= 1'b0;
      io_dotOut_valid_delay_144 <= 1'b0;
      io_dotOut_valid_delay_145 <= 1'b0;
      io_dotOut_valid_delay_146 <= 1'b0;
      io_dotOut_valid_delay_147 <= 1'b0;
      io_dotOut_valid_delay_148 <= 1'b0;
      io_dotOut_valid_delay_149 <= 1'b0;
      io_dotOut_valid_delay_150 <= 1'b0;
      io_dotOut_valid_delay_151 <= 1'b0;
      io_dotOut_valid_delay_152 <= 1'b0;
      io_dotOut_valid_delay_153 <= 1'b0;
      io_dotOut_valid_delay_154 <= 1'b0;
      io_dotOut_valid_delay_155 <= 1'b0;
      io_dotOut_valid_delay_156 <= 1'b0;
      io_dotOut_valid_delay_157 <= 1'b0;
      io_dotOut_valid_delay_158 <= 1'b0;
      io_dotOut_valid_delay_159 <= 1'b0;
      io_dotOut_valid_delay_160 <= 1'b0;
      io_dotOut_valid_delay_161 <= 1'b0;
      io_dotOut_valid_delay_162 <= 1'b0;
      io_dotOut_valid_delay_163 <= 1'b0;
      io_dotOut_valid_delay_164 <= 1'b0;
      io_dotOut_valid_delay_165 <= 1'b0;
      io_dotOut_valid_delay_166 <= 1'b0;
      io_dotOut_valid_delay_167 <= 1'b0;
      io_dotOut_valid_delay_168 <= 1'b0;
      io_dotOut_valid_delay_169 <= 1'b0;
      io_dotOut_valid_delay_170 <= 1'b0;
      io_dotOut_valid_delay_171 <= 1'b0;
      io_dotOut_valid_delay_172 <= 1'b0;
      io_dotOut_valid_delay_173 <= 1'b0;
      io_dotOut_valid_delay_174 <= 1'b0;
      io_dotOut_valid_delay_175 <= 1'b0;
      io_dotOut_valid_delay_176 <= 1'b0;
      io_dotOut_valid_delay_177 <= 1'b0;
      io_dotOut_valid_delay_178 <= 1'b0;
      io_dotOut_valid_delay_179 <= 1'b0;
      io_dotOut_valid_delay_180 <= 1'b0;
      io_dotOut_valid_delay_181 <= 1'b0;
      io_dotOut_valid_delay_182 <= 1'b0;
      io_dotOut_valid_delay_183 <= 1'b0;
      io_dotOut_valid_delay_184 <= 1'b0;
      io_dotOut_valid_delay_185 <= 1'b0;
      io_dotOut_valid_delay_186 <= 1'b0;
      io_dotOut_valid_delay_187 <= 1'b0;
      io_dotOut_valid_delay_188 <= 1'b0;
      io_dotOut_valid_delay_189 <= 1'b0;
      io_dotOut_valid_delay_190 <= 1'b0;
      io_dotOut_valid_delay_191 <= 1'b0;
      io_dotOut_valid_delay_192 <= 1'b0;
      io_dotOut_valid_delay_193 <= 1'b0;
      io_dotOut_valid_delay_194 <= 1'b0;
      io_dotOut_valid_delay_195 <= 1'b0;
      io_dotOut_valid_delay_196 <= 1'b0;
      io_dotOut_valid_delay_197 <= 1'b0;
      io_dotOut_valid_delay_198 <= 1'b0;
      io_dotOut_valid_delay_199 <= 1'b0;
      io_dotOut_valid_delay_200 <= 1'b0;
      io_dotOut_valid_delay_201 <= 1'b0;
      io_dotOut_valid_delay_202 <= 1'b0;
      io_dotOut_valid_delay_203 <= 1'b0;
      io_dotOut_valid_delay_204 <= 1'b0;
      io_dotOut_valid_delay_205 <= 1'b0;
      io_dotOut_valid_delay_206 <= 1'b0;
      io_dotOut_valid_delay_207 <= 1'b0;
      io_dotOut_valid_delay_208 <= 1'b0;
      io_dotOut_valid_delay_209 <= 1'b0;
      io_dotOut_valid_delay_210 <= 1'b0;
      io_dotOut_valid_delay_211 <= 1'b0;
      io_dotOut_valid_delay_212 <= 1'b0;
      io_dotOut_valid_delay_213 <= 1'b0;
      io_dotOut_valid_delay_214 <= 1'b0;
      io_dotOut_valid_delay_215 <= 1'b0;
      io_dotOut_valid_delay_216 <= 1'b0;
      io_dotOut_valid_delay_217 <= 1'b0;
      io_dotOut_valid_delay_218 <= 1'b0;
      io_dotOut_valid_delay_219 <= 1'b0;
      io_dotOut_valid_delay_220 <= 1'b0;
      io_dotOut_valid_delay_221 <= 1'b0;
      io_dotOut_valid_delay_222 <= 1'b0;
      io_dotOut_valid_delay_223 <= 1'b0;
      io_dotOut_valid_delay_224 <= 1'b0;
      io_dotOut_valid_delay_225 <= 1'b0;
      io_dotOut_valid_delay_226 <= 1'b0;
      io_dotOut_valid_delay_227 <= 1'b0;
      io_dotOut_valid_delay_228 <= 1'b0;
      io_dotOut_valid_delay_229 <= 1'b0;
      io_dotOut_valid_delay_230 <= 1'b0;
      io_dotOut_valid_delay_231 <= 1'b0;
      io_dotOut_valid_delay_232 <= 1'b0;
      io_dotOut_valid_delay_233 <= 1'b0;
      io_dotOut_valid_delay_234 <= 1'b0;
      io_dotOut_valid_delay_235 <= 1'b0;
      io_dotOut_valid_delay_236 <= 1'b0;
      io_dotOut_valid_delay_237 <= 1'b0;
      io_dotOut_valid_delay_238 <= 1'b0;
      io_dotOut_valid_delay_239 <= 1'b0;
      io_dotOut_valid_delay_240 <= 1'b0;
      io_dotOut_valid_delay_241 <= 1'b0;
      io_dotOut_valid_delay_242 <= 1'b0;
      io_dotOut_valid_delay_243 <= 1'b0;
      io_dotOut_valid_delay_244 <= 1'b0;
      io_dotOut_valid_delay_245 <= 1'b0;
      io_dotOut_valid_delay_246 <= 1'b0;
      dotOutVldDly <= 1'b0;
      dotOutVldDly_delay_1 <= 1'b0;
      dotOutVldDly_delay_2 <= 1'b0;
      dotOutVldDly_delay_3 <= 1'b0;
      dotOutVldDly_delay_4 <= 1'b0;
      dotOutVldDly_delay_5 <= 1'b0;
      dotOutVldDly_delay_6 <= 1'b0;
      dotOutVldDly_delay_7 <= 1'b0;
      dotOutVldDly_delay_8 <= 1'b0;
      dotOutVldDly_delay_9 <= 1'b0;
      dotOutVldDly_delay_10 <= 1'b0;
      dotOutVldDly_delay_11 <= 1'b0;
      dotOutVldDly_delay_12 <= 1'b0;
      dotOutVldDly_delay_13 <= 1'b0;
      dotOutVldDly_delay_14 <= 1'b0;
      dotOutVldDly_delay_15 <= 1'b0;
      dotOutVldDly_delay_16 <= 1'b0;
      dotOutVldDly_delay_17 <= 1'b0;
      dotOutVldDly_delay_18 <= 1'b0;
      dotOutVldDly_delay_19 <= 1'b0;
      dotOutVldDly_delay_20 <= 1'b0;
      dotOutVldDly_delay_21 <= 1'b0;
      dotOutVldDly_delay_22 <= 1'b0;
      dotOutVldDly_delay_23 <= 1'b0;
      dotOutVldDly_delay_24 <= 1'b0;
      dotOutVldDly_delay_25 <= 1'b0;
      dotOutVldDly_delay_26 <= 1'b0;
      dotOutVldDly_delay_27 <= 1'b0;
      dotOutVldDly_delay_28 <= 1'b0;
      dotOutVldDly_delay_29 <= 1'b0;
      dotOutVldDly_delay_30 <= 1'b0;
      dotOutVldDly_delay_31 <= 1'b0;
      dotOutVldDly_delay_32 <= 1'b0;
      dotOutVldDly_delay_33 <= 1'b0;
      dotOutVldDly_delay_34 <= 1'b0;
      dotOutVldDly_delay_35 <= 1'b0;
      dotOutVldDly_delay_36 <= 1'b0;
      dotOutVldDly_delay_37 <= 1'b0;
      dotOutVldDly_delay_38 <= 1'b0;
      dotOutVldDly_delay_39 <= 1'b0;
      dotOutVldDly_delay_40 <= 1'b0;
      dotOutVldDly_delay_41 <= 1'b0;
      dotOutVldDly_delay_42 <= 1'b0;
      dotOutVldDly_delay_43 <= 1'b0;
      dotOutVldDly_delay_44 <= 1'b0;
      dotOutVldDly_delay_45 <= 1'b0;
      dotOutVldDly_delay_46 <= 1'b0;
      dotOutVldDly_delay_47 <= 1'b0;
      dotOutVldDly_delay_48 <= 1'b0;
      dotOutVldDly_delay_49 <= 1'b0;
      dotOutVldDly_delay_50 <= 1'b0;
      dotOutVldDly_delay_51 <= 1'b0;
      dotOutVldDly_delay_52 <= 1'b0;
      dotOutVldDly_delay_53 <= 1'b0;
      dotOutVldDly_delay_54 <= 1'b0;
      dotOutVldDly_delay_55 <= 1'b0;
      dotOutVldDly_delay_56 <= 1'b0;
      dotOutVldDly_delay_57 <= 1'b0;
      dotOutVldDly_delay_58 <= 1'b0;
      dotOutVldDly_delay_59 <= 1'b0;
      dotOutVldDly_delay_60 <= 1'b0;
      dotOutVldDly_delay_61 <= 1'b0;
      dotOutVldDly_delay_62 <= 1'b0;
      dotOutVldDly_delay_63 <= 1'b0;
      dotOutVldDly2 <= 1'b0;
      t_5 <= 8'h0;
      t_8 <= 7'h0;
      t_io_push_valid <= 1'b0;
      t_io_push_payload <= 7'h0;
      t_10 <= 7'h0;
      t_io_push_valid_1 <= 1'b0;
      t_io_push_payload_1 <= 7'h0;
    end else begin
      io_dotOut_valid_delay_1 <= io_dotOut_valid;
      io_dotOut_valid_delay_2 <= io_dotOut_valid_delay_1;
      io_dotOut_valid_delay_3 <= io_dotOut_valid_delay_2;
      io_dotOut_valid_delay_4 <= io_dotOut_valid_delay_3;
      io_dotOut_valid_delay_5 <= io_dotOut_valid_delay_4;
      io_dotOut_valid_delay_6 <= io_dotOut_valid_delay_5;
      io_dotOut_valid_delay_7 <= io_dotOut_valid_delay_6;
      io_dotOut_valid_delay_8 <= io_dotOut_valid_delay_7;
      io_dotOut_valid_delay_9 <= io_dotOut_valid_delay_8;
      io_dotOut_valid_delay_10 <= io_dotOut_valid_delay_9;
      io_dotOut_valid_delay_11 <= io_dotOut_valid_delay_10;
      io_dotOut_valid_delay_12 <= io_dotOut_valid_delay_11;
      io_dotOut_valid_delay_13 <= io_dotOut_valid_delay_12;
      io_dotOut_valid_delay_14 <= io_dotOut_valid_delay_13;
      io_dotOut_valid_delay_15 <= io_dotOut_valid_delay_14;
      io_dotOut_valid_delay_16 <= io_dotOut_valid_delay_15;
      io_dotOut_valid_delay_17 <= io_dotOut_valid_delay_16;
      io_dotOut_valid_delay_18 <= io_dotOut_valid_delay_17;
      io_dotOut_valid_delay_19 <= io_dotOut_valid_delay_18;
      io_dotOut_valid_delay_20 <= io_dotOut_valid_delay_19;
      io_dotOut_valid_delay_21 <= io_dotOut_valid_delay_20;
      io_dotOut_valid_delay_22 <= io_dotOut_valid_delay_21;
      io_dotOut_valid_delay_23 <= io_dotOut_valid_delay_22;
      io_dotOut_valid_delay_24 <= io_dotOut_valid_delay_23;
      io_dotOut_valid_delay_25 <= io_dotOut_valid_delay_24;
      io_dotOut_valid_delay_26 <= io_dotOut_valid_delay_25;
      io_dotOut_valid_delay_27 <= io_dotOut_valid_delay_26;
      io_dotOut_valid_delay_28 <= io_dotOut_valid_delay_27;
      io_dotOut_valid_delay_29 <= io_dotOut_valid_delay_28;
      io_dotOut_valid_delay_30 <= io_dotOut_valid_delay_29;
      io_dotOut_valid_delay_31 <= io_dotOut_valid_delay_30;
      io_dotOut_valid_delay_32 <= io_dotOut_valid_delay_31;
      io_dotOut_valid_delay_33 <= io_dotOut_valid_delay_32;
      io_dotOut_valid_delay_34 <= io_dotOut_valid_delay_33;
      io_dotOut_valid_delay_35 <= io_dotOut_valid_delay_34;
      io_dotOut_valid_delay_36 <= io_dotOut_valid_delay_35;
      io_dotOut_valid_delay_37 <= io_dotOut_valid_delay_36;
      io_dotOut_valid_delay_38 <= io_dotOut_valid_delay_37;
      io_dotOut_valid_delay_39 <= io_dotOut_valid_delay_38;
      io_dotOut_valid_delay_40 <= io_dotOut_valid_delay_39;
      io_dotOut_valid_delay_41 <= io_dotOut_valid_delay_40;
      io_dotOut_valid_delay_42 <= io_dotOut_valid_delay_41;
      io_dotOut_valid_delay_43 <= io_dotOut_valid_delay_42;
      io_dotOut_valid_delay_44 <= io_dotOut_valid_delay_43;
      io_dotOut_valid_delay_45 <= io_dotOut_valid_delay_44;
      io_dotOut_valid_delay_46 <= io_dotOut_valid_delay_45;
      io_dotOut_valid_delay_47 <= io_dotOut_valid_delay_46;
      io_dotOut_valid_delay_48 <= io_dotOut_valid_delay_47;
      io_dotOut_valid_delay_49 <= io_dotOut_valid_delay_48;
      io_dotOut_valid_delay_50 <= io_dotOut_valid_delay_49;
      io_dotOut_valid_delay_51 <= io_dotOut_valid_delay_50;
      io_dotOut_valid_delay_52 <= io_dotOut_valid_delay_51;
      io_dotOut_valid_delay_53 <= io_dotOut_valid_delay_52;
      io_dotOut_valid_delay_54 <= io_dotOut_valid_delay_53;
      io_dotOut_valid_delay_55 <= io_dotOut_valid_delay_54;
      io_dotOut_valid_delay_56 <= io_dotOut_valid_delay_55;
      io_dotOut_valid_delay_57 <= io_dotOut_valid_delay_56;
      io_dotOut_valid_delay_58 <= io_dotOut_valid_delay_57;
      io_dotOut_valid_delay_59 <= io_dotOut_valid_delay_58;
      io_dotOut_valid_delay_60 <= io_dotOut_valid_delay_59;
      io_dotOut_valid_delay_61 <= io_dotOut_valid_delay_60;
      io_dotOut_valid_delay_62 <= io_dotOut_valid_delay_61;
      io_dotOut_valid_delay_63 <= io_dotOut_valid_delay_62;
      io_dotOut_valid_delay_64 <= io_dotOut_valid_delay_63;
      io_dotOut_valid_delay_65 <= io_dotOut_valid_delay_64;
      io_dotOut_valid_delay_66 <= io_dotOut_valid_delay_65;
      io_dotOut_valid_delay_67 <= io_dotOut_valid_delay_66;
      io_dotOut_valid_delay_68 <= io_dotOut_valid_delay_67;
      io_dotOut_valid_delay_69 <= io_dotOut_valid_delay_68;
      io_dotOut_valid_delay_70 <= io_dotOut_valid_delay_69;
      io_dotOut_valid_delay_71 <= io_dotOut_valid_delay_70;
      io_dotOut_valid_delay_72 <= io_dotOut_valid_delay_71;
      io_dotOut_valid_delay_73 <= io_dotOut_valid_delay_72;
      io_dotOut_valid_delay_74 <= io_dotOut_valid_delay_73;
      io_dotOut_valid_delay_75 <= io_dotOut_valid_delay_74;
      io_dotOut_valid_delay_76 <= io_dotOut_valid_delay_75;
      io_dotOut_valid_delay_77 <= io_dotOut_valid_delay_76;
      io_dotOut_valid_delay_78 <= io_dotOut_valid_delay_77;
      io_dotOut_valid_delay_79 <= io_dotOut_valid_delay_78;
      io_dotOut_valid_delay_80 <= io_dotOut_valid_delay_79;
      io_dotOut_valid_delay_81 <= io_dotOut_valid_delay_80;
      io_dotOut_valid_delay_82 <= io_dotOut_valid_delay_81;
      io_dotOut_valid_delay_83 <= io_dotOut_valid_delay_82;
      io_dotOut_valid_delay_84 <= io_dotOut_valid_delay_83;
      io_dotOut_valid_delay_85 <= io_dotOut_valid_delay_84;
      io_dotOut_valid_delay_86 <= io_dotOut_valid_delay_85;
      io_dotOut_valid_delay_87 <= io_dotOut_valid_delay_86;
      io_dotOut_valid_delay_88 <= io_dotOut_valid_delay_87;
      io_dotOut_valid_delay_89 <= io_dotOut_valid_delay_88;
      io_dotOut_valid_delay_90 <= io_dotOut_valid_delay_89;
      io_dotOut_valid_delay_91 <= io_dotOut_valid_delay_90;
      io_dotOut_valid_delay_92 <= io_dotOut_valid_delay_91;
      io_dotOut_valid_delay_93 <= io_dotOut_valid_delay_92;
      io_dotOut_valid_delay_94 <= io_dotOut_valid_delay_93;
      io_dotOut_valid_delay_95 <= io_dotOut_valid_delay_94;
      io_dotOut_valid_delay_96 <= io_dotOut_valid_delay_95;
      io_dotOut_valid_delay_97 <= io_dotOut_valid_delay_96;
      io_dotOut_valid_delay_98 <= io_dotOut_valid_delay_97;
      io_dotOut_valid_delay_99 <= io_dotOut_valid_delay_98;
      io_dotOut_valid_delay_100 <= io_dotOut_valid_delay_99;
      io_dotOut_valid_delay_101 <= io_dotOut_valid_delay_100;
      io_dotOut_valid_delay_102 <= io_dotOut_valid_delay_101;
      io_dotOut_valid_delay_103 <= io_dotOut_valid_delay_102;
      io_dotOut_valid_delay_104 <= io_dotOut_valid_delay_103;
      io_dotOut_valid_delay_105 <= io_dotOut_valid_delay_104;
      io_dotOut_valid_delay_106 <= io_dotOut_valid_delay_105;
      io_dotOut_valid_delay_107 <= io_dotOut_valid_delay_106;
      io_dotOut_valid_delay_108 <= io_dotOut_valid_delay_107;
      io_dotOut_valid_delay_109 <= io_dotOut_valid_delay_108;
      io_dotOut_valid_delay_110 <= io_dotOut_valid_delay_109;
      io_dotOut_valid_delay_111 <= io_dotOut_valid_delay_110;
      io_dotOut_valid_delay_112 <= io_dotOut_valid_delay_111;
      io_dotOut_valid_delay_113 <= io_dotOut_valid_delay_112;
      io_dotOut_valid_delay_114 <= io_dotOut_valid_delay_113;
      io_dotOut_valid_delay_115 <= io_dotOut_valid_delay_114;
      io_dotOut_valid_delay_116 <= io_dotOut_valid_delay_115;
      io_dotOut_valid_delay_117 <= io_dotOut_valid_delay_116;
      io_dotOut_valid_delay_118 <= io_dotOut_valid_delay_117;
      io_dotOut_valid_delay_119 <= io_dotOut_valid_delay_118;
      io_dotOut_valid_delay_120 <= io_dotOut_valid_delay_119;
      io_dotOut_valid_delay_121 <= io_dotOut_valid_delay_120;
      io_dotOut_valid_delay_122 <= io_dotOut_valid_delay_121;
      io_dotOut_valid_delay_123 <= io_dotOut_valid_delay_122;
      io_dotOut_valid_delay_124 <= io_dotOut_valid_delay_123;
      io_dotOut_valid_delay_125 <= io_dotOut_valid_delay_124;
      io_dotOut_valid_delay_126 <= io_dotOut_valid_delay_125;
      io_dotOut_valid_delay_127 <= io_dotOut_valid_delay_126;
      io_dotOut_valid_delay_128 <= io_dotOut_valid_delay_127;
      io_dotOut_valid_delay_129 <= io_dotOut_valid_delay_128;
      io_dotOut_valid_delay_130 <= io_dotOut_valid_delay_129;
      io_dotOut_valid_delay_131 <= io_dotOut_valid_delay_130;
      io_dotOut_valid_delay_132 <= io_dotOut_valid_delay_131;
      io_dotOut_valid_delay_133 <= io_dotOut_valid_delay_132;
      io_dotOut_valid_delay_134 <= io_dotOut_valid_delay_133;
      io_dotOut_valid_delay_135 <= io_dotOut_valid_delay_134;
      io_dotOut_valid_delay_136 <= io_dotOut_valid_delay_135;
      io_dotOut_valid_delay_137 <= io_dotOut_valid_delay_136;
      io_dotOut_valid_delay_138 <= io_dotOut_valid_delay_137;
      io_dotOut_valid_delay_139 <= io_dotOut_valid_delay_138;
      io_dotOut_valid_delay_140 <= io_dotOut_valid_delay_139;
      io_dotOut_valid_delay_141 <= io_dotOut_valid_delay_140;
      io_dotOut_valid_delay_142 <= io_dotOut_valid_delay_141;
      io_dotOut_valid_delay_143 <= io_dotOut_valid_delay_142;
      io_dotOut_valid_delay_144 <= io_dotOut_valid_delay_143;
      io_dotOut_valid_delay_145 <= io_dotOut_valid_delay_144;
      io_dotOut_valid_delay_146 <= io_dotOut_valid_delay_145;
      io_dotOut_valid_delay_147 <= io_dotOut_valid_delay_146;
      io_dotOut_valid_delay_148 <= io_dotOut_valid_delay_147;
      io_dotOut_valid_delay_149 <= io_dotOut_valid_delay_148;
      io_dotOut_valid_delay_150 <= io_dotOut_valid_delay_149;
      io_dotOut_valid_delay_151 <= io_dotOut_valid_delay_150;
      io_dotOut_valid_delay_152 <= io_dotOut_valid_delay_151;
      io_dotOut_valid_delay_153 <= io_dotOut_valid_delay_152;
      io_dotOut_valid_delay_154 <= io_dotOut_valid_delay_153;
      io_dotOut_valid_delay_155 <= io_dotOut_valid_delay_154;
      io_dotOut_valid_delay_156 <= io_dotOut_valid_delay_155;
      io_dotOut_valid_delay_157 <= io_dotOut_valid_delay_156;
      io_dotOut_valid_delay_158 <= io_dotOut_valid_delay_157;
      io_dotOut_valid_delay_159 <= io_dotOut_valid_delay_158;
      io_dotOut_valid_delay_160 <= io_dotOut_valid_delay_159;
      io_dotOut_valid_delay_161 <= io_dotOut_valid_delay_160;
      io_dotOut_valid_delay_162 <= io_dotOut_valid_delay_161;
      io_dotOut_valid_delay_163 <= io_dotOut_valid_delay_162;
      io_dotOut_valid_delay_164 <= io_dotOut_valid_delay_163;
      io_dotOut_valid_delay_165 <= io_dotOut_valid_delay_164;
      io_dotOut_valid_delay_166 <= io_dotOut_valid_delay_165;
      io_dotOut_valid_delay_167 <= io_dotOut_valid_delay_166;
      io_dotOut_valid_delay_168 <= io_dotOut_valid_delay_167;
      io_dotOut_valid_delay_169 <= io_dotOut_valid_delay_168;
      io_dotOut_valid_delay_170 <= io_dotOut_valid_delay_169;
      io_dotOut_valid_delay_171 <= io_dotOut_valid_delay_170;
      io_dotOut_valid_delay_172 <= io_dotOut_valid_delay_171;
      io_dotOut_valid_delay_173 <= io_dotOut_valid_delay_172;
      io_dotOut_valid_delay_174 <= io_dotOut_valid_delay_173;
      io_dotOut_valid_delay_175 <= io_dotOut_valid_delay_174;
      io_dotOut_valid_delay_176 <= io_dotOut_valid_delay_175;
      io_dotOut_valid_delay_177 <= io_dotOut_valid_delay_176;
      io_dotOut_valid_delay_178 <= io_dotOut_valid_delay_177;
      io_dotOut_valid_delay_179 <= io_dotOut_valid_delay_178;
      io_dotOut_valid_delay_180 <= io_dotOut_valid_delay_179;
      io_dotOut_valid_delay_181 <= io_dotOut_valid_delay_180;
      io_dotOut_valid_delay_182 <= io_dotOut_valid_delay_181;
      io_dotOut_valid_delay_183 <= io_dotOut_valid_delay_182;
      io_dotOut_valid_delay_184 <= io_dotOut_valid_delay_183;
      io_dotOut_valid_delay_185 <= io_dotOut_valid_delay_184;
      io_dotOut_valid_delay_186 <= io_dotOut_valid_delay_185;
      io_dotOut_valid_delay_187 <= io_dotOut_valid_delay_186;
      io_dotOut_valid_delay_188 <= io_dotOut_valid_delay_187;
      io_dotOut_valid_delay_189 <= io_dotOut_valid_delay_188;
      io_dotOut_valid_delay_190 <= io_dotOut_valid_delay_189;
      io_dotOut_valid_delay_191 <= io_dotOut_valid_delay_190;
      io_dotOut_valid_delay_192 <= io_dotOut_valid_delay_191;
      io_dotOut_valid_delay_193 <= io_dotOut_valid_delay_192;
      io_dotOut_valid_delay_194 <= io_dotOut_valid_delay_193;
      io_dotOut_valid_delay_195 <= io_dotOut_valid_delay_194;
      io_dotOut_valid_delay_196 <= io_dotOut_valid_delay_195;
      io_dotOut_valid_delay_197 <= io_dotOut_valid_delay_196;
      io_dotOut_valid_delay_198 <= io_dotOut_valid_delay_197;
      io_dotOut_valid_delay_199 <= io_dotOut_valid_delay_198;
      io_dotOut_valid_delay_200 <= io_dotOut_valid_delay_199;
      io_dotOut_valid_delay_201 <= io_dotOut_valid_delay_200;
      io_dotOut_valid_delay_202 <= io_dotOut_valid_delay_201;
      io_dotOut_valid_delay_203 <= io_dotOut_valid_delay_202;
      io_dotOut_valid_delay_204 <= io_dotOut_valid_delay_203;
      io_dotOut_valid_delay_205 <= io_dotOut_valid_delay_204;
      io_dotOut_valid_delay_206 <= io_dotOut_valid_delay_205;
      io_dotOut_valid_delay_207 <= io_dotOut_valid_delay_206;
      io_dotOut_valid_delay_208 <= io_dotOut_valid_delay_207;
      io_dotOut_valid_delay_209 <= io_dotOut_valid_delay_208;
      io_dotOut_valid_delay_210 <= io_dotOut_valid_delay_209;
      io_dotOut_valid_delay_211 <= io_dotOut_valid_delay_210;
      io_dotOut_valid_delay_212 <= io_dotOut_valid_delay_211;
      io_dotOut_valid_delay_213 <= io_dotOut_valid_delay_212;
      io_dotOut_valid_delay_214 <= io_dotOut_valid_delay_213;
      io_dotOut_valid_delay_215 <= io_dotOut_valid_delay_214;
      io_dotOut_valid_delay_216 <= io_dotOut_valid_delay_215;
      io_dotOut_valid_delay_217 <= io_dotOut_valid_delay_216;
      io_dotOut_valid_delay_218 <= io_dotOut_valid_delay_217;
      io_dotOut_valid_delay_219 <= io_dotOut_valid_delay_218;
      io_dotOut_valid_delay_220 <= io_dotOut_valid_delay_219;
      io_dotOut_valid_delay_221 <= io_dotOut_valid_delay_220;
      io_dotOut_valid_delay_222 <= io_dotOut_valid_delay_221;
      io_dotOut_valid_delay_223 <= io_dotOut_valid_delay_222;
      io_dotOut_valid_delay_224 <= io_dotOut_valid_delay_223;
      io_dotOut_valid_delay_225 <= io_dotOut_valid_delay_224;
      io_dotOut_valid_delay_226 <= io_dotOut_valid_delay_225;
      io_dotOut_valid_delay_227 <= io_dotOut_valid_delay_226;
      io_dotOut_valid_delay_228 <= io_dotOut_valid_delay_227;
      io_dotOut_valid_delay_229 <= io_dotOut_valid_delay_228;
      io_dotOut_valid_delay_230 <= io_dotOut_valid_delay_229;
      io_dotOut_valid_delay_231 <= io_dotOut_valid_delay_230;
      io_dotOut_valid_delay_232 <= io_dotOut_valid_delay_231;
      io_dotOut_valid_delay_233 <= io_dotOut_valid_delay_232;
      io_dotOut_valid_delay_234 <= io_dotOut_valid_delay_233;
      io_dotOut_valid_delay_235 <= io_dotOut_valid_delay_234;
      io_dotOut_valid_delay_236 <= io_dotOut_valid_delay_235;
      io_dotOut_valid_delay_237 <= io_dotOut_valid_delay_236;
      io_dotOut_valid_delay_238 <= io_dotOut_valid_delay_237;
      io_dotOut_valid_delay_239 <= io_dotOut_valid_delay_238;
      io_dotOut_valid_delay_240 <= io_dotOut_valid_delay_239;
      io_dotOut_valid_delay_241 <= io_dotOut_valid_delay_240;
      io_dotOut_valid_delay_242 <= io_dotOut_valid_delay_241;
      io_dotOut_valid_delay_243 <= io_dotOut_valid_delay_242;
      io_dotOut_valid_delay_244 <= io_dotOut_valid_delay_243;
      io_dotOut_valid_delay_245 <= io_dotOut_valid_delay_244;
      io_dotOut_valid_delay_246 <= io_dotOut_valid_delay_245;
      dotOutVldDly <= io_dotOut_valid_delay_246;
      dotOutVldDly_delay_1 <= dotOutVldDly;
      dotOutVldDly_delay_2 <= dotOutVldDly_delay_1;
      dotOutVldDly_delay_3 <= dotOutVldDly_delay_2;
      dotOutVldDly_delay_4 <= dotOutVldDly_delay_3;
      dotOutVldDly_delay_5 <= dotOutVldDly_delay_4;
      dotOutVldDly_delay_6 <= dotOutVldDly_delay_5;
      dotOutVldDly_delay_7 <= dotOutVldDly_delay_6;
      dotOutVldDly_delay_8 <= dotOutVldDly_delay_7;
      dotOutVldDly_delay_9 <= dotOutVldDly_delay_8;
      dotOutVldDly_delay_10 <= dotOutVldDly_delay_9;
      dotOutVldDly_delay_11 <= dotOutVldDly_delay_10;
      dotOutVldDly_delay_12 <= dotOutVldDly_delay_11;
      dotOutVldDly_delay_13 <= dotOutVldDly_delay_12;
      dotOutVldDly_delay_14 <= dotOutVldDly_delay_13;
      dotOutVldDly_delay_15 <= dotOutVldDly_delay_14;
      dotOutVldDly_delay_16 <= dotOutVldDly_delay_15;
      dotOutVldDly_delay_17 <= dotOutVldDly_delay_16;
      dotOutVldDly_delay_18 <= dotOutVldDly_delay_17;
      dotOutVldDly_delay_19 <= dotOutVldDly_delay_18;
      dotOutVldDly_delay_20 <= dotOutVldDly_delay_19;
      dotOutVldDly_delay_21 <= dotOutVldDly_delay_20;
      dotOutVldDly_delay_22 <= dotOutVldDly_delay_21;
      dotOutVldDly_delay_23 <= dotOutVldDly_delay_22;
      dotOutVldDly_delay_24 <= dotOutVldDly_delay_23;
      dotOutVldDly_delay_25 <= dotOutVldDly_delay_24;
      dotOutVldDly_delay_26 <= dotOutVldDly_delay_25;
      dotOutVldDly_delay_27 <= dotOutVldDly_delay_26;
      dotOutVldDly_delay_28 <= dotOutVldDly_delay_27;
      dotOutVldDly_delay_29 <= dotOutVldDly_delay_28;
      dotOutVldDly_delay_30 <= dotOutVldDly_delay_29;
      dotOutVldDly_delay_31 <= dotOutVldDly_delay_30;
      dotOutVldDly_delay_32 <= dotOutVldDly_delay_31;
      dotOutVldDly_delay_33 <= dotOutVldDly_delay_32;
      dotOutVldDly_delay_34 <= dotOutVldDly_delay_33;
      dotOutVldDly_delay_35 <= dotOutVldDly_delay_34;
      dotOutVldDly_delay_36 <= dotOutVldDly_delay_35;
      dotOutVldDly_delay_37 <= dotOutVldDly_delay_36;
      dotOutVldDly_delay_38 <= dotOutVldDly_delay_37;
      dotOutVldDly_delay_39 <= dotOutVldDly_delay_38;
      dotOutVldDly_delay_40 <= dotOutVldDly_delay_39;
      dotOutVldDly_delay_41 <= dotOutVldDly_delay_40;
      dotOutVldDly_delay_42 <= dotOutVldDly_delay_41;
      dotOutVldDly_delay_43 <= dotOutVldDly_delay_42;
      dotOutVldDly_delay_44 <= dotOutVldDly_delay_43;
      dotOutVldDly_delay_45 <= dotOutVldDly_delay_44;
      dotOutVldDly_delay_46 <= dotOutVldDly_delay_45;
      dotOutVldDly_delay_47 <= dotOutVldDly_delay_46;
      dotOutVldDly_delay_48 <= dotOutVldDly_delay_47;
      dotOutVldDly_delay_49 <= dotOutVldDly_delay_48;
      dotOutVldDly_delay_50 <= dotOutVldDly_delay_49;
      dotOutVldDly_delay_51 <= dotOutVldDly_delay_50;
      dotOutVldDly_delay_52 <= dotOutVldDly_delay_51;
      dotOutVldDly_delay_53 <= dotOutVldDly_delay_52;
      dotOutVldDly_delay_54 <= dotOutVldDly_delay_53;
      dotOutVldDly_delay_55 <= dotOutVldDly_delay_54;
      dotOutVldDly_delay_56 <= dotOutVldDly_delay_55;
      dotOutVldDly_delay_57 <= dotOutVldDly_delay_56;
      dotOutVldDly_delay_58 <= dotOutVldDly_delay_57;
      dotOutVldDly_delay_59 <= dotOutVldDly_delay_58;
      dotOutVldDly_delay_60 <= dotOutVldDly_delay_59;
      dotOutVldDly_delay_61 <= dotOutVldDly_delay_60;
      dotOutVldDly_delay_62 <= dotOutVldDly_delay_61;
      dotOutVldDly_delay_63 <= dotOutVldDly_delay_62;
      dotOutVldDly2 <= dotOutVldDly_delay_63;
      if(io_qkNorm_fire) begin
        t_5 <= (t_5 + 8'h01);
      end
      if((io_dotOut_valid && (io_dotOut_tuser == 6'h05))) begin
        t_8 <= (t_8 + 7'h01);
      end
      if((t_io_push_valid && streamFifo_17_io_push_ready)) begin
        t_io_push_payload <= (t_io_push_payload + 7'h01);
        if((t_io_push_payload == 7'h7f)) begin
          t_io_push_valid <= 1'b0;
        end
      end
      if(((io_dotOut_valid && (io_dotOut_tuser == 6'h05)) && (t_8 == 7'h0))) begin
        t_io_push_valid <= 1'b1;
        t_io_push_payload <= 7'h0;
      end
      if((io_dotOut_valid && (io_dotOut_tuser == 6'h06))) begin
        t_10 <= (t_10 + 7'h01);
      end
      if((t_io_push_valid_1 && streamFifo_18_io_push_ready)) begin
        t_io_push_payload_1 <= (t_io_push_payload_1 + 7'h01);
        if((t_io_push_payload_1 == 7'h7f)) begin
          t_io_push_valid_1 <= 1'b0;
        end
      end
      if(((io_dotOut_valid && (io_dotOut_tuser == 6'h06)) && (t_10 == 7'h0))) begin
        t_io_push_valid_1 <= 1'b1;
        t_io_push_payload_1 <= 7'h0;
      end
    end
  end

  always @(posedge clk) begin
    io_dotOut_delay_1_tdata <= io_dotOut_tdata;
    io_dotOut_delay_1_tuser <= io_dotOut_tuser;
    io_dotOut_delay_2_tdata <= io_dotOut_delay_1_tdata;
    io_dotOut_delay_2_tuser <= io_dotOut_delay_1_tuser;
    io_dotOut_delay_3_tdata <= io_dotOut_delay_2_tdata;
    io_dotOut_delay_3_tuser <= io_dotOut_delay_2_tuser;
    io_dotOut_delay_4_tdata <= io_dotOut_delay_3_tdata;
    io_dotOut_delay_4_tuser <= io_dotOut_delay_3_tuser;
    io_dotOut_delay_5_tdata <= io_dotOut_delay_4_tdata;
    io_dotOut_delay_5_tuser <= io_dotOut_delay_4_tuser;
    io_dotOut_delay_6_tdata <= io_dotOut_delay_5_tdata;
    io_dotOut_delay_6_tuser <= io_dotOut_delay_5_tuser;
    io_dotOut_delay_7_tdata <= io_dotOut_delay_6_tdata;
    io_dotOut_delay_7_tuser <= io_dotOut_delay_6_tuser;
    io_dotOut_delay_8_tdata <= io_dotOut_delay_7_tdata;
    io_dotOut_delay_8_tuser <= io_dotOut_delay_7_tuser;
    io_dotOut_delay_9_tdata <= io_dotOut_delay_8_tdata;
    io_dotOut_delay_9_tuser <= io_dotOut_delay_8_tuser;
    io_dotOut_delay_10_tdata <= io_dotOut_delay_9_tdata;
    io_dotOut_delay_10_tuser <= io_dotOut_delay_9_tuser;
    io_dotOut_delay_11_tdata <= io_dotOut_delay_10_tdata;
    io_dotOut_delay_11_tuser <= io_dotOut_delay_10_tuser;
    io_dotOut_delay_12_tdata <= io_dotOut_delay_11_tdata;
    io_dotOut_delay_12_tuser <= io_dotOut_delay_11_tuser;
    io_dotOut_delay_13_tdata <= io_dotOut_delay_12_tdata;
    io_dotOut_delay_13_tuser <= io_dotOut_delay_12_tuser;
    io_dotOut_delay_14_tdata <= io_dotOut_delay_13_tdata;
    io_dotOut_delay_14_tuser <= io_dotOut_delay_13_tuser;
    io_dotOut_delay_15_tdata <= io_dotOut_delay_14_tdata;
    io_dotOut_delay_15_tuser <= io_dotOut_delay_14_tuser;
    io_dotOut_delay_16_tdata <= io_dotOut_delay_15_tdata;
    io_dotOut_delay_16_tuser <= io_dotOut_delay_15_tuser;
    io_dotOut_delay_17_tdata <= io_dotOut_delay_16_tdata;
    io_dotOut_delay_17_tuser <= io_dotOut_delay_16_tuser;
    io_dotOut_delay_18_tdata <= io_dotOut_delay_17_tdata;
    io_dotOut_delay_18_tuser <= io_dotOut_delay_17_tuser;
    io_dotOut_delay_19_tdata <= io_dotOut_delay_18_tdata;
    io_dotOut_delay_19_tuser <= io_dotOut_delay_18_tuser;
    io_dotOut_delay_20_tdata <= io_dotOut_delay_19_tdata;
    io_dotOut_delay_20_tuser <= io_dotOut_delay_19_tuser;
    io_dotOut_delay_21_tdata <= io_dotOut_delay_20_tdata;
    io_dotOut_delay_21_tuser <= io_dotOut_delay_20_tuser;
    io_dotOut_delay_22_tdata <= io_dotOut_delay_21_tdata;
    io_dotOut_delay_22_tuser <= io_dotOut_delay_21_tuser;
    io_dotOut_delay_23_tdata <= io_dotOut_delay_22_tdata;
    io_dotOut_delay_23_tuser <= io_dotOut_delay_22_tuser;
    io_dotOut_delay_24_tdata <= io_dotOut_delay_23_tdata;
    io_dotOut_delay_24_tuser <= io_dotOut_delay_23_tuser;
    io_dotOut_delay_25_tdata <= io_dotOut_delay_24_tdata;
    io_dotOut_delay_25_tuser <= io_dotOut_delay_24_tuser;
    io_dotOut_delay_26_tdata <= io_dotOut_delay_25_tdata;
    io_dotOut_delay_26_tuser <= io_dotOut_delay_25_tuser;
    io_dotOut_delay_27_tdata <= io_dotOut_delay_26_tdata;
    io_dotOut_delay_27_tuser <= io_dotOut_delay_26_tuser;
    io_dotOut_delay_28_tdata <= io_dotOut_delay_27_tdata;
    io_dotOut_delay_28_tuser <= io_dotOut_delay_27_tuser;
    io_dotOut_delay_29_tdata <= io_dotOut_delay_28_tdata;
    io_dotOut_delay_29_tuser <= io_dotOut_delay_28_tuser;
    io_dotOut_delay_30_tdata <= io_dotOut_delay_29_tdata;
    io_dotOut_delay_30_tuser <= io_dotOut_delay_29_tuser;
    io_dotOut_delay_31_tdata <= io_dotOut_delay_30_tdata;
    io_dotOut_delay_31_tuser <= io_dotOut_delay_30_tuser;
    io_dotOut_delay_32_tdata <= io_dotOut_delay_31_tdata;
    io_dotOut_delay_32_tuser <= io_dotOut_delay_31_tuser;
    io_dotOut_delay_33_tdata <= io_dotOut_delay_32_tdata;
    io_dotOut_delay_33_tuser <= io_dotOut_delay_32_tuser;
    io_dotOut_delay_34_tdata <= io_dotOut_delay_33_tdata;
    io_dotOut_delay_34_tuser <= io_dotOut_delay_33_tuser;
    io_dotOut_delay_35_tdata <= io_dotOut_delay_34_tdata;
    io_dotOut_delay_35_tuser <= io_dotOut_delay_34_tuser;
    io_dotOut_delay_36_tdata <= io_dotOut_delay_35_tdata;
    io_dotOut_delay_36_tuser <= io_dotOut_delay_35_tuser;
    io_dotOut_delay_37_tdata <= io_dotOut_delay_36_tdata;
    io_dotOut_delay_37_tuser <= io_dotOut_delay_36_tuser;
    io_dotOut_delay_38_tdata <= io_dotOut_delay_37_tdata;
    io_dotOut_delay_38_tuser <= io_dotOut_delay_37_tuser;
    io_dotOut_delay_39_tdata <= io_dotOut_delay_38_tdata;
    io_dotOut_delay_39_tuser <= io_dotOut_delay_38_tuser;
    io_dotOut_delay_40_tdata <= io_dotOut_delay_39_tdata;
    io_dotOut_delay_40_tuser <= io_dotOut_delay_39_tuser;
    io_dotOut_delay_41_tdata <= io_dotOut_delay_40_tdata;
    io_dotOut_delay_41_tuser <= io_dotOut_delay_40_tuser;
    io_dotOut_delay_42_tdata <= io_dotOut_delay_41_tdata;
    io_dotOut_delay_42_tuser <= io_dotOut_delay_41_tuser;
    io_dotOut_delay_43_tdata <= io_dotOut_delay_42_tdata;
    io_dotOut_delay_43_tuser <= io_dotOut_delay_42_tuser;
    io_dotOut_delay_44_tdata <= io_dotOut_delay_43_tdata;
    io_dotOut_delay_44_tuser <= io_dotOut_delay_43_tuser;
    io_dotOut_delay_45_tdata <= io_dotOut_delay_44_tdata;
    io_dotOut_delay_45_tuser <= io_dotOut_delay_44_tuser;
    io_dotOut_delay_46_tdata <= io_dotOut_delay_45_tdata;
    io_dotOut_delay_46_tuser <= io_dotOut_delay_45_tuser;
    io_dotOut_delay_47_tdata <= io_dotOut_delay_46_tdata;
    io_dotOut_delay_47_tuser <= io_dotOut_delay_46_tuser;
    io_dotOut_delay_48_tdata <= io_dotOut_delay_47_tdata;
    io_dotOut_delay_48_tuser <= io_dotOut_delay_47_tuser;
    io_dotOut_delay_49_tdata <= io_dotOut_delay_48_tdata;
    io_dotOut_delay_49_tuser <= io_dotOut_delay_48_tuser;
    io_dotOut_delay_50_tdata <= io_dotOut_delay_49_tdata;
    io_dotOut_delay_50_tuser <= io_dotOut_delay_49_tuser;
    io_dotOut_delay_51_tdata <= io_dotOut_delay_50_tdata;
    io_dotOut_delay_51_tuser <= io_dotOut_delay_50_tuser;
    io_dotOut_delay_52_tdata <= io_dotOut_delay_51_tdata;
    io_dotOut_delay_52_tuser <= io_dotOut_delay_51_tuser;
    io_dotOut_delay_53_tdata <= io_dotOut_delay_52_tdata;
    io_dotOut_delay_53_tuser <= io_dotOut_delay_52_tuser;
    io_dotOut_delay_54_tdata <= io_dotOut_delay_53_tdata;
    io_dotOut_delay_54_tuser <= io_dotOut_delay_53_tuser;
    io_dotOut_delay_55_tdata <= io_dotOut_delay_54_tdata;
    io_dotOut_delay_55_tuser <= io_dotOut_delay_54_tuser;
    io_dotOut_delay_56_tdata <= io_dotOut_delay_55_tdata;
    io_dotOut_delay_56_tuser <= io_dotOut_delay_55_tuser;
    io_dotOut_delay_57_tdata <= io_dotOut_delay_56_tdata;
    io_dotOut_delay_57_tuser <= io_dotOut_delay_56_tuser;
    io_dotOut_delay_58_tdata <= io_dotOut_delay_57_tdata;
    io_dotOut_delay_58_tuser <= io_dotOut_delay_57_tuser;
    io_dotOut_delay_59_tdata <= io_dotOut_delay_58_tdata;
    io_dotOut_delay_59_tuser <= io_dotOut_delay_58_tuser;
    io_dotOut_delay_60_tdata <= io_dotOut_delay_59_tdata;
    io_dotOut_delay_60_tuser <= io_dotOut_delay_59_tuser;
    io_dotOut_delay_61_tdata <= io_dotOut_delay_60_tdata;
    io_dotOut_delay_61_tuser <= io_dotOut_delay_60_tuser;
    io_dotOut_delay_62_tdata <= io_dotOut_delay_61_tdata;
    io_dotOut_delay_62_tuser <= io_dotOut_delay_61_tuser;
    io_dotOut_delay_63_tdata <= io_dotOut_delay_62_tdata;
    io_dotOut_delay_63_tuser <= io_dotOut_delay_62_tuser;
    io_dotOut_delay_64_tdata <= io_dotOut_delay_63_tdata;
    io_dotOut_delay_64_tuser <= io_dotOut_delay_63_tuser;
    io_dotOut_delay_65_tdata <= io_dotOut_delay_64_tdata;
    io_dotOut_delay_65_tuser <= io_dotOut_delay_64_tuser;
    io_dotOut_delay_66_tdata <= io_dotOut_delay_65_tdata;
    io_dotOut_delay_66_tuser <= io_dotOut_delay_65_tuser;
    io_dotOut_delay_67_tdata <= io_dotOut_delay_66_tdata;
    io_dotOut_delay_67_tuser <= io_dotOut_delay_66_tuser;
    io_dotOut_delay_68_tdata <= io_dotOut_delay_67_tdata;
    io_dotOut_delay_68_tuser <= io_dotOut_delay_67_tuser;
    io_dotOut_delay_69_tdata <= io_dotOut_delay_68_tdata;
    io_dotOut_delay_69_tuser <= io_dotOut_delay_68_tuser;
    io_dotOut_delay_70_tdata <= io_dotOut_delay_69_tdata;
    io_dotOut_delay_70_tuser <= io_dotOut_delay_69_tuser;
    io_dotOut_delay_71_tdata <= io_dotOut_delay_70_tdata;
    io_dotOut_delay_71_tuser <= io_dotOut_delay_70_tuser;
    io_dotOut_delay_72_tdata <= io_dotOut_delay_71_tdata;
    io_dotOut_delay_72_tuser <= io_dotOut_delay_71_tuser;
    io_dotOut_delay_73_tdata <= io_dotOut_delay_72_tdata;
    io_dotOut_delay_73_tuser <= io_dotOut_delay_72_tuser;
    io_dotOut_delay_74_tdata <= io_dotOut_delay_73_tdata;
    io_dotOut_delay_74_tuser <= io_dotOut_delay_73_tuser;
    io_dotOut_delay_75_tdata <= io_dotOut_delay_74_tdata;
    io_dotOut_delay_75_tuser <= io_dotOut_delay_74_tuser;
    io_dotOut_delay_76_tdata <= io_dotOut_delay_75_tdata;
    io_dotOut_delay_76_tuser <= io_dotOut_delay_75_tuser;
    io_dotOut_delay_77_tdata <= io_dotOut_delay_76_tdata;
    io_dotOut_delay_77_tuser <= io_dotOut_delay_76_tuser;
    io_dotOut_delay_78_tdata <= io_dotOut_delay_77_tdata;
    io_dotOut_delay_78_tuser <= io_dotOut_delay_77_tuser;
    io_dotOut_delay_79_tdata <= io_dotOut_delay_78_tdata;
    io_dotOut_delay_79_tuser <= io_dotOut_delay_78_tuser;
    io_dotOut_delay_80_tdata <= io_dotOut_delay_79_tdata;
    io_dotOut_delay_80_tuser <= io_dotOut_delay_79_tuser;
    io_dotOut_delay_81_tdata <= io_dotOut_delay_80_tdata;
    io_dotOut_delay_81_tuser <= io_dotOut_delay_80_tuser;
    io_dotOut_delay_82_tdata <= io_dotOut_delay_81_tdata;
    io_dotOut_delay_82_tuser <= io_dotOut_delay_81_tuser;
    io_dotOut_delay_83_tdata <= io_dotOut_delay_82_tdata;
    io_dotOut_delay_83_tuser <= io_dotOut_delay_82_tuser;
    io_dotOut_delay_84_tdata <= io_dotOut_delay_83_tdata;
    io_dotOut_delay_84_tuser <= io_dotOut_delay_83_tuser;
    io_dotOut_delay_85_tdata <= io_dotOut_delay_84_tdata;
    io_dotOut_delay_85_tuser <= io_dotOut_delay_84_tuser;
    io_dotOut_delay_86_tdata <= io_dotOut_delay_85_tdata;
    io_dotOut_delay_86_tuser <= io_dotOut_delay_85_tuser;
    io_dotOut_delay_87_tdata <= io_dotOut_delay_86_tdata;
    io_dotOut_delay_87_tuser <= io_dotOut_delay_86_tuser;
    io_dotOut_delay_88_tdata <= io_dotOut_delay_87_tdata;
    io_dotOut_delay_88_tuser <= io_dotOut_delay_87_tuser;
    io_dotOut_delay_89_tdata <= io_dotOut_delay_88_tdata;
    io_dotOut_delay_89_tuser <= io_dotOut_delay_88_tuser;
    io_dotOut_delay_90_tdata <= io_dotOut_delay_89_tdata;
    io_dotOut_delay_90_tuser <= io_dotOut_delay_89_tuser;
    io_dotOut_delay_91_tdata <= io_dotOut_delay_90_tdata;
    io_dotOut_delay_91_tuser <= io_dotOut_delay_90_tuser;
    io_dotOut_delay_92_tdata <= io_dotOut_delay_91_tdata;
    io_dotOut_delay_92_tuser <= io_dotOut_delay_91_tuser;
    io_dotOut_delay_93_tdata <= io_dotOut_delay_92_tdata;
    io_dotOut_delay_93_tuser <= io_dotOut_delay_92_tuser;
    io_dotOut_delay_94_tdata <= io_dotOut_delay_93_tdata;
    io_dotOut_delay_94_tuser <= io_dotOut_delay_93_tuser;
    io_dotOut_delay_95_tdata <= io_dotOut_delay_94_tdata;
    io_dotOut_delay_95_tuser <= io_dotOut_delay_94_tuser;
    io_dotOut_delay_96_tdata <= io_dotOut_delay_95_tdata;
    io_dotOut_delay_96_tuser <= io_dotOut_delay_95_tuser;
    io_dotOut_delay_97_tdata <= io_dotOut_delay_96_tdata;
    io_dotOut_delay_97_tuser <= io_dotOut_delay_96_tuser;
    io_dotOut_delay_98_tdata <= io_dotOut_delay_97_tdata;
    io_dotOut_delay_98_tuser <= io_dotOut_delay_97_tuser;
    io_dotOut_delay_99_tdata <= io_dotOut_delay_98_tdata;
    io_dotOut_delay_99_tuser <= io_dotOut_delay_98_tuser;
    io_dotOut_delay_100_tdata <= io_dotOut_delay_99_tdata;
    io_dotOut_delay_100_tuser <= io_dotOut_delay_99_tuser;
    io_dotOut_delay_101_tdata <= io_dotOut_delay_100_tdata;
    io_dotOut_delay_101_tuser <= io_dotOut_delay_100_tuser;
    io_dotOut_delay_102_tdata <= io_dotOut_delay_101_tdata;
    io_dotOut_delay_102_tuser <= io_dotOut_delay_101_tuser;
    io_dotOut_delay_103_tdata <= io_dotOut_delay_102_tdata;
    io_dotOut_delay_103_tuser <= io_dotOut_delay_102_tuser;
    io_dotOut_delay_104_tdata <= io_dotOut_delay_103_tdata;
    io_dotOut_delay_104_tuser <= io_dotOut_delay_103_tuser;
    io_dotOut_delay_105_tdata <= io_dotOut_delay_104_tdata;
    io_dotOut_delay_105_tuser <= io_dotOut_delay_104_tuser;
    io_dotOut_delay_106_tdata <= io_dotOut_delay_105_tdata;
    io_dotOut_delay_106_tuser <= io_dotOut_delay_105_tuser;
    io_dotOut_delay_107_tdata <= io_dotOut_delay_106_tdata;
    io_dotOut_delay_107_tuser <= io_dotOut_delay_106_tuser;
    io_dotOut_delay_108_tdata <= io_dotOut_delay_107_tdata;
    io_dotOut_delay_108_tuser <= io_dotOut_delay_107_tuser;
    io_dotOut_delay_109_tdata <= io_dotOut_delay_108_tdata;
    io_dotOut_delay_109_tuser <= io_dotOut_delay_108_tuser;
    io_dotOut_delay_110_tdata <= io_dotOut_delay_109_tdata;
    io_dotOut_delay_110_tuser <= io_dotOut_delay_109_tuser;
    io_dotOut_delay_111_tdata <= io_dotOut_delay_110_tdata;
    io_dotOut_delay_111_tuser <= io_dotOut_delay_110_tuser;
    io_dotOut_delay_112_tdata <= io_dotOut_delay_111_tdata;
    io_dotOut_delay_112_tuser <= io_dotOut_delay_111_tuser;
    io_dotOut_delay_113_tdata <= io_dotOut_delay_112_tdata;
    io_dotOut_delay_113_tuser <= io_dotOut_delay_112_tuser;
    io_dotOut_delay_114_tdata <= io_dotOut_delay_113_tdata;
    io_dotOut_delay_114_tuser <= io_dotOut_delay_113_tuser;
    io_dotOut_delay_115_tdata <= io_dotOut_delay_114_tdata;
    io_dotOut_delay_115_tuser <= io_dotOut_delay_114_tuser;
    io_dotOut_delay_116_tdata <= io_dotOut_delay_115_tdata;
    io_dotOut_delay_116_tuser <= io_dotOut_delay_115_tuser;
    io_dotOut_delay_117_tdata <= io_dotOut_delay_116_tdata;
    io_dotOut_delay_117_tuser <= io_dotOut_delay_116_tuser;
    io_dotOut_delay_118_tdata <= io_dotOut_delay_117_tdata;
    io_dotOut_delay_118_tuser <= io_dotOut_delay_117_tuser;
    io_dotOut_delay_119_tdata <= io_dotOut_delay_118_tdata;
    io_dotOut_delay_119_tuser <= io_dotOut_delay_118_tuser;
    io_dotOut_delay_120_tdata <= io_dotOut_delay_119_tdata;
    io_dotOut_delay_120_tuser <= io_dotOut_delay_119_tuser;
    io_dotOut_delay_121_tdata <= io_dotOut_delay_120_tdata;
    io_dotOut_delay_121_tuser <= io_dotOut_delay_120_tuser;
    io_dotOut_delay_122_tdata <= io_dotOut_delay_121_tdata;
    io_dotOut_delay_122_tuser <= io_dotOut_delay_121_tuser;
    io_dotOut_delay_123_tdata <= io_dotOut_delay_122_tdata;
    io_dotOut_delay_123_tuser <= io_dotOut_delay_122_tuser;
    io_dotOut_delay_124_tdata <= io_dotOut_delay_123_tdata;
    io_dotOut_delay_124_tuser <= io_dotOut_delay_123_tuser;
    io_dotOut_delay_125_tdata <= io_dotOut_delay_124_tdata;
    io_dotOut_delay_125_tuser <= io_dotOut_delay_124_tuser;
    io_dotOut_delay_126_tdata <= io_dotOut_delay_125_tdata;
    io_dotOut_delay_126_tuser <= io_dotOut_delay_125_tuser;
    io_dotOut_delay_127_tdata <= io_dotOut_delay_126_tdata;
    io_dotOut_delay_127_tuser <= io_dotOut_delay_126_tuser;
    io_dotOut_delay_128_tdata <= io_dotOut_delay_127_tdata;
    io_dotOut_delay_128_tuser <= io_dotOut_delay_127_tuser;
    io_dotOut_delay_129_tdata <= io_dotOut_delay_128_tdata;
    io_dotOut_delay_129_tuser <= io_dotOut_delay_128_tuser;
    io_dotOut_delay_130_tdata <= io_dotOut_delay_129_tdata;
    io_dotOut_delay_130_tuser <= io_dotOut_delay_129_tuser;
    io_dotOut_delay_131_tdata <= io_dotOut_delay_130_tdata;
    io_dotOut_delay_131_tuser <= io_dotOut_delay_130_tuser;
    io_dotOut_delay_132_tdata <= io_dotOut_delay_131_tdata;
    io_dotOut_delay_132_tuser <= io_dotOut_delay_131_tuser;
    io_dotOut_delay_133_tdata <= io_dotOut_delay_132_tdata;
    io_dotOut_delay_133_tuser <= io_dotOut_delay_132_tuser;
    io_dotOut_delay_134_tdata <= io_dotOut_delay_133_tdata;
    io_dotOut_delay_134_tuser <= io_dotOut_delay_133_tuser;
    io_dotOut_delay_135_tdata <= io_dotOut_delay_134_tdata;
    io_dotOut_delay_135_tuser <= io_dotOut_delay_134_tuser;
    io_dotOut_delay_136_tdata <= io_dotOut_delay_135_tdata;
    io_dotOut_delay_136_tuser <= io_dotOut_delay_135_tuser;
    io_dotOut_delay_137_tdata <= io_dotOut_delay_136_tdata;
    io_dotOut_delay_137_tuser <= io_dotOut_delay_136_tuser;
    io_dotOut_delay_138_tdata <= io_dotOut_delay_137_tdata;
    io_dotOut_delay_138_tuser <= io_dotOut_delay_137_tuser;
    io_dotOut_delay_139_tdata <= io_dotOut_delay_138_tdata;
    io_dotOut_delay_139_tuser <= io_dotOut_delay_138_tuser;
    io_dotOut_delay_140_tdata <= io_dotOut_delay_139_tdata;
    io_dotOut_delay_140_tuser <= io_dotOut_delay_139_tuser;
    io_dotOut_delay_141_tdata <= io_dotOut_delay_140_tdata;
    io_dotOut_delay_141_tuser <= io_dotOut_delay_140_tuser;
    io_dotOut_delay_142_tdata <= io_dotOut_delay_141_tdata;
    io_dotOut_delay_142_tuser <= io_dotOut_delay_141_tuser;
    io_dotOut_delay_143_tdata <= io_dotOut_delay_142_tdata;
    io_dotOut_delay_143_tuser <= io_dotOut_delay_142_tuser;
    io_dotOut_delay_144_tdata <= io_dotOut_delay_143_tdata;
    io_dotOut_delay_144_tuser <= io_dotOut_delay_143_tuser;
    io_dotOut_delay_145_tdata <= io_dotOut_delay_144_tdata;
    io_dotOut_delay_145_tuser <= io_dotOut_delay_144_tuser;
    io_dotOut_delay_146_tdata <= io_dotOut_delay_145_tdata;
    io_dotOut_delay_146_tuser <= io_dotOut_delay_145_tuser;
    io_dotOut_delay_147_tdata <= io_dotOut_delay_146_tdata;
    io_dotOut_delay_147_tuser <= io_dotOut_delay_146_tuser;
    io_dotOut_delay_148_tdata <= io_dotOut_delay_147_tdata;
    io_dotOut_delay_148_tuser <= io_dotOut_delay_147_tuser;
    io_dotOut_delay_149_tdata <= io_dotOut_delay_148_tdata;
    io_dotOut_delay_149_tuser <= io_dotOut_delay_148_tuser;
    io_dotOut_delay_150_tdata <= io_dotOut_delay_149_tdata;
    io_dotOut_delay_150_tuser <= io_dotOut_delay_149_tuser;
    io_dotOut_delay_151_tdata <= io_dotOut_delay_150_tdata;
    io_dotOut_delay_151_tuser <= io_dotOut_delay_150_tuser;
    io_dotOut_delay_152_tdata <= io_dotOut_delay_151_tdata;
    io_dotOut_delay_152_tuser <= io_dotOut_delay_151_tuser;
    io_dotOut_delay_153_tdata <= io_dotOut_delay_152_tdata;
    io_dotOut_delay_153_tuser <= io_dotOut_delay_152_tuser;
    io_dotOut_delay_154_tdata <= io_dotOut_delay_153_tdata;
    io_dotOut_delay_154_tuser <= io_dotOut_delay_153_tuser;
    io_dotOut_delay_155_tdata <= io_dotOut_delay_154_tdata;
    io_dotOut_delay_155_tuser <= io_dotOut_delay_154_tuser;
    io_dotOut_delay_156_tdata <= io_dotOut_delay_155_tdata;
    io_dotOut_delay_156_tuser <= io_dotOut_delay_155_tuser;
    io_dotOut_delay_157_tdata <= io_dotOut_delay_156_tdata;
    io_dotOut_delay_157_tuser <= io_dotOut_delay_156_tuser;
    io_dotOut_delay_158_tdata <= io_dotOut_delay_157_tdata;
    io_dotOut_delay_158_tuser <= io_dotOut_delay_157_tuser;
    io_dotOut_delay_159_tdata <= io_dotOut_delay_158_tdata;
    io_dotOut_delay_159_tuser <= io_dotOut_delay_158_tuser;
    io_dotOut_delay_160_tdata <= io_dotOut_delay_159_tdata;
    io_dotOut_delay_160_tuser <= io_dotOut_delay_159_tuser;
    io_dotOut_delay_161_tdata <= io_dotOut_delay_160_tdata;
    io_dotOut_delay_161_tuser <= io_dotOut_delay_160_tuser;
    io_dotOut_delay_162_tdata <= io_dotOut_delay_161_tdata;
    io_dotOut_delay_162_tuser <= io_dotOut_delay_161_tuser;
    io_dotOut_delay_163_tdata <= io_dotOut_delay_162_tdata;
    io_dotOut_delay_163_tuser <= io_dotOut_delay_162_tuser;
    io_dotOut_delay_164_tdata <= io_dotOut_delay_163_tdata;
    io_dotOut_delay_164_tuser <= io_dotOut_delay_163_tuser;
    io_dotOut_delay_165_tdata <= io_dotOut_delay_164_tdata;
    io_dotOut_delay_165_tuser <= io_dotOut_delay_164_tuser;
    io_dotOut_delay_166_tdata <= io_dotOut_delay_165_tdata;
    io_dotOut_delay_166_tuser <= io_dotOut_delay_165_tuser;
    io_dotOut_delay_167_tdata <= io_dotOut_delay_166_tdata;
    io_dotOut_delay_167_tuser <= io_dotOut_delay_166_tuser;
    io_dotOut_delay_168_tdata <= io_dotOut_delay_167_tdata;
    io_dotOut_delay_168_tuser <= io_dotOut_delay_167_tuser;
    io_dotOut_delay_169_tdata <= io_dotOut_delay_168_tdata;
    io_dotOut_delay_169_tuser <= io_dotOut_delay_168_tuser;
    io_dotOut_delay_170_tdata <= io_dotOut_delay_169_tdata;
    io_dotOut_delay_170_tuser <= io_dotOut_delay_169_tuser;
    io_dotOut_delay_171_tdata <= io_dotOut_delay_170_tdata;
    io_dotOut_delay_171_tuser <= io_dotOut_delay_170_tuser;
    io_dotOut_delay_172_tdata <= io_dotOut_delay_171_tdata;
    io_dotOut_delay_172_tuser <= io_dotOut_delay_171_tuser;
    io_dotOut_delay_173_tdata <= io_dotOut_delay_172_tdata;
    io_dotOut_delay_173_tuser <= io_dotOut_delay_172_tuser;
    io_dotOut_delay_174_tdata <= io_dotOut_delay_173_tdata;
    io_dotOut_delay_174_tuser <= io_dotOut_delay_173_tuser;
    io_dotOut_delay_175_tdata <= io_dotOut_delay_174_tdata;
    io_dotOut_delay_175_tuser <= io_dotOut_delay_174_tuser;
    io_dotOut_delay_176_tdata <= io_dotOut_delay_175_tdata;
    io_dotOut_delay_176_tuser <= io_dotOut_delay_175_tuser;
    io_dotOut_delay_177_tdata <= io_dotOut_delay_176_tdata;
    io_dotOut_delay_177_tuser <= io_dotOut_delay_176_tuser;
    io_dotOut_delay_178_tdata <= io_dotOut_delay_177_tdata;
    io_dotOut_delay_178_tuser <= io_dotOut_delay_177_tuser;
    io_dotOut_delay_179_tdata <= io_dotOut_delay_178_tdata;
    io_dotOut_delay_179_tuser <= io_dotOut_delay_178_tuser;
    io_dotOut_delay_180_tdata <= io_dotOut_delay_179_tdata;
    io_dotOut_delay_180_tuser <= io_dotOut_delay_179_tuser;
    io_dotOut_delay_181_tdata <= io_dotOut_delay_180_tdata;
    io_dotOut_delay_181_tuser <= io_dotOut_delay_180_tuser;
    io_dotOut_delay_182_tdata <= io_dotOut_delay_181_tdata;
    io_dotOut_delay_182_tuser <= io_dotOut_delay_181_tuser;
    io_dotOut_delay_183_tdata <= io_dotOut_delay_182_tdata;
    io_dotOut_delay_183_tuser <= io_dotOut_delay_182_tuser;
    io_dotOut_delay_184_tdata <= io_dotOut_delay_183_tdata;
    io_dotOut_delay_184_tuser <= io_dotOut_delay_183_tuser;
    io_dotOut_delay_185_tdata <= io_dotOut_delay_184_tdata;
    io_dotOut_delay_185_tuser <= io_dotOut_delay_184_tuser;
    io_dotOut_delay_186_tdata <= io_dotOut_delay_185_tdata;
    io_dotOut_delay_186_tuser <= io_dotOut_delay_185_tuser;
    io_dotOut_delay_187_tdata <= io_dotOut_delay_186_tdata;
    io_dotOut_delay_187_tuser <= io_dotOut_delay_186_tuser;
    io_dotOut_delay_188_tdata <= io_dotOut_delay_187_tdata;
    io_dotOut_delay_188_tuser <= io_dotOut_delay_187_tuser;
    io_dotOut_delay_189_tdata <= io_dotOut_delay_188_tdata;
    io_dotOut_delay_189_tuser <= io_dotOut_delay_188_tuser;
    io_dotOut_delay_190_tdata <= io_dotOut_delay_189_tdata;
    io_dotOut_delay_190_tuser <= io_dotOut_delay_189_tuser;
    io_dotOut_delay_191_tdata <= io_dotOut_delay_190_tdata;
    io_dotOut_delay_191_tuser <= io_dotOut_delay_190_tuser;
    io_dotOut_delay_192_tdata <= io_dotOut_delay_191_tdata;
    io_dotOut_delay_192_tuser <= io_dotOut_delay_191_tuser;
    io_dotOut_delay_193_tdata <= io_dotOut_delay_192_tdata;
    io_dotOut_delay_193_tuser <= io_dotOut_delay_192_tuser;
    io_dotOut_delay_194_tdata <= io_dotOut_delay_193_tdata;
    io_dotOut_delay_194_tuser <= io_dotOut_delay_193_tuser;
    io_dotOut_delay_195_tdata <= io_dotOut_delay_194_tdata;
    io_dotOut_delay_195_tuser <= io_dotOut_delay_194_tuser;
    io_dotOut_delay_196_tdata <= io_dotOut_delay_195_tdata;
    io_dotOut_delay_196_tuser <= io_dotOut_delay_195_tuser;
    io_dotOut_delay_197_tdata <= io_dotOut_delay_196_tdata;
    io_dotOut_delay_197_tuser <= io_dotOut_delay_196_tuser;
    io_dotOut_delay_198_tdata <= io_dotOut_delay_197_tdata;
    io_dotOut_delay_198_tuser <= io_dotOut_delay_197_tuser;
    io_dotOut_delay_199_tdata <= io_dotOut_delay_198_tdata;
    io_dotOut_delay_199_tuser <= io_dotOut_delay_198_tuser;
    io_dotOut_delay_200_tdata <= io_dotOut_delay_199_tdata;
    io_dotOut_delay_200_tuser <= io_dotOut_delay_199_tuser;
    io_dotOut_delay_201_tdata <= io_dotOut_delay_200_tdata;
    io_dotOut_delay_201_tuser <= io_dotOut_delay_200_tuser;
    io_dotOut_delay_202_tdata <= io_dotOut_delay_201_tdata;
    io_dotOut_delay_202_tuser <= io_dotOut_delay_201_tuser;
    io_dotOut_delay_203_tdata <= io_dotOut_delay_202_tdata;
    io_dotOut_delay_203_tuser <= io_dotOut_delay_202_tuser;
    io_dotOut_delay_204_tdata <= io_dotOut_delay_203_tdata;
    io_dotOut_delay_204_tuser <= io_dotOut_delay_203_tuser;
    io_dotOut_delay_205_tdata <= io_dotOut_delay_204_tdata;
    io_dotOut_delay_205_tuser <= io_dotOut_delay_204_tuser;
    io_dotOut_delay_206_tdata <= io_dotOut_delay_205_tdata;
    io_dotOut_delay_206_tuser <= io_dotOut_delay_205_tuser;
    io_dotOut_delay_207_tdata <= io_dotOut_delay_206_tdata;
    io_dotOut_delay_207_tuser <= io_dotOut_delay_206_tuser;
    io_dotOut_delay_208_tdata <= io_dotOut_delay_207_tdata;
    io_dotOut_delay_208_tuser <= io_dotOut_delay_207_tuser;
    io_dotOut_delay_209_tdata <= io_dotOut_delay_208_tdata;
    io_dotOut_delay_209_tuser <= io_dotOut_delay_208_tuser;
    io_dotOut_delay_210_tdata <= io_dotOut_delay_209_tdata;
    io_dotOut_delay_210_tuser <= io_dotOut_delay_209_tuser;
    io_dotOut_delay_211_tdata <= io_dotOut_delay_210_tdata;
    io_dotOut_delay_211_tuser <= io_dotOut_delay_210_tuser;
    io_dotOut_delay_212_tdata <= io_dotOut_delay_211_tdata;
    io_dotOut_delay_212_tuser <= io_dotOut_delay_211_tuser;
    io_dotOut_delay_213_tdata <= io_dotOut_delay_212_tdata;
    io_dotOut_delay_213_tuser <= io_dotOut_delay_212_tuser;
    io_dotOut_delay_214_tdata <= io_dotOut_delay_213_tdata;
    io_dotOut_delay_214_tuser <= io_dotOut_delay_213_tuser;
    io_dotOut_delay_215_tdata <= io_dotOut_delay_214_tdata;
    io_dotOut_delay_215_tuser <= io_dotOut_delay_214_tuser;
    io_dotOut_delay_216_tdata <= io_dotOut_delay_215_tdata;
    io_dotOut_delay_216_tuser <= io_dotOut_delay_215_tuser;
    io_dotOut_delay_217_tdata <= io_dotOut_delay_216_tdata;
    io_dotOut_delay_217_tuser <= io_dotOut_delay_216_tuser;
    io_dotOut_delay_218_tdata <= io_dotOut_delay_217_tdata;
    io_dotOut_delay_218_tuser <= io_dotOut_delay_217_tuser;
    io_dotOut_delay_219_tdata <= io_dotOut_delay_218_tdata;
    io_dotOut_delay_219_tuser <= io_dotOut_delay_218_tuser;
    io_dotOut_delay_220_tdata <= io_dotOut_delay_219_tdata;
    io_dotOut_delay_220_tuser <= io_dotOut_delay_219_tuser;
    io_dotOut_delay_221_tdata <= io_dotOut_delay_220_tdata;
    io_dotOut_delay_221_tuser <= io_dotOut_delay_220_tuser;
    io_dotOut_delay_222_tdata <= io_dotOut_delay_221_tdata;
    io_dotOut_delay_222_tuser <= io_dotOut_delay_221_tuser;
    io_dotOut_delay_223_tdata <= io_dotOut_delay_222_tdata;
    io_dotOut_delay_223_tuser <= io_dotOut_delay_222_tuser;
    io_dotOut_delay_224_tdata <= io_dotOut_delay_223_tdata;
    io_dotOut_delay_224_tuser <= io_dotOut_delay_223_tuser;
    io_dotOut_delay_225_tdata <= io_dotOut_delay_224_tdata;
    io_dotOut_delay_225_tuser <= io_dotOut_delay_224_tuser;
    io_dotOut_delay_226_tdata <= io_dotOut_delay_225_tdata;
    io_dotOut_delay_226_tuser <= io_dotOut_delay_225_tuser;
    io_dotOut_delay_227_tdata <= io_dotOut_delay_226_tdata;
    io_dotOut_delay_227_tuser <= io_dotOut_delay_226_tuser;
    io_dotOut_delay_228_tdata <= io_dotOut_delay_227_tdata;
    io_dotOut_delay_228_tuser <= io_dotOut_delay_227_tuser;
    io_dotOut_delay_229_tdata <= io_dotOut_delay_228_tdata;
    io_dotOut_delay_229_tuser <= io_dotOut_delay_228_tuser;
    io_dotOut_delay_230_tdata <= io_dotOut_delay_229_tdata;
    io_dotOut_delay_230_tuser <= io_dotOut_delay_229_tuser;
    io_dotOut_delay_231_tdata <= io_dotOut_delay_230_tdata;
    io_dotOut_delay_231_tuser <= io_dotOut_delay_230_tuser;
    io_dotOut_delay_232_tdata <= io_dotOut_delay_231_tdata;
    io_dotOut_delay_232_tuser <= io_dotOut_delay_231_tuser;
    io_dotOut_delay_233_tdata <= io_dotOut_delay_232_tdata;
    io_dotOut_delay_233_tuser <= io_dotOut_delay_232_tuser;
    io_dotOut_delay_234_tdata <= io_dotOut_delay_233_tdata;
    io_dotOut_delay_234_tuser <= io_dotOut_delay_233_tuser;
    io_dotOut_delay_235_tdata <= io_dotOut_delay_234_tdata;
    io_dotOut_delay_235_tuser <= io_dotOut_delay_234_tuser;
    io_dotOut_delay_236_tdata <= io_dotOut_delay_235_tdata;
    io_dotOut_delay_236_tuser <= io_dotOut_delay_235_tuser;
    io_dotOut_delay_237_tdata <= io_dotOut_delay_236_tdata;
    io_dotOut_delay_237_tuser <= io_dotOut_delay_236_tuser;
    io_dotOut_delay_238_tdata <= io_dotOut_delay_237_tdata;
    io_dotOut_delay_238_tuser <= io_dotOut_delay_237_tuser;
    io_dotOut_delay_239_tdata <= io_dotOut_delay_238_tdata;
    io_dotOut_delay_239_tuser <= io_dotOut_delay_238_tuser;
    io_dotOut_delay_240_tdata <= io_dotOut_delay_239_tdata;
    io_dotOut_delay_240_tuser <= io_dotOut_delay_239_tuser;
    io_dotOut_delay_241_tdata <= io_dotOut_delay_240_tdata;
    io_dotOut_delay_241_tuser <= io_dotOut_delay_240_tuser;
    io_dotOut_delay_242_tdata <= io_dotOut_delay_241_tdata;
    io_dotOut_delay_242_tuser <= io_dotOut_delay_241_tuser;
    io_dotOut_delay_243_tdata <= io_dotOut_delay_242_tdata;
    io_dotOut_delay_243_tuser <= io_dotOut_delay_242_tuser;
    io_dotOut_delay_244_tdata <= io_dotOut_delay_243_tdata;
    io_dotOut_delay_244_tuser <= io_dotOut_delay_243_tuser;
    io_dotOut_delay_245_tdata <= io_dotOut_delay_244_tdata;
    io_dotOut_delay_245_tuser <= io_dotOut_delay_244_tuser;
    io_dotOut_delay_246_tdata <= io_dotOut_delay_245_tdata;
    io_dotOut_delay_246_tuser <= io_dotOut_delay_245_tuser;
    dotOutDly_tdata <= io_dotOut_delay_246_tdata;
    dotOutDly_tuser <= io_dotOut_delay_246_tuser;
    dotOutDly_delay_1_tdata <= dotOutDly_tdata;
    dotOutDly_delay_1_tuser <= dotOutDly_tuser;
    dotOutDly_delay_2_tdata <= dotOutDly_delay_1_tdata;
    dotOutDly_delay_2_tuser <= dotOutDly_delay_1_tuser;
    dotOutDly_delay_3_tdata <= dotOutDly_delay_2_tdata;
    dotOutDly_delay_3_tuser <= dotOutDly_delay_2_tuser;
    dotOutDly_delay_4_tdata <= dotOutDly_delay_3_tdata;
    dotOutDly_delay_4_tuser <= dotOutDly_delay_3_tuser;
    dotOutDly_delay_5_tdata <= dotOutDly_delay_4_tdata;
    dotOutDly_delay_5_tuser <= dotOutDly_delay_4_tuser;
    dotOutDly_delay_6_tdata <= dotOutDly_delay_5_tdata;
    dotOutDly_delay_6_tuser <= dotOutDly_delay_5_tuser;
    dotOutDly_delay_7_tdata <= dotOutDly_delay_6_tdata;
    dotOutDly_delay_7_tuser <= dotOutDly_delay_6_tuser;
    dotOutDly_delay_8_tdata <= dotOutDly_delay_7_tdata;
    dotOutDly_delay_8_tuser <= dotOutDly_delay_7_tuser;
    dotOutDly_delay_9_tdata <= dotOutDly_delay_8_tdata;
    dotOutDly_delay_9_tuser <= dotOutDly_delay_8_tuser;
    dotOutDly_delay_10_tdata <= dotOutDly_delay_9_tdata;
    dotOutDly_delay_10_tuser <= dotOutDly_delay_9_tuser;
    dotOutDly_delay_11_tdata <= dotOutDly_delay_10_tdata;
    dotOutDly_delay_11_tuser <= dotOutDly_delay_10_tuser;
    dotOutDly_delay_12_tdata <= dotOutDly_delay_11_tdata;
    dotOutDly_delay_12_tuser <= dotOutDly_delay_11_tuser;
    dotOutDly_delay_13_tdata <= dotOutDly_delay_12_tdata;
    dotOutDly_delay_13_tuser <= dotOutDly_delay_12_tuser;
    dotOutDly_delay_14_tdata <= dotOutDly_delay_13_tdata;
    dotOutDly_delay_14_tuser <= dotOutDly_delay_13_tuser;
    dotOutDly_delay_15_tdata <= dotOutDly_delay_14_tdata;
    dotOutDly_delay_15_tuser <= dotOutDly_delay_14_tuser;
    dotOutDly_delay_16_tdata <= dotOutDly_delay_15_tdata;
    dotOutDly_delay_16_tuser <= dotOutDly_delay_15_tuser;
    dotOutDly_delay_17_tdata <= dotOutDly_delay_16_tdata;
    dotOutDly_delay_17_tuser <= dotOutDly_delay_16_tuser;
    dotOutDly_delay_18_tdata <= dotOutDly_delay_17_tdata;
    dotOutDly_delay_18_tuser <= dotOutDly_delay_17_tuser;
    dotOutDly_delay_19_tdata <= dotOutDly_delay_18_tdata;
    dotOutDly_delay_19_tuser <= dotOutDly_delay_18_tuser;
    dotOutDly_delay_20_tdata <= dotOutDly_delay_19_tdata;
    dotOutDly_delay_20_tuser <= dotOutDly_delay_19_tuser;
    dotOutDly_delay_21_tdata <= dotOutDly_delay_20_tdata;
    dotOutDly_delay_21_tuser <= dotOutDly_delay_20_tuser;
    dotOutDly_delay_22_tdata <= dotOutDly_delay_21_tdata;
    dotOutDly_delay_22_tuser <= dotOutDly_delay_21_tuser;
    dotOutDly_delay_23_tdata <= dotOutDly_delay_22_tdata;
    dotOutDly_delay_23_tuser <= dotOutDly_delay_22_tuser;
    dotOutDly_delay_24_tdata <= dotOutDly_delay_23_tdata;
    dotOutDly_delay_24_tuser <= dotOutDly_delay_23_tuser;
    dotOutDly_delay_25_tdata <= dotOutDly_delay_24_tdata;
    dotOutDly_delay_25_tuser <= dotOutDly_delay_24_tuser;
    dotOutDly_delay_26_tdata <= dotOutDly_delay_25_tdata;
    dotOutDly_delay_26_tuser <= dotOutDly_delay_25_tuser;
    dotOutDly_delay_27_tdata <= dotOutDly_delay_26_tdata;
    dotOutDly_delay_27_tuser <= dotOutDly_delay_26_tuser;
    dotOutDly_delay_28_tdata <= dotOutDly_delay_27_tdata;
    dotOutDly_delay_28_tuser <= dotOutDly_delay_27_tuser;
    dotOutDly_delay_29_tdata <= dotOutDly_delay_28_tdata;
    dotOutDly_delay_29_tuser <= dotOutDly_delay_28_tuser;
    dotOutDly_delay_30_tdata <= dotOutDly_delay_29_tdata;
    dotOutDly_delay_30_tuser <= dotOutDly_delay_29_tuser;
    dotOutDly_delay_31_tdata <= dotOutDly_delay_30_tdata;
    dotOutDly_delay_31_tuser <= dotOutDly_delay_30_tuser;
    dotOutDly_delay_32_tdata <= dotOutDly_delay_31_tdata;
    dotOutDly_delay_32_tuser <= dotOutDly_delay_31_tuser;
    dotOutDly_delay_33_tdata <= dotOutDly_delay_32_tdata;
    dotOutDly_delay_33_tuser <= dotOutDly_delay_32_tuser;
    dotOutDly_delay_34_tdata <= dotOutDly_delay_33_tdata;
    dotOutDly_delay_34_tuser <= dotOutDly_delay_33_tuser;
    dotOutDly_delay_35_tdata <= dotOutDly_delay_34_tdata;
    dotOutDly_delay_35_tuser <= dotOutDly_delay_34_tuser;
    dotOutDly_delay_36_tdata <= dotOutDly_delay_35_tdata;
    dotOutDly_delay_36_tuser <= dotOutDly_delay_35_tuser;
    dotOutDly_delay_37_tdata <= dotOutDly_delay_36_tdata;
    dotOutDly_delay_37_tuser <= dotOutDly_delay_36_tuser;
    dotOutDly_delay_38_tdata <= dotOutDly_delay_37_tdata;
    dotOutDly_delay_38_tuser <= dotOutDly_delay_37_tuser;
    dotOutDly_delay_39_tdata <= dotOutDly_delay_38_tdata;
    dotOutDly_delay_39_tuser <= dotOutDly_delay_38_tuser;
    dotOutDly_delay_40_tdata <= dotOutDly_delay_39_tdata;
    dotOutDly_delay_40_tuser <= dotOutDly_delay_39_tuser;
    dotOutDly_delay_41_tdata <= dotOutDly_delay_40_tdata;
    dotOutDly_delay_41_tuser <= dotOutDly_delay_40_tuser;
    dotOutDly_delay_42_tdata <= dotOutDly_delay_41_tdata;
    dotOutDly_delay_42_tuser <= dotOutDly_delay_41_tuser;
    dotOutDly_delay_43_tdata <= dotOutDly_delay_42_tdata;
    dotOutDly_delay_43_tuser <= dotOutDly_delay_42_tuser;
    dotOutDly_delay_44_tdata <= dotOutDly_delay_43_tdata;
    dotOutDly_delay_44_tuser <= dotOutDly_delay_43_tuser;
    dotOutDly_delay_45_tdata <= dotOutDly_delay_44_tdata;
    dotOutDly_delay_45_tuser <= dotOutDly_delay_44_tuser;
    dotOutDly_delay_46_tdata <= dotOutDly_delay_45_tdata;
    dotOutDly_delay_46_tuser <= dotOutDly_delay_45_tuser;
    dotOutDly_delay_47_tdata <= dotOutDly_delay_46_tdata;
    dotOutDly_delay_47_tuser <= dotOutDly_delay_46_tuser;
    dotOutDly_delay_48_tdata <= dotOutDly_delay_47_tdata;
    dotOutDly_delay_48_tuser <= dotOutDly_delay_47_tuser;
    dotOutDly_delay_49_tdata <= dotOutDly_delay_48_tdata;
    dotOutDly_delay_49_tuser <= dotOutDly_delay_48_tuser;
    dotOutDly_delay_50_tdata <= dotOutDly_delay_49_tdata;
    dotOutDly_delay_50_tuser <= dotOutDly_delay_49_tuser;
    dotOutDly_delay_51_tdata <= dotOutDly_delay_50_tdata;
    dotOutDly_delay_51_tuser <= dotOutDly_delay_50_tuser;
    dotOutDly_delay_52_tdata <= dotOutDly_delay_51_tdata;
    dotOutDly_delay_52_tuser <= dotOutDly_delay_51_tuser;
    dotOutDly_delay_53_tdata <= dotOutDly_delay_52_tdata;
    dotOutDly_delay_53_tuser <= dotOutDly_delay_52_tuser;
    dotOutDly_delay_54_tdata <= dotOutDly_delay_53_tdata;
    dotOutDly_delay_54_tuser <= dotOutDly_delay_53_tuser;
    dotOutDly_delay_55_tdata <= dotOutDly_delay_54_tdata;
    dotOutDly_delay_55_tuser <= dotOutDly_delay_54_tuser;
    dotOutDly_delay_56_tdata <= dotOutDly_delay_55_tdata;
    dotOutDly_delay_56_tuser <= dotOutDly_delay_55_tuser;
    dotOutDly_delay_57_tdata <= dotOutDly_delay_56_tdata;
    dotOutDly_delay_57_tuser <= dotOutDly_delay_56_tuser;
    dotOutDly_delay_58_tdata <= dotOutDly_delay_57_tdata;
    dotOutDly_delay_58_tuser <= dotOutDly_delay_57_tuser;
    dotOutDly_delay_59_tdata <= dotOutDly_delay_58_tdata;
    dotOutDly_delay_59_tuser <= dotOutDly_delay_58_tuser;
    dotOutDly_delay_60_tdata <= dotOutDly_delay_59_tdata;
    dotOutDly_delay_60_tuser <= dotOutDly_delay_59_tuser;
    dotOutDly_delay_61_tdata <= dotOutDly_delay_60_tdata;
    dotOutDly_delay_61_tuser <= dotOutDly_delay_60_tuser;
    dotOutDly_delay_62_tdata <= dotOutDly_delay_61_tdata;
    dotOutDly_delay_62_tuser <= dotOutDly_delay_61_tuser;
    dotOutDly_delay_63_tdata <= dotOutDly_delay_62_tdata;
    dotOutDly_delay_63_tuser <= dotOutDly_delay_62_tuser;
    dotOutDly2_tdata <= dotOutDly_delay_63_tdata;
    dotOutDly2_tuser <= dotOutDly_delay_63_tuser;
  end


endmodule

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
  StreamFifo_13 qOut (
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
  StreamFifo_13 kOut (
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

//StreamFifo_16 replaced by StreamFifo_9

//StreamFifo_15 replaced by StreamFifo_9

module SerialSafeSoftmax (
  input  wire          io_input_0_valid,
  input  wire [15:0]   io_input_0_tdata,
  input  wire [5:0]    io_input_0_tuser,
  input  wire          io_input_1_valid,
  input  wire [15:0]   io_input_1_tdata,
  input  wire [5:0]    io_input_1_tuser,
  output wire          io_output_valid,
  output wire          io_output_payload_last,
  output wire [15:0]   io_output_payload_tdata,
  output wire [5:0]    io_output_payload_tuser,
  input  wire          io_seqLen_valid,
  output reg           io_seqLen_ready,
  input  wire [9:0]    io_seqLen_payload,
  input  wire          clk,
  input  wire          resetn
);

  wire                fifo_io_push_valid;
  wire       [15:0]   fifo_io_push_payload;
  wire                fifo_io_pop_ready;
  wire                ipFlowIO_m_axis_result_tvalid;
  wire       [7:0]    ipFlowIO_m_axis_result_tdata;
  wire                toSubFlow_sub_ip_m_axis_result_tvalid;
  wire       [15:0]   toSubFlow_sub_ip_m_axis_result_tdata;
  wire                ipFlowIO_1_m_axis_result_tvalid;
  wire       [7:0]    ipFlowIO_1_m_axis_result_tdata;
  wire                toExpClip_exp_ip_m_axis_result_tvalid;
  wire       [15:0]   toExpClip_exp_ip_m_axis_result_tdata;
  wire                accIn_acc_ip_m_axis_result_tvalid;
  wire                accIn_acc_ip_m_axis_result_tlast;
  wire       [15:0]   accIn_acc_ip_m_axis_result_tdata;
  wire                toDivFlow_regNext_div_ip_m_axis_result_tvalid;
  wire       [15:0]   toDivFlow_regNext_div_ip_m_axis_result_tdata;
  wire                fifo_io_push_ready;
  wire                fifo_io_pop_valid;
  wire       [15:0]   fifo_io_pop_payload;
  wire       [10:0]   fifo_io_occupancy;
  wire       [10:0]   fifo_io_availability;
  wire       [15:0]   fp16Minus16Bits;
  wire                localQKIn_valid;
  wire       [15:0]   localQKIn_payload;
  wire                dotQKIn_valid;
  wire       [15:0]   dotQKIn_payload;
  wire                muxOut_valid;
  wire       [15:0]   muxOut_payload;
  reg                 input_valid;
  reg        [15:0]   input_payload;
  reg        [9:0]    inCnt;
  wire                inCntZero;
  wire                inCntOvf;
  reg                 maxValFlow_valid;
  reg        [15:0]   maxValFlow_payload;
  wire                toSubFlow_valid;
  wire       [15:0]   toSubFlow_payload;
  wire                toExpClip_valid;
  reg        [15:0]   toExpClip_payload;
  wire                accIn_valid;
  wire                accIn_payload_last;
  wire       [15:0]   accIn_payload_fragment;
  reg        [9:0]    accInCnt;
  wire                accInCntOvf;
  reg                 normFlow_valid;
  reg        [15:0]   normFlow_payload;
  wire                toDivFlow_valid;
  wire       [15:0]   toDivFlow_payload;
  reg                 toDivFlow_regNext_valid;
  reg        [15:0]   toDivFlow_regNext_payload;
  reg                 normFlow_regNext_valid;
  reg        [15:0]   normFlow_regNext_payload;
  reg        [9:0]    outCnt;
  wire                outCntOvf;
  wire       [16:0]   t_normFlow_valid;
  reg        [9:0]    subCnt;
  wire                subCntOvf;
  reg                 phase0;
  reg                 phase1;
  wire                conflict;

  fp16lt0 ipFlowIO (
    .s_axis_a_tvalid      (1'b1                             ), //i
    .s_axis_a_tdata       (maxValFlow_payload[15:0]         ), //i
    .s_axis_b_tvalid      (1'b1                             ), //i
    .s_axis_b_tdata       (input_payload[15:0]              ), //i
    .m_axis_result_tvalid (ipFlowIO_m_axis_result_tvalid    ), //o
    .m_axis_result_tdata  (ipFlowIO_m_axis_result_tdata[7:0])  //o
  );
  fp16sub8 toSubFlow_sub_ip (
    .aclk                 (clk                                       ), //i
    .s_axis_a_tvalid      (toSubFlow_valid                           ), //i
    .s_axis_a_tdata       (toSubFlow_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (maxValFlow_valid                          ), //i
    .s_axis_b_tdata       (maxValFlow_payload[15:0]                  ), //i
    .m_axis_result_tvalid (toSubFlow_sub_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (toSubFlow_sub_ip_m_axis_result_tdata[15:0])  //o
  );
  fp16lt0 ipFlowIO_1 (
    .s_axis_a_tvalid      (1'b1                                      ), //i
    .s_axis_a_tdata       (toSubFlow_sub_ip_m_axis_result_tdata[15:0]), //i
    .s_axis_b_tvalid      (1'b1                                      ), //i
    .s_axis_b_tdata       (fp16Minus16Bits[15:0]                     ), //i
    .m_axis_result_tvalid (ipFlowIO_1_m_axis_result_tvalid           ), //o
    .m_axis_result_tdata  (ipFlowIO_1_m_axis_result_tdata[7:0]       )  //o
  );
  fp16ex12 toExpClip_exp_ip (
    .aclk                 (clk                                       ), //i
    .s_axis_a_tvalid      (toExpClip_valid                           ), //i
    .s_axis_a_tdata       (toExpClip_payload[15:0]                   ), //i
    .m_axis_result_tvalid (toExpClip_exp_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (toExpClip_exp_ip_m_axis_result_tdata[15:0])  //o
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
  fp16div12 toDivFlow_regNext_div_ip (
    .aclk                 (clk                                               ), //i
    .s_axis_a_tvalid      (toDivFlow_regNext_valid                           ), //i
    .s_axis_a_tdata       (toDivFlow_regNext_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (normFlow_regNext_valid                            ), //i
    .s_axis_b_tdata       (normFlow_regNext_payload[15:0]                    ), //i
    .m_axis_result_tvalid (toDivFlow_regNext_div_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (toDivFlow_regNext_div_ip_m_axis_result_tdata[15:0])  //o
  );
  StreamFifo_8 fifo (
    .io_push_valid   (fifo_io_push_valid        ), //i
    .io_push_ready   (fifo_io_push_ready        ), //o
    .io_push_payload (fifo_io_push_payload[15:0]), //i
    .io_pop_valid    (fifo_io_pop_valid         ), //o
    .io_pop_ready    (fifo_io_pop_ready         ), //i
    .io_pop_payload  (fifo_io_pop_payload[15:0] ), //o
    .io_flush        (1'b0                      ), //i
    .io_occupancy    (fifo_io_occupancy[10:0]   ), //o
    .io_availability (fifo_io_availability[10:0]), //o
    .clk             (clk                       ), //i
    .resetn          (resetn                    )  //i
  );
  assign fp16Minus16Bits = 16'hcc00;
  assign localQKIn_valid = (io_input_1_valid && (io_input_1_tuser == 6'h0c));
  assign localQKIn_payload = io_input_1_tdata;
  assign dotQKIn_valid = (io_input_0_valid && (io_input_0_tuser == 6'h0d));
  assign dotQKIn_payload = io_input_0_tdata;
  assign muxOut_valid = (|{dotQKIn_valid,localQKIn_valid});
  assign muxOut_payload = (localQKIn_valid ? localQKIn_payload : dotQKIn_payload);
  assign inCntZero = (inCnt == 10'h0);
  assign inCntOvf = (inCnt == io_seqLen_payload);
  assign toExpClip_valid = toSubFlow_sub_ip_m_axis_result_tvalid;
  always @(*) begin
    toExpClip_payload = toSubFlow_sub_ip_m_axis_result_tdata;
    if(ipFlowIO_1_m_axis_result_tdata[0]) begin
      toExpClip_payload = fp16Minus16Bits;
    end
  end

  assign accInCntOvf = (accInCnt == io_seqLen_payload);
  assign accIn_valid = toExpClip_exp_ip_m_axis_result_tvalid;
  assign accIn_payload_fragment = toExpClip_exp_ip_m_axis_result_tdata;
  assign accIn_payload_last = accInCntOvf;
  assign io_output_valid = toDivFlow_regNext_div_ip_m_axis_result_tvalid;
  assign io_output_payload_tdata = toDivFlow_regNext_div_ip_m_axis_result_tdata;
  assign io_output_payload_tuser = 6'h0e;
  always @(*) begin
    io_seqLen_ready = 1'b0;
    if(io_output_valid) begin
      if(outCntOvf) begin
        io_seqLen_ready = 1'b1;
      end
    end
  end

  assign outCntOvf = (outCnt == io_seqLen_payload);
  assign t_normFlow_valid = 17'h0;
  assign io_output_payload_last = outCntOvf;
  assign subCntOvf = (subCnt == io_seqLen_payload);
  assign conflict = (input_valid && accIn_valid);
  assign fifo_io_push_valid = (input_valid || accIn_valid);
  assign fifo_io_push_payload = (input_valid ? input_payload : accIn_payload_fragment);
  assign toSubFlow_valid = (fifo_io_pop_valid && phase1);
  assign toSubFlow_payload = fifo_io_pop_payload;
  assign toDivFlow_valid = (fifo_io_pop_valid && normFlow_valid);
  assign toDivFlow_payload = fifo_io_pop_payload;
  assign fifo_io_pop_ready = (phase1 ? phase1 : normFlow_valid);
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      input_valid <= 1'b0;
      inCnt <= 10'h0;
      maxValFlow_payload <= 16'hfc00;
      maxValFlow_valid <= 1'b0;
      accInCnt <= 10'h0;
      normFlow_valid <= 1'b0;
      normFlow_payload <= 16'h0;
      toDivFlow_regNext_valid <= 1'b0;
      normFlow_regNext_valid <= 1'b0;
      outCnt <= 10'h0;
      subCnt <= 10'h0;
      phase0 <= 1'b1;
      phase1 <= 1'b0;
    end else begin
      input_valid <= muxOut_valid;
      if(input_valid) begin
        inCnt <= (inCnt + 10'h001);
        if(inCntOvf) begin
          inCnt <= 10'h0;
        end
      end
      if(input_valid) begin
        if(ipFlowIO_m_axis_result_tdata[0]) begin
          maxValFlow_payload <= input_payload;
        end
        if(inCntOvf) begin
          maxValFlow_valid <= 1'b1;
        end
      end
      if(accIn_valid) begin
        accInCnt <= (accInCnt + 10'h001);
        if(accInCntOvf) begin
          accInCnt <= 10'h0;
        end
      end
      if((accIn_acc_ip_m_axis_result_tvalid && accIn_acc_ip_m_axis_result_tlast)) begin
        normFlow_valid <= 1'b1;
        normFlow_payload <= accIn_acc_ip_m_axis_result_tdata;
      end
      toDivFlow_regNext_valid <= toDivFlow_valid;
      normFlow_regNext_valid <= normFlow_valid;
      if(io_output_valid) begin
        outCnt <= (outCnt + 10'h001);
        if(outCntOvf) begin
          outCnt <= 10'h0;
          maxValFlow_valid <= 1'b0;
          maxValFlow_payload <= 16'hfc00;
          normFlow_valid <= t_normFlow_valid[0];
          normFlow_payload <= t_normFlow_valid[16 : 1];
        end
      end
      if(toSubFlow_valid) begin
        subCnt <= (subCnt + 10'h001);
        if(subCntOvf) begin
          subCnt <= 10'h0;
        end
      end
      if(input_valid) begin
        if(inCntOvf) begin
          phase0 <= 1'b0;
          phase1 <= 1'b1;
        end
      end
      if(toSubFlow_valid) begin
        if(subCntOvf) begin
          phase1 <= 1'b0;
        end
      end
    end
  end

  always @(posedge clk) begin
    input_payload <= muxOut_payload;
    toDivFlow_regNext_payload <= toDivFlow_payload;
    normFlow_regNext_payload <= normFlow_payload;
  end


endmodule

module QKMul (
  input  wire          io_input_valid,
  input  wire [15:0]   io_input_tdata,
  input  wire [5:0]    io_input_tuser,
  output wire          io_output_valid,
  output wire [15:0]   io_output_tdata,
  output wire [5:0]    io_output_tuser,
  output wire          qProbe_valid,
  output wire [15:0]   qProbe_payload,
  input  wire          clk,
  input  wire          resetn
);

  wire                qIn_mul_ip_m_axis_result_tvalid;
  wire       [15:0]   qIn_mul_ip_m_axis_result_tdata;
  wire                fifo_io_push_ready;
  wire                fifo_io_pop_valid;
  wire       [15:0]   fifo_io_pop_payload;
  wire       [7:0]    fifo_io_occupancy;
  wire       [7:0]    fifo_io_availability;
  wire                qFlow_mul_ip_m_axis_result_tvalid;
  wire       [15:0]   qFlow_mul_ip_m_axis_result_tdata;
  wire                accIn_acc_ip_m_axis_result_tvalid;
  wire                accIn_acc_ip_m_axis_result_tlast;
  wire       [15:0]   accIn_acc_ip_m_axis_result_tdata;
  wire                qIn_tvalid;
  wire       [15:0]   qIn_tdata;
  reg        [6:0]    inCnt;
  reg        [4:0]    headCnt;
  wire                kInput_valid;
  wire       [15:0]   kInput_payload;
  wire                sqrtD_valid;
  wire       [15:0]   sqrtD_payload;
  wire                qFlow_valid;
  wire       [15:0]   qFlow_payload;
  wire                kFlow_valid;
  wire       [15:0]   kFlow_payload;
  wire                accIn_valid;
  wire                accIn_payload_last;
  wire       [15:0]   accIn_payload_fragment;
  reg        [6:0]    accInCnt;
  wire                accInCntOvf;

  fp16mul6 qIn_mul_ip (
    .aclk                 (clk                                 ), //i
    .s_axis_a_tvalid      (qIn_tvalid                          ), //i
    .s_axis_a_tdata       (qIn_tdata[15:0]                     ), //i
    .s_axis_b_tvalid      (sqrtD_valid                         ), //i
    .s_axis_b_tdata       (sqrtD_payload[15:0]                 ), //i
    .m_axis_result_tvalid (qIn_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (qIn_mul_ip_m_axis_result_tdata[15:0])  //o
  );
  StreamFifo_7 fifo (
    .io_push_valid   (qIn_mul_ip_m_axis_result_tvalid     ), //i
    .io_push_ready   (fifo_io_push_ready                  ), //o
    .io_push_payload (qIn_mul_ip_m_axis_result_tdata[15:0]), //i
    .io_pop_valid    (fifo_io_pop_valid                   ), //o
    .io_pop_ready    (kFlow_valid                         ), //i
    .io_pop_payload  (fifo_io_pop_payload[15:0]           ), //o
    .io_flush        (1'b0                                ), //i
    .io_occupancy    (fifo_io_occupancy[7:0]              ), //o
    .io_availability (fifo_io_availability[7:0]           ), //o
    .clk             (clk                                 ), //i
    .resetn          (resetn                              )  //i
  );
  fp16mul6 qFlow_mul_ip (
    .aclk                 (clk                                   ), //i
    .s_axis_a_tvalid      (qFlow_valid                           ), //i
    .s_axis_a_tdata       (qFlow_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (kFlow_valid                           ), //i
    .s_axis_b_tdata       (kFlow_payload[15:0]                   ), //i
    .m_axis_result_tvalid (qFlow_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (qFlow_mul_ip_m_axis_result_tdata[15:0])  //o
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
  assign qIn_tvalid = (io_input_valid && (io_input_tuser == 6'h08));
  assign qIn_tdata = io_input_tdata;
  assign qProbe_valid = ((qIn_tvalid && (inCnt == 7'h0)) && (headCnt == 5'h0));
  assign qProbe_payload = qIn_tdata;
  assign kInput_valid = (io_input_valid && (io_input_tuser == 6'h09));
  assign kInput_payload = io_input_tdata;
  assign sqrtD_payload = 16'h2da8;
  assign sqrtD_valid = 1'b1;
  assign qFlow_valid = kFlow_valid;
  assign qFlow_payload = fifo_io_pop_payload;
  assign kFlow_payload = kInput_payload;
  assign kFlow_valid = kInput_valid;
  assign accInCntOvf = (accInCnt == 7'h7f);
  assign accIn_valid = qFlow_mul_ip_m_axis_result_tvalid;
  assign accIn_payload_fragment = qFlow_mul_ip_m_axis_result_tdata;
  assign accIn_payload_last = accInCntOvf;
  assign io_output_valid = (accIn_acc_ip_m_axis_result_tvalid && accIn_acc_ip_m_axis_result_tlast);
  assign io_output_tdata = accIn_acc_ip_m_axis_result_tdata;
  assign io_output_tuser = 6'h0c;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      inCnt <= 7'h0;
      headCnt <= 5'h0;
      accInCnt <= 7'h0;
    end else begin
      if(qIn_tvalid) begin
        inCnt <= (inCnt + 7'h01);
        if((inCnt == 7'h7f)) begin
          inCnt <= 7'h0;
          headCnt <= (headCnt + 5'h01);
        end
      end
      if(qFlow_mul_ip_m_axis_result_tvalid) begin
        accInCnt <= (accInCnt + 7'h01);
        if(accInCntOvf) begin
          accInCnt <= 7'h0;
        end
      end
    end
  end


endmodule

module QuantWrapper (
  input  wire          io_toBeQuant_0_valid,
  input  wire [15:0]   io_toBeQuant_0_tdata,
  input  wire [5:0]    io_toBeQuant_0_tuser,
  input  wire          io_toBeQuant_1_valid,
  input  wire [15:0]   io_toBeQuant_1_tdata,
  input  wire [5:0]    io_toBeQuant_1_tuser,
  output wire          io_quantZero_valid,
  output wire [7:0]    io_quantZero_payload,
  output wire          io_quantScale_valid,
  output wire [15:0]   io_quantScale_payload,
  output wire          io_afterQuant_valid,
  output wire          io_afterQuant_payload_last,
  output wire [7:0]    io_afterQuant_payload_fragment,
  input  wire          clk,
  input  wire          resetn
);

  wire                scaleFifo_io_pop_ready;
  wire                zeroFifo_io_pop_ready;
  wire                find_max_tvalid;
  wire       [15:0]   find_max_tdata;
  wire                find_min_tvalid;
  wire       [15:0]   find_min_tdata;
  wire                getCfg_scale_tvalid;
  wire       [15:0]   getCfg_scale_tdata;
  wire                getCfg_zero_tvalid;
  wire       [7:0]    getCfg_zero_tdata;
  wire                quant_zero_tready;
  wire                quant_q_tvalid;
  wire       [7:0]    quant_q_tdata;
  wire                xFifo_io_push_ready;
  wire                xFifo_io_pop_valid;
  wire       [15:0]   xFifo_io_pop_payload;
  wire       [10:0]   xFifo_io_occupancy;
  wire       [10:0]   xFifo_io_availability;
  wire                scaleFifo_io_push_ready;
  wire                scaleFifo_io_pop_valid;
  wire       [15:0]   scaleFifo_io_pop_payload;
  wire       [5:0]    scaleFifo_io_occupancy;
  wire       [5:0]    scaleFifo_io_availability;
  wire                zeroFifo_io_push_ready;
  wire                zeroFifo_io_pop_valid;
  wire       [7:0]    zeroFifo_io_pop_payload;
  wire       [5:0]    zeroFifo_io_occupancy;
  wire       [5:0]    zeroFifo_io_availability;
  wire       [1:0]    t_kToBeQuant_tuser;
  wire       [1:0]    t_vToBeQuant_tuser;
  wire       [6:0]    t_t_io_pop_ready_1;
  wire       [0:0]    t_t_io_pop_ready_1_1;
  wire       [6:0]    t_t_io_pop_ready_5;
  wire       [0:0]    t_t_io_pop_ready_5_1;
  reg                 kToBeQuant_valid;
  reg        [15:0]   kToBeQuant_tdata;
  reg        [5:0]    kToBeQuant_tuser;
  reg                 vToBeQuant_valid;
  reg        [15:0]   vToBeQuant_tdata;
  reg        [5:0]    vToBeQuant_tuser;
  wire                toBeQuant_tvalid;
  wire       [15:0]   toBeQuant_tdata;
  wire       [5:0]    toBeQuant_tuser;
  wire                scaleFifo_io_pop_repeat_valid;
  reg                 scaleFifo_io_pop_repeat_ready;
  wire       [15:0]   scaleFifo_io_pop_repeat_payload;
  wire                scaleFifo_io_pop_repeat_fire;
  reg                 t_io_pop_ready;
  reg        [6:0]    t_io_pop_ready_1;
  reg        [6:0]    t_io_pop_ready_2;
  wire                t_io_pop_ready_3;
  wire                scaleRep_valid;
  wire                scaleRep_ready;
  wire       [15:0]   scaleRep_payload;
  reg                 scaleFifo_io_pop_repeat_rValid;
  reg        [15:0]   scaleFifo_io_pop_repeat_rData;
  wire                zeroFifo_io_pop_repeat_valid;
  reg                 zeroFifo_io_pop_repeat_ready;
  wire       [7:0]    zeroFifo_io_pop_repeat_payload;
  wire                zeroFifo_io_pop_repeat_fire;
  reg                 t_io_pop_ready_4;
  reg        [6:0]    t_io_pop_ready_5;
  reg        [6:0]    t_io_pop_ready_6;
  wire                t_io_pop_ready_7;
  wire                zeroRep_valid;
  wire                zeroRep_ready;
  wire       [7:0]    zeroRep_payload;
  reg                 zeroFifo_io_pop_repeat_rValid;
  reg        [7:0]    zeroFifo_io_pop_repeat_rData;
  wire                xFifo_io_pop_toEvent_valid;
  wire                xFifo_io_pop_toEvent_ready;
  wire                scaleRep_toEvent_valid;
  wire                scaleRep_toEvent_ready;
  wire                joinEvent_valid;
  wire                joinEvent_ready;
  wire                joinEventFire;
  wire                afterQuant_valid;
  wire                afterQuant_payload_last;
  wire       [7:0]    afterQuant_payload_fragment;
  reg        [6:0]    cnt;
  wire                cntOvf;
  reg                 afterQuant_regNext_valid;
  reg                 afterQuant_regNext_payload_last;
  reg        [7:0]    afterQuant_regNext_payload_fragment;
  reg                 getCfg_scale_regNext_valid;
  reg        [15:0]   getCfg_scale_regNext_payload;
  reg                 getCfg_zero_regNext_valid;
  reg        [7:0]    getCfg_zero_regNext_payload;

  assign t_kToBeQuant_tuser = {(io_toBeQuant_0_tuser == 6'h12),(io_toBeQuant_0_tuser == 6'h09)};
  assign t_vToBeQuant_tuser = {(io_toBeQuant_1_tuser == 6'h13),(io_toBeQuant_1_tuser == 6'h07)};
  assign t_t_io_pop_ready_1_1 = t_io_pop_ready;
  assign t_t_io_pop_ready_1 = {6'd0, t_t_io_pop_ready_1_1};
  assign t_t_io_pop_ready_5_1 = t_io_pop_ready_4;
  assign t_t_io_pop_ready_5 = {6'd0, t_t_io_pop_ready_5_1};
  FindRange find (
    .x_tvalid   (toBeQuant_tvalid     ), //i
    .x_tdata    (toBeQuant_tdata[15:0]), //i
    .max_tvalid (find_max_tvalid      ), //o
    .max_tdata  (find_max_tdata[15:0] ), //o
    .min_tvalid (find_min_tvalid      ), //o
    .min_tdata  (find_min_tdata[15:0] ), //o
    .cfg_length (16'h007f             ), //i
    .clk        (clk                  ), //i
    .resetn     (resetn               )  //i
  );
  GetScaleZero getCfg (
    .max_tvalid   (find_max_tvalid         ), //i
    .max_tdata    (find_max_tdata[15:0]    ), //i
    .min_tvalid   (find_min_tvalid         ), //i
    .min_tdata    (find_min_tdata[15:0]    ), //i
    .scale_tvalid (getCfg_scale_tvalid     ), //o
    .scale_tdata  (getCfg_scale_tdata[15:0]), //o
    .zero_tvalid  (getCfg_zero_tvalid      ), //o
    .zero_tdata   (getCfg_zero_tdata[7:0]  ), //o
    .clk          (clk                     ), //i
    .resetn       (resetn                  )  //i
  );
  LinearQuant quant (
    .x_tvalid     (joinEventFire             ), //i
    .x_tdata      (xFifo_io_pop_payload[15:0]), //i
    .scale_tvalid (joinEventFire             ), //i
    .scale_tdata  (scaleRep_payload[15:0]    ), //i
    .zero_tvalid  (zeroRep_valid             ), //i
    .zero_tready  (quant_zero_tready         ), //o
    .zero_tdata   (zeroRep_payload[7:0]      ), //i
    .q_tvalid     (quant_q_tvalid            ), //o
    .q_tdata      (quant_q_tdata[7:0]        ), //o
    .clk          (clk                       ), //i
    .resetn       (resetn                    )  //i
  );
  StreamFifo_4 xFifo (
    .io_push_valid   (toBeQuant_tvalid           ), //i
    .io_push_ready   (xFifo_io_push_ready        ), //o
    .io_push_payload (toBeQuant_tdata[15:0]      ), //i
    .io_pop_valid    (xFifo_io_pop_valid         ), //o
    .io_pop_ready    (xFifo_io_pop_toEvent_ready ), //i
    .io_pop_payload  (xFifo_io_pop_payload[15:0] ), //o
    .io_flush        (1'b0                       ), //i
    .io_occupancy    (xFifo_io_occupancy[10:0]   ), //o
    .io_availability (xFifo_io_availability[10:0]), //o
    .clk             (clk                        ), //i
    .resetn          (resetn                     )  //i
  );
  StreamFifo_5 scaleFifo (
    .io_push_valid   (getCfg_scale_tvalid           ), //i
    .io_push_ready   (scaleFifo_io_push_ready       ), //o
    .io_push_payload (getCfg_scale_tdata[15:0]      ), //i
    .io_pop_valid    (scaleFifo_io_pop_valid        ), //o
    .io_pop_ready    (scaleFifo_io_pop_ready        ), //i
    .io_pop_payload  (scaleFifo_io_pop_payload[15:0]), //o
    .io_flush        (1'b0                          ), //i
    .io_occupancy    (scaleFifo_io_occupancy[5:0]   ), //o
    .io_availability (scaleFifo_io_availability[5:0]), //o
    .clk             (clk                           ), //i
    .resetn          (resetn                        )  //i
  );
  StreamFifo_6 zeroFifo (
    .io_push_valid   (getCfg_zero_tvalid           ), //i
    .io_push_ready   (zeroFifo_io_push_ready       ), //o
    .io_push_payload (getCfg_zero_tdata[7:0]       ), //i
    .io_pop_valid    (zeroFifo_io_pop_valid        ), //o
    .io_pop_ready    (zeroFifo_io_pop_ready        ), //i
    .io_pop_payload  (zeroFifo_io_pop_payload[7:0] ), //o
    .io_flush        (1'b0                         ), //i
    .io_occupancy    (zeroFifo_io_occupancy[5:0]   ), //o
    .io_availability (zeroFifo_io_availability[5:0]), //o
    .clk             (clk                          ), //i
    .resetn          (resetn                       )  //i
  );
  assign toBeQuant_tvalid = (|{vToBeQuant_valid,kToBeQuant_valid});
  assign toBeQuant_tdata = (kToBeQuant_valid ? kToBeQuant_tdata : vToBeQuant_tdata);
  assign toBeQuant_tuser = (kToBeQuant_valid ? kToBeQuant_tuser : vToBeQuant_tuser);
  assign scaleFifo_io_pop_repeat_fire = (scaleFifo_io_pop_repeat_valid && scaleFifo_io_pop_repeat_ready);
  always @(*) begin
    t_io_pop_ready = 1'b0;
    if(scaleFifo_io_pop_repeat_fire) begin
      t_io_pop_ready = 1'b1;
    end
  end

  assign t_io_pop_ready_3 = (t_io_pop_ready_2 == 7'h7f);
  always @(*) begin
    t_io_pop_ready_1 = (t_io_pop_ready_2 + t_t_io_pop_ready_1);
    if(1'b0) begin
      t_io_pop_ready_1 = 7'h0;
    end
  end

  assign scaleFifo_io_pop_repeat_valid = scaleFifo_io_pop_valid;
  assign scaleFifo_io_pop_repeat_payload = scaleFifo_io_pop_payload;
  assign scaleFifo_io_pop_ready = (scaleFifo_io_pop_repeat_ready && t_io_pop_ready_3);
  always @(*) begin
    scaleFifo_io_pop_repeat_ready = scaleRep_ready;
    if((! scaleRep_valid)) begin
      scaleFifo_io_pop_repeat_ready = 1'b1;
    end
  end

  assign scaleRep_valid = scaleFifo_io_pop_repeat_rValid;
  assign scaleRep_payload = scaleFifo_io_pop_repeat_rData;
  assign zeroFifo_io_pop_repeat_fire = (zeroFifo_io_pop_repeat_valid && zeroFifo_io_pop_repeat_ready);
  always @(*) begin
    t_io_pop_ready_4 = 1'b0;
    if(zeroFifo_io_pop_repeat_fire) begin
      t_io_pop_ready_4 = 1'b1;
    end
  end

  assign t_io_pop_ready_7 = (t_io_pop_ready_6 == 7'h7f);
  always @(*) begin
    t_io_pop_ready_5 = (t_io_pop_ready_6 + t_t_io_pop_ready_5);
    if(1'b0) begin
      t_io_pop_ready_5 = 7'h0;
    end
  end

  assign zeroFifo_io_pop_repeat_valid = zeroFifo_io_pop_valid;
  assign zeroFifo_io_pop_repeat_payload = zeroFifo_io_pop_payload;
  assign zeroFifo_io_pop_ready = (zeroFifo_io_pop_repeat_ready && t_io_pop_ready_7);
  always @(*) begin
    zeroFifo_io_pop_repeat_ready = zeroRep_ready;
    if((! zeroRep_valid)) begin
      zeroFifo_io_pop_repeat_ready = 1'b1;
    end
  end

  assign zeroRep_valid = zeroFifo_io_pop_repeat_rValid;
  assign zeroRep_payload = zeroFifo_io_pop_repeat_rData;
  assign xFifo_io_pop_toEvent_valid = xFifo_io_pop_valid;
  assign scaleRep_toEvent_valid = scaleRep_valid;
  assign scaleRep_ready = scaleRep_toEvent_ready;
  assign joinEvent_valid = (xFifo_io_pop_toEvent_valid && scaleRep_toEvent_valid);
  assign joinEventFire = (joinEvent_valid && joinEvent_ready);
  assign xFifo_io_pop_toEvent_ready = joinEventFire;
  assign scaleRep_toEvent_ready = joinEventFire;
  assign joinEvent_ready = 1'b1;
  assign zeroRep_ready = quant_zero_tready;
  assign cntOvf = (cnt == 7'h7f);
  assign afterQuant_valid = quant_q_tvalid;
  assign afterQuant_payload_fragment = quant_q_tdata;
  assign afterQuant_payload_last = (cntOvf && quant_q_tvalid);
  assign io_afterQuant_valid = afterQuant_regNext_valid;
  assign io_afterQuant_payload_last = afterQuant_regNext_payload_last;
  assign io_afterQuant_payload_fragment = afterQuant_regNext_payload_fragment;
  assign io_quantScale_valid = getCfg_scale_regNext_valid;
  assign io_quantScale_payload = getCfg_scale_regNext_payload;
  assign io_quantZero_valid = getCfg_zero_regNext_valid;
  assign io_quantZero_payload = getCfg_zero_regNext_payload;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      kToBeQuant_valid <= 1'b0;
      vToBeQuant_valid <= 1'b0;
      t_io_pop_ready_2 <= 7'h0;
      scaleFifo_io_pop_repeat_rValid <= 1'b0;
      t_io_pop_ready_6 <= 7'h0;
      zeroFifo_io_pop_repeat_rValid <= 1'b0;
      cnt <= 7'h0;
      afterQuant_regNext_valid <= 1'b0;
      getCfg_scale_regNext_valid <= 1'b0;
      getCfg_zero_regNext_valid <= 1'b0;
    end else begin
      kToBeQuant_valid <= (io_toBeQuant_0_valid && (|{(6'h12 == io_toBeQuant_0_tuser),(6'h09 == io_toBeQuant_0_tuser)}));
      vToBeQuant_valid <= (io_toBeQuant_1_valid && (|{(6'h13 == io_toBeQuant_1_tuser),(6'h07 == io_toBeQuant_1_tuser)}));
      t_io_pop_ready_2 <= t_io_pop_ready_1;
      if(scaleFifo_io_pop_repeat_ready) begin
        scaleFifo_io_pop_repeat_rValid <= scaleFifo_io_pop_repeat_valid;
      end
      t_io_pop_ready_6 <= t_io_pop_ready_5;
      if(zeroFifo_io_pop_repeat_ready) begin
        zeroFifo_io_pop_repeat_rValid <= zeroFifo_io_pop_repeat_valid;
      end
      if(afterQuant_valid) begin
        cnt <= (cnt + 7'h01);
        if(cntOvf) begin
          cnt <= 7'h0;
        end
      end
      afterQuant_regNext_valid <= afterQuant_valid;
      getCfg_scale_regNext_valid <= getCfg_scale_tvalid;
      getCfg_zero_regNext_valid <= getCfg_zero_tvalid;
    end
  end

  always @(posedge clk) begin
    kToBeQuant_tdata <= io_toBeQuant_0_tdata;
    kToBeQuant_tuser <= (t_kToBeQuant_tuser[0] ? 6'h0a : 6'h0a);
    vToBeQuant_tdata <= io_toBeQuant_1_tdata;
    vToBeQuant_tuser <= (t_vToBeQuant_tuser[0] ? 6'h0b : 6'h0b);
    if(scaleFifo_io_pop_repeat_ready) begin
      scaleFifo_io_pop_repeat_rData <= scaleFifo_io_pop_repeat_payload;
    end
    if(zeroFifo_io_pop_repeat_ready) begin
      zeroFifo_io_pop_repeat_rData <= zeroFifo_io_pop_repeat_payload;
    end
    afterQuant_regNext_payload_last <= afterQuant_payload_last;
    afterQuant_regNext_payload_fragment <= afterQuant_payload_fragment;
    getCfg_scale_regNext_payload <= getCfg_scale_tdata;
    getCfg_zero_regNext_payload <= getCfg_zero_tdata;
  end


endmodule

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
  wire                qkFlow_mul_ip_m_axis_result_add_ip_m_axis_result_tvalid;
  wire       [15:0]   qkFlow_mul_ip_m_axis_result_add_ip_m_axis_result_tdata;
  reg        [5:0]    t_ropeTgM_tuser_4;
  wire       [1:0]    t_ropeTgM_tuser_5;
  wire       [5:0]    t_ropeTgM_tuser;
  wire                ropeErr;
  wire       [2:0]    t_ropeTgM_tuser_1;
  wire                t_ropeTgM_tuser_2;
  wire                t_ropeTgM_tuser_3;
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
  wire                usrStreamPipe_valid;
  wire                usrStreamPipe_ready;
  wire       [5:0]    usrStreamPipe_payload;
  reg                 usrStream_m2sPipe_rValid;
  reg        [5:0]    usrStream_m2sPipe_rData;
  wire                indexMon_tvalid;
  wire       [15:0]   indexMon_tdata;
  wire                indexGen_index_fire;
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

  assign t_ropeTgM_tuser_5 = {t_ropeTgM_tuser_3,t_ropeTgM_tuser_2};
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
  fp16add6 qkFlow_mul_ip_m_axis_result_add_ip (
    .aclk                 (clk                                                         ), //i
    .s_axis_a_tvalid      (qkFlow_mul_ip_m_axis_result_tvalid                          ), //i
    .s_axis_a_tdata       (qkFlow_mul_ip_m_axis_result_tdata[15:0]                     ), //i
    .s_axis_b_tvalid      (qkRotateFlow_mul_ip_m_axis_result_tvalid                    ), //i
    .s_axis_b_tdata       (qkRotateFlow_mul_ip_m_axis_result_tdata[15:0]               ), //i
    .m_axis_result_tvalid (qkFlow_mul_ip_m_axis_result_add_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (qkFlow_mul_ip_m_axis_result_add_ip_m_axis_result_tdata[15:0])  //o
  );
  always @(*) begin
    case(t_ropeTgM_tuser_5)
      2'b00 : t_ropeTgM_tuser_4 = 6'h08;
      2'b01 : t_ropeTgM_tuser_4 = 6'h09;
      default : t_ropeTgM_tuser_4 = 6'h12;
    endcase
  end

  assign ropeErr = 1'b0;
  assign t_ropeTgM_tuser = io_input_0_tuser;
  assign t_ropeTgM_tuser_1 = {(t_ropeTgM_tuser == 6'h11),{(t_ropeTgM_tuser == 6'h06),(t_ropeTgM_tuser == 6'h05)}};
  assign t_ropeTgM_tuser_2 = t_ropeTgM_tuser_1[1];
  assign t_ropeTgM_tuser_3 = t_ropeTgM_tuser_1[2];
  assign ropeTgM_valid = (|(io_input_0_valid && (((io_input_0_tuser == 6'h05) || (io_input_0_tuser == 6'h06)) || (io_input_0_tuser == 6'h11))));
  assign ropeTgM_tdata = io_input_0_tdata;
  assign ropeTgM_tuser = t_ropeTgM_tuser_4;
  assign inCntOvf = (inCnt == 7'h7f);
  assign inCntZero = (inCnt == 7'h0);
  always @(*) begin
    usrStream_ready = usrStream_m2sPipe_ready;
    if((! usrStream_m2sPipe_valid)) begin
      usrStream_ready = 1'b1;
    end
  end

  assign usrStream_m2sPipe_valid = usrStream_rValid;
  assign usrStream_m2sPipe_payload = usrStream_rData;
  always @(*) begin
    usrStream_m2sPipe_ready = usrStreamPipe_ready;
    if((! usrStreamPipe_valid)) begin
      usrStream_m2sPipe_ready = 1'b1;
    end
  end

  assign usrStreamPipe_valid = usrStream_m2sPipe_rValid;
  assign usrStreamPipe_payload = usrStream_m2sPipe_rData;
  assign usrStream_valid = (inCntZero && ropeIn_tvalid);
  assign usrStream_payload = ropeIn_tuser;
  assign indexGen_index_fire = (indexGen_index_tvalid && cosSinGen_1_index_tready);
  assign indexMon_tvalid = indexGen_index_fire;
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
  assign output_tvalid = qkFlow_mul_ip_m_axis_result_add_ip_m_axis_result_tvalid;
  assign output_tdata = qkFlow_mul_ip_m_axis_result_add_ip_m_axis_result_tdata;
  assign output_tuser = usrStreamPipe_payload;
  assign outCntOvf = (outCnt == 7'h7f);
  assign usrStreamPipe_ready = (qkFlow_mul_ip_m_axis_result_add_ip_m_axis_result_tvalid && outCntOvf);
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
      if(qkFlow_mul_ip_m_axis_result_add_ip_m_axis_result_tvalid) begin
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

//StreamFifo_14 replaced by StreamFifo_13

module StreamFifo_13 (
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
  wire       [21:0]   t_logic_ram_port;
  reg                 t_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [8:0]    logic_ptr_push;
  reg        [8:0]    logic_ptr_pop;
  wire       [8:0]    logic_ptr_occupancy;
  wire       [8:0]    logic_ptr_popOnIo;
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
  wire                logic_pop_sync_readPort_cmd_valid;
  wire       [7:0]    logic_pop_sync_readPort_cmd_payload;
  wire       [15:0]   logic_pop_sync_readPort_tdata;
  wire       [5:0]    logic_pop_sync_readPort_tuser;
  wire       [21:0]   t_logic_pop_sync_readPort_tdata;
  wire                logic_pop_addressGen_toFlowFire_valid;
  wire       [7:0]    logic_pop_addressGen_toFlowFire_payload;
  wire                logic_pop_sync_readArbitation_translated_valid;
  wire                logic_pop_sync_readArbitation_translated_ready;
  wire       [15:0]   logic_pop_sync_readArbitation_translated_tdata;
  wire       [5:0]    logic_pop_sync_readArbitation_translated_tuser;
  wire                logic_pop_sync_readArbitation_fire;
  reg        [8:0]    logic_pop_sync_popReg;
  reg [21:0] logic_ram [0:255];

  assign t_logic_ram_port = {logic_push_onRam_write_payload_tuser,logic_push_onRam_write_payload_tdata};
  always @(posedge clk) begin
    if(t_1) begin
      logic_ram[logic_push_onRam_write_payload_address] <= t_logic_ram_port;
    end
  end

  always @(posedge clk) begin
    if(logic_pop_sync_readPort_cmd_valid) begin
      logic_ram_spinal_port1 <= logic_ram[logic_pop_sync_readPort_cmd_payload];
    end
  end

  always @(*) begin
    t_1 = 1'b0;
    if(logic_push_onRam_write_valid) begin
      t_1 = 1'b1;
    end
  end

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
    if((! logic_pop_sync_readArbitation_valid)) begin
      logic_pop_addressGen_ready = 1'b1;
    end
  end

  assign logic_pop_sync_readArbitation_valid = logic_pop_addressGen_rValid;
  assign logic_pop_sync_readArbitation_payload = logic_pop_addressGen_rData;
  assign t_logic_pop_sync_readPort_tdata = logic_ram_spinal_port1;
  assign logic_pop_sync_readPort_tdata = t_logic_pop_sync_readPort_tdata[15 : 0];
  assign logic_pop_sync_readPort_tuser = t_logic_pop_sync_readPort_tdata[21 : 16];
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
      if((logic_ptr_doPush != logic_ptr_doPop)) begin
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

module StreamFifo_8 (
  input  wire          io_push_valid,
  output wire          io_push_ready,
  input  wire [15:0]   io_push_payload,
  output wire          io_pop_valid,
  input  wire          io_pop_ready,
  output wire [15:0]   io_pop_payload,
  input  wire          io_flush,
  output wire [10:0]   io_occupancy,
  output wire [10:0]   io_availability,
  input  wire          clk,
  input  wire          resetn
);

  reg        [15:0]   logic_ram_spinal_port1;
  reg                 t_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [10:0]   logic_ptr_push;
  reg        [10:0]   logic_ptr_pop;
  wire       [10:0]   logic_ptr_occupancy;
  wire       [10:0]   logic_ptr_popOnIo;
  reg                 logic_ptr_wentUp;
  wire                io_push_fire;
  wire                logic_push_onRam_write_valid;
  wire       [9:0]    logic_push_onRam_write_payload_address;
  wire       [15:0]   logic_push_onRam_write_payload_data;
  wire                logic_pop_addressGen_valid;
  reg                 logic_pop_addressGen_ready;
  wire       [9:0]    logic_pop_addressGen_payload;
  wire                logic_pop_addressGen_fire;
  wire                logic_pop_sync_readArbitation_valid;
  wire                logic_pop_sync_readArbitation_ready;
  wire       [9:0]    logic_pop_sync_readArbitation_payload;
  reg                 logic_pop_addressGen_rValid;
  reg        [9:0]    logic_pop_addressGen_rData;
  wire                logic_pop_sync_readPort_cmd_valid;
  wire       [9:0]    logic_pop_sync_readPort_cmd_payload;
  wire       [15:0]   logic_pop_sync_readPort_rsp;
  wire                logic_pop_addressGen_toFlowFire_valid;
  wire       [9:0]    logic_pop_addressGen_toFlowFire_payload;
  wire                logic_pop_sync_readArbitation_translated_valid;
  wire                logic_pop_sync_readArbitation_translated_ready;
  wire       [15:0]   logic_pop_sync_readArbitation_translated_payload;
  wire                logic_pop_sync_readArbitation_fire;
  reg        [10:0]   logic_pop_sync_popReg;
  reg [15:0] logic_ram [0:1023];

  always @(posedge clk) begin
    if(t_1) begin
      logic_ram[logic_push_onRam_write_payload_address] <= logic_push_onRam_write_payload_data;
    end
  end

  always @(posedge clk) begin
    if(logic_pop_sync_readPort_cmd_valid) begin
      logic_ram_spinal_port1 <= logic_ram[logic_pop_sync_readPort_cmd_payload];
    end
  end

  always @(*) begin
    t_1 = 1'b0;
    if(logic_push_onRam_write_valid) begin
      t_1 = 1'b1;
    end
  end

  assign logic_ptr_full = (((logic_ptr_push ^ logic_ptr_popOnIo) ^ 11'h400) == 11'h0);
  assign logic_ptr_empty = (logic_ptr_push == logic_ptr_pop);
  assign logic_ptr_occupancy = (logic_ptr_push - logic_ptr_popOnIo);
  assign io_push_ready = (! logic_ptr_full);
  assign io_push_fire = (io_push_valid && io_push_ready);
  assign logic_ptr_doPush = io_push_fire;
  assign logic_push_onRam_write_valid = io_push_fire;
  assign logic_push_onRam_write_payload_address = logic_ptr_push[9:0];
  assign logic_push_onRam_write_payload_data = io_push_payload;
  assign logic_pop_addressGen_valid = (! logic_ptr_empty);
  assign logic_pop_addressGen_payload = logic_ptr_pop[9:0];
  assign logic_pop_addressGen_fire = (logic_pop_addressGen_valid && logic_pop_addressGen_ready);
  assign logic_ptr_doPop = logic_pop_addressGen_fire;
  always @(*) begin
    logic_pop_addressGen_ready = logic_pop_sync_readArbitation_ready;
    if((! logic_pop_sync_readArbitation_valid)) begin
      logic_pop_addressGen_ready = 1'b1;
    end
  end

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
  assign io_availability = (11'h400 - logic_ptr_occupancy);
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      logic_ptr_push <= 11'h0;
      logic_ptr_pop <= 11'h0;
      logic_ptr_wentUp <= 1'b0;
      logic_pop_addressGen_rValid <= 1'b0;
      logic_pop_sync_popReg <= 11'h0;
    end else begin
      if((logic_ptr_doPush != logic_ptr_doPop)) begin
        logic_ptr_wentUp <= logic_ptr_doPush;
      end
      if(io_flush) begin
        logic_ptr_wentUp <= 1'b0;
      end
      if(logic_ptr_doPush) begin
        logic_ptr_push <= (logic_ptr_push + 11'h001);
      end
      if(logic_ptr_doPop) begin
        logic_ptr_pop <= (logic_ptr_pop + 11'h001);
      end
      if(io_flush) begin
        logic_ptr_push <= 11'h0;
        logic_ptr_pop <= 11'h0;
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
        logic_pop_sync_popReg <= 11'h0;
      end
    end
  end

  always @(posedge clk) begin
    if(logic_pop_addressGen_ready) begin
      logic_pop_addressGen_rData <= logic_pop_addressGen_payload;
    end
  end


endmodule

module StreamFifo_7 (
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
  reg                 t_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [7:0]    logic_ptr_push;
  reg        [7:0]    logic_ptr_pop;
  wire       [7:0]    logic_ptr_occupancy;
  wire       [7:0]    logic_ptr_popOnIo;
  reg                 logic_ptr_wentUp;
  wire                logic_ptr_arb_fmax_emptyTracker_incr;
  wire                logic_ptr_arb_fmax_emptyTracker_decr;
  reg        [7:0]    logic_ptr_arb_fmax_emptyTracker_value;
  (* keep , syn_keep *) wire       [7:0]    logic_ptr_arb_fmax_emptyTracker_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [7:0]    logic_ptr_arb_fmax_emptyTracker_minusOne /* synthesis syn_keep = 1 */ ;
  wire                logic_ptr_arb_fmax_fullTracker_incr;
  wire                logic_ptr_arb_fmax_fullTracker_decr;
  reg        [7:0]    logic_ptr_arb_fmax_fullTracker_value;
  (* keep , syn_keep *) wire       [7:0]    logic_ptr_arb_fmax_fullTracker_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [7:0]    logic_ptr_arb_fmax_fullTracker_minusOne /* synthesis syn_keep = 1 */ ;
  wire                io_push_fire;
  wire                io_pop_fire;
  wire                logic_ptr_fmax_incr;
  wire                logic_ptr_fmax_decr;
  reg        [7:0]    logic_ptr_fmax_value;
  (* keep , syn_keep *) wire       [7:0]    logic_ptr_fmax_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [7:0]    logic_ptr_fmax_minusOne /* synthesis syn_keep = 1 */ ;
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
  wire                logic_fmaxAvail_incr;
  wire                logic_fmaxAvail_decr;
  reg        [7:0]    logic_fmaxAvail_value;
  (* keep , syn_keep *) wire       [7:0]    logic_fmaxAvail_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [7:0]    logic_fmaxAvail_minusOne /* synthesis syn_keep = 1 */ ;
  reg [15:0] logic_ram [0:127];

  always @(posedge clk) begin
    if(t_1) begin
      logic_ram[logic_push_onRam_write_payload_address] <= logic_push_onRam_write_payload_data;
    end
  end

  always @(posedge clk) begin
    if(logic_pop_sync_readPort_cmd_valid) begin
      logic_ram_spinal_port1 <= logic_ram[logic_pop_sync_readPort_cmd_payload];
    end
  end

  always @(*) begin
    t_1 = 1'b0;
    if(logic_push_onRam_write_valid) begin
      t_1 = 1'b1;
    end
  end

  assign logic_ptr_arb_fmax_emptyTracker_plusOne = (logic_ptr_arb_fmax_emptyTracker_value + 8'h01);
  assign logic_ptr_arb_fmax_emptyTracker_minusOne = (logic_ptr_arb_fmax_emptyTracker_value - 8'h01);
  assign logic_ptr_arb_fmax_emptyTracker_incr = logic_ptr_doPop;
  assign logic_ptr_arb_fmax_emptyTracker_decr = logic_ptr_doPush;
  assign logic_ptr_empty = logic_ptr_arb_fmax_emptyTracker_value[7];
  assign logic_ptr_arb_fmax_fullTracker_plusOne = (logic_ptr_arb_fmax_fullTracker_value + 8'h01);
  assign logic_ptr_arb_fmax_fullTracker_minusOne = (logic_ptr_arb_fmax_fullTracker_value - 8'h01);
  assign io_push_fire = (io_push_valid && io_push_ready);
  assign logic_ptr_arb_fmax_fullTracker_incr = io_push_fire;
  assign io_pop_fire = (io_pop_valid && io_pop_ready);
  assign logic_ptr_arb_fmax_fullTracker_decr = io_pop_fire;
  assign logic_ptr_full = logic_ptr_arb_fmax_fullTracker_value[7];
  assign logic_ptr_fmax_plusOne = (logic_ptr_fmax_value + 8'h01);
  assign logic_ptr_fmax_minusOne = (logic_ptr_fmax_value - 8'h01);
  assign logic_ptr_fmax_incr = io_push_fire;
  assign logic_ptr_fmax_decr = io_pop_fire;
  assign logic_ptr_occupancy = logic_ptr_fmax_value;
  assign io_push_ready = (! logic_ptr_full);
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
    if((! logic_pop_sync_readArbitation_valid)) begin
      logic_pop_addressGen_ready = 1'b1;
    end
  end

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
  assign logic_fmaxAvail_plusOne = (logic_fmaxAvail_value + 8'h01);
  assign logic_fmaxAvail_minusOne = (logic_fmaxAvail_value - 8'h01);
  assign logic_fmaxAvail_incr = io_pop_fire;
  assign logic_fmaxAvail_decr = io_push_fire;
  assign io_availability = logic_fmaxAvail_value;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      logic_ptr_push <= 8'h0;
      logic_ptr_pop <= 8'h0;
      logic_ptr_wentUp <= 1'b0;
      logic_ptr_arb_fmax_emptyTracker_value <= 8'h80;
      logic_ptr_arb_fmax_fullTracker_value <= 8'h0;
      logic_ptr_fmax_value <= 8'h0;
      logic_pop_addressGen_rValid <= 1'b0;
      logic_pop_sync_popReg <= 8'h0;
      logic_fmaxAvail_value <= 8'h80;
    end else begin
      if((logic_ptr_doPush != logic_ptr_doPop)) begin
        logic_ptr_wentUp <= logic_ptr_doPush;
      end
      if(io_flush) begin
        logic_ptr_wentUp <= 1'b0;
      end
      if((logic_ptr_arb_fmax_emptyTracker_incr != logic_ptr_arb_fmax_emptyTracker_decr)) begin
        logic_ptr_arb_fmax_emptyTracker_value <= (logic_ptr_arb_fmax_emptyTracker_incr ? logic_ptr_arb_fmax_emptyTracker_plusOne : logic_ptr_arb_fmax_emptyTracker_minusOne);
      end
      if(io_flush) begin
        logic_ptr_arb_fmax_emptyTracker_value <= 8'h80;
      end
      if((logic_ptr_arb_fmax_fullTracker_incr != logic_ptr_arb_fmax_fullTracker_decr)) begin
        logic_ptr_arb_fmax_fullTracker_value <= (logic_ptr_arb_fmax_fullTracker_incr ? logic_ptr_arb_fmax_fullTracker_plusOne : logic_ptr_arb_fmax_fullTracker_minusOne);
      end
      if(io_flush) begin
        logic_ptr_arb_fmax_fullTracker_value <= 8'h0;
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
      if((logic_ptr_fmax_incr != logic_ptr_fmax_decr)) begin
        logic_ptr_fmax_value <= (logic_ptr_fmax_incr ? logic_ptr_fmax_plusOne : logic_ptr_fmax_minusOne);
      end
      if(io_flush) begin
        logic_ptr_fmax_value <= 8'h0;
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
      if((logic_fmaxAvail_incr != logic_fmaxAvail_decr)) begin
        logic_fmaxAvail_value <= (logic_fmaxAvail_incr ? logic_fmaxAvail_plusOne : logic_fmaxAvail_minusOne);
      end
      if(io_flush) begin
        logic_fmaxAvail_value <= 8'h80;
      end
    end
  end

  always @(posedge clk) begin
    if(logic_pop_addressGen_ready) begin
      logic_pop_addressGen_rData <= logic_pop_addressGen_payload;
    end
  end


endmodule

module StreamFifo_6 (
  input  wire          io_push_valid,
  output wire          io_push_ready,
  input  wire [7:0]    io_push_payload,
  output wire          io_pop_valid,
  input  wire          io_pop_ready,
  output wire [7:0]    io_pop_payload,
  input  wire          io_flush,
  output wire [5:0]    io_occupancy,
  output wire [5:0]    io_availability,
  input  wire          clk,
  input  wire          resetn
);

  reg        [7:0]    logic_ram_spinal_port1;
  reg                 t_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [5:0]    logic_ptr_push;
  reg        [5:0]    logic_ptr_pop;
  wire       [5:0]    logic_ptr_occupancy;
  wire       [5:0]    logic_ptr_popOnIo;
  reg                 logic_ptr_wentUp;
  wire                logic_ptr_arb_fmax_emptyTracker_incr;
  wire                logic_ptr_arb_fmax_emptyTracker_decr;
  reg        [5:0]    logic_ptr_arb_fmax_emptyTracker_value;
  (* keep , syn_keep *) wire       [5:0]    logic_ptr_arb_fmax_emptyTracker_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [5:0]    logic_ptr_arb_fmax_emptyTracker_minusOne /* synthesis syn_keep = 1 */ ;
  wire                logic_ptr_arb_fmax_fullTracker_incr;
  wire                logic_ptr_arb_fmax_fullTracker_decr;
  reg        [5:0]    logic_ptr_arb_fmax_fullTracker_value;
  (* keep , syn_keep *) wire       [5:0]    logic_ptr_arb_fmax_fullTracker_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [5:0]    logic_ptr_arb_fmax_fullTracker_minusOne /* synthesis syn_keep = 1 */ ;
  wire                io_push_fire;
  wire                io_pop_fire;
  wire                logic_ptr_fmax_incr;
  wire                logic_ptr_fmax_decr;
  reg        [5:0]    logic_ptr_fmax_value;
  (* keep , syn_keep *) wire       [5:0]    logic_ptr_fmax_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [5:0]    logic_ptr_fmax_minusOne /* synthesis syn_keep = 1 */ ;
  wire                logic_push_onRam_write_valid;
  wire       [4:0]    logic_push_onRam_write_payload_address;
  wire       [7:0]    logic_push_onRam_write_payload_data;
  wire                logic_pop_addressGen_valid;
  reg                 logic_pop_addressGen_ready;
  wire       [4:0]    logic_pop_addressGen_payload;
  wire                logic_pop_addressGen_fire;
  wire                logic_pop_sync_readArbitation_valid;
  wire                logic_pop_sync_readArbitation_ready;
  wire       [4:0]    logic_pop_sync_readArbitation_payload;
  reg                 logic_pop_addressGen_rValid;
  reg        [4:0]    logic_pop_addressGen_rData;
  wire                logic_pop_sync_readPort_cmd_valid;
  wire       [4:0]    logic_pop_sync_readPort_cmd_payload;
  wire       [7:0]    logic_pop_sync_readPort_rsp;
  wire                logic_pop_addressGen_toFlowFire_valid;
  wire       [4:0]    logic_pop_addressGen_toFlowFire_payload;
  wire                logic_pop_sync_readArbitation_translated_valid;
  wire                logic_pop_sync_readArbitation_translated_ready;
  wire       [7:0]    logic_pop_sync_readArbitation_translated_payload;
  wire                logic_pop_sync_readArbitation_fire;
  reg        [5:0]    logic_pop_sync_popReg;
  wire                logic_fmaxAvail_incr;
  wire                logic_fmaxAvail_decr;
  reg        [5:0]    logic_fmaxAvail_value;
  (* keep , syn_keep *) wire       [5:0]    logic_fmaxAvail_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [5:0]    logic_fmaxAvail_minusOne /* synthesis syn_keep = 1 */ ;
  reg [7:0] logic_ram [0:31];

  always @(posedge clk) begin
    if(t_1) begin
      logic_ram[logic_push_onRam_write_payload_address] <= logic_push_onRam_write_payload_data;
    end
  end

  always @(posedge clk) begin
    if(logic_pop_sync_readPort_cmd_valid) begin
      logic_ram_spinal_port1 <= logic_ram[logic_pop_sync_readPort_cmd_payload];
    end
  end

  always @(*) begin
    t_1 = 1'b0;
    if(logic_push_onRam_write_valid) begin
      t_1 = 1'b1;
    end
  end

  assign logic_ptr_arb_fmax_emptyTracker_plusOne = (logic_ptr_arb_fmax_emptyTracker_value + 6'h01);
  assign logic_ptr_arb_fmax_emptyTracker_minusOne = (logic_ptr_arb_fmax_emptyTracker_value - 6'h01);
  assign logic_ptr_arb_fmax_emptyTracker_incr = logic_ptr_doPop;
  assign logic_ptr_arb_fmax_emptyTracker_decr = logic_ptr_doPush;
  assign logic_ptr_empty = logic_ptr_arb_fmax_emptyTracker_value[5];
  assign logic_ptr_arb_fmax_fullTracker_plusOne = (logic_ptr_arb_fmax_fullTracker_value + 6'h01);
  assign logic_ptr_arb_fmax_fullTracker_minusOne = (logic_ptr_arb_fmax_fullTracker_value - 6'h01);
  assign io_push_fire = (io_push_valid && io_push_ready);
  assign logic_ptr_arb_fmax_fullTracker_incr = io_push_fire;
  assign io_pop_fire = (io_pop_valid && io_pop_ready);
  assign logic_ptr_arb_fmax_fullTracker_decr = io_pop_fire;
  assign logic_ptr_full = logic_ptr_arb_fmax_fullTracker_value[5];
  assign logic_ptr_fmax_plusOne = (logic_ptr_fmax_value + 6'h01);
  assign logic_ptr_fmax_minusOne = (logic_ptr_fmax_value - 6'h01);
  assign logic_ptr_fmax_incr = io_push_fire;
  assign logic_ptr_fmax_decr = io_pop_fire;
  assign logic_ptr_occupancy = logic_ptr_fmax_value;
  assign io_push_ready = (! logic_ptr_full);
  assign logic_ptr_doPush = io_push_fire;
  assign logic_push_onRam_write_valid = io_push_fire;
  assign logic_push_onRam_write_payload_address = logic_ptr_push[4:0];
  assign logic_push_onRam_write_payload_data = io_push_payload;
  assign logic_pop_addressGen_valid = (! logic_ptr_empty);
  assign logic_pop_addressGen_payload = logic_ptr_pop[4:0];
  assign logic_pop_addressGen_fire = (logic_pop_addressGen_valid && logic_pop_addressGen_ready);
  assign logic_ptr_doPop = logic_pop_addressGen_fire;
  always @(*) begin
    logic_pop_addressGen_ready = logic_pop_sync_readArbitation_ready;
    if((! logic_pop_sync_readArbitation_valid)) begin
      logic_pop_addressGen_ready = 1'b1;
    end
  end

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
  assign logic_fmaxAvail_plusOne = (logic_fmaxAvail_value + 6'h01);
  assign logic_fmaxAvail_minusOne = (logic_fmaxAvail_value - 6'h01);
  assign logic_fmaxAvail_incr = io_pop_fire;
  assign logic_fmaxAvail_decr = io_push_fire;
  assign io_availability = logic_fmaxAvail_value;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      logic_ptr_push <= 6'h0;
      logic_ptr_pop <= 6'h0;
      logic_ptr_wentUp <= 1'b0;
      logic_ptr_arb_fmax_emptyTracker_value <= 6'h20;
      logic_ptr_arb_fmax_fullTracker_value <= 6'h0;
      logic_ptr_fmax_value <= 6'h0;
      logic_pop_addressGen_rValid <= 1'b0;
      logic_pop_sync_popReg <= 6'h0;
      logic_fmaxAvail_value <= 6'h20;
    end else begin
      if((logic_ptr_doPush != logic_ptr_doPop)) begin
        logic_ptr_wentUp <= logic_ptr_doPush;
      end
      if(io_flush) begin
        logic_ptr_wentUp <= 1'b0;
      end
      if((logic_ptr_arb_fmax_emptyTracker_incr != logic_ptr_arb_fmax_emptyTracker_decr)) begin
        logic_ptr_arb_fmax_emptyTracker_value <= (logic_ptr_arb_fmax_emptyTracker_incr ? logic_ptr_arb_fmax_emptyTracker_plusOne : logic_ptr_arb_fmax_emptyTracker_minusOne);
      end
      if(io_flush) begin
        logic_ptr_arb_fmax_emptyTracker_value <= 6'h20;
      end
      if((logic_ptr_arb_fmax_fullTracker_incr != logic_ptr_arb_fmax_fullTracker_decr)) begin
        logic_ptr_arb_fmax_fullTracker_value <= (logic_ptr_arb_fmax_fullTracker_incr ? logic_ptr_arb_fmax_fullTracker_plusOne : logic_ptr_arb_fmax_fullTracker_minusOne);
      end
      if(io_flush) begin
        logic_ptr_arb_fmax_fullTracker_value <= 6'h0;
      end
      if(logic_ptr_doPush) begin
        logic_ptr_push <= (logic_ptr_push + 6'h01);
      end
      if(logic_ptr_doPop) begin
        logic_ptr_pop <= (logic_ptr_pop + 6'h01);
      end
      if(io_flush) begin
        logic_ptr_push <= 6'h0;
        logic_ptr_pop <= 6'h0;
      end
      if((logic_ptr_fmax_incr != logic_ptr_fmax_decr)) begin
        logic_ptr_fmax_value <= (logic_ptr_fmax_incr ? logic_ptr_fmax_plusOne : logic_ptr_fmax_minusOne);
      end
      if(io_flush) begin
        logic_ptr_fmax_value <= 6'h0;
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
        logic_pop_sync_popReg <= 6'h0;
      end
      if((logic_fmaxAvail_incr != logic_fmaxAvail_decr)) begin
        logic_fmaxAvail_value <= (logic_fmaxAvail_incr ? logic_fmaxAvail_plusOne : logic_fmaxAvail_minusOne);
      end
      if(io_flush) begin
        logic_fmaxAvail_value <= 6'h20;
      end
    end
  end

  always @(posedge clk) begin
    if(logic_pop_addressGen_ready) begin
      logic_pop_addressGen_rData <= logic_pop_addressGen_payload;
    end
  end


endmodule

module StreamFifo_5 (
  input  wire          io_push_valid,
  output wire          io_push_ready,
  input  wire [15:0]   io_push_payload,
  output wire          io_pop_valid,
  input  wire          io_pop_ready,
  output wire [15:0]   io_pop_payload,
  input  wire          io_flush,
  output wire [5:0]    io_occupancy,
  output wire [5:0]    io_availability,
  input  wire          clk,
  input  wire          resetn
);

  reg        [15:0]   logic_ram_spinal_port1;
  reg                 t_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [5:0]    logic_ptr_push;
  reg        [5:0]    logic_ptr_pop;
  wire       [5:0]    logic_ptr_occupancy;
  wire       [5:0]    logic_ptr_popOnIo;
  reg                 logic_ptr_wentUp;
  wire                logic_ptr_arb_fmax_emptyTracker_incr;
  wire                logic_ptr_arb_fmax_emptyTracker_decr;
  reg        [5:0]    logic_ptr_arb_fmax_emptyTracker_value;
  (* keep , syn_keep *) wire       [5:0]    logic_ptr_arb_fmax_emptyTracker_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [5:0]    logic_ptr_arb_fmax_emptyTracker_minusOne /* synthesis syn_keep = 1 */ ;
  wire                logic_ptr_arb_fmax_fullTracker_incr;
  wire                logic_ptr_arb_fmax_fullTracker_decr;
  reg        [5:0]    logic_ptr_arb_fmax_fullTracker_value;
  (* keep , syn_keep *) wire       [5:0]    logic_ptr_arb_fmax_fullTracker_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [5:0]    logic_ptr_arb_fmax_fullTracker_minusOne /* synthesis syn_keep = 1 */ ;
  wire                io_push_fire;
  wire                io_pop_fire;
  wire                logic_ptr_fmax_incr;
  wire                logic_ptr_fmax_decr;
  reg        [5:0]    logic_ptr_fmax_value;
  (* keep , syn_keep *) wire       [5:0]    logic_ptr_fmax_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [5:0]    logic_ptr_fmax_minusOne /* synthesis syn_keep = 1 */ ;
  wire                logic_push_onRam_write_valid;
  wire       [4:0]    logic_push_onRam_write_payload_address;
  wire       [15:0]   logic_push_onRam_write_payload_data;
  wire                logic_pop_addressGen_valid;
  reg                 logic_pop_addressGen_ready;
  wire       [4:0]    logic_pop_addressGen_payload;
  wire                logic_pop_addressGen_fire;
  wire                logic_pop_sync_readArbitation_valid;
  wire                logic_pop_sync_readArbitation_ready;
  wire       [4:0]    logic_pop_sync_readArbitation_payload;
  reg                 logic_pop_addressGen_rValid;
  reg        [4:0]    logic_pop_addressGen_rData;
  wire                logic_pop_sync_readPort_cmd_valid;
  wire       [4:0]    logic_pop_sync_readPort_cmd_payload;
  wire       [15:0]   logic_pop_sync_readPort_rsp;
  wire                logic_pop_addressGen_toFlowFire_valid;
  wire       [4:0]    logic_pop_addressGen_toFlowFire_payload;
  wire                logic_pop_sync_readArbitation_translated_valid;
  wire                logic_pop_sync_readArbitation_translated_ready;
  wire       [15:0]   logic_pop_sync_readArbitation_translated_payload;
  wire                logic_pop_sync_readArbitation_fire;
  reg        [5:0]    logic_pop_sync_popReg;
  wire                logic_fmaxAvail_incr;
  wire                logic_fmaxAvail_decr;
  reg        [5:0]    logic_fmaxAvail_value;
  (* keep , syn_keep *) wire       [5:0]    logic_fmaxAvail_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [5:0]    logic_fmaxAvail_minusOne /* synthesis syn_keep = 1 */ ;
  reg [15:0] logic_ram [0:31];

  always @(posedge clk) begin
    if(t_1) begin
      logic_ram[logic_push_onRam_write_payload_address] <= logic_push_onRam_write_payload_data;
    end
  end

  always @(posedge clk) begin
    if(logic_pop_sync_readPort_cmd_valid) begin
      logic_ram_spinal_port1 <= logic_ram[logic_pop_sync_readPort_cmd_payload];
    end
  end

  always @(*) begin
    t_1 = 1'b0;
    if(logic_push_onRam_write_valid) begin
      t_1 = 1'b1;
    end
  end

  assign logic_ptr_arb_fmax_emptyTracker_plusOne = (logic_ptr_arb_fmax_emptyTracker_value + 6'h01);
  assign logic_ptr_arb_fmax_emptyTracker_minusOne = (logic_ptr_arb_fmax_emptyTracker_value - 6'h01);
  assign logic_ptr_arb_fmax_emptyTracker_incr = logic_ptr_doPop;
  assign logic_ptr_arb_fmax_emptyTracker_decr = logic_ptr_doPush;
  assign logic_ptr_empty = logic_ptr_arb_fmax_emptyTracker_value[5];
  assign logic_ptr_arb_fmax_fullTracker_plusOne = (logic_ptr_arb_fmax_fullTracker_value + 6'h01);
  assign logic_ptr_arb_fmax_fullTracker_minusOne = (logic_ptr_arb_fmax_fullTracker_value - 6'h01);
  assign io_push_fire = (io_push_valid && io_push_ready);
  assign logic_ptr_arb_fmax_fullTracker_incr = io_push_fire;
  assign io_pop_fire = (io_pop_valid && io_pop_ready);
  assign logic_ptr_arb_fmax_fullTracker_decr = io_pop_fire;
  assign logic_ptr_full = logic_ptr_arb_fmax_fullTracker_value[5];
  assign logic_ptr_fmax_plusOne = (logic_ptr_fmax_value + 6'h01);
  assign logic_ptr_fmax_minusOne = (logic_ptr_fmax_value - 6'h01);
  assign logic_ptr_fmax_incr = io_push_fire;
  assign logic_ptr_fmax_decr = io_pop_fire;
  assign logic_ptr_occupancy = logic_ptr_fmax_value;
  assign io_push_ready = (! logic_ptr_full);
  assign logic_ptr_doPush = io_push_fire;
  assign logic_push_onRam_write_valid = io_push_fire;
  assign logic_push_onRam_write_payload_address = logic_ptr_push[4:0];
  assign logic_push_onRam_write_payload_data = io_push_payload;
  assign logic_pop_addressGen_valid = (! logic_ptr_empty);
  assign logic_pop_addressGen_payload = logic_ptr_pop[4:0];
  assign logic_pop_addressGen_fire = (logic_pop_addressGen_valid && logic_pop_addressGen_ready);
  assign logic_ptr_doPop = logic_pop_addressGen_fire;
  always @(*) begin
    logic_pop_addressGen_ready = logic_pop_sync_readArbitation_ready;
    if((! logic_pop_sync_readArbitation_valid)) begin
      logic_pop_addressGen_ready = 1'b1;
    end
  end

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
  assign logic_fmaxAvail_plusOne = (logic_fmaxAvail_value + 6'h01);
  assign logic_fmaxAvail_minusOne = (logic_fmaxAvail_value - 6'h01);
  assign logic_fmaxAvail_incr = io_pop_fire;
  assign logic_fmaxAvail_decr = io_push_fire;
  assign io_availability = logic_fmaxAvail_value;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      logic_ptr_push <= 6'h0;
      logic_ptr_pop <= 6'h0;
      logic_ptr_wentUp <= 1'b0;
      logic_ptr_arb_fmax_emptyTracker_value <= 6'h20;
      logic_ptr_arb_fmax_fullTracker_value <= 6'h0;
      logic_ptr_fmax_value <= 6'h0;
      logic_pop_addressGen_rValid <= 1'b0;
      logic_pop_sync_popReg <= 6'h0;
      logic_fmaxAvail_value <= 6'h20;
    end else begin
      if((logic_ptr_doPush != logic_ptr_doPop)) begin
        logic_ptr_wentUp <= logic_ptr_doPush;
      end
      if(io_flush) begin
        logic_ptr_wentUp <= 1'b0;
      end
      if((logic_ptr_arb_fmax_emptyTracker_incr != logic_ptr_arb_fmax_emptyTracker_decr)) begin
        logic_ptr_arb_fmax_emptyTracker_value <= (logic_ptr_arb_fmax_emptyTracker_incr ? logic_ptr_arb_fmax_emptyTracker_plusOne : logic_ptr_arb_fmax_emptyTracker_minusOne);
      end
      if(io_flush) begin
        logic_ptr_arb_fmax_emptyTracker_value <= 6'h20;
      end
      if((logic_ptr_arb_fmax_fullTracker_incr != logic_ptr_arb_fmax_fullTracker_decr)) begin
        logic_ptr_arb_fmax_fullTracker_value <= (logic_ptr_arb_fmax_fullTracker_incr ? logic_ptr_arb_fmax_fullTracker_plusOne : logic_ptr_arb_fmax_fullTracker_minusOne);
      end
      if(io_flush) begin
        logic_ptr_arb_fmax_fullTracker_value <= 6'h0;
      end
      if(logic_ptr_doPush) begin
        logic_ptr_push <= (logic_ptr_push + 6'h01);
      end
      if(logic_ptr_doPop) begin
        logic_ptr_pop <= (logic_ptr_pop + 6'h01);
      end
      if(io_flush) begin
        logic_ptr_push <= 6'h0;
        logic_ptr_pop <= 6'h0;
      end
      if((logic_ptr_fmax_incr != logic_ptr_fmax_decr)) begin
        logic_ptr_fmax_value <= (logic_ptr_fmax_incr ? logic_ptr_fmax_plusOne : logic_ptr_fmax_minusOne);
      end
      if(io_flush) begin
        logic_ptr_fmax_value <= 6'h0;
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
        logic_pop_sync_popReg <= 6'h0;
      end
      if((logic_fmaxAvail_incr != logic_fmaxAvail_decr)) begin
        logic_fmaxAvail_value <= (logic_fmaxAvail_incr ? logic_fmaxAvail_plusOne : logic_fmaxAvail_minusOne);
      end
      if(io_flush) begin
        logic_fmaxAvail_value <= 6'h20;
      end
    end
  end

  always @(posedge clk) begin
    if(logic_pop_addressGen_ready) begin
      logic_pop_addressGen_rData <= logic_pop_addressGen_payload;
    end
  end


endmodule

module StreamFifo_4 (
  input  wire          io_push_valid,
  output wire          io_push_ready,
  input  wire [15:0]   io_push_payload,
  output wire          io_pop_valid,
  input  wire          io_pop_ready,
  output wire [15:0]   io_pop_payload,
  input  wire          io_flush,
  output wire [10:0]   io_occupancy,
  output wire [10:0]   io_availability,
  input  wire          clk,
  input  wire          resetn
);

  reg        [15:0]   logic_ram_spinal_port1;
  reg                 t_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [10:0]   logic_ptr_push;
  reg        [10:0]   logic_ptr_pop;
  wire       [10:0]   logic_ptr_occupancy;
  wire       [10:0]   logic_ptr_popOnIo;
  reg                 logic_ptr_wentUp;
  wire                logic_ptr_arb_fmax_emptyTracker_incr;
  wire                logic_ptr_arb_fmax_emptyTracker_decr;
  reg        [10:0]   logic_ptr_arb_fmax_emptyTracker_value;
  (* keep , syn_keep *) wire       [10:0]   logic_ptr_arb_fmax_emptyTracker_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [10:0]   logic_ptr_arb_fmax_emptyTracker_minusOne /* synthesis syn_keep = 1 */ ;
  wire                logic_ptr_arb_fmax_fullTracker_incr;
  wire                logic_ptr_arb_fmax_fullTracker_decr;
  reg        [10:0]   logic_ptr_arb_fmax_fullTracker_value;
  (* keep , syn_keep *) wire       [10:0]   logic_ptr_arb_fmax_fullTracker_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [10:0]   logic_ptr_arb_fmax_fullTracker_minusOne /* synthesis syn_keep = 1 */ ;
  wire                io_push_fire;
  wire                io_pop_fire;
  wire                logic_ptr_fmax_incr;
  wire                logic_ptr_fmax_decr;
  reg        [10:0]   logic_ptr_fmax_value;
  (* keep , syn_keep *) wire       [10:0]   logic_ptr_fmax_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [10:0]   logic_ptr_fmax_minusOne /* synthesis syn_keep = 1 */ ;
  wire                logic_push_onRam_write_valid;
  wire       [9:0]    logic_push_onRam_write_payload_address;
  wire       [15:0]   logic_push_onRam_write_payload_data;
  wire                logic_pop_addressGen_valid;
  reg                 logic_pop_addressGen_ready;
  wire       [9:0]    logic_pop_addressGen_payload;
  wire                logic_pop_addressGen_fire;
  wire                logic_pop_sync_readArbitation_valid;
  wire                logic_pop_sync_readArbitation_ready;
  wire       [9:0]    logic_pop_sync_readArbitation_payload;
  reg                 logic_pop_addressGen_rValid;
  reg        [9:0]    logic_pop_addressGen_rData;
  wire                logic_pop_sync_readPort_cmd_valid;
  wire       [9:0]    logic_pop_sync_readPort_cmd_payload;
  wire       [15:0]   logic_pop_sync_readPort_rsp;
  wire                logic_pop_addressGen_toFlowFire_valid;
  wire       [9:0]    logic_pop_addressGen_toFlowFire_payload;
  wire                logic_pop_sync_readArbitation_translated_valid;
  wire                logic_pop_sync_readArbitation_translated_ready;
  wire       [15:0]   logic_pop_sync_readArbitation_translated_payload;
  wire                logic_pop_sync_readArbitation_fire;
  reg        [10:0]   logic_pop_sync_popReg;
  wire                logic_fmaxAvail_incr;
  wire                logic_fmaxAvail_decr;
  reg        [10:0]   logic_fmaxAvail_value;
  (* keep , syn_keep *) wire       [10:0]   logic_fmaxAvail_plusOne /* synthesis syn_keep = 1 */ ;
  (* keep , syn_keep *) wire       [10:0]   logic_fmaxAvail_minusOne /* synthesis syn_keep = 1 */ ;
  reg [15:0] logic_ram [0:1023];

  always @(posedge clk) begin
    if(t_1) begin
      logic_ram[logic_push_onRam_write_payload_address] <= logic_push_onRam_write_payload_data;
    end
  end

  always @(posedge clk) begin
    if(logic_pop_sync_readPort_cmd_valid) begin
      logic_ram_spinal_port1 <= logic_ram[logic_pop_sync_readPort_cmd_payload];
    end
  end

  always @(*) begin
    t_1 = 1'b0;
    if(logic_push_onRam_write_valid) begin
      t_1 = 1'b1;
    end
  end

  assign logic_ptr_arb_fmax_emptyTracker_plusOne = (logic_ptr_arb_fmax_emptyTracker_value + 11'h001);
  assign logic_ptr_arb_fmax_emptyTracker_minusOne = (logic_ptr_arb_fmax_emptyTracker_value - 11'h001);
  assign logic_ptr_arb_fmax_emptyTracker_incr = logic_ptr_doPop;
  assign logic_ptr_arb_fmax_emptyTracker_decr = logic_ptr_doPush;
  assign logic_ptr_empty = logic_ptr_arb_fmax_emptyTracker_value[10];
  assign logic_ptr_arb_fmax_fullTracker_plusOne = (logic_ptr_arb_fmax_fullTracker_value + 11'h001);
  assign logic_ptr_arb_fmax_fullTracker_minusOne = (logic_ptr_arb_fmax_fullTracker_value - 11'h001);
  assign io_push_fire = (io_push_valid && io_push_ready);
  assign logic_ptr_arb_fmax_fullTracker_incr = io_push_fire;
  assign io_pop_fire = (io_pop_valid && io_pop_ready);
  assign logic_ptr_arb_fmax_fullTracker_decr = io_pop_fire;
  assign logic_ptr_full = logic_ptr_arb_fmax_fullTracker_value[10];
  assign logic_ptr_fmax_plusOne = (logic_ptr_fmax_value + 11'h001);
  assign logic_ptr_fmax_minusOne = (logic_ptr_fmax_value - 11'h001);
  assign logic_ptr_fmax_incr = io_push_fire;
  assign logic_ptr_fmax_decr = io_pop_fire;
  assign logic_ptr_occupancy = logic_ptr_fmax_value;
  assign io_push_ready = (! logic_ptr_full);
  assign logic_ptr_doPush = io_push_fire;
  assign logic_push_onRam_write_valid = io_push_fire;
  assign logic_push_onRam_write_payload_address = logic_ptr_push[9:0];
  assign logic_push_onRam_write_payload_data = io_push_payload;
  assign logic_pop_addressGen_valid = (! logic_ptr_empty);
  assign logic_pop_addressGen_payload = logic_ptr_pop[9:0];
  assign logic_pop_addressGen_fire = (logic_pop_addressGen_valid && logic_pop_addressGen_ready);
  assign logic_ptr_doPop = logic_pop_addressGen_fire;
  always @(*) begin
    logic_pop_addressGen_ready = logic_pop_sync_readArbitation_ready;
    if((! logic_pop_sync_readArbitation_valid)) begin
      logic_pop_addressGen_ready = 1'b1;
    end
  end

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
  assign logic_fmaxAvail_plusOne = (logic_fmaxAvail_value + 11'h001);
  assign logic_fmaxAvail_minusOne = (logic_fmaxAvail_value - 11'h001);
  assign logic_fmaxAvail_incr = io_pop_fire;
  assign logic_fmaxAvail_decr = io_push_fire;
  assign io_availability = logic_fmaxAvail_value;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      logic_ptr_push <= 11'h0;
      logic_ptr_pop <= 11'h0;
      logic_ptr_wentUp <= 1'b0;
      logic_ptr_arb_fmax_emptyTracker_value <= 11'h400;
      logic_ptr_arb_fmax_fullTracker_value <= 11'h0;
      logic_ptr_fmax_value <= 11'h0;
      logic_pop_addressGen_rValid <= 1'b0;
      logic_pop_sync_popReg <= 11'h0;
      logic_fmaxAvail_value <= 11'h400;
    end else begin
      if((logic_ptr_doPush != logic_ptr_doPop)) begin
        logic_ptr_wentUp <= logic_ptr_doPush;
      end
      if(io_flush) begin
        logic_ptr_wentUp <= 1'b0;
      end
      if((logic_ptr_arb_fmax_emptyTracker_incr != logic_ptr_arb_fmax_emptyTracker_decr)) begin
        logic_ptr_arb_fmax_emptyTracker_value <= (logic_ptr_arb_fmax_emptyTracker_incr ? logic_ptr_arb_fmax_emptyTracker_plusOne : logic_ptr_arb_fmax_emptyTracker_minusOne);
      end
      if(io_flush) begin
        logic_ptr_arb_fmax_emptyTracker_value <= 11'h400;
      end
      if((logic_ptr_arb_fmax_fullTracker_incr != logic_ptr_arb_fmax_fullTracker_decr)) begin
        logic_ptr_arb_fmax_fullTracker_value <= (logic_ptr_arb_fmax_fullTracker_incr ? logic_ptr_arb_fmax_fullTracker_plusOne : logic_ptr_arb_fmax_fullTracker_minusOne);
      end
      if(io_flush) begin
        logic_ptr_arb_fmax_fullTracker_value <= 11'h0;
      end
      if(logic_ptr_doPush) begin
        logic_ptr_push <= (logic_ptr_push + 11'h001);
      end
      if(logic_ptr_doPop) begin
        logic_ptr_pop <= (logic_ptr_pop + 11'h001);
      end
      if(io_flush) begin
        logic_ptr_push <= 11'h0;
        logic_ptr_pop <= 11'h0;
      end
      if((logic_ptr_fmax_incr != logic_ptr_fmax_decr)) begin
        logic_ptr_fmax_value <= (logic_ptr_fmax_incr ? logic_ptr_fmax_plusOne : logic_ptr_fmax_minusOne);
      end
      if(io_flush) begin
        logic_ptr_fmax_value <= 11'h0;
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
        logic_pop_sync_popReg <= 11'h0;
      end
      if((logic_fmaxAvail_incr != logic_fmaxAvail_decr)) begin
        logic_fmaxAvail_value <= (logic_fmaxAvail_incr ? logic_fmaxAvail_plusOne : logic_fmaxAvail_minusOne);
      end
      if(io_flush) begin
        logic_fmaxAvail_value <= 11'h400;
      end
    end
  end

  always @(posedge clk) begin
    if(logic_pop_addressGen_ready) begin
      logic_pop_addressGen_rData <= logic_pop_addressGen_payload;
    end
  end


endmodule

module LinearQuant (
  input  wire          x_tvalid,
  input  wire [15:0]   x_tdata,
  input  wire          scale_tvalid,
  input  wire [15:0]   scale_tdata,
  input  wire          zero_tvalid,
  output wire          zero_tready,
  input  wire [7:0]    zero_tdata,
  output wire          q_tvalid,
  output wire [7:0]    q_tdata,
  input  wire          clk,
  input  wire          resetn
);

  wire                x_regNext_div_ip_m_axis_result_tvalid;
  wire       [15:0]   x_regNext_div_ip_m_axis_result_tdata;
  wire                x_regNext_div_ip_m_axis_result_regNext_to_ip_m_axis_result_tvalid;
  wire       [15:0]   x_regNext_div_ip_m_axis_result_regNext_to_ip_m_axis_result_tdata;
  wire       [9:0]    t_add;
  wire       [15:0]   t_add_1;
  wire       [9:0]    t_add_2;
  wire       [9:0]    t_add_3;
  wire       [7:0]    t_q;
  reg                 x_regNext_valid;
  reg        [15:0]   x_regNext_payload;
  reg                 scale_regNext_valid;
  reg        [15:0]   scale_regNext_payload;
  reg                 x_regNext_div_ip_m_axis_result_regNext_valid;
  reg        [15:0]   x_regNext_div_ip_m_axis_result_regNext_payload;
  wire       [9:0]    add;
  reg        [7:0]    q;

  assign t_add_1 = x_regNext_div_ip_m_axis_result_regNext_to_ip_m_axis_result_tdata;
  assign t_add = t_add_1[9:0];
  assign t_add_2 = t_add_3;
  assign t_add_3 = {2'd0, zero_tdata};
  assign t_q = add[7:0];
  fp16div12 x_regNext_div_ip (
    .aclk                 (clk                                       ), //i
    .s_axis_a_tvalid      (x_regNext_valid                           ), //i
    .s_axis_a_tdata       (x_regNext_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (scale_regNext_valid                       ), //i
    .s_axis_b_tdata       (scale_regNext_payload[15:0]               ), //i
    .m_axis_result_tvalid (x_regNext_div_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (x_regNext_div_ip_m_axis_result_tdata[15:0])  //o
  );
  fp16toint9d4 x_regNext_div_ip_m_axis_result_regNext_to_ip (
    .aclk                 (clk                                                                   ), //i
    .s_axis_a_tvalid      (x_regNext_div_ip_m_axis_result_regNext_valid                          ), //i
    .s_axis_a_tdata       (x_regNext_div_ip_m_axis_result_regNext_payload[15:0]                  ), //i
    .m_axis_result_tvalid (x_regNext_div_ip_m_axis_result_regNext_to_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (x_regNext_div_ip_m_axis_result_regNext_to_ip_m_axis_result_tdata[15:0])  //o
  );
  assign zero_tready = x_regNext_div_ip_m_axis_result_regNext_to_ip_m_axis_result_tvalid;
  assign add = ($signed(t_add) + $signed(t_add_2));
  always @(*) begin
    q = t_q;
    if(($signed(add) < $signed(10'h0))) begin
      q = 8'h0;
    end
    if(($signed(10'h100) <= $signed(add))) begin
      q = 8'hff;
    end
  end

  assign q_tvalid = x_regNext_div_ip_m_axis_result_regNext_to_ip_m_axis_result_tvalid;
  assign q_tdata = q;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      x_regNext_valid <= 1'b0;
      scale_regNext_valid <= 1'b0;
      x_regNext_div_ip_m_axis_result_regNext_valid <= 1'b0;
    end else begin
      x_regNext_valid <= x_tvalid;
      scale_regNext_valid <= scale_tvalid;
      x_regNext_div_ip_m_axis_result_regNext_valid <= x_regNext_div_ip_m_axis_result_tvalid;
    end
  end

  always @(posedge clk) begin
    x_regNext_payload <= x_tdata;
    scale_regNext_payload <= scale_tdata;
    x_regNext_div_ip_m_axis_result_regNext_payload <= x_regNext_div_ip_m_axis_result_tdata;
  end


endmodule

module GetScaleZero (
  input  wire          max_tvalid,
  input  wire [15:0]   max_tdata,
  input  wire          min_tvalid,
  input  wire [15:0]   min_tdata,
  output wire          scale_tvalid,
  output wire [15:0]   scale_tdata,
  output wire          zero_tvalid,
  output wire [7:0]    zero_tdata,
  input  wire          clk,
  input  wire          resetn
);

  wire                fifo_io_push_ready;
  wire                fifo_io_pop_valid;
  wire       [15:0]   fifo_io_pop_payload;
  wire       [5:0]    fifo_io_occupancy;
  wire       [5:0]    fifo_io_availability;
  wire                max_sub_ip_m_axis_result_tvalid;
  wire       [15:0]   max_sub_ip_m_axis_result_tdata;
  wire                max_sub_ip_m_axis_result_div_ip_m_axis_result_tvalid;
  wire       [15:0]   max_sub_ip_m_axis_result_div_ip_m_axis_result_tdata;
  wire                minFlowDly_div_ip_m_axis_result_tvalid;
  wire       [15:0]   minFlowDly_div_ip_m_axis_result_tdata;
  wire                divRev_to_ip_m_axis_result_tvalid;
  wire       [15:0]   divRev_to_ip_m_axis_result_tdata;
  wire       [15:0]   t_when;
  wire                maxIntFlow_valid;
  wire       [15:0]   maxIntFlow_payload;
  wire                minFlowDly_valid;
  wire       [15:0]   minFlowDly_payload;
  wire                scale_valid;
  wire       [15:0]   scale_payload;
  wire                divRev_valid;
  wire       [15:0]   divRev_payload;
  wire       [7:0]    maxInt;
  reg        [7:0]    zero;

  assign t_when = {8'd0, maxInt};
  StreamFifo_3 fifo (
    .io_push_valid   (min_tvalid               ), //i
    .io_push_ready   (fifo_io_push_ready       ), //o
    .io_push_payload (min_tdata[15:0]          ), //i
    .io_pop_valid    (fifo_io_pop_valid        ), //o
    .io_pop_ready    (scale_valid              ), //i
    .io_pop_payload  (fifo_io_pop_payload[15:0]), //o
    .io_flush        (1'b0                     ), //i
    .io_occupancy    (fifo_io_occupancy[5:0]   ), //o
    .io_availability (fifo_io_availability[5:0]), //o
    .clk             (clk                      ), //i
    .resetn          (resetn                   )  //i
  );
  fp16sub8 max_sub_ip (
    .aclk                 (clk                                 ), //i
    .s_axis_a_tvalid      (max_tvalid                          ), //i
    .s_axis_a_tdata       (max_tdata[15:0]                     ), //i
    .s_axis_b_tvalid      (min_tvalid                          ), //i
    .s_axis_b_tdata       (min_tdata[15:0]                     ), //i
    .m_axis_result_tvalid (max_sub_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (max_sub_ip_m_axis_result_tdata[15:0])  //o
  );
  fp16div12 max_sub_ip_m_axis_result_div_ip (
    .aclk                 (clk                                                      ), //i
    .s_axis_a_tvalid      (max_sub_ip_m_axis_result_tvalid                          ), //i
    .s_axis_a_tdata       (max_sub_ip_m_axis_result_tdata[15:0]                     ), //i
    .s_axis_b_tvalid      (maxIntFlow_valid                                         ), //i
    .s_axis_b_tdata       (maxIntFlow_payload[15:0]                                 ), //i
    .m_axis_result_tvalid (max_sub_ip_m_axis_result_div_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (max_sub_ip_m_axis_result_div_ip_m_axis_result_tdata[15:0])  //o
  );
  fp16div12 minFlowDly_div_ip (
    .aclk                 (clk                                        ), //i
    .s_axis_a_tvalid      (minFlowDly_valid                           ), //i
    .s_axis_a_tdata       (minFlowDly_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (scale_valid                                ), //i
    .s_axis_b_tdata       (scale_payload[15:0]                        ), //i
    .m_axis_result_tvalid (minFlowDly_div_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (minFlowDly_div_ip_m_axis_result_tdata[15:0])  //o
  );
  fp16toint9d4 divRev_to_ip (
    .aclk                 (clk                                   ), //i
    .s_axis_a_tvalid      (divRev_valid                          ), //i
    .s_axis_a_tdata       (divRev_payload[15:0]                  ), //i
    .m_axis_result_tvalid (divRev_to_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (divRev_to_ip_m_axis_result_tdata[15:0])  //o
  );
  assign maxIntFlow_valid = 1'b1;
  assign maxIntFlow_payload = 16'h5bf8;
  assign scale_valid = max_sub_ip_m_axis_result_div_ip_m_axis_result_tvalid;
  assign scale_payload = max_sub_ip_m_axis_result_div_ip_m_axis_result_tdata;
  assign divRev_valid = minFlowDly_div_ip_m_axis_result_tvalid;
  assign divRev_payload = {(~ minFlowDly_div_ip_m_axis_result_tdata[15 : 15]),minFlowDly_div_ip_m_axis_result_tdata[14 : 0]};
  assign minFlowDly_valid = fifo_io_pop_valid;
  assign minFlowDly_payload = fifo_io_pop_payload;
  assign maxInt = 8'hff;
  always @(*) begin
    zero = divRev_to_ip_m_axis_result_tdata[7:0];
    if((t_when < divRev_to_ip_m_axis_result_tdata)) begin
      zero = maxInt;
    end
  end

  assign zero_tvalid = divRev_to_ip_m_axis_result_tvalid;
  assign zero_tdata = zero;
  assign scale_tvalid = scale_valid;
  assign scale_tdata = scale_payload;

endmodule

module FindRange (
  input  wire          x_tvalid,
  input  wire [15:0]   x_tdata,
  output wire          max_tvalid,
  output wire [15:0]   max_tdata,
  output wire          min_tvalid,
  output wire [15:0]   min_tdata,
  input  wire [15:0]   cfg_length,
  input  wire          clk,
  input  wire          resetn
);

  wire                x_lt_async_ip_m_axis_result_tvalid;
  wire       [7:0]    x_lt_async_ip_m_axis_result_tdata;
  wire                maxFlow_lt_async_ip_m_axis_result_tvalid;
  wire       [7:0]    maxFlow_lt_async_ip_m_axis_result_tdata;
  wire       [15:0]   t_cntAbout2Ovf;
  reg        [15:0]   cnt;
  wire                cntAbout2Ovf;
  reg                 cntOvf;
  reg                 maxFlow_valid;
  reg        [15:0]   maxFlow_payload;
  reg                 minFlow_valid;
  reg        [15:0]   minFlow_payload;
  wire                xLessThanMin_valid;
  wire                xLessThanMin_payload;
  wire                xGreaterThanMax_valid;
  wire                xGreaterThanMax_payload;
  reg        [15:0]   minNext;
  reg        [15:0]   maxNext;
  wire                vld;
  reg                 vldDly;
  reg        [15:0]   minNext_regNext;
  reg        [15:0]   maxNext_regNext;

  assign t_cntAbout2Ovf = (cfg_length - 16'h0001);
  fp16lt0 x_lt_async_ip (
    .s_axis_a_tvalid      (x_tvalid                              ), //i
    .s_axis_a_tdata       (x_tdata[15:0]                         ), //i
    .s_axis_b_tvalid      (minFlow_valid                         ), //i
    .s_axis_b_tdata       (minFlow_payload[15:0]                 ), //i
    .m_axis_result_tvalid (x_lt_async_ip_m_axis_result_tvalid    ), //o
    .m_axis_result_tdata  (x_lt_async_ip_m_axis_result_tdata[7:0])  //o
  );
  fp16lt0 maxFlow_lt_async_ip (
    .s_axis_a_tvalid      (maxFlow_valid                               ), //i
    .s_axis_a_tdata       (maxFlow_payload[15:0]                       ), //i
    .s_axis_b_tvalid      (x_tvalid                                    ), //i
    .s_axis_b_tdata       (x_tdata[15:0]                               ), //i
    .m_axis_result_tvalid (maxFlow_lt_async_ip_m_axis_result_tvalid    ), //o
    .m_axis_result_tdata  (maxFlow_lt_async_ip_m_axis_result_tdata[7:0])  //o
  );
  assign cntAbout2Ovf = (cnt == t_cntAbout2Ovf);
  always @(*) begin
    maxFlow_valid = x_tvalid;
    if(x_tvalid) begin
      if(cntOvf) begin
        maxFlow_valid = 1'b0;
      end
    end
  end

  always @(*) begin
    minFlow_valid = x_tvalid;
    if(x_tvalid) begin
      if(cntOvf) begin
        minFlow_valid = 1'b0;
      end
    end
  end

  assign xLessThanMin_valid = x_lt_async_ip_m_axis_result_tvalid;
  assign xLessThanMin_payload = x_lt_async_ip_m_axis_result_tdata[0];
  assign xGreaterThanMax_valid = maxFlow_lt_async_ip_m_axis_result_tvalid;
  assign xGreaterThanMax_payload = maxFlow_lt_async_ip_m_axis_result_tdata[0];
  always @(*) begin
    minNext = minFlow_payload;
    if(x_tvalid) begin
      if(xLessThanMin_payload) begin
        minNext = x_tdata;
      end
    end
  end

  always @(*) begin
    maxNext = maxFlow_payload;
    if(x_tvalid) begin
      if(xGreaterThanMax_payload) begin
        maxNext = x_tdata;
      end
    end
  end

  assign vld = (x_tvalid && cntOvf);
  assign min_tvalid = vldDly;
  assign max_tvalid = vldDly;
  assign min_tdata = minNext_regNext;
  assign max_tdata = maxNext_regNext;
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      cnt <= 16'h0;
      cntOvf <= 1'b0;
      maxFlow_payload <= 16'hfc00;
      minFlow_payload <= 16'h7c00;
      vldDly <= 1'b0;
    end else begin
      if(x_tvalid) begin
        cnt <= (cnt + 16'h0001);
        if(cntAbout2Ovf) begin
          cntOvf <= 1'b1;
        end
        if(cntOvf) begin
          cnt <= 16'h0;
          cntOvf <= 1'b0;
        end
      end
      if(x_tvalid) begin
        minFlow_payload <= minNext;
        maxFlow_payload <= maxNext;
        if(cntOvf) begin
          minFlow_payload <= 16'h7c00;
          maxFlow_payload <= 16'hfc00;
        end
      end
      vldDly <= vld;
    end
  end

  always @(posedge clk) begin
    minNext_regNext <= minNext;
    maxNext_regNext <= maxNext;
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
  wire       [11:0]   t_sinAddr;
  wire       [11:0]   t_cosAddr;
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
  reg [15:0] rom [0:4095];

  assign t_sinAddr = (12'hfff - lowQuarter);
  assign t_cosAddr = (12'hfff - lowQuarter);
  initial begin
    rom[0] = 16'b0000000000000000;
    rom[1] = 16'b0000111001001000;
    rom[2] = 16'b0001001001001000;
    rom[3] = 16'b0001010010110110;
    rom[4] = 16'b0001011001001000;
    rom[5] = 16'b0001011111011011;
    rom[6] = 16'b0001100010110110;
    rom[7] = 16'b0001100101111111;
    rom[8] = 16'b0001101001001000;
    rom[9] = 16'b0001101100010010;
    rom[10] = 16'b0001101111011011;
    rom[11] = 16'b0001110001010010;
    rom[12] = 16'b0001110010110110;
    rom[13] = 16'b0001110100011011;
    rom[14] = 16'b0001110101111111;
    rom[15] = 16'b0001110111100100;
    rom[16] = 16'b0001111001001000;
    rom[17] = 16'b0001111010101101;
    rom[18] = 16'b0001111100010010;
    rom[19] = 16'b0001111101110110;
    rom[20] = 16'b0001111111011011;
    rom[21] = 16'b0010000000100000;
    rom[22] = 16'b0010000001010010;
    rom[23] = 16'b0010000010000100;
    rom[24] = 16'b0010000010110110;
    rom[25] = 16'b0010000011101001;
    rom[26] = 16'b0010000100011011;
    rom[27] = 16'b0010000101001101;
    rom[28] = 16'b0010000101111111;
    rom[29] = 16'b0010000110110010;
    rom[30] = 16'b0010000111100100;
    rom[31] = 16'b0010001000010110;
    rom[32] = 16'b0010001001001000;
    rom[33] = 16'b0010001001111011;
    rom[34] = 16'b0010001010101101;
    rom[35] = 16'b0010001011011111;
    rom[36] = 16'b0010001100010001;
    rom[37] = 16'b0010001101000100;
    rom[38] = 16'b0010001101110110;
    rom[39] = 16'b0010001110101000;
    rom[40] = 16'b0010001111011011;
    rom[41] = 16'b0010010000000110;
    rom[42] = 16'b0010010000100000;
    rom[43] = 16'b0010010000111001;
    rom[44] = 16'b0010010001010010;
    rom[45] = 16'b0010010001101011;
    rom[46] = 16'b0010010010000100;
    rom[47] = 16'b0010010010011101;
    rom[48] = 16'b0010010010110110;
    rom[49] = 16'b0010010011001111;
    rom[50] = 16'b0010010011101001;
    rom[51] = 16'b0010010100000010;
    rom[52] = 16'b0010010100011011;
    rom[53] = 16'b0010010100110100;
    rom[54] = 16'b0010010101001101;
    rom[55] = 16'b0010010101100110;
    rom[56] = 16'b0010010101111111;
    rom[57] = 16'b0010010110011000;
    rom[58] = 16'b0010010110110010;
    rom[59] = 16'b0010010111001011;
    rom[60] = 16'b0010010111100100;
    rom[61] = 16'b0010010111111101;
    rom[62] = 16'b0010011000010110;
    rom[63] = 16'b0010011000101111;
    rom[64] = 16'b0010011001001000;
    rom[65] = 16'b0010011001100001;
    rom[66] = 16'b0010011001111011;
    rom[67] = 16'b0010011010010100;
    rom[68] = 16'b0010011010101101;
    rom[69] = 16'b0010011011000110;
    rom[70] = 16'b0010011011011111;
    rom[71] = 16'b0010011011111000;
    rom[72] = 16'b0010011100010001;
    rom[73] = 16'b0010011100101010;
    rom[74] = 16'b0010011101000100;
    rom[75] = 16'b0010011101011101;
    rom[76] = 16'b0010011101110110;
    rom[77] = 16'b0010011110001111;
    rom[78] = 16'b0010011110101000;
    rom[79] = 16'b0010011111000001;
    rom[80] = 16'b0010011111011010;
    rom[81] = 16'b0010011111110011;
    rom[82] = 16'b0010100000000110;
    rom[83] = 16'b0010100000010011;
    rom[84] = 16'b0010100000011111;
    rom[85] = 16'b0010100000101100;
    rom[86] = 16'b0010100000111001;
    rom[87] = 16'b0010100001000101;
    rom[88] = 16'b0010100001010010;
    rom[89] = 16'b0010100001011110;
    rom[90] = 16'b0010100001101011;
    rom[91] = 16'b0010100001110111;
    rom[92] = 16'b0010100010000100;
    rom[93] = 16'b0010100010010000;
    rom[94] = 16'b0010100010011101;
    rom[95] = 16'b0010100010101010;
    rom[96] = 16'b0010100010110110;
    rom[97] = 16'b0010100011000011;
    rom[98] = 16'b0010100011001111;
    rom[99] = 16'b0010100011011100;
    rom[100] = 16'b0010100011101000;
    rom[101] = 16'b0010100011110101;
    rom[102] = 16'b0010100100000001;
    rom[103] = 16'b0010100100001110;
    rom[104] = 16'b0010100100011011;
    rom[105] = 16'b0010100100100111;
    rom[106] = 16'b0010100100110100;
    rom[107] = 16'b0010100101000000;
    rom[108] = 16'b0010100101001101;
    rom[109] = 16'b0010100101011001;
    rom[110] = 16'b0010100101100110;
    rom[111] = 16'b0010100101110010;
    rom[112] = 16'b0010100101111111;
    rom[113] = 16'b0010100110001100;
    rom[114] = 16'b0010100110011000;
    rom[115] = 16'b0010100110100101;
    rom[116] = 16'b0010100110110001;
    rom[117] = 16'b0010100110111110;
    rom[118] = 16'b0010100111001010;
    rom[119] = 16'b0010100111010111;
    rom[120] = 16'b0010100111100011;
    rom[121] = 16'b0010100111110000;
    rom[122] = 16'b0010100111111101;
    rom[123] = 16'b0010101000001001;
    rom[124] = 16'b0010101000010110;
    rom[125] = 16'b0010101000100010;
    rom[126] = 16'b0010101000101111;
    rom[127] = 16'b0010101000111011;
    rom[128] = 16'b0010101001001000;
    rom[129] = 16'b0010101001010100;
    rom[130] = 16'b0010101001100001;
    rom[131] = 16'b0010101001101110;
    rom[132] = 16'b0010101001111010;
    rom[133] = 16'b0010101010000111;
    rom[134] = 16'b0010101010010011;
    rom[135] = 16'b0010101010100000;
    rom[136] = 16'b0010101010101100;
    rom[137] = 16'b0010101010111001;
    rom[138] = 16'b0010101011000101;
    rom[139] = 16'b0010101011010010;
    rom[140] = 16'b0010101011011110;
    rom[141] = 16'b0010101011101011;
    rom[142] = 16'b0010101011111000;
    rom[143] = 16'b0010101100000100;
    rom[144] = 16'b0010101100010001;
    rom[145] = 16'b0010101100011101;
    rom[146] = 16'b0010101100101010;
    rom[147] = 16'b0010101100110110;
    rom[148] = 16'b0010101101000011;
    rom[149] = 16'b0010101101001111;
    rom[150] = 16'b0010101101011100;
    rom[151] = 16'b0010101101101000;
    rom[152] = 16'b0010101101110101;
    rom[153] = 16'b0010101110000010;
    rom[154] = 16'b0010101110001110;
    rom[155] = 16'b0010101110011011;
    rom[156] = 16'b0010101110100111;
    rom[157] = 16'b0010101110110100;
    rom[158] = 16'b0010101111000000;
    rom[159] = 16'b0010101111001101;
    rom[160] = 16'b0010101111011001;
    rom[161] = 16'b0010101111100110;
    rom[162] = 16'b0010101111110010;
    rom[163] = 16'b0010101111111111;
    rom[164] = 16'b0010110000000110;
    rom[165] = 16'b0010110000001100;
    rom[166] = 16'b0010110000010010;
    rom[167] = 16'b0010110000011001;
    rom[168] = 16'b0010110000011111;
    rom[169] = 16'b0010110000100101;
    rom[170] = 16'b0010110000101011;
    rom[171] = 16'b0010110000110010;
    rom[172] = 16'b0010110000111000;
    rom[173] = 16'b0010110000111110;
    rom[174] = 16'b0010110001000100;
    rom[175] = 16'b0010110001001011;
    rom[176] = 16'b0010110001010001;
    rom[177] = 16'b0010110001010111;
    rom[178] = 16'b0010110001011110;
    rom[179] = 16'b0010110001100100;
    rom[180] = 16'b0010110001101010;
    rom[181] = 16'b0010110001110000;
    rom[182] = 16'b0010110001110111;
    rom[183] = 16'b0010110001111101;
    rom[184] = 16'b0010110010000011;
    rom[185] = 16'b0010110010001001;
    rom[186] = 16'b0010110010010000;
    rom[187] = 16'b0010110010010110;
    rom[188] = 16'b0010110010011100;
    rom[189] = 16'b0010110010100010;
    rom[190] = 16'b0010110010101001;
    rom[191] = 16'b0010110010101111;
    rom[192] = 16'b0010110010110101;
    rom[193] = 16'b0010110010111100;
    rom[194] = 16'b0010110011000010;
    rom[195] = 16'b0010110011001000;
    rom[196] = 16'b0010110011001110;
    rom[197] = 16'b0010110011010101;
    rom[198] = 16'b0010110011011011;
    rom[199] = 16'b0010110011100001;
    rom[200] = 16'b0010110011100111;
    rom[201] = 16'b0010110011101110;
    rom[202] = 16'b0010110011110100;
    rom[203] = 16'b0010110011111010;
    rom[204] = 16'b0010110100000000;
    rom[205] = 16'b0010110100000111;
    rom[206] = 16'b0010110100001101;
    rom[207] = 16'b0010110100010011;
    rom[208] = 16'b0010110100011010;
    rom[209] = 16'b0010110100100000;
    rom[210] = 16'b0010110100100110;
    rom[211] = 16'b0010110100101100;
    rom[212] = 16'b0010110100110011;
    rom[213] = 16'b0010110100111001;
    rom[214] = 16'b0010110100111111;
    rom[215] = 16'b0010110101000101;
    rom[216] = 16'b0010110101001100;
    rom[217] = 16'b0010110101010010;
    rom[218] = 16'b0010110101011000;
    rom[219] = 16'b0010110101011110;
    rom[220] = 16'b0010110101100101;
    rom[221] = 16'b0010110101101011;
    rom[222] = 16'b0010110101110001;
    rom[223] = 16'b0010110101110111;
    rom[224] = 16'b0010110101111110;
    rom[225] = 16'b0010110110000100;
    rom[226] = 16'b0010110110001010;
    rom[227] = 16'b0010110110010000;
    rom[228] = 16'b0010110110010111;
    rom[229] = 16'b0010110110011101;
    rom[230] = 16'b0010110110100011;
    rom[231] = 16'b0010110110101010;
    rom[232] = 16'b0010110110110000;
    rom[233] = 16'b0010110110110110;
    rom[234] = 16'b0010110110111100;
    rom[235] = 16'b0010110111000011;
    rom[236] = 16'b0010110111001001;
    rom[237] = 16'b0010110111001111;
    rom[238] = 16'b0010110111010101;
    rom[239] = 16'b0010110111011100;
    rom[240] = 16'b0010110111100010;
    rom[241] = 16'b0010110111101000;
    rom[242] = 16'b0010110111101110;
    rom[243] = 16'b0010110111110101;
    rom[244] = 16'b0010110111111011;
    rom[245] = 16'b0010111000000001;
    rom[246] = 16'b0010111000000111;
    rom[247] = 16'b0010111000001110;
    rom[248] = 16'b0010111000010100;
    rom[249] = 16'b0010111000011010;
    rom[250] = 16'b0010111000100000;
    rom[251] = 16'b0010111000100111;
    rom[252] = 16'b0010111000101101;
    rom[253] = 16'b0010111000110011;
    rom[254] = 16'b0010111000111001;
    rom[255] = 16'b0010111001000000;
    rom[256] = 16'b0010111001000110;
    rom[257] = 16'b0010111001001100;
    rom[258] = 16'b0010111001010010;
    rom[259] = 16'b0010111001011001;
    rom[260] = 16'b0010111001011111;
    rom[261] = 16'b0010111001100101;
    rom[262] = 16'b0010111001101011;
    rom[263] = 16'b0010111001110010;
    rom[264] = 16'b0010111001111000;
    rom[265] = 16'b0010111001111110;
    rom[266] = 16'b0010111010000100;
    rom[267] = 16'b0010111010001011;
    rom[268] = 16'b0010111010010001;
    rom[269] = 16'b0010111010010111;
    rom[270] = 16'b0010111010011101;
    rom[271] = 16'b0010111010100100;
    rom[272] = 16'b0010111010101010;
    rom[273] = 16'b0010111010110000;
    rom[274] = 16'b0010111010110110;
    rom[275] = 16'b0010111010111101;
    rom[276] = 16'b0010111011000011;
    rom[277] = 16'b0010111011001001;
    rom[278] = 16'b0010111011001111;
    rom[279] = 16'b0010111011010110;
    rom[280] = 16'b0010111011011100;
    rom[281] = 16'b0010111011100010;
    rom[282] = 16'b0010111011101000;
    rom[283] = 16'b0010111011101111;
    rom[284] = 16'b0010111011110101;
    rom[285] = 16'b0010111011111011;
    rom[286] = 16'b0010111100000001;
    rom[287] = 16'b0010111100001000;
    rom[288] = 16'b0010111100001110;
    rom[289] = 16'b0010111100010100;
    rom[290] = 16'b0010111100011010;
    rom[291] = 16'b0010111100100001;
    rom[292] = 16'b0010111100100111;
    rom[293] = 16'b0010111100101101;
    rom[294] = 16'b0010111100110011;
    rom[295] = 16'b0010111100111010;
    rom[296] = 16'b0010111101000000;
    rom[297] = 16'b0010111101000110;
    rom[298] = 16'b0010111101001100;
    rom[299] = 16'b0010111101010011;
    rom[300] = 16'b0010111101011001;
    rom[301] = 16'b0010111101011111;
    rom[302] = 16'b0010111101100101;
    rom[303] = 16'b0010111101101100;
    rom[304] = 16'b0010111101110010;
    rom[305] = 16'b0010111101111000;
    rom[306] = 16'b0010111101111110;
    rom[307] = 16'b0010111110000100;
    rom[308] = 16'b0010111110001011;
    rom[309] = 16'b0010111110010001;
    rom[310] = 16'b0010111110010111;
    rom[311] = 16'b0010111110011101;
    rom[312] = 16'b0010111110100100;
    rom[313] = 16'b0010111110101010;
    rom[314] = 16'b0010111110110000;
    rom[315] = 16'b0010111110110110;
    rom[316] = 16'b0010111110111101;
    rom[317] = 16'b0010111111000011;
    rom[318] = 16'b0010111111001001;
    rom[319] = 16'b0010111111001111;
    rom[320] = 16'b0010111111010110;
    rom[321] = 16'b0010111111011100;
    rom[322] = 16'b0010111111100010;
    rom[323] = 16'b0010111111101000;
    rom[324] = 16'b0010111111101111;
    rom[325] = 16'b0010111111110101;
    rom[326] = 16'b0010111111111011;
    rom[327] = 16'b0011000000000001;
    rom[328] = 16'b0011000000000100;
    rom[329] = 16'b0011000000000111;
    rom[330] = 16'b0011000000001010;
    rom[331] = 16'b0011000000001101;
    rom[332] = 16'b0011000000010000;
    rom[333] = 16'b0011000000010011;
    rom[334] = 16'b0011000000010110;
    rom[335] = 16'b0011000000011010;
    rom[336] = 16'b0011000000011101;
    rom[337] = 16'b0011000000100000;
    rom[338] = 16'b0011000000100011;
    rom[339] = 16'b0011000000100110;
    rom[340] = 16'b0011000000101001;
    rom[341] = 16'b0011000000101100;
    rom[342] = 16'b0011000000101111;
    rom[343] = 16'b0011000000110010;
    rom[344] = 16'b0011000000110110;
    rom[345] = 16'b0011000000111001;
    rom[346] = 16'b0011000000111100;
    rom[347] = 16'b0011000000111111;
    rom[348] = 16'b0011000001000010;
    rom[349] = 16'b0011000001000101;
    rom[350] = 16'b0011000001001000;
    rom[351] = 16'b0011000001001011;
    rom[352] = 16'b0011000001001110;
    rom[353] = 16'b0011000001010010;
    rom[354] = 16'b0011000001010101;
    rom[355] = 16'b0011000001011000;
    rom[356] = 16'b0011000001011011;
    rom[357] = 16'b0011000001011110;
    rom[358] = 16'b0011000001100001;
    rom[359] = 16'b0011000001100100;
    rom[360] = 16'b0011000001100111;
    rom[361] = 16'b0011000001101010;
    rom[362] = 16'b0011000001101110;
    rom[363] = 16'b0011000001110001;
    rom[364] = 16'b0011000001110100;
    rom[365] = 16'b0011000001110111;
    rom[366] = 16'b0011000001111010;
    rom[367] = 16'b0011000001111101;
    rom[368] = 16'b0011000010000000;
    rom[369] = 16'b0011000010000011;
    rom[370] = 16'b0011000010000110;
    rom[371] = 16'b0011000010001010;
    rom[372] = 16'b0011000010001101;
    rom[373] = 16'b0011000010010000;
    rom[374] = 16'b0011000010010011;
    rom[375] = 16'b0011000010010110;
    rom[376] = 16'b0011000010011001;
    rom[377] = 16'b0011000010011100;
    rom[378] = 16'b0011000010011111;
    rom[379] = 16'b0011000010100010;
    rom[380] = 16'b0011000010100110;
    rom[381] = 16'b0011000010101001;
    rom[382] = 16'b0011000010101100;
    rom[383] = 16'b0011000010101111;
    rom[384] = 16'b0011000010110010;
    rom[385] = 16'b0011000010110101;
    rom[386] = 16'b0011000010111000;
    rom[387] = 16'b0011000010111011;
    rom[388] = 16'b0011000010111110;
    rom[389] = 16'b0011000011000010;
    rom[390] = 16'b0011000011000101;
    rom[391] = 16'b0011000011001000;
    rom[392] = 16'b0011000011001011;
    rom[393] = 16'b0011000011001110;
    rom[394] = 16'b0011000011010001;
    rom[395] = 16'b0011000011010100;
    rom[396] = 16'b0011000011010111;
    rom[397] = 16'b0011000011011010;
    rom[398] = 16'b0011000011011110;
    rom[399] = 16'b0011000011100001;
    rom[400] = 16'b0011000011100100;
    rom[401] = 16'b0011000011100111;
    rom[402] = 16'b0011000011101010;
    rom[403] = 16'b0011000011101101;
    rom[404] = 16'b0011000011110000;
    rom[405] = 16'b0011000011110011;
    rom[406] = 16'b0011000011110110;
    rom[407] = 16'b0011000011111001;
    rom[408] = 16'b0011000011111101;
    rom[409] = 16'b0011000100000000;
    rom[410] = 16'b0011000100000011;
    rom[411] = 16'b0011000100000110;
    rom[412] = 16'b0011000100001001;
    rom[413] = 16'b0011000100001100;
    rom[414] = 16'b0011000100001111;
    rom[415] = 16'b0011000100010010;
    rom[416] = 16'b0011000100010101;
    rom[417] = 16'b0011000100011000;
    rom[418] = 16'b0011000100011100;
    rom[419] = 16'b0011000100011111;
    rom[420] = 16'b0011000100100010;
    rom[421] = 16'b0011000100100101;
    rom[422] = 16'b0011000100101000;
    rom[423] = 16'b0011000100101011;
    rom[424] = 16'b0011000100101110;
    rom[425] = 16'b0011000100110001;
    rom[426] = 16'b0011000100110100;
    rom[427] = 16'b0011000100110111;
    rom[428] = 16'b0011000100111011;
    rom[429] = 16'b0011000100111110;
    rom[430] = 16'b0011000101000001;
    rom[431] = 16'b0011000101000100;
    rom[432] = 16'b0011000101000111;
    rom[433] = 16'b0011000101001010;
    rom[434] = 16'b0011000101001101;
    rom[435] = 16'b0011000101010000;
    rom[436] = 16'b0011000101010011;
    rom[437] = 16'b0011000101010110;
    rom[438] = 16'b0011000101011010;
    rom[439] = 16'b0011000101011101;
    rom[440] = 16'b0011000101100000;
    rom[441] = 16'b0011000101100011;
    rom[442] = 16'b0011000101100110;
    rom[443] = 16'b0011000101101001;
    rom[444] = 16'b0011000101101100;
    rom[445] = 16'b0011000101101111;
    rom[446] = 16'b0011000101110010;
    rom[447] = 16'b0011000101110101;
    rom[448] = 16'b0011000101111001;
    rom[449] = 16'b0011000101111100;
    rom[450] = 16'b0011000101111111;
    rom[451] = 16'b0011000110000010;
    rom[452] = 16'b0011000110000101;
    rom[453] = 16'b0011000110001000;
    rom[454] = 16'b0011000110001011;
    rom[455] = 16'b0011000110001110;
    rom[456] = 16'b0011000110010001;
    rom[457] = 16'b0011000110010100;
    rom[458] = 16'b0011000110010111;
    rom[459] = 16'b0011000110011011;
    rom[460] = 16'b0011000110011110;
    rom[461] = 16'b0011000110100001;
    rom[462] = 16'b0011000110100100;
    rom[463] = 16'b0011000110100111;
    rom[464] = 16'b0011000110101010;
    rom[465] = 16'b0011000110101101;
    rom[466] = 16'b0011000110110000;
    rom[467] = 16'b0011000110110011;
    rom[468] = 16'b0011000110110110;
    rom[469] = 16'b0011000110111001;
    rom[470] = 16'b0011000110111101;
    rom[471] = 16'b0011000111000000;
    rom[472] = 16'b0011000111000011;
    rom[473] = 16'b0011000111000110;
    rom[474] = 16'b0011000111001001;
    rom[475] = 16'b0011000111001100;
    rom[476] = 16'b0011000111001111;
    rom[477] = 16'b0011000111010010;
    rom[478] = 16'b0011000111010101;
    rom[479] = 16'b0011000111011000;
    rom[480] = 16'b0011000111011011;
    rom[481] = 16'b0011000111011111;
    rom[482] = 16'b0011000111100010;
    rom[483] = 16'b0011000111100101;
    rom[484] = 16'b0011000111101000;
    rom[485] = 16'b0011000111101011;
    rom[486] = 16'b0011000111101110;
    rom[487] = 16'b0011000111110001;
    rom[488] = 16'b0011000111110100;
    rom[489] = 16'b0011000111110111;
    rom[490] = 16'b0011000111111010;
    rom[491] = 16'b0011000111111101;
    rom[492] = 16'b0011001000000001;
    rom[493] = 16'b0011001000000100;
    rom[494] = 16'b0011001000000111;
    rom[495] = 16'b0011001000001010;
    rom[496] = 16'b0011001000001101;
    rom[497] = 16'b0011001000010000;
    rom[498] = 16'b0011001000010011;
    rom[499] = 16'b0011001000010110;
    rom[500] = 16'b0011001000011001;
    rom[501] = 16'b0011001000011100;
    rom[502] = 16'b0011001000011111;
    rom[503] = 16'b0011001000100010;
    rom[504] = 16'b0011001000100110;
    rom[505] = 16'b0011001000101001;
    rom[506] = 16'b0011001000101100;
    rom[507] = 16'b0011001000101111;
    rom[508] = 16'b0011001000110010;
    rom[509] = 16'b0011001000110101;
    rom[510] = 16'b0011001000111000;
    rom[511] = 16'b0011001000111011;
    rom[512] = 16'b0011001000111110;
    rom[513] = 16'b0011001001000001;
    rom[514] = 16'b0011001001000100;
    rom[515] = 16'b0011001001000111;
    rom[516] = 16'b0011001001001011;
    rom[517] = 16'b0011001001001110;
    rom[518] = 16'b0011001001010001;
    rom[519] = 16'b0011001001010100;
    rom[520] = 16'b0011001001010111;
    rom[521] = 16'b0011001001011010;
    rom[522] = 16'b0011001001011101;
    rom[523] = 16'b0011001001100000;
    rom[524] = 16'b0011001001100011;
    rom[525] = 16'b0011001001100110;
    rom[526] = 16'b0011001001101001;
    rom[527] = 16'b0011001001101100;
    rom[528] = 16'b0011001001101111;
    rom[529] = 16'b0011001001110011;
    rom[530] = 16'b0011001001110110;
    rom[531] = 16'b0011001001111001;
    rom[532] = 16'b0011001001111100;
    rom[533] = 16'b0011001001111111;
    rom[534] = 16'b0011001010000010;
    rom[535] = 16'b0011001010000101;
    rom[536] = 16'b0011001010001000;
    rom[537] = 16'b0011001010001011;
    rom[538] = 16'b0011001010001110;
    rom[539] = 16'b0011001010010001;
    rom[540] = 16'b0011001010010100;
    rom[541] = 16'b0011001010010111;
    rom[542] = 16'b0011001010011011;
    rom[543] = 16'b0011001010011110;
    rom[544] = 16'b0011001010100001;
    rom[545] = 16'b0011001010100100;
    rom[546] = 16'b0011001010100111;
    rom[547] = 16'b0011001010101010;
    rom[548] = 16'b0011001010101101;
    rom[549] = 16'b0011001010110000;
    rom[550] = 16'b0011001010110011;
    rom[551] = 16'b0011001010110110;
    rom[552] = 16'b0011001010111001;
    rom[553] = 16'b0011001010111100;
    rom[554] = 16'b0011001010111111;
    rom[555] = 16'b0011001011000010;
    rom[556] = 16'b0011001011000110;
    rom[557] = 16'b0011001011001001;
    rom[558] = 16'b0011001011001100;
    rom[559] = 16'b0011001011001111;
    rom[560] = 16'b0011001011010010;
    rom[561] = 16'b0011001011010101;
    rom[562] = 16'b0011001011011000;
    rom[563] = 16'b0011001011011011;
    rom[564] = 16'b0011001011011110;
    rom[565] = 16'b0011001011100001;
    rom[566] = 16'b0011001011100100;
    rom[567] = 16'b0011001011100111;
    rom[568] = 16'b0011001011101010;
    rom[569] = 16'b0011001011101101;
    rom[570] = 16'b0011001011110000;
    rom[571] = 16'b0011001011110100;
    rom[572] = 16'b0011001011110111;
    rom[573] = 16'b0011001011111010;
    rom[574] = 16'b0011001011111101;
    rom[575] = 16'b0011001100000000;
    rom[576] = 16'b0011001100000011;
    rom[577] = 16'b0011001100000110;
    rom[578] = 16'b0011001100001001;
    rom[579] = 16'b0011001100001100;
    rom[580] = 16'b0011001100001111;
    rom[581] = 16'b0011001100010010;
    rom[582] = 16'b0011001100010101;
    rom[583] = 16'b0011001100011000;
    rom[584] = 16'b0011001100011011;
    rom[585] = 16'b0011001100011110;
    rom[586] = 16'b0011001100100010;
    rom[587] = 16'b0011001100100101;
    rom[588] = 16'b0011001100101000;
    rom[589] = 16'b0011001100101011;
    rom[590] = 16'b0011001100101110;
    rom[591] = 16'b0011001100110001;
    rom[592] = 16'b0011001100110100;
    rom[593] = 16'b0011001100110111;
    rom[594] = 16'b0011001100111010;
    rom[595] = 16'b0011001100111101;
    rom[596] = 16'b0011001101000000;
    rom[597] = 16'b0011001101000011;
    rom[598] = 16'b0011001101000110;
    rom[599] = 16'b0011001101001001;
    rom[600] = 16'b0011001101001100;
    rom[601] = 16'b0011001101001111;
    rom[602] = 16'b0011001101010010;
    rom[603] = 16'b0011001101010110;
    rom[604] = 16'b0011001101011001;
    rom[605] = 16'b0011001101011100;
    rom[606] = 16'b0011001101011111;
    rom[607] = 16'b0011001101100010;
    rom[608] = 16'b0011001101100101;
    rom[609] = 16'b0011001101101000;
    rom[610] = 16'b0011001101101011;
    rom[611] = 16'b0011001101101110;
    rom[612] = 16'b0011001101110001;
    rom[613] = 16'b0011001101110100;
    rom[614] = 16'b0011001101110111;
    rom[615] = 16'b0011001101111010;
    rom[616] = 16'b0011001101111101;
    rom[617] = 16'b0011001110000000;
    rom[618] = 16'b0011001110000011;
    rom[619] = 16'b0011001110000110;
    rom[620] = 16'b0011001110001001;
    rom[621] = 16'b0011001110001101;
    rom[622] = 16'b0011001110010000;
    rom[623] = 16'b0011001110010011;
    rom[624] = 16'b0011001110010110;
    rom[625] = 16'b0011001110011001;
    rom[626] = 16'b0011001110011100;
    rom[627] = 16'b0011001110011111;
    rom[628] = 16'b0011001110100010;
    rom[629] = 16'b0011001110100101;
    rom[630] = 16'b0011001110101000;
    rom[631] = 16'b0011001110101011;
    rom[632] = 16'b0011001110101110;
    rom[633] = 16'b0011001110110001;
    rom[634] = 16'b0011001110110100;
    rom[635] = 16'b0011001110110111;
    rom[636] = 16'b0011001110111010;
    rom[637] = 16'b0011001110111101;
    rom[638] = 16'b0011001111000000;
    rom[639] = 16'b0011001111000011;
    rom[640] = 16'b0011001111000110;
    rom[641] = 16'b0011001111001010;
    rom[642] = 16'b0011001111001101;
    rom[643] = 16'b0011001111010000;
    rom[644] = 16'b0011001111010011;
    rom[645] = 16'b0011001111010110;
    rom[646] = 16'b0011001111011001;
    rom[647] = 16'b0011001111011100;
    rom[648] = 16'b0011001111011111;
    rom[649] = 16'b0011001111100010;
    rom[650] = 16'b0011001111100101;
    rom[651] = 16'b0011001111101000;
    rom[652] = 16'b0011001111101011;
    rom[653] = 16'b0011001111101110;
    rom[654] = 16'b0011001111110001;
    rom[655] = 16'b0011001111110100;
    rom[656] = 16'b0011001111110111;
    rom[657] = 16'b0011001111111010;
    rom[658] = 16'b0011001111111101;
    rom[659] = 16'b0011010000000000;
    rom[660] = 16'b0011010000000010;
    rom[661] = 16'b0011010000000011;
    rom[662] = 16'b0011010000000101;
    rom[663] = 16'b0011010000000110;
    rom[664] = 16'b0011010000001000;
    rom[665] = 16'b0011010000001001;
    rom[666] = 16'b0011010000001011;
    rom[667] = 16'b0011010000001100;
    rom[668] = 16'b0011010000001110;
    rom[669] = 16'b0011010000001111;
    rom[670] = 16'b0011010000010001;
    rom[671] = 16'b0011010000010010;
    rom[672] = 16'b0011010000010100;
    rom[673] = 16'b0011010000010101;
    rom[674] = 16'b0011010000010111;
    rom[675] = 16'b0011010000011000;
    rom[676] = 16'b0011010000011010;
    rom[677] = 16'b0011010000011100;
    rom[678] = 16'b0011010000011101;
    rom[679] = 16'b0011010000011111;
    rom[680] = 16'b0011010000100000;
    rom[681] = 16'b0011010000100010;
    rom[682] = 16'b0011010000100011;
    rom[683] = 16'b0011010000100101;
    rom[684] = 16'b0011010000100110;
    rom[685] = 16'b0011010000101000;
    rom[686] = 16'b0011010000101001;
    rom[687] = 16'b0011010000101011;
    rom[688] = 16'b0011010000101100;
    rom[689] = 16'b0011010000101110;
    rom[690] = 16'b0011010000101111;
    rom[691] = 16'b0011010000110001;
    rom[692] = 16'b0011010000110010;
    rom[693] = 16'b0011010000110100;
    rom[694] = 16'b0011010000110101;
    rom[695] = 16'b0011010000110111;
    rom[696] = 16'b0011010000111000;
    rom[697] = 16'b0011010000111010;
    rom[698] = 16'b0011010000111011;
    rom[699] = 16'b0011010000111101;
    rom[700] = 16'b0011010000111110;
    rom[701] = 16'b0011010001000000;
    rom[702] = 16'b0011010001000001;
    rom[703] = 16'b0011010001000011;
    rom[704] = 16'b0011010001000100;
    rom[705] = 16'b0011010001000110;
    rom[706] = 16'b0011010001000111;
    rom[707] = 16'b0011010001001001;
    rom[708] = 16'b0011010001001011;
    rom[709] = 16'b0011010001001100;
    rom[710] = 16'b0011010001001110;
    rom[711] = 16'b0011010001001111;
    rom[712] = 16'b0011010001010001;
    rom[713] = 16'b0011010001010010;
    rom[714] = 16'b0011010001010100;
    rom[715] = 16'b0011010001010101;
    rom[716] = 16'b0011010001010111;
    rom[717] = 16'b0011010001011000;
    rom[718] = 16'b0011010001011010;
    rom[719] = 16'b0011010001011011;
    rom[720] = 16'b0011010001011101;
    rom[721] = 16'b0011010001011110;
    rom[722] = 16'b0011010001100000;
    rom[723] = 16'b0011010001100001;
    rom[724] = 16'b0011010001100011;
    rom[725] = 16'b0011010001100100;
    rom[726] = 16'b0011010001100110;
    rom[727] = 16'b0011010001100111;
    rom[728] = 16'b0011010001101001;
    rom[729] = 16'b0011010001101010;
    rom[730] = 16'b0011010001101100;
    rom[731] = 16'b0011010001101101;
    rom[732] = 16'b0011010001101111;
    rom[733] = 16'b0011010001110000;
    rom[734] = 16'b0011010001110010;
    rom[735] = 16'b0011010001110011;
    rom[736] = 16'b0011010001110101;
    rom[737] = 16'b0011010001110110;
    rom[738] = 16'b0011010001111000;
    rom[739] = 16'b0011010001111001;
    rom[740] = 16'b0011010001111011;
    rom[741] = 16'b0011010001111100;
    rom[742] = 16'b0011010001111110;
    rom[743] = 16'b0011010001111111;
    rom[744] = 16'b0011010010000001;
    rom[745] = 16'b0011010010000010;
    rom[746] = 16'b0011010010000100;
    rom[747] = 16'b0011010010000101;
    rom[748] = 16'b0011010010000111;
    rom[749] = 16'b0011010010001000;
    rom[750] = 16'b0011010010001010;
    rom[751] = 16'b0011010010001011;
    rom[752] = 16'b0011010010001101;
    rom[753] = 16'b0011010010001110;
    rom[754] = 16'b0011010010010000;
    rom[755] = 16'b0011010010010001;
    rom[756] = 16'b0011010010010011;
    rom[757] = 16'b0011010010010100;
    rom[758] = 16'b0011010010010110;
    rom[759] = 16'b0011010010010111;
    rom[760] = 16'b0011010010011001;
    rom[761] = 16'b0011010010011010;
    rom[762] = 16'b0011010010011100;
    rom[763] = 16'b0011010010011101;
    rom[764] = 16'b0011010010011111;
    rom[765] = 16'b0011010010100000;
    rom[766] = 16'b0011010010100010;
    rom[767] = 16'b0011010010100100;
    rom[768] = 16'b0011010010100101;
    rom[769] = 16'b0011010010100111;
    rom[770] = 16'b0011010010101000;
    rom[771] = 16'b0011010010101010;
    rom[772] = 16'b0011010010101011;
    rom[773] = 16'b0011010010101101;
    rom[774] = 16'b0011010010101110;
    rom[775] = 16'b0011010010110000;
    rom[776] = 16'b0011010010110001;
    rom[777] = 16'b0011010010110011;
    rom[778] = 16'b0011010010110100;
    rom[779] = 16'b0011010010110110;
    rom[780] = 16'b0011010010110111;
    rom[781] = 16'b0011010010111001;
    rom[782] = 16'b0011010010111010;
    rom[783] = 16'b0011010010111100;
    rom[784] = 16'b0011010010111101;
    rom[785] = 16'b0011010010111111;
    rom[786] = 16'b0011010011000000;
    rom[787] = 16'b0011010011000010;
    rom[788] = 16'b0011010011000011;
    rom[789] = 16'b0011010011000101;
    rom[790] = 16'b0011010011000110;
    rom[791] = 16'b0011010011001000;
    rom[792] = 16'b0011010011001001;
    rom[793] = 16'b0011010011001011;
    rom[794] = 16'b0011010011001100;
    rom[795] = 16'b0011010011001110;
    rom[796] = 16'b0011010011001111;
    rom[797] = 16'b0011010011010001;
    rom[798] = 16'b0011010011010010;
    rom[799] = 16'b0011010011010100;
    rom[800] = 16'b0011010011010101;
    rom[801] = 16'b0011010011010111;
    rom[802] = 16'b0011010011011000;
    rom[803] = 16'b0011010011011010;
    rom[804] = 16'b0011010011011011;
    rom[805] = 16'b0011010011011101;
    rom[806] = 16'b0011010011011110;
    rom[807] = 16'b0011010011011111;
    rom[808] = 16'b0011010011100001;
    rom[809] = 16'b0011010011100010;
    rom[810] = 16'b0011010011100100;
    rom[811] = 16'b0011010011100101;
    rom[812] = 16'b0011010011100111;
    rom[813] = 16'b0011010011101000;
    rom[814] = 16'b0011010011101010;
    rom[815] = 16'b0011010011101011;
    rom[816] = 16'b0011010011101101;
    rom[817] = 16'b0011010011101110;
    rom[818] = 16'b0011010011110000;
    rom[819] = 16'b0011010011110001;
    rom[820] = 16'b0011010011110011;
    rom[821] = 16'b0011010011110100;
    rom[822] = 16'b0011010011110110;
    rom[823] = 16'b0011010011110111;
    rom[824] = 16'b0011010011111001;
    rom[825] = 16'b0011010011111010;
    rom[826] = 16'b0011010011111100;
    rom[827] = 16'b0011010011111101;
    rom[828] = 16'b0011010011111111;
    rom[829] = 16'b0011010100000000;
    rom[830] = 16'b0011010100000010;
    rom[831] = 16'b0011010100000011;
    rom[832] = 16'b0011010100000101;
    rom[833] = 16'b0011010100000110;
    rom[834] = 16'b0011010100001000;
    rom[835] = 16'b0011010100001001;
    rom[836] = 16'b0011010100001011;
    rom[837] = 16'b0011010100001100;
    rom[838] = 16'b0011010100001110;
    rom[839] = 16'b0011010100001111;
    rom[840] = 16'b0011010100010001;
    rom[841] = 16'b0011010100010010;
    rom[842] = 16'b0011010100010100;
    rom[843] = 16'b0011010100010101;
    rom[844] = 16'b0011010100010111;
    rom[845] = 16'b0011010100011000;
    rom[846] = 16'b0011010100011010;
    rom[847] = 16'b0011010100011011;
    rom[848] = 16'b0011010100011101;
    rom[849] = 16'b0011010100011110;
    rom[850] = 16'b0011010100100000;
    rom[851] = 16'b0011010100100001;
    rom[852] = 16'b0011010100100011;
    rom[853] = 16'b0011010100100100;
    rom[854] = 16'b0011010100100110;
    rom[855] = 16'b0011010100100111;
    rom[856] = 16'b0011010100101001;
    rom[857] = 16'b0011010100101010;
    rom[858] = 16'b0011010100101100;
    rom[859] = 16'b0011010100101101;
    rom[860] = 16'b0011010100101111;
    rom[861] = 16'b0011010100110000;
    rom[862] = 16'b0011010100110001;
    rom[863] = 16'b0011010100110011;
    rom[864] = 16'b0011010100110100;
    rom[865] = 16'b0011010100110110;
    rom[866] = 16'b0011010100110111;
    rom[867] = 16'b0011010100111001;
    rom[868] = 16'b0011010100111010;
    rom[869] = 16'b0011010100111100;
    rom[870] = 16'b0011010100111101;
    rom[871] = 16'b0011010100111111;
    rom[872] = 16'b0011010101000000;
    rom[873] = 16'b0011010101000010;
    rom[874] = 16'b0011010101000011;
    rom[875] = 16'b0011010101000101;
    rom[876] = 16'b0011010101000110;
    rom[877] = 16'b0011010101001000;
    rom[878] = 16'b0011010101001001;
    rom[879] = 16'b0011010101001011;
    rom[880] = 16'b0011010101001100;
    rom[881] = 16'b0011010101001110;
    rom[882] = 16'b0011010101001111;
    rom[883] = 16'b0011010101010001;
    rom[884] = 16'b0011010101010010;
    rom[885] = 16'b0011010101010100;
    rom[886] = 16'b0011010101010101;
    rom[887] = 16'b0011010101010111;
    rom[888] = 16'b0011010101011000;
    rom[889] = 16'b0011010101011010;
    rom[890] = 16'b0011010101011011;
    rom[891] = 16'b0011010101011101;
    rom[892] = 16'b0011010101011110;
    rom[893] = 16'b0011010101011111;
    rom[894] = 16'b0011010101100001;
    rom[895] = 16'b0011010101100010;
    rom[896] = 16'b0011010101100100;
    rom[897] = 16'b0011010101100101;
    rom[898] = 16'b0011010101100111;
    rom[899] = 16'b0011010101101000;
    rom[900] = 16'b0011010101101010;
    rom[901] = 16'b0011010101101011;
    rom[902] = 16'b0011010101101101;
    rom[903] = 16'b0011010101101110;
    rom[904] = 16'b0011010101110000;
    rom[905] = 16'b0011010101110001;
    rom[906] = 16'b0011010101110011;
    rom[907] = 16'b0011010101110100;
    rom[908] = 16'b0011010101110110;
    rom[909] = 16'b0011010101110111;
    rom[910] = 16'b0011010101111001;
    rom[911] = 16'b0011010101111010;
    rom[912] = 16'b0011010101111100;
    rom[913] = 16'b0011010101111101;
    rom[914] = 16'b0011010101111110;
    rom[915] = 16'b0011010110000000;
    rom[916] = 16'b0011010110000001;
    rom[917] = 16'b0011010110000011;
    rom[918] = 16'b0011010110000100;
    rom[919] = 16'b0011010110000110;
    rom[920] = 16'b0011010110000111;
    rom[921] = 16'b0011010110001001;
    rom[922] = 16'b0011010110001010;
    rom[923] = 16'b0011010110001100;
    rom[924] = 16'b0011010110001101;
    rom[925] = 16'b0011010110001111;
    rom[926] = 16'b0011010110010000;
    rom[927] = 16'b0011010110010010;
    rom[928] = 16'b0011010110010011;
    rom[929] = 16'b0011010110010101;
    rom[930] = 16'b0011010110010110;
    rom[931] = 16'b0011010110011000;
    rom[932] = 16'b0011010110011001;
    rom[933] = 16'b0011010110011010;
    rom[934] = 16'b0011010110011100;
    rom[935] = 16'b0011010110011101;
    rom[936] = 16'b0011010110011111;
    rom[937] = 16'b0011010110100000;
    rom[938] = 16'b0011010110100010;
    rom[939] = 16'b0011010110100011;
    rom[940] = 16'b0011010110100101;
    rom[941] = 16'b0011010110100110;
    rom[942] = 16'b0011010110101000;
    rom[943] = 16'b0011010110101001;
    rom[944] = 16'b0011010110101011;
    rom[945] = 16'b0011010110101100;
    rom[946] = 16'b0011010110101110;
    rom[947] = 16'b0011010110101111;
    rom[948] = 16'b0011010110110001;
    rom[949] = 16'b0011010110110010;
    rom[950] = 16'b0011010110110011;
    rom[951] = 16'b0011010110110101;
    rom[952] = 16'b0011010110110110;
    rom[953] = 16'b0011010110111000;
    rom[954] = 16'b0011010110111001;
    rom[955] = 16'b0011010110111011;
    rom[956] = 16'b0011010110111100;
    rom[957] = 16'b0011010110111110;
    rom[958] = 16'b0011010110111111;
    rom[959] = 16'b0011010111000001;
    rom[960] = 16'b0011010111000010;
    rom[961] = 16'b0011010111000100;
    rom[962] = 16'b0011010111000101;
    rom[963] = 16'b0011010111000111;
    rom[964] = 16'b0011010111001000;
    rom[965] = 16'b0011010111001001;
    rom[966] = 16'b0011010111001011;
    rom[967] = 16'b0011010111001100;
    rom[968] = 16'b0011010111001110;
    rom[969] = 16'b0011010111001111;
    rom[970] = 16'b0011010111010001;
    rom[971] = 16'b0011010111010010;
    rom[972] = 16'b0011010111010100;
    rom[973] = 16'b0011010111010101;
    rom[974] = 16'b0011010111010111;
    rom[975] = 16'b0011010111011000;
    rom[976] = 16'b0011010111011010;
    rom[977] = 16'b0011010111011011;
    rom[978] = 16'b0011010111011100;
    rom[979] = 16'b0011010111011110;
    rom[980] = 16'b0011010111011111;
    rom[981] = 16'b0011010111100001;
    rom[982] = 16'b0011010111100010;
    rom[983] = 16'b0011010111100100;
    rom[984] = 16'b0011010111100101;
    rom[985] = 16'b0011010111100111;
    rom[986] = 16'b0011010111101000;
    rom[987] = 16'b0011010111101010;
    rom[988] = 16'b0011010111101011;
    rom[989] = 16'b0011010111101101;
    rom[990] = 16'b0011010111101110;
    rom[991] = 16'b0011010111101111;
    rom[992] = 16'b0011010111110001;
    rom[993] = 16'b0011010111110010;
    rom[994] = 16'b0011010111110100;
    rom[995] = 16'b0011010111110101;
    rom[996] = 16'b0011010111110111;
    rom[997] = 16'b0011010111111000;
    rom[998] = 16'b0011010111111010;
    rom[999] = 16'b0011010111111011;
    rom[1000] = 16'b0011010111111101;
    rom[1001] = 16'b0011010111111110;
    rom[1002] = 16'b0011010111111111;
    rom[1003] = 16'b0011011000000001;
    rom[1004] = 16'b0011011000000010;
    rom[1005] = 16'b0011011000000100;
    rom[1006] = 16'b0011011000000101;
    rom[1007] = 16'b0011011000000111;
    rom[1008] = 16'b0011011000001000;
    rom[1009] = 16'b0011011000001010;
    rom[1010] = 16'b0011011000001011;
    rom[1011] = 16'b0011011000001101;
    rom[1012] = 16'b0011011000001110;
    rom[1013] = 16'b0011011000001111;
    rom[1014] = 16'b0011011000010001;
    rom[1015] = 16'b0011011000010010;
    rom[1016] = 16'b0011011000010100;
    rom[1017] = 16'b0011011000010101;
    rom[1018] = 16'b0011011000010111;
    rom[1019] = 16'b0011011000011000;
    rom[1020] = 16'b0011011000011010;
    rom[1021] = 16'b0011011000011011;
    rom[1022] = 16'b0011011000011101;
    rom[1023] = 16'b0011011000011110;
    rom[1024] = 16'b0011011000011111;
    rom[1025] = 16'b0011011000100001;
    rom[1026] = 16'b0011011000100010;
    rom[1027] = 16'b0011011000100100;
    rom[1028] = 16'b0011011000100101;
    rom[1029] = 16'b0011011000100111;
    rom[1030] = 16'b0011011000101000;
    rom[1031] = 16'b0011011000101010;
    rom[1032] = 16'b0011011000101011;
    rom[1033] = 16'b0011011000101101;
    rom[1034] = 16'b0011011000101110;
    rom[1035] = 16'b0011011000101111;
    rom[1036] = 16'b0011011000110001;
    rom[1037] = 16'b0011011000110010;
    rom[1038] = 16'b0011011000110100;
    rom[1039] = 16'b0011011000110101;
    rom[1040] = 16'b0011011000110111;
    rom[1041] = 16'b0011011000111000;
    rom[1042] = 16'b0011011000111010;
    rom[1043] = 16'b0011011000111011;
    rom[1044] = 16'b0011011000111100;
    rom[1045] = 16'b0011011000111110;
    rom[1046] = 16'b0011011000111111;
    rom[1047] = 16'b0011011001000001;
    rom[1048] = 16'b0011011001000010;
    rom[1049] = 16'b0011011001000100;
    rom[1050] = 16'b0011011001000101;
    rom[1051] = 16'b0011011001000111;
    rom[1052] = 16'b0011011001001000;
    rom[1053] = 16'b0011011001001001;
    rom[1054] = 16'b0011011001001011;
    rom[1055] = 16'b0011011001001100;
    rom[1056] = 16'b0011011001001110;
    rom[1057] = 16'b0011011001001111;
    rom[1058] = 16'b0011011001010001;
    rom[1059] = 16'b0011011001010010;
    rom[1060] = 16'b0011011001010100;
    rom[1061] = 16'b0011011001010101;
    rom[1062] = 16'b0011011001010110;
    rom[1063] = 16'b0011011001011000;
    rom[1064] = 16'b0011011001011001;
    rom[1065] = 16'b0011011001011011;
    rom[1066] = 16'b0011011001011100;
    rom[1067] = 16'b0011011001011110;
    rom[1068] = 16'b0011011001011111;
    rom[1069] = 16'b0011011001100001;
    rom[1070] = 16'b0011011001100010;
    rom[1071] = 16'b0011011001100011;
    rom[1072] = 16'b0011011001100101;
    rom[1073] = 16'b0011011001100110;
    rom[1074] = 16'b0011011001101000;
    rom[1075] = 16'b0011011001101001;
    rom[1076] = 16'b0011011001101011;
    rom[1077] = 16'b0011011001101100;
    rom[1078] = 16'b0011011001101101;
    rom[1079] = 16'b0011011001101111;
    rom[1080] = 16'b0011011001110000;
    rom[1081] = 16'b0011011001110010;
    rom[1082] = 16'b0011011001110011;
    rom[1083] = 16'b0011011001110101;
    rom[1084] = 16'b0011011001110110;
    rom[1085] = 16'b0011011001111000;
    rom[1086] = 16'b0011011001111001;
    rom[1087] = 16'b0011011001111010;
    rom[1088] = 16'b0011011001111100;
    rom[1089] = 16'b0011011001111101;
    rom[1090] = 16'b0011011001111111;
    rom[1091] = 16'b0011011010000000;
    rom[1092] = 16'b0011011010000010;
    rom[1093] = 16'b0011011010000011;
    rom[1094] = 16'b0011011010000100;
    rom[1095] = 16'b0011011010000110;
    rom[1096] = 16'b0011011010000111;
    rom[1097] = 16'b0011011010001001;
    rom[1098] = 16'b0011011010001010;
    rom[1099] = 16'b0011011010001100;
    rom[1100] = 16'b0011011010001101;
    rom[1101] = 16'b0011011010001111;
    rom[1102] = 16'b0011011010010000;
    rom[1103] = 16'b0011011010010001;
    rom[1104] = 16'b0011011010010011;
    rom[1105] = 16'b0011011010010100;
    rom[1106] = 16'b0011011010010110;
    rom[1107] = 16'b0011011010010111;
    rom[1108] = 16'b0011011010011001;
    rom[1109] = 16'b0011011010011010;
    rom[1110] = 16'b0011011010011011;
    rom[1111] = 16'b0011011010011101;
    rom[1112] = 16'b0011011010011110;
    rom[1113] = 16'b0011011010100000;
    rom[1114] = 16'b0011011010100001;
    rom[1115] = 16'b0011011010100011;
    rom[1116] = 16'b0011011010100100;
    rom[1117] = 16'b0011011010100101;
    rom[1118] = 16'b0011011010100111;
    rom[1119] = 16'b0011011010101000;
    rom[1120] = 16'b0011011010101010;
    rom[1121] = 16'b0011011010101011;
    rom[1122] = 16'b0011011010101101;
    rom[1123] = 16'b0011011010101110;
    rom[1124] = 16'b0011011010101111;
    rom[1125] = 16'b0011011010110001;
    rom[1126] = 16'b0011011010110010;
    rom[1127] = 16'b0011011010110100;
    rom[1128] = 16'b0011011010110101;
    rom[1129] = 16'b0011011010110111;
    rom[1130] = 16'b0011011010111000;
    rom[1131] = 16'b0011011010111001;
    rom[1132] = 16'b0011011010111011;
    rom[1133] = 16'b0011011010111100;
    rom[1134] = 16'b0011011010111110;
    rom[1135] = 16'b0011011010111111;
    rom[1136] = 16'b0011011011000001;
    rom[1137] = 16'b0011011011000010;
    rom[1138] = 16'b0011011011000011;
    rom[1139] = 16'b0011011011000101;
    rom[1140] = 16'b0011011011000110;
    rom[1141] = 16'b0011011011001000;
    rom[1142] = 16'b0011011011001001;
    rom[1143] = 16'b0011011011001010;
    rom[1144] = 16'b0011011011001100;
    rom[1145] = 16'b0011011011001101;
    rom[1146] = 16'b0011011011001111;
    rom[1147] = 16'b0011011011010000;
    rom[1148] = 16'b0011011011010010;
    rom[1149] = 16'b0011011011010011;
    rom[1150] = 16'b0011011011010100;
    rom[1151] = 16'b0011011011010110;
    rom[1152] = 16'b0011011011010111;
    rom[1153] = 16'b0011011011011001;
    rom[1154] = 16'b0011011011011010;
    rom[1155] = 16'b0011011011011100;
    rom[1156] = 16'b0011011011011101;
    rom[1157] = 16'b0011011011011110;
    rom[1158] = 16'b0011011011100000;
    rom[1159] = 16'b0011011011100001;
    rom[1160] = 16'b0011011011100011;
    rom[1161] = 16'b0011011011100100;
    rom[1162] = 16'b0011011011100101;
    rom[1163] = 16'b0011011011100111;
    rom[1164] = 16'b0011011011101000;
    rom[1165] = 16'b0011011011101010;
    rom[1166] = 16'b0011011011101011;
    rom[1167] = 16'b0011011011101101;
    rom[1168] = 16'b0011011011101110;
    rom[1169] = 16'b0011011011101111;
    rom[1170] = 16'b0011011011110001;
    rom[1171] = 16'b0011011011110010;
    rom[1172] = 16'b0011011011110100;
    rom[1173] = 16'b0011011011110101;
    rom[1174] = 16'b0011011011110110;
    rom[1175] = 16'b0011011011111000;
    rom[1176] = 16'b0011011011111001;
    rom[1177] = 16'b0011011011111011;
    rom[1178] = 16'b0011011011111100;
    rom[1179] = 16'b0011011011111110;
    rom[1180] = 16'b0011011011111111;
    rom[1181] = 16'b0011011100000000;
    rom[1182] = 16'b0011011100000010;
    rom[1183] = 16'b0011011100000011;
    rom[1184] = 16'b0011011100000101;
    rom[1185] = 16'b0011011100000110;
    rom[1186] = 16'b0011011100000111;
    rom[1187] = 16'b0011011100001001;
    rom[1188] = 16'b0011011100001010;
    rom[1189] = 16'b0011011100001100;
    rom[1190] = 16'b0011011100001101;
    rom[1191] = 16'b0011011100001110;
    rom[1192] = 16'b0011011100010000;
    rom[1193] = 16'b0011011100010001;
    rom[1194] = 16'b0011011100010011;
    rom[1195] = 16'b0011011100010100;
    rom[1196] = 16'b0011011100010101;
    rom[1197] = 16'b0011011100010111;
    rom[1198] = 16'b0011011100011000;
    rom[1199] = 16'b0011011100011010;
    rom[1200] = 16'b0011011100011011;
    rom[1201] = 16'b0011011100011101;
    rom[1202] = 16'b0011011100011110;
    rom[1203] = 16'b0011011100011111;
    rom[1204] = 16'b0011011100100001;
    rom[1205] = 16'b0011011100100010;
    rom[1206] = 16'b0011011100100100;
    rom[1207] = 16'b0011011100100101;
    rom[1208] = 16'b0011011100100110;
    rom[1209] = 16'b0011011100101000;
    rom[1210] = 16'b0011011100101001;
    rom[1211] = 16'b0011011100101011;
    rom[1212] = 16'b0011011100101100;
    rom[1213] = 16'b0011011100101101;
    rom[1214] = 16'b0011011100101111;
    rom[1215] = 16'b0011011100110000;
    rom[1216] = 16'b0011011100110010;
    rom[1217] = 16'b0011011100110011;
    rom[1218] = 16'b0011011100110100;
    rom[1219] = 16'b0011011100110110;
    rom[1220] = 16'b0011011100110111;
    rom[1221] = 16'b0011011100111001;
    rom[1222] = 16'b0011011100111010;
    rom[1223] = 16'b0011011100111011;
    rom[1224] = 16'b0011011100111101;
    rom[1225] = 16'b0011011100111110;
    rom[1226] = 16'b0011011101000000;
    rom[1227] = 16'b0011011101000001;
    rom[1228] = 16'b0011011101000010;
    rom[1229] = 16'b0011011101000100;
    rom[1230] = 16'b0011011101000101;
    rom[1231] = 16'b0011011101000111;
    rom[1232] = 16'b0011011101001000;
    rom[1233] = 16'b0011011101001001;
    rom[1234] = 16'b0011011101001011;
    rom[1235] = 16'b0011011101001100;
    rom[1236] = 16'b0011011101001110;
    rom[1237] = 16'b0011011101001111;
    rom[1238] = 16'b0011011101010000;
    rom[1239] = 16'b0011011101010010;
    rom[1240] = 16'b0011011101010011;
    rom[1241] = 16'b0011011101010101;
    rom[1242] = 16'b0011011101010110;
    rom[1243] = 16'b0011011101010111;
    rom[1244] = 16'b0011011101011001;
    rom[1245] = 16'b0011011101011010;
    rom[1246] = 16'b0011011101011100;
    rom[1247] = 16'b0011011101011101;
    rom[1248] = 16'b0011011101011110;
    rom[1249] = 16'b0011011101100000;
    rom[1250] = 16'b0011011101100001;
    rom[1251] = 16'b0011011101100011;
    rom[1252] = 16'b0011011101100100;
    rom[1253] = 16'b0011011101100101;
    rom[1254] = 16'b0011011101100111;
    rom[1255] = 16'b0011011101101000;
    rom[1256] = 16'b0011011101101010;
    rom[1257] = 16'b0011011101101011;
    rom[1258] = 16'b0011011101101100;
    rom[1259] = 16'b0011011101101110;
    rom[1260] = 16'b0011011101101111;
    rom[1261] = 16'b0011011101110000;
    rom[1262] = 16'b0011011101110010;
    rom[1263] = 16'b0011011101110011;
    rom[1264] = 16'b0011011101110101;
    rom[1265] = 16'b0011011101110110;
    rom[1266] = 16'b0011011101110111;
    rom[1267] = 16'b0011011101111001;
    rom[1268] = 16'b0011011101111010;
    rom[1269] = 16'b0011011101111100;
    rom[1270] = 16'b0011011101111101;
    rom[1271] = 16'b0011011101111110;
    rom[1272] = 16'b0011011110000000;
    rom[1273] = 16'b0011011110000001;
    rom[1274] = 16'b0011011110000011;
    rom[1275] = 16'b0011011110000100;
    rom[1276] = 16'b0011011110000101;
    rom[1277] = 16'b0011011110000111;
    rom[1278] = 16'b0011011110001000;
    rom[1279] = 16'b0011011110001001;
    rom[1280] = 16'b0011011110001011;
    rom[1281] = 16'b0011011110001100;
    rom[1282] = 16'b0011011110001110;
    rom[1283] = 16'b0011011110001111;
    rom[1284] = 16'b0011011110010000;
    rom[1285] = 16'b0011011110010010;
    rom[1286] = 16'b0011011110010011;
    rom[1287] = 16'b0011011110010101;
    rom[1288] = 16'b0011011110010110;
    rom[1289] = 16'b0011011110010111;
    rom[1290] = 16'b0011011110011001;
    rom[1291] = 16'b0011011110011010;
    rom[1292] = 16'b0011011110011011;
    rom[1293] = 16'b0011011110011101;
    rom[1294] = 16'b0011011110011110;
    rom[1295] = 16'b0011011110100000;
    rom[1296] = 16'b0011011110100001;
    rom[1297] = 16'b0011011110100010;
    rom[1298] = 16'b0011011110100100;
    rom[1299] = 16'b0011011110100101;
    rom[1300] = 16'b0011011110100110;
    rom[1301] = 16'b0011011110101000;
    rom[1302] = 16'b0011011110101001;
    rom[1303] = 16'b0011011110101011;
    rom[1304] = 16'b0011011110101100;
    rom[1305] = 16'b0011011110101101;
    rom[1306] = 16'b0011011110101111;
    rom[1307] = 16'b0011011110110000;
    rom[1308] = 16'b0011011110110010;
    rom[1309] = 16'b0011011110110011;
    rom[1310] = 16'b0011011110110100;
    rom[1311] = 16'b0011011110110110;
    rom[1312] = 16'b0011011110110111;
    rom[1313] = 16'b0011011110111000;
    rom[1314] = 16'b0011011110111010;
    rom[1315] = 16'b0011011110111011;
    rom[1316] = 16'b0011011110111101;
    rom[1317] = 16'b0011011110111110;
    rom[1318] = 16'b0011011110111111;
    rom[1319] = 16'b0011011111000001;
    rom[1320] = 16'b0011011111000010;
    rom[1321] = 16'b0011011111000011;
    rom[1322] = 16'b0011011111000101;
    rom[1323] = 16'b0011011111000110;
    rom[1324] = 16'b0011011111001000;
    rom[1325] = 16'b0011011111001001;
    rom[1326] = 16'b0011011111001010;
    rom[1327] = 16'b0011011111001100;
    rom[1328] = 16'b0011011111001101;
    rom[1329] = 16'b0011011111001110;
    rom[1330] = 16'b0011011111010000;
    rom[1331] = 16'b0011011111010001;
    rom[1332] = 16'b0011011111010010;
    rom[1333] = 16'b0011011111010100;
    rom[1334] = 16'b0011011111010101;
    rom[1335] = 16'b0011011111010111;
    rom[1336] = 16'b0011011111011000;
    rom[1337] = 16'b0011011111011001;
    rom[1338] = 16'b0011011111011011;
    rom[1339] = 16'b0011011111011100;
    rom[1340] = 16'b0011011111011101;
    rom[1341] = 16'b0011011111011111;
    rom[1342] = 16'b0011011111100000;
    rom[1343] = 16'b0011011111100010;
    rom[1344] = 16'b0011011111100011;
    rom[1345] = 16'b0011011111100100;
    rom[1346] = 16'b0011011111100110;
    rom[1347] = 16'b0011011111100111;
    rom[1348] = 16'b0011011111101000;
    rom[1349] = 16'b0011011111101010;
    rom[1350] = 16'b0011011111101011;
    rom[1351] = 16'b0011011111101100;
    rom[1352] = 16'b0011011111101110;
    rom[1353] = 16'b0011011111101111;
    rom[1354] = 16'b0011011111110001;
    rom[1355] = 16'b0011011111110010;
    rom[1356] = 16'b0011011111110011;
    rom[1357] = 16'b0011011111110101;
    rom[1358] = 16'b0011011111110110;
    rom[1359] = 16'b0011011111110111;
    rom[1360] = 16'b0011011111111001;
    rom[1361] = 16'b0011011111111010;
    rom[1362] = 16'b0011011111111011;
    rom[1363] = 16'b0011011111111101;
    rom[1364] = 16'b0011011111111110;
    rom[1365] = 16'b0011100000000000;
    rom[1366] = 16'b0011100000000000;
    rom[1367] = 16'b0011100000000001;
    rom[1368] = 16'b0011100000000010;
    rom[1369] = 16'b0011100000000010;
    rom[1370] = 16'b0011100000000011;
    rom[1371] = 16'b0011100000000100;
    rom[1372] = 16'b0011100000000101;
    rom[1373] = 16'b0011100000000101;
    rom[1374] = 16'b0011100000000110;
    rom[1375] = 16'b0011100000000111;
    rom[1376] = 16'b0011100000000111;
    rom[1377] = 16'b0011100000001000;
    rom[1378] = 16'b0011100000001001;
    rom[1379] = 16'b0011100000001001;
    rom[1380] = 16'b0011100000001010;
    rom[1381] = 16'b0011100000001011;
    rom[1382] = 16'b0011100000001011;
    rom[1383] = 16'b0011100000001100;
    rom[1384] = 16'b0011100000001101;
    rom[1385] = 16'b0011100000001101;
    rom[1386] = 16'b0011100000001110;
    rom[1387] = 16'b0011100000001111;
    rom[1388] = 16'b0011100000001111;
    rom[1389] = 16'b0011100000010000;
    rom[1390] = 16'b0011100000010001;
    rom[1391] = 16'b0011100000010001;
    rom[1392] = 16'b0011100000010010;
    rom[1393] = 16'b0011100000010011;
    rom[1394] = 16'b0011100000010011;
    rom[1395] = 16'b0011100000010100;
    rom[1396] = 16'b0011100000010101;
    rom[1397] = 16'b0011100000010101;
    rom[1398] = 16'b0011100000010110;
    rom[1399] = 16'b0011100000010111;
    rom[1400] = 16'b0011100000010111;
    rom[1401] = 16'b0011100000011000;
    rom[1402] = 16'b0011100000011001;
    rom[1403] = 16'b0011100000011010;
    rom[1404] = 16'b0011100000011010;
    rom[1405] = 16'b0011100000011011;
    rom[1406] = 16'b0011100000011100;
    rom[1407] = 16'b0011100000011100;
    rom[1408] = 16'b0011100000011101;
    rom[1409] = 16'b0011100000011110;
    rom[1410] = 16'b0011100000011110;
    rom[1411] = 16'b0011100000011111;
    rom[1412] = 16'b0011100000100000;
    rom[1413] = 16'b0011100000100000;
    rom[1414] = 16'b0011100000100001;
    rom[1415] = 16'b0011100000100010;
    rom[1416] = 16'b0011100000100010;
    rom[1417] = 16'b0011100000100011;
    rom[1418] = 16'b0011100000100100;
    rom[1419] = 16'b0011100000100100;
    rom[1420] = 16'b0011100000100101;
    rom[1421] = 16'b0011100000100110;
    rom[1422] = 16'b0011100000100110;
    rom[1423] = 16'b0011100000100111;
    rom[1424] = 16'b0011100000101000;
    rom[1425] = 16'b0011100000101000;
    rom[1426] = 16'b0011100000101001;
    rom[1427] = 16'b0011100000101010;
    rom[1428] = 16'b0011100000101010;
    rom[1429] = 16'b0011100000101011;
    rom[1430] = 16'b0011100000101100;
    rom[1431] = 16'b0011100000101100;
    rom[1432] = 16'b0011100000101101;
    rom[1433] = 16'b0011100000101110;
    rom[1434] = 16'b0011100000101110;
    rom[1435] = 16'b0011100000101111;
    rom[1436] = 16'b0011100000110000;
    rom[1437] = 16'b0011100000110000;
    rom[1438] = 16'b0011100000110001;
    rom[1439] = 16'b0011100000110010;
    rom[1440] = 16'b0011100000110010;
    rom[1441] = 16'b0011100000110011;
    rom[1442] = 16'b0011100000110100;
    rom[1443] = 16'b0011100000110100;
    rom[1444] = 16'b0011100000110101;
    rom[1445] = 16'b0011100000110110;
    rom[1446] = 16'b0011100000110110;
    rom[1447] = 16'b0011100000110111;
    rom[1448] = 16'b0011100000111000;
    rom[1449] = 16'b0011100000111000;
    rom[1450] = 16'b0011100000111001;
    rom[1451] = 16'b0011100000111010;
    rom[1452] = 16'b0011100000111010;
    rom[1453] = 16'b0011100000111011;
    rom[1454] = 16'b0011100000111100;
    rom[1455] = 16'b0011100000111100;
    rom[1456] = 16'b0011100000111101;
    rom[1457] = 16'b0011100000111110;
    rom[1458] = 16'b0011100000111110;
    rom[1459] = 16'b0011100000111111;
    rom[1460] = 16'b0011100001000000;
    rom[1461] = 16'b0011100001000000;
    rom[1462] = 16'b0011100001000001;
    rom[1463] = 16'b0011100001000010;
    rom[1464] = 16'b0011100001000010;
    rom[1465] = 16'b0011100001000011;
    rom[1466] = 16'b0011100001000100;
    rom[1467] = 16'b0011100001000100;
    rom[1468] = 16'b0011100001000101;
    rom[1469] = 16'b0011100001000110;
    rom[1470] = 16'b0011100001000110;
    rom[1471] = 16'b0011100001000111;
    rom[1472] = 16'b0011100001001000;
    rom[1473] = 16'b0011100001001000;
    rom[1474] = 16'b0011100001001001;
    rom[1475] = 16'b0011100001001010;
    rom[1476] = 16'b0011100001001010;
    rom[1477] = 16'b0011100001001011;
    rom[1478] = 16'b0011100001001100;
    rom[1479] = 16'b0011100001001100;
    rom[1480] = 16'b0011100001001101;
    rom[1481] = 16'b0011100001001110;
    rom[1482] = 16'b0011100001001110;
    rom[1483] = 16'b0011100001001111;
    rom[1484] = 16'b0011100001010000;
    rom[1485] = 16'b0011100001010000;
    rom[1486] = 16'b0011100001010001;
    rom[1487] = 16'b0011100001010010;
    rom[1488] = 16'b0011100001010010;
    rom[1489] = 16'b0011100001010011;
    rom[1490] = 16'b0011100001010100;
    rom[1491] = 16'b0011100001010100;
    rom[1492] = 16'b0011100001010101;
    rom[1493] = 16'b0011100001010110;
    rom[1494] = 16'b0011100001010110;
    rom[1495] = 16'b0011100001010111;
    rom[1496] = 16'b0011100001011000;
    rom[1497] = 16'b0011100001011000;
    rom[1498] = 16'b0011100001011001;
    rom[1499] = 16'b0011100001011010;
    rom[1500] = 16'b0011100001011010;
    rom[1501] = 16'b0011100001011011;
    rom[1502] = 16'b0011100001011100;
    rom[1503] = 16'b0011100001011100;
    rom[1504] = 16'b0011100001011101;
    rom[1505] = 16'b0011100001011101;
    rom[1506] = 16'b0011100001011110;
    rom[1507] = 16'b0011100001011111;
    rom[1508] = 16'b0011100001011111;
    rom[1509] = 16'b0011100001100000;
    rom[1510] = 16'b0011100001100001;
    rom[1511] = 16'b0011100001100001;
    rom[1512] = 16'b0011100001100010;
    rom[1513] = 16'b0011100001100011;
    rom[1514] = 16'b0011100001100011;
    rom[1515] = 16'b0011100001100100;
    rom[1516] = 16'b0011100001100101;
    rom[1517] = 16'b0011100001100101;
    rom[1518] = 16'b0011100001100110;
    rom[1519] = 16'b0011100001100111;
    rom[1520] = 16'b0011100001100111;
    rom[1521] = 16'b0011100001101000;
    rom[1522] = 16'b0011100001101001;
    rom[1523] = 16'b0011100001101001;
    rom[1524] = 16'b0011100001101010;
    rom[1525] = 16'b0011100001101011;
    rom[1526] = 16'b0011100001101011;
    rom[1527] = 16'b0011100001101100;
    rom[1528] = 16'b0011100001101101;
    rom[1529] = 16'b0011100001101101;
    rom[1530] = 16'b0011100001101110;
    rom[1531] = 16'b0011100001101111;
    rom[1532] = 16'b0011100001101111;
    rom[1533] = 16'b0011100001110000;
    rom[1534] = 16'b0011100001110001;
    rom[1535] = 16'b0011100001110001;
    rom[1536] = 16'b0011100001110010;
    rom[1537] = 16'b0011100001110010;
    rom[1538] = 16'b0011100001110011;
    rom[1539] = 16'b0011100001110100;
    rom[1540] = 16'b0011100001110100;
    rom[1541] = 16'b0011100001110101;
    rom[1542] = 16'b0011100001110110;
    rom[1543] = 16'b0011100001110110;
    rom[1544] = 16'b0011100001110111;
    rom[1545] = 16'b0011100001111000;
    rom[1546] = 16'b0011100001111000;
    rom[1547] = 16'b0011100001111001;
    rom[1548] = 16'b0011100001111010;
    rom[1549] = 16'b0011100001111010;
    rom[1550] = 16'b0011100001111011;
    rom[1551] = 16'b0011100001111100;
    rom[1552] = 16'b0011100001111100;
    rom[1553] = 16'b0011100001111101;
    rom[1554] = 16'b0011100001111110;
    rom[1555] = 16'b0011100001111110;
    rom[1556] = 16'b0011100001111111;
    rom[1557] = 16'b0011100001111111;
    rom[1558] = 16'b0011100010000000;
    rom[1559] = 16'b0011100010000001;
    rom[1560] = 16'b0011100010000001;
    rom[1561] = 16'b0011100010000010;
    rom[1562] = 16'b0011100010000011;
    rom[1563] = 16'b0011100010000011;
    rom[1564] = 16'b0011100010000100;
    rom[1565] = 16'b0011100010000101;
    rom[1566] = 16'b0011100010000101;
    rom[1567] = 16'b0011100010000110;
    rom[1568] = 16'b0011100010000111;
    rom[1569] = 16'b0011100010000111;
    rom[1570] = 16'b0011100010001000;
    rom[1571] = 16'b0011100010001001;
    rom[1572] = 16'b0011100010001001;
    rom[1573] = 16'b0011100010001010;
    rom[1574] = 16'b0011100010001011;
    rom[1575] = 16'b0011100010001011;
    rom[1576] = 16'b0011100010001100;
    rom[1577] = 16'b0011100010001100;
    rom[1578] = 16'b0011100010001101;
    rom[1579] = 16'b0011100010001110;
    rom[1580] = 16'b0011100010001110;
    rom[1581] = 16'b0011100010001111;
    rom[1582] = 16'b0011100010010000;
    rom[1583] = 16'b0011100010010000;
    rom[1584] = 16'b0011100010010001;
    rom[1585] = 16'b0011100010010010;
    rom[1586] = 16'b0011100010010010;
    rom[1587] = 16'b0011100010010011;
    rom[1588] = 16'b0011100010010100;
    rom[1589] = 16'b0011100010010100;
    rom[1590] = 16'b0011100010010101;
    rom[1591] = 16'b0011100010010101;
    rom[1592] = 16'b0011100010010110;
    rom[1593] = 16'b0011100010010111;
    rom[1594] = 16'b0011100010010111;
    rom[1595] = 16'b0011100010011000;
    rom[1596] = 16'b0011100010011001;
    rom[1597] = 16'b0011100010011001;
    rom[1598] = 16'b0011100010011010;
    rom[1599] = 16'b0011100010011011;
    rom[1600] = 16'b0011100010011011;
    rom[1601] = 16'b0011100010011100;
    rom[1602] = 16'b0011100010011101;
    rom[1603] = 16'b0011100010011101;
    rom[1604] = 16'b0011100010011110;
    rom[1605] = 16'b0011100010011110;
    rom[1606] = 16'b0011100010011111;
    rom[1607] = 16'b0011100010100000;
    rom[1608] = 16'b0011100010100000;
    rom[1609] = 16'b0011100010100001;
    rom[1610] = 16'b0011100010100010;
    rom[1611] = 16'b0011100010100010;
    rom[1612] = 16'b0011100010100011;
    rom[1613] = 16'b0011100010100100;
    rom[1614] = 16'b0011100010100100;
    rom[1615] = 16'b0011100010100101;
    rom[1616] = 16'b0011100010100110;
    rom[1617] = 16'b0011100010100110;
    rom[1618] = 16'b0011100010100111;
    rom[1619] = 16'b0011100010100111;
    rom[1620] = 16'b0011100010101000;
    rom[1621] = 16'b0011100010101001;
    rom[1622] = 16'b0011100010101001;
    rom[1623] = 16'b0011100010101010;
    rom[1624] = 16'b0011100010101011;
    rom[1625] = 16'b0011100010101011;
    rom[1626] = 16'b0011100010101100;
    rom[1627] = 16'b0011100010101101;
    rom[1628] = 16'b0011100010101101;
    rom[1629] = 16'b0011100010101110;
    rom[1630] = 16'b0011100010101110;
    rom[1631] = 16'b0011100010101111;
    rom[1632] = 16'b0011100010110000;
    rom[1633] = 16'b0011100010110000;
    rom[1634] = 16'b0011100010110001;
    rom[1635] = 16'b0011100010110010;
    rom[1636] = 16'b0011100010110010;
    rom[1637] = 16'b0011100010110011;
    rom[1638] = 16'b0011100010110100;
    rom[1639] = 16'b0011100010110100;
    rom[1640] = 16'b0011100010110101;
    rom[1641] = 16'b0011100010110101;
    rom[1642] = 16'b0011100010110110;
    rom[1643] = 16'b0011100010110111;
    rom[1644] = 16'b0011100010110111;
    rom[1645] = 16'b0011100010111000;
    rom[1646] = 16'b0011100010111001;
    rom[1647] = 16'b0011100010111001;
    rom[1648] = 16'b0011100010111010;
    rom[1649] = 16'b0011100010111011;
    rom[1650] = 16'b0011100010111011;
    rom[1651] = 16'b0011100010111100;
    rom[1652] = 16'b0011100010111100;
    rom[1653] = 16'b0011100010111101;
    rom[1654] = 16'b0011100010111110;
    rom[1655] = 16'b0011100010111110;
    rom[1656] = 16'b0011100010111111;
    rom[1657] = 16'b0011100011000000;
    rom[1658] = 16'b0011100011000000;
    rom[1659] = 16'b0011100011000001;
    rom[1660] = 16'b0011100011000001;
    rom[1661] = 16'b0011100011000010;
    rom[1662] = 16'b0011100011000011;
    rom[1663] = 16'b0011100011000011;
    rom[1664] = 16'b0011100011000100;
    rom[1665] = 16'b0011100011000101;
    rom[1666] = 16'b0011100011000101;
    rom[1667] = 16'b0011100011000110;
    rom[1668] = 16'b0011100011000111;
    rom[1669] = 16'b0011100011000111;
    rom[1670] = 16'b0011100011001000;
    rom[1671] = 16'b0011100011001000;
    rom[1672] = 16'b0011100011001001;
    rom[1673] = 16'b0011100011001010;
    rom[1674] = 16'b0011100011001010;
    rom[1675] = 16'b0011100011001011;
    rom[1676] = 16'b0011100011001100;
    rom[1677] = 16'b0011100011001100;
    rom[1678] = 16'b0011100011001101;
    rom[1679] = 16'b0011100011001101;
    rom[1680] = 16'b0011100011001110;
    rom[1681] = 16'b0011100011001111;
    rom[1682] = 16'b0011100011001111;
    rom[1683] = 16'b0011100011010000;
    rom[1684] = 16'b0011100011010001;
    rom[1685] = 16'b0011100011010001;
    rom[1686] = 16'b0011100011010010;
    rom[1687] = 16'b0011100011010010;
    rom[1688] = 16'b0011100011010011;
    rom[1689] = 16'b0011100011010100;
    rom[1690] = 16'b0011100011010100;
    rom[1691] = 16'b0011100011010101;
    rom[1692] = 16'b0011100011010110;
    rom[1693] = 16'b0011100011010110;
    rom[1694] = 16'b0011100011010111;
    rom[1695] = 16'b0011100011010111;
    rom[1696] = 16'b0011100011011000;
    rom[1697] = 16'b0011100011011001;
    rom[1698] = 16'b0011100011011001;
    rom[1699] = 16'b0011100011011010;
    rom[1700] = 16'b0011100011011011;
    rom[1701] = 16'b0011100011011011;
    rom[1702] = 16'b0011100011011100;
    rom[1703] = 16'b0011100011011100;
    rom[1704] = 16'b0011100011011101;
    rom[1705] = 16'b0011100011011110;
    rom[1706] = 16'b0011100011011110;
    rom[1707] = 16'b0011100011011111;
    rom[1708] = 16'b0011100011100000;
    rom[1709] = 16'b0011100011100000;
    rom[1710] = 16'b0011100011100001;
    rom[1711] = 16'b0011100011100001;
    rom[1712] = 16'b0011100011100010;
    rom[1713] = 16'b0011100011100011;
    rom[1714] = 16'b0011100011100011;
    rom[1715] = 16'b0011100011100100;
    rom[1716] = 16'b0011100011100101;
    rom[1717] = 16'b0011100011100101;
    rom[1718] = 16'b0011100011100110;
    rom[1719] = 16'b0011100011100110;
    rom[1720] = 16'b0011100011100111;
    rom[1721] = 16'b0011100011101000;
    rom[1722] = 16'b0011100011101000;
    rom[1723] = 16'b0011100011101001;
    rom[1724] = 16'b0011100011101010;
    rom[1725] = 16'b0011100011101010;
    rom[1726] = 16'b0011100011101011;
    rom[1727] = 16'b0011100011101011;
    rom[1728] = 16'b0011100011101100;
    rom[1729] = 16'b0011100011101101;
    rom[1730] = 16'b0011100011101101;
    rom[1731] = 16'b0011100011101110;
    rom[1732] = 16'b0011100011101110;
    rom[1733] = 16'b0011100011101111;
    rom[1734] = 16'b0011100011110000;
    rom[1735] = 16'b0011100011110000;
    rom[1736] = 16'b0011100011110001;
    rom[1737] = 16'b0011100011110010;
    rom[1738] = 16'b0011100011110010;
    rom[1739] = 16'b0011100011110011;
    rom[1740] = 16'b0011100011110011;
    rom[1741] = 16'b0011100011110100;
    rom[1742] = 16'b0011100011110101;
    rom[1743] = 16'b0011100011110101;
    rom[1744] = 16'b0011100011110110;
    rom[1745] = 16'b0011100011110110;
    rom[1746] = 16'b0011100011110111;
    rom[1747] = 16'b0011100011111000;
    rom[1748] = 16'b0011100011111000;
    rom[1749] = 16'b0011100011111001;
    rom[1750] = 16'b0011100011111010;
    rom[1751] = 16'b0011100011111010;
    rom[1752] = 16'b0011100011111011;
    rom[1753] = 16'b0011100011111011;
    rom[1754] = 16'b0011100011111100;
    rom[1755] = 16'b0011100011111101;
    rom[1756] = 16'b0011100011111101;
    rom[1757] = 16'b0011100011111110;
    rom[1758] = 16'b0011100011111110;
    rom[1759] = 16'b0011100011111111;
    rom[1760] = 16'b0011100100000000;
    rom[1761] = 16'b0011100100000000;
    rom[1762] = 16'b0011100100000001;
    rom[1763] = 16'b0011100100000010;
    rom[1764] = 16'b0011100100000010;
    rom[1765] = 16'b0011100100000011;
    rom[1766] = 16'b0011100100000011;
    rom[1767] = 16'b0011100100000100;
    rom[1768] = 16'b0011100100000101;
    rom[1769] = 16'b0011100100000101;
    rom[1770] = 16'b0011100100000110;
    rom[1771] = 16'b0011100100000110;
    rom[1772] = 16'b0011100100000111;
    rom[1773] = 16'b0011100100001000;
    rom[1774] = 16'b0011100100001000;
    rom[1775] = 16'b0011100100001001;
    rom[1776] = 16'b0011100100001001;
    rom[1777] = 16'b0011100100001010;
    rom[1778] = 16'b0011100100001011;
    rom[1779] = 16'b0011100100001011;
    rom[1780] = 16'b0011100100001100;
    rom[1781] = 16'b0011100100001101;
    rom[1782] = 16'b0011100100001101;
    rom[1783] = 16'b0011100100001110;
    rom[1784] = 16'b0011100100001110;
    rom[1785] = 16'b0011100100001111;
    rom[1786] = 16'b0011100100010000;
    rom[1787] = 16'b0011100100010000;
    rom[1788] = 16'b0011100100010001;
    rom[1789] = 16'b0011100100010001;
    rom[1790] = 16'b0011100100010010;
    rom[1791] = 16'b0011100100010011;
    rom[1792] = 16'b0011100100010011;
    rom[1793] = 16'b0011100100010100;
    rom[1794] = 16'b0011100100010100;
    rom[1795] = 16'b0011100100010101;
    rom[1796] = 16'b0011100100010110;
    rom[1797] = 16'b0011100100010110;
    rom[1798] = 16'b0011100100010111;
    rom[1799] = 16'b0011100100010111;
    rom[1800] = 16'b0011100100011000;
    rom[1801] = 16'b0011100100011001;
    rom[1802] = 16'b0011100100011001;
    rom[1803] = 16'b0011100100011010;
    rom[1804] = 16'b0011100100011011;
    rom[1805] = 16'b0011100100011011;
    rom[1806] = 16'b0011100100011100;
    rom[1807] = 16'b0011100100011100;
    rom[1808] = 16'b0011100100011101;
    rom[1809] = 16'b0011100100011110;
    rom[1810] = 16'b0011100100011110;
    rom[1811] = 16'b0011100100011111;
    rom[1812] = 16'b0011100100011111;
    rom[1813] = 16'b0011100100100000;
    rom[1814] = 16'b0011100100100001;
    rom[1815] = 16'b0011100100100001;
    rom[1816] = 16'b0011100100100010;
    rom[1817] = 16'b0011100100100010;
    rom[1818] = 16'b0011100100100011;
    rom[1819] = 16'b0011100100100100;
    rom[1820] = 16'b0011100100100100;
    rom[1821] = 16'b0011100100100101;
    rom[1822] = 16'b0011100100100101;
    rom[1823] = 16'b0011100100100110;
    rom[1824] = 16'b0011100100100111;
    rom[1825] = 16'b0011100100100111;
    rom[1826] = 16'b0011100100101000;
    rom[1827] = 16'b0011100100101000;
    rom[1828] = 16'b0011100100101001;
    rom[1829] = 16'b0011100100101010;
    rom[1830] = 16'b0011100100101010;
    rom[1831] = 16'b0011100100101011;
    rom[1832] = 16'b0011100100101011;
    rom[1833] = 16'b0011100100101100;
    rom[1834] = 16'b0011100100101101;
    rom[1835] = 16'b0011100100101101;
    rom[1836] = 16'b0011100100101110;
    rom[1837] = 16'b0011100100101110;
    rom[1838] = 16'b0011100100101111;
    rom[1839] = 16'b0011100100110000;
    rom[1840] = 16'b0011100100110000;
    rom[1841] = 16'b0011100100110001;
    rom[1842] = 16'b0011100100110001;
    rom[1843] = 16'b0011100100110010;
    rom[1844] = 16'b0011100100110011;
    rom[1845] = 16'b0011100100110011;
    rom[1846] = 16'b0011100100110100;
    rom[1847] = 16'b0011100100110100;
    rom[1848] = 16'b0011100100110101;
    rom[1849] = 16'b0011100100110110;
    rom[1850] = 16'b0011100100110110;
    rom[1851] = 16'b0011100100110111;
    rom[1852] = 16'b0011100100110111;
    rom[1853] = 16'b0011100100111000;
    rom[1854] = 16'b0011100100111001;
    rom[1855] = 16'b0011100100111001;
    rom[1856] = 16'b0011100100111010;
    rom[1857] = 16'b0011100100111010;
    rom[1858] = 16'b0011100100111011;
    rom[1859] = 16'b0011100100111011;
    rom[1860] = 16'b0011100100111100;
    rom[1861] = 16'b0011100100111101;
    rom[1862] = 16'b0011100100111101;
    rom[1863] = 16'b0011100100111110;
    rom[1864] = 16'b0011100100111110;
    rom[1865] = 16'b0011100100111111;
    rom[1866] = 16'b0011100101000000;
    rom[1867] = 16'b0011100101000000;
    rom[1868] = 16'b0011100101000001;
    rom[1869] = 16'b0011100101000001;
    rom[1870] = 16'b0011100101000010;
    rom[1871] = 16'b0011100101000011;
    rom[1872] = 16'b0011100101000011;
    rom[1873] = 16'b0011100101000100;
    rom[1874] = 16'b0011100101000100;
    rom[1875] = 16'b0011100101000101;
    rom[1876] = 16'b0011100101000110;
    rom[1877] = 16'b0011100101000110;
    rom[1878] = 16'b0011100101000111;
    rom[1879] = 16'b0011100101000111;
    rom[1880] = 16'b0011100101001000;
    rom[1881] = 16'b0011100101001001;
    rom[1882] = 16'b0011100101001001;
    rom[1883] = 16'b0011100101001010;
    rom[1884] = 16'b0011100101001010;
    rom[1885] = 16'b0011100101001011;
    rom[1886] = 16'b0011100101001011;
    rom[1887] = 16'b0011100101001100;
    rom[1888] = 16'b0011100101001101;
    rom[1889] = 16'b0011100101001101;
    rom[1890] = 16'b0011100101001110;
    rom[1891] = 16'b0011100101001110;
    rom[1892] = 16'b0011100101001111;
    rom[1893] = 16'b0011100101010000;
    rom[1894] = 16'b0011100101010000;
    rom[1895] = 16'b0011100101010001;
    rom[1896] = 16'b0011100101010001;
    rom[1897] = 16'b0011100101010010;
    rom[1898] = 16'b0011100101010011;
    rom[1899] = 16'b0011100101010011;
    rom[1900] = 16'b0011100101010100;
    rom[1901] = 16'b0011100101010100;
    rom[1902] = 16'b0011100101010101;
    rom[1903] = 16'b0011100101010101;
    rom[1904] = 16'b0011100101010110;
    rom[1905] = 16'b0011100101010111;
    rom[1906] = 16'b0011100101010111;
    rom[1907] = 16'b0011100101011000;
    rom[1908] = 16'b0011100101011000;
    rom[1909] = 16'b0011100101011001;
    rom[1910] = 16'b0011100101011010;
    rom[1911] = 16'b0011100101011010;
    rom[1912] = 16'b0011100101011011;
    rom[1913] = 16'b0011100101011011;
    rom[1914] = 16'b0011100101011100;
    rom[1915] = 16'b0011100101011100;
    rom[1916] = 16'b0011100101011101;
    rom[1917] = 16'b0011100101011110;
    rom[1918] = 16'b0011100101011110;
    rom[1919] = 16'b0011100101011111;
    rom[1920] = 16'b0011100101011111;
    rom[1921] = 16'b0011100101100000;
    rom[1922] = 16'b0011100101100001;
    rom[1923] = 16'b0011100101100001;
    rom[1924] = 16'b0011100101100010;
    rom[1925] = 16'b0011100101100010;
    rom[1926] = 16'b0011100101100011;
    rom[1927] = 16'b0011100101100011;
    rom[1928] = 16'b0011100101100100;
    rom[1929] = 16'b0011100101100101;
    rom[1930] = 16'b0011100101100101;
    rom[1931] = 16'b0011100101100110;
    rom[1932] = 16'b0011100101100110;
    rom[1933] = 16'b0011100101100111;
    rom[1934] = 16'b0011100101100111;
    rom[1935] = 16'b0011100101101000;
    rom[1936] = 16'b0011100101101001;
    rom[1937] = 16'b0011100101101001;
    rom[1938] = 16'b0011100101101010;
    rom[1939] = 16'b0011100101101010;
    rom[1940] = 16'b0011100101101011;
    rom[1941] = 16'b0011100101101100;
    rom[1942] = 16'b0011100101101100;
    rom[1943] = 16'b0011100101101101;
    rom[1944] = 16'b0011100101101101;
    rom[1945] = 16'b0011100101101110;
    rom[1946] = 16'b0011100101101110;
    rom[1947] = 16'b0011100101101111;
    rom[1948] = 16'b0011100101110000;
    rom[1949] = 16'b0011100101110000;
    rom[1950] = 16'b0011100101110001;
    rom[1951] = 16'b0011100101110001;
    rom[1952] = 16'b0011100101110010;
    rom[1953] = 16'b0011100101110010;
    rom[1954] = 16'b0011100101110011;
    rom[1955] = 16'b0011100101110100;
    rom[1956] = 16'b0011100101110100;
    rom[1957] = 16'b0011100101110101;
    rom[1958] = 16'b0011100101110101;
    rom[1959] = 16'b0011100101110110;
    rom[1960] = 16'b0011100101110110;
    rom[1961] = 16'b0011100101110111;
    rom[1962] = 16'b0011100101111000;
    rom[1963] = 16'b0011100101111000;
    rom[1964] = 16'b0011100101111001;
    rom[1965] = 16'b0011100101111001;
    rom[1966] = 16'b0011100101111010;
    rom[1967] = 16'b0011100101111010;
    rom[1968] = 16'b0011100101111011;
    rom[1969] = 16'b0011100101111100;
    rom[1970] = 16'b0011100101111100;
    rom[1971] = 16'b0011100101111101;
    rom[1972] = 16'b0011100101111101;
    rom[1973] = 16'b0011100101111110;
    rom[1974] = 16'b0011100101111110;
    rom[1975] = 16'b0011100101111111;
    rom[1976] = 16'b0011100110000000;
    rom[1977] = 16'b0011100110000000;
    rom[1978] = 16'b0011100110000001;
    rom[1979] = 16'b0011100110000001;
    rom[1980] = 16'b0011100110000010;
    rom[1981] = 16'b0011100110000010;
    rom[1982] = 16'b0011100110000011;
    rom[1983] = 16'b0011100110000100;
    rom[1984] = 16'b0011100110000100;
    rom[1985] = 16'b0011100110000101;
    rom[1986] = 16'b0011100110000101;
    rom[1987] = 16'b0011100110000110;
    rom[1988] = 16'b0011100110000110;
    rom[1989] = 16'b0011100110000111;
    rom[1990] = 16'b0011100110001000;
    rom[1991] = 16'b0011100110001000;
    rom[1992] = 16'b0011100110001001;
    rom[1993] = 16'b0011100110001001;
    rom[1994] = 16'b0011100110001010;
    rom[1995] = 16'b0011100110001010;
    rom[1996] = 16'b0011100110001011;
    rom[1997] = 16'b0011100110001100;
    rom[1998] = 16'b0011100110001100;
    rom[1999] = 16'b0011100110001101;
    rom[2000] = 16'b0011100110001101;
    rom[2001] = 16'b0011100110001110;
    rom[2002] = 16'b0011100110001110;
    rom[2003] = 16'b0011100110001111;
    rom[2004] = 16'b0011100110010000;
    rom[2005] = 16'b0011100110010000;
    rom[2006] = 16'b0011100110010001;
    rom[2007] = 16'b0011100110010001;
    rom[2008] = 16'b0011100110010010;
    rom[2009] = 16'b0011100110010010;
    rom[2010] = 16'b0011100110010011;
    rom[2011] = 16'b0011100110010011;
    rom[2012] = 16'b0011100110010100;
    rom[2013] = 16'b0011100110010101;
    rom[2014] = 16'b0011100110010101;
    rom[2015] = 16'b0011100110010110;
    rom[2016] = 16'b0011100110010110;
    rom[2017] = 16'b0011100110010111;
    rom[2018] = 16'b0011100110010111;
    rom[2019] = 16'b0011100110011000;
    rom[2020] = 16'b0011100110011001;
    rom[2021] = 16'b0011100110011001;
    rom[2022] = 16'b0011100110011010;
    rom[2023] = 16'b0011100110011010;
    rom[2024] = 16'b0011100110011011;
    rom[2025] = 16'b0011100110011011;
    rom[2026] = 16'b0011100110011100;
    rom[2027] = 16'b0011100110011100;
    rom[2028] = 16'b0011100110011101;
    rom[2029] = 16'b0011100110011110;
    rom[2030] = 16'b0011100110011110;
    rom[2031] = 16'b0011100110011111;
    rom[2032] = 16'b0011100110011111;
    rom[2033] = 16'b0011100110100000;
    rom[2034] = 16'b0011100110100000;
    rom[2035] = 16'b0011100110100001;
    rom[2036] = 16'b0011100110100001;
    rom[2037] = 16'b0011100110100010;
    rom[2038] = 16'b0011100110100011;
    rom[2039] = 16'b0011100110100011;
    rom[2040] = 16'b0011100110100100;
    rom[2041] = 16'b0011100110100100;
    rom[2042] = 16'b0011100110100101;
    rom[2043] = 16'b0011100110100101;
    rom[2044] = 16'b0011100110100110;
    rom[2045] = 16'b0011100110100110;
    rom[2046] = 16'b0011100110100111;
    rom[2047] = 16'b0011100110101000;
    rom[2048] = 16'b0011100110101000;
    rom[2049] = 16'b0011100110101001;
    rom[2050] = 16'b0011100110101001;
    rom[2051] = 16'b0011100110101010;
    rom[2052] = 16'b0011100110101010;
    rom[2053] = 16'b0011100110101011;
    rom[2054] = 16'b0011100110101011;
    rom[2055] = 16'b0011100110101100;
    rom[2056] = 16'b0011100110101101;
    rom[2057] = 16'b0011100110101101;
    rom[2058] = 16'b0011100110101110;
    rom[2059] = 16'b0011100110101110;
    rom[2060] = 16'b0011100110101111;
    rom[2061] = 16'b0011100110101111;
    rom[2062] = 16'b0011100110110000;
    rom[2063] = 16'b0011100110110000;
    rom[2064] = 16'b0011100110110001;
    rom[2065] = 16'b0011100110110010;
    rom[2066] = 16'b0011100110110010;
    rom[2067] = 16'b0011100110110011;
    rom[2068] = 16'b0011100110110011;
    rom[2069] = 16'b0011100110110100;
    rom[2070] = 16'b0011100110110100;
    rom[2071] = 16'b0011100110110101;
    rom[2072] = 16'b0011100110110101;
    rom[2073] = 16'b0011100110110110;
    rom[2074] = 16'b0011100110110111;
    rom[2075] = 16'b0011100110110111;
    rom[2076] = 16'b0011100110111000;
    rom[2077] = 16'b0011100110111000;
    rom[2078] = 16'b0011100110111001;
    rom[2079] = 16'b0011100110111001;
    rom[2080] = 16'b0011100110111010;
    rom[2081] = 16'b0011100110111010;
    rom[2082] = 16'b0011100110111011;
    rom[2083] = 16'b0011100110111011;
    rom[2084] = 16'b0011100110111100;
    rom[2085] = 16'b0011100110111101;
    rom[2086] = 16'b0011100110111101;
    rom[2087] = 16'b0011100110111110;
    rom[2088] = 16'b0011100110111110;
    rom[2089] = 16'b0011100110111111;
    rom[2090] = 16'b0011100110111111;
    rom[2091] = 16'b0011100111000000;
    rom[2092] = 16'b0011100111000000;
    rom[2093] = 16'b0011100111000001;
    rom[2094] = 16'b0011100111000001;
    rom[2095] = 16'b0011100111000010;
    rom[2096] = 16'b0011100111000011;
    rom[2097] = 16'b0011100111000011;
    rom[2098] = 16'b0011100111000100;
    rom[2099] = 16'b0011100111000100;
    rom[2100] = 16'b0011100111000101;
    rom[2101] = 16'b0011100111000101;
    rom[2102] = 16'b0011100111000110;
    rom[2103] = 16'b0011100111000110;
    rom[2104] = 16'b0011100111000111;
    rom[2105] = 16'b0011100111000111;
    rom[2106] = 16'b0011100111001000;
    rom[2107] = 16'b0011100111001001;
    rom[2108] = 16'b0011100111001001;
    rom[2109] = 16'b0011100111001010;
    rom[2110] = 16'b0011100111001010;
    rom[2111] = 16'b0011100111001011;
    rom[2112] = 16'b0011100111001011;
    rom[2113] = 16'b0011100111001100;
    rom[2114] = 16'b0011100111001100;
    rom[2115] = 16'b0011100111001101;
    rom[2116] = 16'b0011100111001101;
    rom[2117] = 16'b0011100111001110;
    rom[2118] = 16'b0011100111001111;
    rom[2119] = 16'b0011100111001111;
    rom[2120] = 16'b0011100111010000;
    rom[2121] = 16'b0011100111010000;
    rom[2122] = 16'b0011100111010001;
    rom[2123] = 16'b0011100111010001;
    rom[2124] = 16'b0011100111010010;
    rom[2125] = 16'b0011100111010010;
    rom[2126] = 16'b0011100111010011;
    rom[2127] = 16'b0011100111010011;
    rom[2128] = 16'b0011100111010100;
    rom[2129] = 16'b0011100111010100;
    rom[2130] = 16'b0011100111010101;
    rom[2131] = 16'b0011100111010110;
    rom[2132] = 16'b0011100111010110;
    rom[2133] = 16'b0011100111010111;
    rom[2134] = 16'b0011100111010111;
    rom[2135] = 16'b0011100111011000;
    rom[2136] = 16'b0011100111011000;
    rom[2137] = 16'b0011100111011001;
    rom[2138] = 16'b0011100111011001;
    rom[2139] = 16'b0011100111011010;
    rom[2140] = 16'b0011100111011010;
    rom[2141] = 16'b0011100111011011;
    rom[2142] = 16'b0011100111011011;
    rom[2143] = 16'b0011100111011100;
    rom[2144] = 16'b0011100111011100;
    rom[2145] = 16'b0011100111011101;
    rom[2146] = 16'b0011100111011110;
    rom[2147] = 16'b0011100111011110;
    rom[2148] = 16'b0011100111011111;
    rom[2149] = 16'b0011100111011111;
    rom[2150] = 16'b0011100111100000;
    rom[2151] = 16'b0011100111100000;
    rom[2152] = 16'b0011100111100001;
    rom[2153] = 16'b0011100111100001;
    rom[2154] = 16'b0011100111100010;
    rom[2155] = 16'b0011100111100010;
    rom[2156] = 16'b0011100111100011;
    rom[2157] = 16'b0011100111100011;
    rom[2158] = 16'b0011100111100100;
    rom[2159] = 16'b0011100111100100;
    rom[2160] = 16'b0011100111100101;
    rom[2161] = 16'b0011100111100110;
    rom[2162] = 16'b0011100111100110;
    rom[2163] = 16'b0011100111100111;
    rom[2164] = 16'b0011100111100111;
    rom[2165] = 16'b0011100111101000;
    rom[2166] = 16'b0011100111101000;
    rom[2167] = 16'b0011100111101001;
    rom[2168] = 16'b0011100111101001;
    rom[2169] = 16'b0011100111101010;
    rom[2170] = 16'b0011100111101010;
    rom[2171] = 16'b0011100111101011;
    rom[2172] = 16'b0011100111101011;
    rom[2173] = 16'b0011100111101100;
    rom[2174] = 16'b0011100111101100;
    rom[2175] = 16'b0011100111101101;
    rom[2176] = 16'b0011100111101101;
    rom[2177] = 16'b0011100111101110;
    rom[2178] = 16'b0011100111101111;
    rom[2179] = 16'b0011100111101111;
    rom[2180] = 16'b0011100111110000;
    rom[2181] = 16'b0011100111110000;
    rom[2182] = 16'b0011100111110001;
    rom[2183] = 16'b0011100111110001;
    rom[2184] = 16'b0011100111110010;
    rom[2185] = 16'b0011100111110010;
    rom[2186] = 16'b0011100111110011;
    rom[2187] = 16'b0011100111110011;
    rom[2188] = 16'b0011100111110100;
    rom[2189] = 16'b0011100111110100;
    rom[2190] = 16'b0011100111110101;
    rom[2191] = 16'b0011100111110101;
    rom[2192] = 16'b0011100111110110;
    rom[2193] = 16'b0011100111110110;
    rom[2194] = 16'b0011100111110111;
    rom[2195] = 16'b0011100111110111;
    rom[2196] = 16'b0011100111111000;
    rom[2197] = 16'b0011100111111000;
    rom[2198] = 16'b0011100111111001;
    rom[2199] = 16'b0011100111111010;
    rom[2200] = 16'b0011100111111010;
    rom[2201] = 16'b0011100111111011;
    rom[2202] = 16'b0011100111111011;
    rom[2203] = 16'b0011100111111100;
    rom[2204] = 16'b0011100111111100;
    rom[2205] = 16'b0011100111111101;
    rom[2206] = 16'b0011100111111101;
    rom[2207] = 16'b0011100111111110;
    rom[2208] = 16'b0011100111111110;
    rom[2209] = 16'b0011100111111111;
    rom[2210] = 16'b0011100111111111;
    rom[2211] = 16'b0011101000000000;
    rom[2212] = 16'b0011101000000000;
    rom[2213] = 16'b0011101000000001;
    rom[2214] = 16'b0011101000000001;
    rom[2215] = 16'b0011101000000010;
    rom[2216] = 16'b0011101000000010;
    rom[2217] = 16'b0011101000000011;
    rom[2218] = 16'b0011101000000011;
    rom[2219] = 16'b0011101000000100;
    rom[2220] = 16'b0011101000000100;
    rom[2221] = 16'b0011101000000101;
    rom[2222] = 16'b0011101000000101;
    rom[2223] = 16'b0011101000000110;
    rom[2224] = 16'b0011101000000111;
    rom[2225] = 16'b0011101000000111;
    rom[2226] = 16'b0011101000001000;
    rom[2227] = 16'b0011101000001000;
    rom[2228] = 16'b0011101000001001;
    rom[2229] = 16'b0011101000001001;
    rom[2230] = 16'b0011101000001010;
    rom[2231] = 16'b0011101000001010;
    rom[2232] = 16'b0011101000001011;
    rom[2233] = 16'b0011101000001011;
    rom[2234] = 16'b0011101000001100;
    rom[2235] = 16'b0011101000001100;
    rom[2236] = 16'b0011101000001101;
    rom[2237] = 16'b0011101000001101;
    rom[2238] = 16'b0011101000001110;
    rom[2239] = 16'b0011101000001110;
    rom[2240] = 16'b0011101000001111;
    rom[2241] = 16'b0011101000001111;
    rom[2242] = 16'b0011101000010000;
    rom[2243] = 16'b0011101000010000;
    rom[2244] = 16'b0011101000010001;
    rom[2245] = 16'b0011101000010001;
    rom[2246] = 16'b0011101000010010;
    rom[2247] = 16'b0011101000010010;
    rom[2248] = 16'b0011101000010011;
    rom[2249] = 16'b0011101000010011;
    rom[2250] = 16'b0011101000010100;
    rom[2251] = 16'b0011101000010100;
    rom[2252] = 16'b0011101000010101;
    rom[2253] = 16'b0011101000010101;
    rom[2254] = 16'b0011101000010110;
    rom[2255] = 16'b0011101000010110;
    rom[2256] = 16'b0011101000010111;
    rom[2257] = 16'b0011101000010111;
    rom[2258] = 16'b0011101000011000;
    rom[2259] = 16'b0011101000011000;
    rom[2260] = 16'b0011101000011001;
    rom[2261] = 16'b0011101000011001;
    rom[2262] = 16'b0011101000011010;
    rom[2263] = 16'b0011101000011011;
    rom[2264] = 16'b0011101000011011;
    rom[2265] = 16'b0011101000011100;
    rom[2266] = 16'b0011101000011100;
    rom[2267] = 16'b0011101000011101;
    rom[2268] = 16'b0011101000011101;
    rom[2269] = 16'b0011101000011110;
    rom[2270] = 16'b0011101000011110;
    rom[2271] = 16'b0011101000011111;
    rom[2272] = 16'b0011101000011111;
    rom[2273] = 16'b0011101000100000;
    rom[2274] = 16'b0011101000100000;
    rom[2275] = 16'b0011101000100001;
    rom[2276] = 16'b0011101000100001;
    rom[2277] = 16'b0011101000100010;
    rom[2278] = 16'b0011101000100010;
    rom[2279] = 16'b0011101000100011;
    rom[2280] = 16'b0011101000100011;
    rom[2281] = 16'b0011101000100100;
    rom[2282] = 16'b0011101000100100;
    rom[2283] = 16'b0011101000100101;
    rom[2284] = 16'b0011101000100101;
    rom[2285] = 16'b0011101000100110;
    rom[2286] = 16'b0011101000100110;
    rom[2287] = 16'b0011101000100111;
    rom[2288] = 16'b0011101000100111;
    rom[2289] = 16'b0011101000101000;
    rom[2290] = 16'b0011101000101000;
    rom[2291] = 16'b0011101000101001;
    rom[2292] = 16'b0011101000101001;
    rom[2293] = 16'b0011101000101010;
    rom[2294] = 16'b0011101000101010;
    rom[2295] = 16'b0011101000101011;
    rom[2296] = 16'b0011101000101011;
    rom[2297] = 16'b0011101000101100;
    rom[2298] = 16'b0011101000101100;
    rom[2299] = 16'b0011101000101101;
    rom[2300] = 16'b0011101000101101;
    rom[2301] = 16'b0011101000101110;
    rom[2302] = 16'b0011101000101110;
    rom[2303] = 16'b0011101000101111;
    rom[2304] = 16'b0011101000101111;
    rom[2305] = 16'b0011101000110000;
    rom[2306] = 16'b0011101000110000;
    rom[2307] = 16'b0011101000110001;
    rom[2308] = 16'b0011101000110001;
    rom[2309] = 16'b0011101000110010;
    rom[2310] = 16'b0011101000110010;
    rom[2311] = 16'b0011101000110011;
    rom[2312] = 16'b0011101000110011;
    rom[2313] = 16'b0011101000110100;
    rom[2314] = 16'b0011101000110100;
    rom[2315] = 16'b0011101000110101;
    rom[2316] = 16'b0011101000110101;
    rom[2317] = 16'b0011101000110110;
    rom[2318] = 16'b0011101000110110;
    rom[2319] = 16'b0011101000110111;
    rom[2320] = 16'b0011101000110111;
    rom[2321] = 16'b0011101000111000;
    rom[2322] = 16'b0011101000111000;
    rom[2323] = 16'b0011101000111001;
    rom[2324] = 16'b0011101000111001;
    rom[2325] = 16'b0011101000111010;
    rom[2326] = 16'b0011101000111010;
    rom[2327] = 16'b0011101000111011;
    rom[2328] = 16'b0011101000111011;
    rom[2329] = 16'b0011101000111100;
    rom[2330] = 16'b0011101000111100;
    rom[2331] = 16'b0011101000111100;
    rom[2332] = 16'b0011101000111101;
    rom[2333] = 16'b0011101000111101;
    rom[2334] = 16'b0011101000111110;
    rom[2335] = 16'b0011101000111110;
    rom[2336] = 16'b0011101000111111;
    rom[2337] = 16'b0011101000111111;
    rom[2338] = 16'b0011101001000000;
    rom[2339] = 16'b0011101001000000;
    rom[2340] = 16'b0011101001000001;
    rom[2341] = 16'b0011101001000001;
    rom[2342] = 16'b0011101001000010;
    rom[2343] = 16'b0011101001000010;
    rom[2344] = 16'b0011101001000011;
    rom[2345] = 16'b0011101001000011;
    rom[2346] = 16'b0011101001000100;
    rom[2347] = 16'b0011101001000100;
    rom[2348] = 16'b0011101001000101;
    rom[2349] = 16'b0011101001000101;
    rom[2350] = 16'b0011101001000110;
    rom[2351] = 16'b0011101001000110;
    rom[2352] = 16'b0011101001000111;
    rom[2353] = 16'b0011101001000111;
    rom[2354] = 16'b0011101001001000;
    rom[2355] = 16'b0011101001001000;
    rom[2356] = 16'b0011101001001001;
    rom[2357] = 16'b0011101001001001;
    rom[2358] = 16'b0011101001001010;
    rom[2359] = 16'b0011101001001010;
    rom[2360] = 16'b0011101001001011;
    rom[2361] = 16'b0011101001001011;
    rom[2362] = 16'b0011101001001100;
    rom[2363] = 16'b0011101001001100;
    rom[2364] = 16'b0011101001001101;
    rom[2365] = 16'b0011101001001101;
    rom[2366] = 16'b0011101001001110;
    rom[2367] = 16'b0011101001001110;
    rom[2368] = 16'b0011101001001111;
    rom[2369] = 16'b0011101001001111;
    rom[2370] = 16'b0011101001001111;
    rom[2371] = 16'b0011101001010000;
    rom[2372] = 16'b0011101001010000;
    rom[2373] = 16'b0011101001010001;
    rom[2374] = 16'b0011101001010001;
    rom[2375] = 16'b0011101001010010;
    rom[2376] = 16'b0011101001010010;
    rom[2377] = 16'b0011101001010011;
    rom[2378] = 16'b0011101001010011;
    rom[2379] = 16'b0011101001010100;
    rom[2380] = 16'b0011101001010100;
    rom[2381] = 16'b0011101001010101;
    rom[2382] = 16'b0011101001010101;
    rom[2383] = 16'b0011101001010110;
    rom[2384] = 16'b0011101001010110;
    rom[2385] = 16'b0011101001010111;
    rom[2386] = 16'b0011101001010111;
    rom[2387] = 16'b0011101001011000;
    rom[2388] = 16'b0011101001011000;
    rom[2389] = 16'b0011101001011001;
    rom[2390] = 16'b0011101001011001;
    rom[2391] = 16'b0011101001011010;
    rom[2392] = 16'b0011101001011010;
    rom[2393] = 16'b0011101001011011;
    rom[2394] = 16'b0011101001011011;
    rom[2395] = 16'b0011101001011011;
    rom[2396] = 16'b0011101001011100;
    rom[2397] = 16'b0011101001011100;
    rom[2398] = 16'b0011101001011101;
    rom[2399] = 16'b0011101001011101;
    rom[2400] = 16'b0011101001011110;
    rom[2401] = 16'b0011101001011110;
    rom[2402] = 16'b0011101001011111;
    rom[2403] = 16'b0011101001011111;
    rom[2404] = 16'b0011101001100000;
    rom[2405] = 16'b0011101001100000;
    rom[2406] = 16'b0011101001100001;
    rom[2407] = 16'b0011101001100001;
    rom[2408] = 16'b0011101001100010;
    rom[2409] = 16'b0011101001100010;
    rom[2410] = 16'b0011101001100011;
    rom[2411] = 16'b0011101001100011;
    rom[2412] = 16'b0011101001100100;
    rom[2413] = 16'b0011101001100100;
    rom[2414] = 16'b0011101001100101;
    rom[2415] = 16'b0011101001100101;
    rom[2416] = 16'b0011101001100101;
    rom[2417] = 16'b0011101001100110;
    rom[2418] = 16'b0011101001100110;
    rom[2419] = 16'b0011101001100111;
    rom[2420] = 16'b0011101001100111;
    rom[2421] = 16'b0011101001101000;
    rom[2422] = 16'b0011101001101000;
    rom[2423] = 16'b0011101001101001;
    rom[2424] = 16'b0011101001101001;
    rom[2425] = 16'b0011101001101010;
    rom[2426] = 16'b0011101001101010;
    rom[2427] = 16'b0011101001101011;
    rom[2428] = 16'b0011101001101011;
    rom[2429] = 16'b0011101001101100;
    rom[2430] = 16'b0011101001101100;
    rom[2431] = 16'b0011101001101101;
    rom[2432] = 16'b0011101001101101;
    rom[2433] = 16'b0011101001101101;
    rom[2434] = 16'b0011101001101110;
    rom[2435] = 16'b0011101001101110;
    rom[2436] = 16'b0011101001101111;
    rom[2437] = 16'b0011101001101111;
    rom[2438] = 16'b0011101001110000;
    rom[2439] = 16'b0011101001110000;
    rom[2440] = 16'b0011101001110001;
    rom[2441] = 16'b0011101001110001;
    rom[2442] = 16'b0011101001110010;
    rom[2443] = 16'b0011101001110010;
    rom[2444] = 16'b0011101001110011;
    rom[2445] = 16'b0011101001110011;
    rom[2446] = 16'b0011101001110011;
    rom[2447] = 16'b0011101001110100;
    rom[2448] = 16'b0011101001110100;
    rom[2449] = 16'b0011101001110101;
    rom[2450] = 16'b0011101001110101;
    rom[2451] = 16'b0011101001110110;
    rom[2452] = 16'b0011101001110110;
    rom[2453] = 16'b0011101001110111;
    rom[2454] = 16'b0011101001110111;
    rom[2455] = 16'b0011101001111000;
    rom[2456] = 16'b0011101001111000;
    rom[2457] = 16'b0011101001111001;
    rom[2458] = 16'b0011101001111001;
    rom[2459] = 16'b0011101001111010;
    rom[2460] = 16'b0011101001111010;
    rom[2461] = 16'b0011101001111010;
    rom[2462] = 16'b0011101001111011;
    rom[2463] = 16'b0011101001111011;
    rom[2464] = 16'b0011101001111100;
    rom[2465] = 16'b0011101001111100;
    rom[2466] = 16'b0011101001111101;
    rom[2467] = 16'b0011101001111101;
    rom[2468] = 16'b0011101001111110;
    rom[2469] = 16'b0011101001111110;
    rom[2470] = 16'b0011101001111111;
    rom[2471] = 16'b0011101001111111;
    rom[2472] = 16'b0011101001111111;
    rom[2473] = 16'b0011101010000000;
    rom[2474] = 16'b0011101010000000;
    rom[2475] = 16'b0011101010000001;
    rom[2476] = 16'b0011101010000001;
    rom[2477] = 16'b0011101010000010;
    rom[2478] = 16'b0011101010000010;
    rom[2479] = 16'b0011101010000011;
    rom[2480] = 16'b0011101010000011;
    rom[2481] = 16'b0011101010000100;
    rom[2482] = 16'b0011101010000100;
    rom[2483] = 16'b0011101010000101;
    rom[2484] = 16'b0011101010000101;
    rom[2485] = 16'b0011101010000101;
    rom[2486] = 16'b0011101010000110;
    rom[2487] = 16'b0011101010000110;
    rom[2488] = 16'b0011101010000111;
    rom[2489] = 16'b0011101010000111;
    rom[2490] = 16'b0011101010001000;
    rom[2491] = 16'b0011101010001000;
    rom[2492] = 16'b0011101010001001;
    rom[2493] = 16'b0011101010001001;
    rom[2494] = 16'b0011101010001010;
    rom[2495] = 16'b0011101010001010;
    rom[2496] = 16'b0011101010001010;
    rom[2497] = 16'b0011101010001011;
    rom[2498] = 16'b0011101010001011;
    rom[2499] = 16'b0011101010001100;
    rom[2500] = 16'b0011101010001100;
    rom[2501] = 16'b0011101010001101;
    rom[2502] = 16'b0011101010001101;
    rom[2503] = 16'b0011101010001110;
    rom[2504] = 16'b0011101010001110;
    rom[2505] = 16'b0011101010001110;
    rom[2506] = 16'b0011101010001111;
    rom[2507] = 16'b0011101010001111;
    rom[2508] = 16'b0011101010010000;
    rom[2509] = 16'b0011101010010000;
    rom[2510] = 16'b0011101010010001;
    rom[2511] = 16'b0011101010010001;
    rom[2512] = 16'b0011101010010010;
    rom[2513] = 16'b0011101010010010;
    rom[2514] = 16'b0011101010010011;
    rom[2515] = 16'b0011101010010011;
    rom[2516] = 16'b0011101010010011;
    rom[2517] = 16'b0011101010010100;
    rom[2518] = 16'b0011101010010100;
    rom[2519] = 16'b0011101010010101;
    rom[2520] = 16'b0011101010010101;
    rom[2521] = 16'b0011101010010110;
    rom[2522] = 16'b0011101010010110;
    rom[2523] = 16'b0011101010010111;
    rom[2524] = 16'b0011101010010111;
    rom[2525] = 16'b0011101010010111;
    rom[2526] = 16'b0011101010011000;
    rom[2527] = 16'b0011101010011000;
    rom[2528] = 16'b0011101010011001;
    rom[2529] = 16'b0011101010011001;
    rom[2530] = 16'b0011101010011010;
    rom[2531] = 16'b0011101010011010;
    rom[2532] = 16'b0011101010011011;
    rom[2533] = 16'b0011101010011011;
    rom[2534] = 16'b0011101010011011;
    rom[2535] = 16'b0011101010011100;
    rom[2536] = 16'b0011101010011100;
    rom[2537] = 16'b0011101010011101;
    rom[2538] = 16'b0011101010011101;
    rom[2539] = 16'b0011101010011110;
    rom[2540] = 16'b0011101010011110;
    rom[2541] = 16'b0011101010011111;
    rom[2542] = 16'b0011101010011111;
    rom[2543] = 16'b0011101010011111;
    rom[2544] = 16'b0011101010100000;
    rom[2545] = 16'b0011101010100000;
    rom[2546] = 16'b0011101010100001;
    rom[2547] = 16'b0011101010100001;
    rom[2548] = 16'b0011101010100010;
    rom[2549] = 16'b0011101010100010;
    rom[2550] = 16'b0011101010100010;
    rom[2551] = 16'b0011101010100011;
    rom[2552] = 16'b0011101010100011;
    rom[2553] = 16'b0011101010100100;
    rom[2554] = 16'b0011101010100100;
    rom[2555] = 16'b0011101010100101;
    rom[2556] = 16'b0011101010100101;
    rom[2557] = 16'b0011101010100110;
    rom[2558] = 16'b0011101010100110;
    rom[2559] = 16'b0011101010100110;
    rom[2560] = 16'b0011101010100111;
    rom[2561] = 16'b0011101010100111;
    rom[2562] = 16'b0011101010101000;
    rom[2563] = 16'b0011101010101000;
    rom[2564] = 16'b0011101010101001;
    rom[2565] = 16'b0011101010101001;
    rom[2566] = 16'b0011101010101001;
    rom[2567] = 16'b0011101010101010;
    rom[2568] = 16'b0011101010101010;
    rom[2569] = 16'b0011101010101011;
    rom[2570] = 16'b0011101010101011;
    rom[2571] = 16'b0011101010101100;
    rom[2572] = 16'b0011101010101100;
    rom[2573] = 16'b0011101010101101;
    rom[2574] = 16'b0011101010101101;
    rom[2575] = 16'b0011101010101101;
    rom[2576] = 16'b0011101010101110;
    rom[2577] = 16'b0011101010101110;
    rom[2578] = 16'b0011101010101111;
    rom[2579] = 16'b0011101010101111;
    rom[2580] = 16'b0011101010110000;
    rom[2581] = 16'b0011101010110000;
    rom[2582] = 16'b0011101010110000;
    rom[2583] = 16'b0011101010110001;
    rom[2584] = 16'b0011101010110001;
    rom[2585] = 16'b0011101010110010;
    rom[2586] = 16'b0011101010110010;
    rom[2587] = 16'b0011101010110011;
    rom[2588] = 16'b0011101010110011;
    rom[2589] = 16'b0011101010110011;
    rom[2590] = 16'b0011101010110100;
    rom[2591] = 16'b0011101010110100;
    rom[2592] = 16'b0011101010110101;
    rom[2593] = 16'b0011101010110101;
    rom[2594] = 16'b0011101010110110;
    rom[2595] = 16'b0011101010110110;
    rom[2596] = 16'b0011101010110110;
    rom[2597] = 16'b0011101010110111;
    rom[2598] = 16'b0011101010110111;
    rom[2599] = 16'b0011101010111000;
    rom[2600] = 16'b0011101010111000;
    rom[2601] = 16'b0011101010111001;
    rom[2602] = 16'b0011101010111001;
    rom[2603] = 16'b0011101010111001;
    rom[2604] = 16'b0011101010111010;
    rom[2605] = 16'b0011101010111010;
    rom[2606] = 16'b0011101010111011;
    rom[2607] = 16'b0011101010111011;
    rom[2608] = 16'b0011101010111100;
    rom[2609] = 16'b0011101010111100;
    rom[2610] = 16'b0011101010111100;
    rom[2611] = 16'b0011101010111101;
    rom[2612] = 16'b0011101010111101;
    rom[2613] = 16'b0011101010111110;
    rom[2614] = 16'b0011101010111110;
    rom[2615] = 16'b0011101010111110;
    rom[2616] = 16'b0011101010111111;
    rom[2617] = 16'b0011101010111111;
    rom[2618] = 16'b0011101011000000;
    rom[2619] = 16'b0011101011000000;
    rom[2620] = 16'b0011101011000001;
    rom[2621] = 16'b0011101011000001;
    rom[2622] = 16'b0011101011000001;
    rom[2623] = 16'b0011101011000010;
    rom[2624] = 16'b0011101011000010;
    rom[2625] = 16'b0011101011000011;
    rom[2626] = 16'b0011101011000011;
    rom[2627] = 16'b0011101011000100;
    rom[2628] = 16'b0011101011000100;
    rom[2629] = 16'b0011101011000100;
    rom[2630] = 16'b0011101011000101;
    rom[2631] = 16'b0011101011000101;
    rom[2632] = 16'b0011101011000110;
    rom[2633] = 16'b0011101011000110;
    rom[2634] = 16'b0011101011000110;
    rom[2635] = 16'b0011101011000111;
    rom[2636] = 16'b0011101011000111;
    rom[2637] = 16'b0011101011001000;
    rom[2638] = 16'b0011101011001000;
    rom[2639] = 16'b0011101011001001;
    rom[2640] = 16'b0011101011001001;
    rom[2641] = 16'b0011101011001001;
    rom[2642] = 16'b0011101011001010;
    rom[2643] = 16'b0011101011001010;
    rom[2644] = 16'b0011101011001011;
    rom[2645] = 16'b0011101011001011;
    rom[2646] = 16'b0011101011001011;
    rom[2647] = 16'b0011101011001100;
    rom[2648] = 16'b0011101011001100;
    rom[2649] = 16'b0011101011001101;
    rom[2650] = 16'b0011101011001101;
    rom[2651] = 16'b0011101011001110;
    rom[2652] = 16'b0011101011001110;
    rom[2653] = 16'b0011101011001110;
    rom[2654] = 16'b0011101011001111;
    rom[2655] = 16'b0011101011001111;
    rom[2656] = 16'b0011101011010000;
    rom[2657] = 16'b0011101011010000;
    rom[2658] = 16'b0011101011010000;
    rom[2659] = 16'b0011101011010001;
    rom[2660] = 16'b0011101011010001;
    rom[2661] = 16'b0011101011010010;
    rom[2662] = 16'b0011101011010010;
    rom[2663] = 16'b0011101011010010;
    rom[2664] = 16'b0011101011010011;
    rom[2665] = 16'b0011101011010011;
    rom[2666] = 16'b0011101011010100;
    rom[2667] = 16'b0011101011010100;
    rom[2668] = 16'b0011101011010101;
    rom[2669] = 16'b0011101011010101;
    rom[2670] = 16'b0011101011010101;
    rom[2671] = 16'b0011101011010110;
    rom[2672] = 16'b0011101011010110;
    rom[2673] = 16'b0011101011010111;
    rom[2674] = 16'b0011101011010111;
    rom[2675] = 16'b0011101011010111;
    rom[2676] = 16'b0011101011011000;
    rom[2677] = 16'b0011101011011000;
    rom[2678] = 16'b0011101011011001;
    rom[2679] = 16'b0011101011011001;
    rom[2680] = 16'b0011101011011001;
    rom[2681] = 16'b0011101011011010;
    rom[2682] = 16'b0011101011011010;
    rom[2683] = 16'b0011101011011011;
    rom[2684] = 16'b0011101011011011;
    rom[2685] = 16'b0011101011011011;
    rom[2686] = 16'b0011101011011100;
    rom[2687] = 16'b0011101011011100;
    rom[2688] = 16'b0011101011011101;
    rom[2689] = 16'b0011101011011101;
    rom[2690] = 16'b0011101011011101;
    rom[2691] = 16'b0011101011011110;
    rom[2692] = 16'b0011101011011110;
    rom[2693] = 16'b0011101011011111;
    rom[2694] = 16'b0011101011011111;
    rom[2695] = 16'b0011101011011111;
    rom[2696] = 16'b0011101011100000;
    rom[2697] = 16'b0011101011100000;
    rom[2698] = 16'b0011101011100001;
    rom[2699] = 16'b0011101011100001;
    rom[2700] = 16'b0011101011100001;
    rom[2701] = 16'b0011101011100010;
    rom[2702] = 16'b0011101011100010;
    rom[2703] = 16'b0011101011100011;
    rom[2704] = 16'b0011101011100011;
    rom[2705] = 16'b0011101011100011;
    rom[2706] = 16'b0011101011100100;
    rom[2707] = 16'b0011101011100100;
    rom[2708] = 16'b0011101011100101;
    rom[2709] = 16'b0011101011100101;
    rom[2710] = 16'b0011101011100101;
    rom[2711] = 16'b0011101011100110;
    rom[2712] = 16'b0011101011100110;
    rom[2713] = 16'b0011101011100111;
    rom[2714] = 16'b0011101011100111;
    rom[2715] = 16'b0011101011100111;
    rom[2716] = 16'b0011101011101000;
    rom[2717] = 16'b0011101011101000;
    rom[2718] = 16'b0011101011101001;
    rom[2719] = 16'b0011101011101001;
    rom[2720] = 16'b0011101011101001;
    rom[2721] = 16'b0011101011101010;
    rom[2722] = 16'b0011101011101010;
    rom[2723] = 16'b0011101011101011;
    rom[2724] = 16'b0011101011101011;
    rom[2725] = 16'b0011101011101011;
    rom[2726] = 16'b0011101011101100;
    rom[2727] = 16'b0011101011101100;
    rom[2728] = 16'b0011101011101101;
    rom[2729] = 16'b0011101011101101;
    rom[2730] = 16'b0011101011101101;
    rom[2731] = 16'b0011101011101110;
    rom[2732] = 16'b0011101011101110;
    rom[2733] = 16'b0011101011101111;
    rom[2734] = 16'b0011101011101111;
    rom[2735] = 16'b0011101011101111;
    rom[2736] = 16'b0011101011110000;
    rom[2737] = 16'b0011101011110000;
    rom[2738] = 16'b0011101011110000;
    rom[2739] = 16'b0011101011110001;
    rom[2740] = 16'b0011101011110001;
    rom[2741] = 16'b0011101011110010;
    rom[2742] = 16'b0011101011110010;
    rom[2743] = 16'b0011101011110010;
    rom[2744] = 16'b0011101011110011;
    rom[2745] = 16'b0011101011110011;
    rom[2746] = 16'b0011101011110100;
    rom[2747] = 16'b0011101011110100;
    rom[2748] = 16'b0011101011110100;
    rom[2749] = 16'b0011101011110101;
    rom[2750] = 16'b0011101011110101;
    rom[2751] = 16'b0011101011110110;
    rom[2752] = 16'b0011101011110110;
    rom[2753] = 16'b0011101011110110;
    rom[2754] = 16'b0011101011110111;
    rom[2755] = 16'b0011101011110111;
    rom[2756] = 16'b0011101011110111;
    rom[2757] = 16'b0011101011111000;
    rom[2758] = 16'b0011101011111000;
    rom[2759] = 16'b0011101011111001;
    rom[2760] = 16'b0011101011111001;
    rom[2761] = 16'b0011101011111001;
    rom[2762] = 16'b0011101011111010;
    rom[2763] = 16'b0011101011111010;
    rom[2764] = 16'b0011101011111011;
    rom[2765] = 16'b0011101011111011;
    rom[2766] = 16'b0011101011111011;
    rom[2767] = 16'b0011101011111100;
    rom[2768] = 16'b0011101011111100;
    rom[2769] = 16'b0011101011111100;
    rom[2770] = 16'b0011101011111101;
    rom[2771] = 16'b0011101011111101;
    rom[2772] = 16'b0011101011111110;
    rom[2773] = 16'b0011101011111110;
    rom[2774] = 16'b0011101011111110;
    rom[2775] = 16'b0011101011111111;
    rom[2776] = 16'b0011101011111111;
    rom[2777] = 16'b0011101100000000;
    rom[2778] = 16'b0011101100000000;
    rom[2779] = 16'b0011101100000000;
    rom[2780] = 16'b0011101100000001;
    rom[2781] = 16'b0011101100000001;
    rom[2782] = 16'b0011101100000001;
    rom[2783] = 16'b0011101100000010;
    rom[2784] = 16'b0011101100000010;
    rom[2785] = 16'b0011101100000011;
    rom[2786] = 16'b0011101100000011;
    rom[2787] = 16'b0011101100000011;
    rom[2788] = 16'b0011101100000100;
    rom[2789] = 16'b0011101100000100;
    rom[2790] = 16'b0011101100000100;
    rom[2791] = 16'b0011101100000101;
    rom[2792] = 16'b0011101100000101;
    rom[2793] = 16'b0011101100000110;
    rom[2794] = 16'b0011101100000110;
    rom[2795] = 16'b0011101100000110;
    rom[2796] = 16'b0011101100000111;
    rom[2797] = 16'b0011101100000111;
    rom[2798] = 16'b0011101100000111;
    rom[2799] = 16'b0011101100001000;
    rom[2800] = 16'b0011101100001000;
    rom[2801] = 16'b0011101100001001;
    rom[2802] = 16'b0011101100001001;
    rom[2803] = 16'b0011101100001001;
    rom[2804] = 16'b0011101100001010;
    rom[2805] = 16'b0011101100001010;
    rom[2806] = 16'b0011101100001010;
    rom[2807] = 16'b0011101100001011;
    rom[2808] = 16'b0011101100001011;
    rom[2809] = 16'b0011101100001100;
    rom[2810] = 16'b0011101100001100;
    rom[2811] = 16'b0011101100001100;
    rom[2812] = 16'b0011101100001101;
    rom[2813] = 16'b0011101100001101;
    rom[2814] = 16'b0011101100001101;
    rom[2815] = 16'b0011101100001110;
    rom[2816] = 16'b0011101100001110;
    rom[2817] = 16'b0011101100001111;
    rom[2818] = 16'b0011101100001111;
    rom[2819] = 16'b0011101100001111;
    rom[2820] = 16'b0011101100010000;
    rom[2821] = 16'b0011101100010000;
    rom[2822] = 16'b0011101100010000;
    rom[2823] = 16'b0011101100010001;
    rom[2824] = 16'b0011101100010001;
    rom[2825] = 16'b0011101100010001;
    rom[2826] = 16'b0011101100010010;
    rom[2827] = 16'b0011101100010010;
    rom[2828] = 16'b0011101100010011;
    rom[2829] = 16'b0011101100010011;
    rom[2830] = 16'b0011101100010011;
    rom[2831] = 16'b0011101100010100;
    rom[2832] = 16'b0011101100010100;
    rom[2833] = 16'b0011101100010100;
    rom[2834] = 16'b0011101100010101;
    rom[2835] = 16'b0011101100010101;
    rom[2836] = 16'b0011101100010110;
    rom[2837] = 16'b0011101100010110;
    rom[2838] = 16'b0011101100010110;
    rom[2839] = 16'b0011101100010111;
    rom[2840] = 16'b0011101100010111;
    rom[2841] = 16'b0011101100010111;
    rom[2842] = 16'b0011101100011000;
    rom[2843] = 16'b0011101100011000;
    rom[2844] = 16'b0011101100011000;
    rom[2845] = 16'b0011101100011001;
    rom[2846] = 16'b0011101100011001;
    rom[2847] = 16'b0011101100011010;
    rom[2848] = 16'b0011101100011010;
    rom[2849] = 16'b0011101100011010;
    rom[2850] = 16'b0011101100011011;
    rom[2851] = 16'b0011101100011011;
    rom[2852] = 16'b0011101100011011;
    rom[2853] = 16'b0011101100011100;
    rom[2854] = 16'b0011101100011100;
    rom[2855] = 16'b0011101100011100;
    rom[2856] = 16'b0011101100011101;
    rom[2857] = 16'b0011101100011101;
    rom[2858] = 16'b0011101100011101;
    rom[2859] = 16'b0011101100011110;
    rom[2860] = 16'b0011101100011110;
    rom[2861] = 16'b0011101100011111;
    rom[2862] = 16'b0011101100011111;
    rom[2863] = 16'b0011101100011111;
    rom[2864] = 16'b0011101100100000;
    rom[2865] = 16'b0011101100100000;
    rom[2866] = 16'b0011101100100000;
    rom[2867] = 16'b0011101100100001;
    rom[2868] = 16'b0011101100100001;
    rom[2869] = 16'b0011101100100001;
    rom[2870] = 16'b0011101100100010;
    rom[2871] = 16'b0011101100100010;
    rom[2872] = 16'b0011101100100010;
    rom[2873] = 16'b0011101100100011;
    rom[2874] = 16'b0011101100100011;
    rom[2875] = 16'b0011101100100100;
    rom[2876] = 16'b0011101100100100;
    rom[2877] = 16'b0011101100100100;
    rom[2878] = 16'b0011101100100101;
    rom[2879] = 16'b0011101100100101;
    rom[2880] = 16'b0011101100100101;
    rom[2881] = 16'b0011101100100110;
    rom[2882] = 16'b0011101100100110;
    rom[2883] = 16'b0011101100100110;
    rom[2884] = 16'b0011101100100111;
    rom[2885] = 16'b0011101100100111;
    rom[2886] = 16'b0011101100100111;
    rom[2887] = 16'b0011101100101000;
    rom[2888] = 16'b0011101100101000;
    rom[2889] = 16'b0011101100101000;
    rom[2890] = 16'b0011101100101001;
    rom[2891] = 16'b0011101100101001;
    rom[2892] = 16'b0011101100101010;
    rom[2893] = 16'b0011101100101010;
    rom[2894] = 16'b0011101100101010;
    rom[2895] = 16'b0011101100101011;
    rom[2896] = 16'b0011101100101011;
    rom[2897] = 16'b0011101100101011;
    rom[2898] = 16'b0011101100101100;
    rom[2899] = 16'b0011101100101100;
    rom[2900] = 16'b0011101100101100;
    rom[2901] = 16'b0011101100101101;
    rom[2902] = 16'b0011101100101101;
    rom[2903] = 16'b0011101100101101;
    rom[2904] = 16'b0011101100101110;
    rom[2905] = 16'b0011101100101110;
    rom[2906] = 16'b0011101100101110;
    rom[2907] = 16'b0011101100101111;
    rom[2908] = 16'b0011101100101111;
    rom[2909] = 16'b0011101100101111;
    rom[2910] = 16'b0011101100110000;
    rom[2911] = 16'b0011101100110000;
    rom[2912] = 16'b0011101100110000;
    rom[2913] = 16'b0011101100110001;
    rom[2914] = 16'b0011101100110001;
    rom[2915] = 16'b0011101100110010;
    rom[2916] = 16'b0011101100110010;
    rom[2917] = 16'b0011101100110010;
    rom[2918] = 16'b0011101100110011;
    rom[2919] = 16'b0011101100110011;
    rom[2920] = 16'b0011101100110011;
    rom[2921] = 16'b0011101100110100;
    rom[2922] = 16'b0011101100110100;
    rom[2923] = 16'b0011101100110100;
    rom[2924] = 16'b0011101100110101;
    rom[2925] = 16'b0011101100110101;
    rom[2926] = 16'b0011101100110101;
    rom[2927] = 16'b0011101100110110;
    rom[2928] = 16'b0011101100110110;
    rom[2929] = 16'b0011101100110110;
    rom[2930] = 16'b0011101100110111;
    rom[2931] = 16'b0011101100110111;
    rom[2932] = 16'b0011101100110111;
    rom[2933] = 16'b0011101100111000;
    rom[2934] = 16'b0011101100111000;
    rom[2935] = 16'b0011101100111000;
    rom[2936] = 16'b0011101100111001;
    rom[2937] = 16'b0011101100111001;
    rom[2938] = 16'b0011101100111001;
    rom[2939] = 16'b0011101100111010;
    rom[2940] = 16'b0011101100111010;
    rom[2941] = 16'b0011101100111010;
    rom[2942] = 16'b0011101100111011;
    rom[2943] = 16'b0011101100111011;
    rom[2944] = 16'b0011101100111011;
    rom[2945] = 16'b0011101100111100;
    rom[2946] = 16'b0011101100111100;
    rom[2947] = 16'b0011101100111100;
    rom[2948] = 16'b0011101100111101;
    rom[2949] = 16'b0011101100111101;
    rom[2950] = 16'b0011101100111101;
    rom[2951] = 16'b0011101100111110;
    rom[2952] = 16'b0011101100111110;
    rom[2953] = 16'b0011101100111110;
    rom[2954] = 16'b0011101100111111;
    rom[2955] = 16'b0011101100111111;
    rom[2956] = 16'b0011101100111111;
    rom[2957] = 16'b0011101101000000;
    rom[2958] = 16'b0011101101000000;
    rom[2959] = 16'b0011101101000000;
    rom[2960] = 16'b0011101101000001;
    rom[2961] = 16'b0011101101000001;
    rom[2962] = 16'b0011101101000001;
    rom[2963] = 16'b0011101101000010;
    rom[2964] = 16'b0011101101000010;
    rom[2965] = 16'b0011101101000010;
    rom[2966] = 16'b0011101101000011;
    rom[2967] = 16'b0011101101000011;
    rom[2968] = 16'b0011101101000011;
    rom[2969] = 16'b0011101101000100;
    rom[2970] = 16'b0011101101000100;
    rom[2971] = 16'b0011101101000100;
    rom[2972] = 16'b0011101101000101;
    rom[2973] = 16'b0011101101000101;
    rom[2974] = 16'b0011101101000101;
    rom[2975] = 16'b0011101101000110;
    rom[2976] = 16'b0011101101000110;
    rom[2977] = 16'b0011101101000110;
    rom[2978] = 16'b0011101101000111;
    rom[2979] = 16'b0011101101000111;
    rom[2980] = 16'b0011101101000111;
    rom[2981] = 16'b0011101101001000;
    rom[2982] = 16'b0011101101001000;
    rom[2983] = 16'b0011101101001000;
    rom[2984] = 16'b0011101101001001;
    rom[2985] = 16'b0011101101001001;
    rom[2986] = 16'b0011101101001001;
    rom[2987] = 16'b0011101101001010;
    rom[2988] = 16'b0011101101001010;
    rom[2989] = 16'b0011101101001010;
    rom[2990] = 16'b0011101101001011;
    rom[2991] = 16'b0011101101001011;
    rom[2992] = 16'b0011101101001011;
    rom[2993] = 16'b0011101101001011;
    rom[2994] = 16'b0011101101001100;
    rom[2995] = 16'b0011101101001100;
    rom[2996] = 16'b0011101101001100;
    rom[2997] = 16'b0011101101001101;
    rom[2998] = 16'b0011101101001101;
    rom[2999] = 16'b0011101101001101;
    rom[3000] = 16'b0011101101001110;
    rom[3001] = 16'b0011101101001110;
    rom[3002] = 16'b0011101101001110;
    rom[3003] = 16'b0011101101001111;
    rom[3004] = 16'b0011101101001111;
    rom[3005] = 16'b0011101101001111;
    rom[3006] = 16'b0011101101010000;
    rom[3007] = 16'b0011101101010000;
    rom[3008] = 16'b0011101101010000;
    rom[3009] = 16'b0011101101010001;
    rom[3010] = 16'b0011101101010001;
    rom[3011] = 16'b0011101101010001;
    rom[3012] = 16'b0011101101010010;
    rom[3013] = 16'b0011101101010010;
    rom[3014] = 16'b0011101101010010;
    rom[3015] = 16'b0011101101010011;
    rom[3016] = 16'b0011101101010011;
    rom[3017] = 16'b0011101101010011;
    rom[3018] = 16'b0011101101010011;
    rom[3019] = 16'b0011101101010100;
    rom[3020] = 16'b0011101101010100;
    rom[3021] = 16'b0011101101010100;
    rom[3022] = 16'b0011101101010101;
    rom[3023] = 16'b0011101101010101;
    rom[3024] = 16'b0011101101010101;
    rom[3025] = 16'b0011101101010110;
    rom[3026] = 16'b0011101101010110;
    rom[3027] = 16'b0011101101010110;
    rom[3028] = 16'b0011101101010111;
    rom[3029] = 16'b0011101101010111;
    rom[3030] = 16'b0011101101010111;
    rom[3031] = 16'b0011101101011000;
    rom[3032] = 16'b0011101101011000;
    rom[3033] = 16'b0011101101011000;
    rom[3034] = 16'b0011101101011000;
    rom[3035] = 16'b0011101101011001;
    rom[3036] = 16'b0011101101011001;
    rom[3037] = 16'b0011101101011001;
    rom[3038] = 16'b0011101101011010;
    rom[3039] = 16'b0011101101011010;
    rom[3040] = 16'b0011101101011010;
    rom[3041] = 16'b0011101101011011;
    rom[3042] = 16'b0011101101011011;
    rom[3043] = 16'b0011101101011011;
    rom[3044] = 16'b0011101101011100;
    rom[3045] = 16'b0011101101011100;
    rom[3046] = 16'b0011101101011100;
    rom[3047] = 16'b0011101101011101;
    rom[3048] = 16'b0011101101011101;
    rom[3049] = 16'b0011101101011101;
    rom[3050] = 16'b0011101101011101;
    rom[3051] = 16'b0011101101011110;
    rom[3052] = 16'b0011101101011110;
    rom[3053] = 16'b0011101101011110;
    rom[3054] = 16'b0011101101011111;
    rom[3055] = 16'b0011101101011111;
    rom[3056] = 16'b0011101101011111;
    rom[3057] = 16'b0011101101100000;
    rom[3058] = 16'b0011101101100000;
    rom[3059] = 16'b0011101101100000;
    rom[3060] = 16'b0011101101100000;
    rom[3061] = 16'b0011101101100001;
    rom[3062] = 16'b0011101101100001;
    rom[3063] = 16'b0011101101100001;
    rom[3064] = 16'b0011101101100010;
    rom[3065] = 16'b0011101101100010;
    rom[3066] = 16'b0011101101100010;
    rom[3067] = 16'b0011101101100011;
    rom[3068] = 16'b0011101101100011;
    rom[3069] = 16'b0011101101100011;
    rom[3070] = 16'b0011101101100100;
    rom[3071] = 16'b0011101101100100;
    rom[3072] = 16'b0011101101100100;
    rom[3073] = 16'b0011101101100100;
    rom[3074] = 16'b0011101101100101;
    rom[3075] = 16'b0011101101100101;
    rom[3076] = 16'b0011101101100101;
    rom[3077] = 16'b0011101101100110;
    rom[3078] = 16'b0011101101100110;
    rom[3079] = 16'b0011101101100110;
    rom[3080] = 16'b0011101101100111;
    rom[3081] = 16'b0011101101100111;
    rom[3082] = 16'b0011101101100111;
    rom[3083] = 16'b0011101101100111;
    rom[3084] = 16'b0011101101101000;
    rom[3085] = 16'b0011101101101000;
    rom[3086] = 16'b0011101101101000;
    rom[3087] = 16'b0011101101101001;
    rom[3088] = 16'b0011101101101001;
    rom[3089] = 16'b0011101101101001;
    rom[3090] = 16'b0011101101101001;
    rom[3091] = 16'b0011101101101010;
    rom[3092] = 16'b0011101101101010;
    rom[3093] = 16'b0011101101101010;
    rom[3094] = 16'b0011101101101011;
    rom[3095] = 16'b0011101101101011;
    rom[3096] = 16'b0011101101101011;
    rom[3097] = 16'b0011101101101100;
    rom[3098] = 16'b0011101101101100;
    rom[3099] = 16'b0011101101101100;
    rom[3100] = 16'b0011101101101100;
    rom[3101] = 16'b0011101101101101;
    rom[3102] = 16'b0011101101101101;
    rom[3103] = 16'b0011101101101101;
    rom[3104] = 16'b0011101101101110;
    rom[3105] = 16'b0011101101101110;
    rom[3106] = 16'b0011101101101110;
    rom[3107] = 16'b0011101101101110;
    rom[3108] = 16'b0011101101101111;
    rom[3109] = 16'b0011101101101111;
    rom[3110] = 16'b0011101101101111;
    rom[3111] = 16'b0011101101110000;
    rom[3112] = 16'b0011101101110000;
    rom[3113] = 16'b0011101101110000;
    rom[3114] = 16'b0011101101110000;
    rom[3115] = 16'b0011101101110001;
    rom[3116] = 16'b0011101101110001;
    rom[3117] = 16'b0011101101110001;
    rom[3118] = 16'b0011101101110010;
    rom[3119] = 16'b0011101101110010;
    rom[3120] = 16'b0011101101110010;
    rom[3121] = 16'b0011101101110010;
    rom[3122] = 16'b0011101101110011;
    rom[3123] = 16'b0011101101110011;
    rom[3124] = 16'b0011101101110011;
    rom[3125] = 16'b0011101101110100;
    rom[3126] = 16'b0011101101110100;
    rom[3127] = 16'b0011101101110100;
    rom[3128] = 16'b0011101101110100;
    rom[3129] = 16'b0011101101110101;
    rom[3130] = 16'b0011101101110101;
    rom[3131] = 16'b0011101101110101;
    rom[3132] = 16'b0011101101110110;
    rom[3133] = 16'b0011101101110110;
    rom[3134] = 16'b0011101101110110;
    rom[3135] = 16'b0011101101110110;
    rom[3136] = 16'b0011101101110111;
    rom[3137] = 16'b0011101101110111;
    rom[3138] = 16'b0011101101110111;
    rom[3139] = 16'b0011101101111000;
    rom[3140] = 16'b0011101101111000;
    rom[3141] = 16'b0011101101111000;
    rom[3142] = 16'b0011101101111000;
    rom[3143] = 16'b0011101101111001;
    rom[3144] = 16'b0011101101111001;
    rom[3145] = 16'b0011101101111001;
    rom[3146] = 16'b0011101101111010;
    rom[3147] = 16'b0011101101111010;
    rom[3148] = 16'b0011101101111010;
    rom[3149] = 16'b0011101101111010;
    rom[3150] = 16'b0011101101111011;
    rom[3151] = 16'b0011101101111011;
    rom[3152] = 16'b0011101101111011;
    rom[3153] = 16'b0011101101111100;
    rom[3154] = 16'b0011101101111100;
    rom[3155] = 16'b0011101101111100;
    rom[3156] = 16'b0011101101111100;
    rom[3157] = 16'b0011101101111101;
    rom[3158] = 16'b0011101101111101;
    rom[3159] = 16'b0011101101111101;
    rom[3160] = 16'b0011101101111101;
    rom[3161] = 16'b0011101101111110;
    rom[3162] = 16'b0011101101111110;
    rom[3163] = 16'b0011101101111110;
    rom[3164] = 16'b0011101101111111;
    rom[3165] = 16'b0011101101111111;
    rom[3166] = 16'b0011101101111111;
    rom[3167] = 16'b0011101101111111;
    rom[3168] = 16'b0011101110000000;
    rom[3169] = 16'b0011101110000000;
    rom[3170] = 16'b0011101110000000;
    rom[3171] = 16'b0011101110000000;
    rom[3172] = 16'b0011101110000001;
    rom[3173] = 16'b0011101110000001;
    rom[3174] = 16'b0011101110000001;
    rom[3175] = 16'b0011101110000010;
    rom[3176] = 16'b0011101110000010;
    rom[3177] = 16'b0011101110000010;
    rom[3178] = 16'b0011101110000010;
    rom[3179] = 16'b0011101110000011;
    rom[3180] = 16'b0011101110000011;
    rom[3181] = 16'b0011101110000011;
    rom[3182] = 16'b0011101110000011;
    rom[3183] = 16'b0011101110000100;
    rom[3184] = 16'b0011101110000100;
    rom[3185] = 16'b0011101110000100;
    rom[3186] = 16'b0011101110000101;
    rom[3187] = 16'b0011101110000101;
    rom[3188] = 16'b0011101110000101;
    rom[3189] = 16'b0011101110000101;
    rom[3190] = 16'b0011101110000110;
    rom[3191] = 16'b0011101110000110;
    rom[3192] = 16'b0011101110000110;
    rom[3193] = 16'b0011101110000110;
    rom[3194] = 16'b0011101110000111;
    rom[3195] = 16'b0011101110000111;
    rom[3196] = 16'b0011101110000111;
    rom[3197] = 16'b0011101110000111;
    rom[3198] = 16'b0011101110001000;
    rom[3199] = 16'b0011101110001000;
    rom[3200] = 16'b0011101110001000;
    rom[3201] = 16'b0011101110001001;
    rom[3202] = 16'b0011101110001001;
    rom[3203] = 16'b0011101110001001;
    rom[3204] = 16'b0011101110001001;
    rom[3205] = 16'b0011101110001010;
    rom[3206] = 16'b0011101110001010;
    rom[3207] = 16'b0011101110001010;
    rom[3208] = 16'b0011101110001010;
    rom[3209] = 16'b0011101110001011;
    rom[3210] = 16'b0011101110001011;
    rom[3211] = 16'b0011101110001011;
    rom[3212] = 16'b0011101110001011;
    rom[3213] = 16'b0011101110001100;
    rom[3214] = 16'b0011101110001100;
    rom[3215] = 16'b0011101110001100;
    rom[3216] = 16'b0011101110001100;
    rom[3217] = 16'b0011101110001101;
    rom[3218] = 16'b0011101110001101;
    rom[3219] = 16'b0011101110001101;
    rom[3220] = 16'b0011101110001110;
    rom[3221] = 16'b0011101110001110;
    rom[3222] = 16'b0011101110001110;
    rom[3223] = 16'b0011101110001110;
    rom[3224] = 16'b0011101110001111;
    rom[3225] = 16'b0011101110001111;
    rom[3226] = 16'b0011101110001111;
    rom[3227] = 16'b0011101110001111;
    rom[3228] = 16'b0011101110010000;
    rom[3229] = 16'b0011101110010000;
    rom[3230] = 16'b0011101110010000;
    rom[3231] = 16'b0011101110010000;
    rom[3232] = 16'b0011101110010001;
    rom[3233] = 16'b0011101110010001;
    rom[3234] = 16'b0011101110010001;
    rom[3235] = 16'b0011101110010001;
    rom[3236] = 16'b0011101110010010;
    rom[3237] = 16'b0011101110010010;
    rom[3238] = 16'b0011101110010010;
    rom[3239] = 16'b0011101110010010;
    rom[3240] = 16'b0011101110010011;
    rom[3241] = 16'b0011101110010011;
    rom[3242] = 16'b0011101110010011;
    rom[3243] = 16'b0011101110010011;
    rom[3244] = 16'b0011101110010100;
    rom[3245] = 16'b0011101110010100;
    rom[3246] = 16'b0011101110010100;
    rom[3247] = 16'b0011101110010100;
    rom[3248] = 16'b0011101110010101;
    rom[3249] = 16'b0011101110010101;
    rom[3250] = 16'b0011101110010101;
    rom[3251] = 16'b0011101110010101;
    rom[3252] = 16'b0011101110010110;
    rom[3253] = 16'b0011101110010110;
    rom[3254] = 16'b0011101110010110;
    rom[3255] = 16'b0011101110010110;
    rom[3256] = 16'b0011101110010111;
    rom[3257] = 16'b0011101110010111;
    rom[3258] = 16'b0011101110010111;
    rom[3259] = 16'b0011101110010111;
    rom[3260] = 16'b0011101110011000;
    rom[3261] = 16'b0011101110011000;
    rom[3262] = 16'b0011101110011000;
    rom[3263] = 16'b0011101110011000;
    rom[3264] = 16'b0011101110011001;
    rom[3265] = 16'b0011101110011001;
    rom[3266] = 16'b0011101110011001;
    rom[3267] = 16'b0011101110011001;
    rom[3268] = 16'b0011101110011010;
    rom[3269] = 16'b0011101110011010;
    rom[3270] = 16'b0011101110011010;
    rom[3271] = 16'b0011101110011010;
    rom[3272] = 16'b0011101110011011;
    rom[3273] = 16'b0011101110011011;
    rom[3274] = 16'b0011101110011011;
    rom[3275] = 16'b0011101110011011;
    rom[3276] = 16'b0011101110011100;
    rom[3277] = 16'b0011101110011100;
    rom[3278] = 16'b0011101110011100;
    rom[3279] = 16'b0011101110011100;
    rom[3280] = 16'b0011101110011101;
    rom[3281] = 16'b0011101110011101;
    rom[3282] = 16'b0011101110011101;
    rom[3283] = 16'b0011101110011101;
    rom[3284] = 16'b0011101110011110;
    rom[3285] = 16'b0011101110011110;
    rom[3286] = 16'b0011101110011110;
    rom[3287] = 16'b0011101110011110;
    rom[3288] = 16'b0011101110011110;
    rom[3289] = 16'b0011101110011111;
    rom[3290] = 16'b0011101110011111;
    rom[3291] = 16'b0011101110011111;
    rom[3292] = 16'b0011101110011111;
    rom[3293] = 16'b0011101110100000;
    rom[3294] = 16'b0011101110100000;
    rom[3295] = 16'b0011101110100000;
    rom[3296] = 16'b0011101110100000;
    rom[3297] = 16'b0011101110100001;
    rom[3298] = 16'b0011101110100001;
    rom[3299] = 16'b0011101110100001;
    rom[3300] = 16'b0011101110100001;
    rom[3301] = 16'b0011101110100010;
    rom[3302] = 16'b0011101110100010;
    rom[3303] = 16'b0011101110100010;
    rom[3304] = 16'b0011101110100010;
    rom[3305] = 16'b0011101110100010;
    rom[3306] = 16'b0011101110100011;
    rom[3307] = 16'b0011101110100011;
    rom[3308] = 16'b0011101110100011;
    rom[3309] = 16'b0011101110100011;
    rom[3310] = 16'b0011101110100100;
    rom[3311] = 16'b0011101110100100;
    rom[3312] = 16'b0011101110100100;
    rom[3313] = 16'b0011101110100100;
    rom[3314] = 16'b0011101110100101;
    rom[3315] = 16'b0011101110100101;
    rom[3316] = 16'b0011101110100101;
    rom[3317] = 16'b0011101110100101;
    rom[3318] = 16'b0011101110100110;
    rom[3319] = 16'b0011101110100110;
    rom[3320] = 16'b0011101110100110;
    rom[3321] = 16'b0011101110100110;
    rom[3322] = 16'b0011101110100110;
    rom[3323] = 16'b0011101110100111;
    rom[3324] = 16'b0011101110100111;
    rom[3325] = 16'b0011101110100111;
    rom[3326] = 16'b0011101110100111;
    rom[3327] = 16'b0011101110101000;
    rom[3328] = 16'b0011101110101000;
    rom[3329] = 16'b0011101110101000;
    rom[3330] = 16'b0011101110101000;
    rom[3331] = 16'b0011101110101000;
    rom[3332] = 16'b0011101110101001;
    rom[3333] = 16'b0011101110101001;
    rom[3334] = 16'b0011101110101001;
    rom[3335] = 16'b0011101110101001;
    rom[3336] = 16'b0011101110101010;
    rom[3337] = 16'b0011101110101010;
    rom[3338] = 16'b0011101110101010;
    rom[3339] = 16'b0011101110101010;
    rom[3340] = 16'b0011101110101011;
    rom[3341] = 16'b0011101110101011;
    rom[3342] = 16'b0011101110101011;
    rom[3343] = 16'b0011101110101011;
    rom[3344] = 16'b0011101110101011;
    rom[3345] = 16'b0011101110101100;
    rom[3346] = 16'b0011101110101100;
    rom[3347] = 16'b0011101110101100;
    rom[3348] = 16'b0011101110101100;
    rom[3349] = 16'b0011101110101101;
    rom[3350] = 16'b0011101110101101;
    rom[3351] = 16'b0011101110101101;
    rom[3352] = 16'b0011101110101101;
    rom[3353] = 16'b0011101110101101;
    rom[3354] = 16'b0011101110101110;
    rom[3355] = 16'b0011101110101110;
    rom[3356] = 16'b0011101110101110;
    rom[3357] = 16'b0011101110101110;
    rom[3358] = 16'b0011101110101111;
    rom[3359] = 16'b0011101110101111;
    rom[3360] = 16'b0011101110101111;
    rom[3361] = 16'b0011101110101111;
    rom[3362] = 16'b0011101110101111;
    rom[3363] = 16'b0011101110110000;
    rom[3364] = 16'b0011101110110000;
    rom[3365] = 16'b0011101110110000;
    rom[3366] = 16'b0011101110110000;
    rom[3367] = 16'b0011101110110000;
    rom[3368] = 16'b0011101110110001;
    rom[3369] = 16'b0011101110110001;
    rom[3370] = 16'b0011101110110001;
    rom[3371] = 16'b0011101110110001;
    rom[3372] = 16'b0011101110110010;
    rom[3373] = 16'b0011101110110010;
    rom[3374] = 16'b0011101110110010;
    rom[3375] = 16'b0011101110110010;
    rom[3376] = 16'b0011101110110010;
    rom[3377] = 16'b0011101110110011;
    rom[3378] = 16'b0011101110110011;
    rom[3379] = 16'b0011101110110011;
    rom[3380] = 16'b0011101110110011;
    rom[3381] = 16'b0011101110110011;
    rom[3382] = 16'b0011101110110100;
    rom[3383] = 16'b0011101110110100;
    rom[3384] = 16'b0011101110110100;
    rom[3385] = 16'b0011101110110100;
    rom[3386] = 16'b0011101110110101;
    rom[3387] = 16'b0011101110110101;
    rom[3388] = 16'b0011101110110101;
    rom[3389] = 16'b0011101110110101;
    rom[3390] = 16'b0011101110110101;
    rom[3391] = 16'b0011101110110110;
    rom[3392] = 16'b0011101110110110;
    rom[3393] = 16'b0011101110110110;
    rom[3394] = 16'b0011101110110110;
    rom[3395] = 16'b0011101110110110;
    rom[3396] = 16'b0011101110110111;
    rom[3397] = 16'b0011101110110111;
    rom[3398] = 16'b0011101110110111;
    rom[3399] = 16'b0011101110110111;
    rom[3400] = 16'b0011101110110111;
    rom[3401] = 16'b0011101110111000;
    rom[3402] = 16'b0011101110111000;
    rom[3403] = 16'b0011101110111000;
    rom[3404] = 16'b0011101110111000;
    rom[3405] = 16'b0011101110111001;
    rom[3406] = 16'b0011101110111001;
    rom[3407] = 16'b0011101110111001;
    rom[3408] = 16'b0011101110111001;
    rom[3409] = 16'b0011101110111001;
    rom[3410] = 16'b0011101110111010;
    rom[3411] = 16'b0011101110111010;
    rom[3412] = 16'b0011101110111010;
    rom[3413] = 16'b0011101110111010;
    rom[3414] = 16'b0011101110111010;
    rom[3415] = 16'b0011101110111011;
    rom[3416] = 16'b0011101110111011;
    rom[3417] = 16'b0011101110111011;
    rom[3418] = 16'b0011101110111011;
    rom[3419] = 16'b0011101110111011;
    rom[3420] = 16'b0011101110111100;
    rom[3421] = 16'b0011101110111100;
    rom[3422] = 16'b0011101110111100;
    rom[3423] = 16'b0011101110111100;
    rom[3424] = 16'b0011101110111100;
    rom[3425] = 16'b0011101110111101;
    rom[3426] = 16'b0011101110111101;
    rom[3427] = 16'b0011101110111101;
    rom[3428] = 16'b0011101110111101;
    rom[3429] = 16'b0011101110111101;
    rom[3430] = 16'b0011101110111110;
    rom[3431] = 16'b0011101110111110;
    rom[3432] = 16'b0011101110111110;
    rom[3433] = 16'b0011101110111110;
    rom[3434] = 16'b0011101110111110;
    rom[3435] = 16'b0011101110111111;
    rom[3436] = 16'b0011101110111111;
    rom[3437] = 16'b0011101110111111;
    rom[3438] = 16'b0011101110111111;
    rom[3439] = 16'b0011101110111111;
    rom[3440] = 16'b0011101111000000;
    rom[3441] = 16'b0011101111000000;
    rom[3442] = 16'b0011101111000000;
    rom[3443] = 16'b0011101111000000;
    rom[3444] = 16'b0011101111000000;
    rom[3445] = 16'b0011101111000001;
    rom[3446] = 16'b0011101111000001;
    rom[3447] = 16'b0011101111000001;
    rom[3448] = 16'b0011101111000001;
    rom[3449] = 16'b0011101111000001;
    rom[3450] = 16'b0011101111000001;
    rom[3451] = 16'b0011101111000010;
    rom[3452] = 16'b0011101111000010;
    rom[3453] = 16'b0011101111000010;
    rom[3454] = 16'b0011101111000010;
    rom[3455] = 16'b0011101111000010;
    rom[3456] = 16'b0011101111000011;
    rom[3457] = 16'b0011101111000011;
    rom[3458] = 16'b0011101111000011;
    rom[3459] = 16'b0011101111000011;
    rom[3460] = 16'b0011101111000011;
    rom[3461] = 16'b0011101111000100;
    rom[3462] = 16'b0011101111000100;
    rom[3463] = 16'b0011101111000100;
    rom[3464] = 16'b0011101111000100;
    rom[3465] = 16'b0011101111000100;
    rom[3466] = 16'b0011101111000101;
    rom[3467] = 16'b0011101111000101;
    rom[3468] = 16'b0011101111000101;
    rom[3469] = 16'b0011101111000101;
    rom[3470] = 16'b0011101111000101;
    rom[3471] = 16'b0011101111000101;
    rom[3472] = 16'b0011101111000110;
    rom[3473] = 16'b0011101111000110;
    rom[3474] = 16'b0011101111000110;
    rom[3475] = 16'b0011101111000110;
    rom[3476] = 16'b0011101111000110;
    rom[3477] = 16'b0011101111000111;
    rom[3478] = 16'b0011101111000111;
    rom[3479] = 16'b0011101111000111;
    rom[3480] = 16'b0011101111000111;
    rom[3481] = 16'b0011101111000111;
    rom[3482] = 16'b0011101111000111;
    rom[3483] = 16'b0011101111001000;
    rom[3484] = 16'b0011101111001000;
    rom[3485] = 16'b0011101111001000;
    rom[3486] = 16'b0011101111001000;
    rom[3487] = 16'b0011101111001000;
    rom[3488] = 16'b0011101111001001;
    rom[3489] = 16'b0011101111001001;
    rom[3490] = 16'b0011101111001001;
    rom[3491] = 16'b0011101111001001;
    rom[3492] = 16'b0011101111001001;
    rom[3493] = 16'b0011101111001001;
    rom[3494] = 16'b0011101111001010;
    rom[3495] = 16'b0011101111001010;
    rom[3496] = 16'b0011101111001010;
    rom[3497] = 16'b0011101111001010;
    rom[3498] = 16'b0011101111001010;
    rom[3499] = 16'b0011101111001011;
    rom[3500] = 16'b0011101111001011;
    rom[3501] = 16'b0011101111001011;
    rom[3502] = 16'b0011101111001011;
    rom[3503] = 16'b0011101111001011;
    rom[3504] = 16'b0011101111001011;
    rom[3505] = 16'b0011101111001100;
    rom[3506] = 16'b0011101111001100;
    rom[3507] = 16'b0011101111001100;
    rom[3508] = 16'b0011101111001100;
    rom[3509] = 16'b0011101111001100;
    rom[3510] = 16'b0011101111001101;
    rom[3511] = 16'b0011101111001101;
    rom[3512] = 16'b0011101111001101;
    rom[3513] = 16'b0011101111001101;
    rom[3514] = 16'b0011101111001101;
    rom[3515] = 16'b0011101111001101;
    rom[3516] = 16'b0011101111001110;
    rom[3517] = 16'b0011101111001110;
    rom[3518] = 16'b0011101111001110;
    rom[3519] = 16'b0011101111001110;
    rom[3520] = 16'b0011101111001110;
    rom[3521] = 16'b0011101111001110;
    rom[3522] = 16'b0011101111001111;
    rom[3523] = 16'b0011101111001111;
    rom[3524] = 16'b0011101111001111;
    rom[3525] = 16'b0011101111001111;
    rom[3526] = 16'b0011101111001111;
    rom[3527] = 16'b0011101111001111;
    rom[3528] = 16'b0011101111010000;
    rom[3529] = 16'b0011101111010000;
    rom[3530] = 16'b0011101111010000;
    rom[3531] = 16'b0011101111010000;
    rom[3532] = 16'b0011101111010000;
    rom[3533] = 16'b0011101111010000;
    rom[3534] = 16'b0011101111010001;
    rom[3535] = 16'b0011101111010001;
    rom[3536] = 16'b0011101111010001;
    rom[3537] = 16'b0011101111010001;
    rom[3538] = 16'b0011101111010001;
    rom[3539] = 16'b0011101111010001;
    rom[3540] = 16'b0011101111010010;
    rom[3541] = 16'b0011101111010010;
    rom[3542] = 16'b0011101111010010;
    rom[3543] = 16'b0011101111010010;
    rom[3544] = 16'b0011101111010010;
    rom[3545] = 16'b0011101111010010;
    rom[3546] = 16'b0011101111010011;
    rom[3547] = 16'b0011101111010011;
    rom[3548] = 16'b0011101111010011;
    rom[3549] = 16'b0011101111010011;
    rom[3550] = 16'b0011101111010011;
    rom[3551] = 16'b0011101111010011;
    rom[3552] = 16'b0011101111010100;
    rom[3553] = 16'b0011101111010100;
    rom[3554] = 16'b0011101111010100;
    rom[3555] = 16'b0011101111010100;
    rom[3556] = 16'b0011101111010100;
    rom[3557] = 16'b0011101111010100;
    rom[3558] = 16'b0011101111010101;
    rom[3559] = 16'b0011101111010101;
    rom[3560] = 16'b0011101111010101;
    rom[3561] = 16'b0011101111010101;
    rom[3562] = 16'b0011101111010101;
    rom[3563] = 16'b0011101111010101;
    rom[3564] = 16'b0011101111010110;
    rom[3565] = 16'b0011101111010110;
    rom[3566] = 16'b0011101111010110;
    rom[3567] = 16'b0011101111010110;
    rom[3568] = 16'b0011101111010110;
    rom[3569] = 16'b0011101111010110;
    rom[3570] = 16'b0011101111010110;
    rom[3571] = 16'b0011101111010111;
    rom[3572] = 16'b0011101111010111;
    rom[3573] = 16'b0011101111010111;
    rom[3574] = 16'b0011101111010111;
    rom[3575] = 16'b0011101111010111;
    rom[3576] = 16'b0011101111010111;
    rom[3577] = 16'b0011101111011000;
    rom[3578] = 16'b0011101111011000;
    rom[3579] = 16'b0011101111011000;
    rom[3580] = 16'b0011101111011000;
    rom[3581] = 16'b0011101111011000;
    rom[3582] = 16'b0011101111011000;
    rom[3583] = 16'b0011101111011000;
    rom[3584] = 16'b0011101111011001;
    rom[3585] = 16'b0011101111011001;
    rom[3586] = 16'b0011101111011001;
    rom[3587] = 16'b0011101111011001;
    rom[3588] = 16'b0011101111011001;
    rom[3589] = 16'b0011101111011001;
    rom[3590] = 16'b0011101111011010;
    rom[3591] = 16'b0011101111011010;
    rom[3592] = 16'b0011101111011010;
    rom[3593] = 16'b0011101111011010;
    rom[3594] = 16'b0011101111011010;
    rom[3595] = 16'b0011101111011010;
    rom[3596] = 16'b0011101111011010;
    rom[3597] = 16'b0011101111011011;
    rom[3598] = 16'b0011101111011011;
    rom[3599] = 16'b0011101111011011;
    rom[3600] = 16'b0011101111011011;
    rom[3601] = 16'b0011101111011011;
    rom[3602] = 16'b0011101111011011;
    rom[3603] = 16'b0011101111011100;
    rom[3604] = 16'b0011101111011100;
    rom[3605] = 16'b0011101111011100;
    rom[3606] = 16'b0011101111011100;
    rom[3607] = 16'b0011101111011100;
    rom[3608] = 16'b0011101111011100;
    rom[3609] = 16'b0011101111011100;
    rom[3610] = 16'b0011101111011101;
    rom[3611] = 16'b0011101111011101;
    rom[3612] = 16'b0011101111011101;
    rom[3613] = 16'b0011101111011101;
    rom[3614] = 16'b0011101111011101;
    rom[3615] = 16'b0011101111011101;
    rom[3616] = 16'b0011101111011101;
    rom[3617] = 16'b0011101111011110;
    rom[3618] = 16'b0011101111011110;
    rom[3619] = 16'b0011101111011110;
    rom[3620] = 16'b0011101111011110;
    rom[3621] = 16'b0011101111011110;
    rom[3622] = 16'b0011101111011110;
    rom[3623] = 16'b0011101111011110;
    rom[3624] = 16'b0011101111011111;
    rom[3625] = 16'b0011101111011111;
    rom[3626] = 16'b0011101111011111;
    rom[3627] = 16'b0011101111011111;
    rom[3628] = 16'b0011101111011111;
    rom[3629] = 16'b0011101111011111;
    rom[3630] = 16'b0011101111011111;
    rom[3631] = 16'b0011101111100000;
    rom[3632] = 16'b0011101111100000;
    rom[3633] = 16'b0011101111100000;
    rom[3634] = 16'b0011101111100000;
    rom[3635] = 16'b0011101111100000;
    rom[3636] = 16'b0011101111100000;
    rom[3637] = 16'b0011101111100000;
    rom[3638] = 16'b0011101111100000;
    rom[3639] = 16'b0011101111100001;
    rom[3640] = 16'b0011101111100001;
    rom[3641] = 16'b0011101111100001;
    rom[3642] = 16'b0011101111100001;
    rom[3643] = 16'b0011101111100001;
    rom[3644] = 16'b0011101111100001;
    rom[3645] = 16'b0011101111100001;
    rom[3646] = 16'b0011101111100010;
    rom[3647] = 16'b0011101111100010;
    rom[3648] = 16'b0011101111100010;
    rom[3649] = 16'b0011101111100010;
    rom[3650] = 16'b0011101111100010;
    rom[3651] = 16'b0011101111100010;
    rom[3652] = 16'b0011101111100010;
    rom[3653] = 16'b0011101111100011;
    rom[3654] = 16'b0011101111100011;
    rom[3655] = 16'b0011101111100011;
    rom[3656] = 16'b0011101111100011;
    rom[3657] = 16'b0011101111100011;
    rom[3658] = 16'b0011101111100011;
    rom[3659] = 16'b0011101111100011;
    rom[3660] = 16'b0011101111100011;
    rom[3661] = 16'b0011101111100100;
    rom[3662] = 16'b0011101111100100;
    rom[3663] = 16'b0011101111100100;
    rom[3664] = 16'b0011101111100100;
    rom[3665] = 16'b0011101111100100;
    rom[3666] = 16'b0011101111100100;
    rom[3667] = 16'b0011101111100100;
    rom[3668] = 16'b0011101111100100;
    rom[3669] = 16'b0011101111100101;
    rom[3670] = 16'b0011101111100101;
    rom[3671] = 16'b0011101111100101;
    rom[3672] = 16'b0011101111100101;
    rom[3673] = 16'b0011101111100101;
    rom[3674] = 16'b0011101111100101;
    rom[3675] = 16'b0011101111100101;
    rom[3676] = 16'b0011101111100101;
    rom[3677] = 16'b0011101111100110;
    rom[3678] = 16'b0011101111100110;
    rom[3679] = 16'b0011101111100110;
    rom[3680] = 16'b0011101111100110;
    rom[3681] = 16'b0011101111100110;
    rom[3682] = 16'b0011101111100110;
    rom[3683] = 16'b0011101111100110;
    rom[3684] = 16'b0011101111100110;
    rom[3685] = 16'b0011101111100111;
    rom[3686] = 16'b0011101111100111;
    rom[3687] = 16'b0011101111100111;
    rom[3688] = 16'b0011101111100111;
    rom[3689] = 16'b0011101111100111;
    rom[3690] = 16'b0011101111100111;
    rom[3691] = 16'b0011101111100111;
    rom[3692] = 16'b0011101111100111;
    rom[3693] = 16'b0011101111101000;
    rom[3694] = 16'b0011101111101000;
    rom[3695] = 16'b0011101111101000;
    rom[3696] = 16'b0011101111101000;
    rom[3697] = 16'b0011101111101000;
    rom[3698] = 16'b0011101111101000;
    rom[3699] = 16'b0011101111101000;
    rom[3700] = 16'b0011101111101000;
    rom[3701] = 16'b0011101111101001;
    rom[3702] = 16'b0011101111101001;
    rom[3703] = 16'b0011101111101001;
    rom[3704] = 16'b0011101111101001;
    rom[3705] = 16'b0011101111101001;
    rom[3706] = 16'b0011101111101001;
    rom[3707] = 16'b0011101111101001;
    rom[3708] = 16'b0011101111101001;
    rom[3709] = 16'b0011101111101001;
    rom[3710] = 16'b0011101111101010;
    rom[3711] = 16'b0011101111101010;
    rom[3712] = 16'b0011101111101010;
    rom[3713] = 16'b0011101111101010;
    rom[3714] = 16'b0011101111101010;
    rom[3715] = 16'b0011101111101010;
    rom[3716] = 16'b0011101111101010;
    rom[3717] = 16'b0011101111101010;
    rom[3718] = 16'b0011101111101011;
    rom[3719] = 16'b0011101111101011;
    rom[3720] = 16'b0011101111101011;
    rom[3721] = 16'b0011101111101011;
    rom[3722] = 16'b0011101111101011;
    rom[3723] = 16'b0011101111101011;
    rom[3724] = 16'b0011101111101011;
    rom[3725] = 16'b0011101111101011;
    rom[3726] = 16'b0011101111101011;
    rom[3727] = 16'b0011101111101100;
    rom[3728] = 16'b0011101111101100;
    rom[3729] = 16'b0011101111101100;
    rom[3730] = 16'b0011101111101100;
    rom[3731] = 16'b0011101111101100;
    rom[3732] = 16'b0011101111101100;
    rom[3733] = 16'b0011101111101100;
    rom[3734] = 16'b0011101111101100;
    rom[3735] = 16'b0011101111101100;
    rom[3736] = 16'b0011101111101101;
    rom[3737] = 16'b0011101111101101;
    rom[3738] = 16'b0011101111101101;
    rom[3739] = 16'b0011101111101101;
    rom[3740] = 16'b0011101111101101;
    rom[3741] = 16'b0011101111101101;
    rom[3742] = 16'b0011101111101101;
    rom[3743] = 16'b0011101111101101;
    rom[3744] = 16'b0011101111101101;
    rom[3745] = 16'b0011101111101101;
    rom[3746] = 16'b0011101111101110;
    rom[3747] = 16'b0011101111101110;
    rom[3748] = 16'b0011101111101110;
    rom[3749] = 16'b0011101111101110;
    rom[3750] = 16'b0011101111101110;
    rom[3751] = 16'b0011101111101110;
    rom[3752] = 16'b0011101111101110;
    rom[3753] = 16'b0011101111101110;
    rom[3754] = 16'b0011101111101110;
    rom[3755] = 16'b0011101111101111;
    rom[3756] = 16'b0011101111101111;
    rom[3757] = 16'b0011101111101111;
    rom[3758] = 16'b0011101111101111;
    rom[3759] = 16'b0011101111101111;
    rom[3760] = 16'b0011101111101111;
    rom[3761] = 16'b0011101111101111;
    rom[3762] = 16'b0011101111101111;
    rom[3763] = 16'b0011101111101111;
    rom[3764] = 16'b0011101111101111;
    rom[3765] = 16'b0011101111110000;
    rom[3766] = 16'b0011101111110000;
    rom[3767] = 16'b0011101111110000;
    rom[3768] = 16'b0011101111110000;
    rom[3769] = 16'b0011101111110000;
    rom[3770] = 16'b0011101111110000;
    rom[3771] = 16'b0011101111110000;
    rom[3772] = 16'b0011101111110000;
    rom[3773] = 16'b0011101111110000;
    rom[3774] = 16'b0011101111110000;
    rom[3775] = 16'b0011101111110001;
    rom[3776] = 16'b0011101111110001;
    rom[3777] = 16'b0011101111110001;
    rom[3778] = 16'b0011101111110001;
    rom[3779] = 16'b0011101111110001;
    rom[3780] = 16'b0011101111110001;
    rom[3781] = 16'b0011101111110001;
    rom[3782] = 16'b0011101111110001;
    rom[3783] = 16'b0011101111110001;
    rom[3784] = 16'b0011101111110001;
    rom[3785] = 16'b0011101111110001;
    rom[3786] = 16'b0011101111110010;
    rom[3787] = 16'b0011101111110010;
    rom[3788] = 16'b0011101111110010;
    rom[3789] = 16'b0011101111110010;
    rom[3790] = 16'b0011101111110010;
    rom[3791] = 16'b0011101111110010;
    rom[3792] = 16'b0011101111110010;
    rom[3793] = 16'b0011101111110010;
    rom[3794] = 16'b0011101111110010;
    rom[3795] = 16'b0011101111110010;
    rom[3796] = 16'b0011101111110010;
    rom[3797] = 16'b0011101111110011;
    rom[3798] = 16'b0011101111110011;
    rom[3799] = 16'b0011101111110011;
    rom[3800] = 16'b0011101111110011;
    rom[3801] = 16'b0011101111110011;
    rom[3802] = 16'b0011101111110011;
    rom[3803] = 16'b0011101111110011;
    rom[3804] = 16'b0011101111110011;
    rom[3805] = 16'b0011101111110011;
    rom[3806] = 16'b0011101111110011;
    rom[3807] = 16'b0011101111110011;
    rom[3808] = 16'b0011101111110100;
    rom[3809] = 16'b0011101111110100;
    rom[3810] = 16'b0011101111110100;
    rom[3811] = 16'b0011101111110100;
    rom[3812] = 16'b0011101111110100;
    rom[3813] = 16'b0011101111110100;
    rom[3814] = 16'b0011101111110100;
    rom[3815] = 16'b0011101111110100;
    rom[3816] = 16'b0011101111110100;
    rom[3817] = 16'b0011101111110100;
    rom[3818] = 16'b0011101111110100;
    rom[3819] = 16'b0011101111110100;
    rom[3820] = 16'b0011101111110101;
    rom[3821] = 16'b0011101111110101;
    rom[3822] = 16'b0011101111110101;
    rom[3823] = 16'b0011101111110101;
    rom[3824] = 16'b0011101111110101;
    rom[3825] = 16'b0011101111110101;
    rom[3826] = 16'b0011101111110101;
    rom[3827] = 16'b0011101111110101;
    rom[3828] = 16'b0011101111110101;
    rom[3829] = 16'b0011101111110101;
    rom[3830] = 16'b0011101111110101;
    rom[3831] = 16'b0011101111110101;
    rom[3832] = 16'b0011101111110110;
    rom[3833] = 16'b0011101111110110;
    rom[3834] = 16'b0011101111110110;
    rom[3835] = 16'b0011101111110110;
    rom[3836] = 16'b0011101111110110;
    rom[3837] = 16'b0011101111110110;
    rom[3838] = 16'b0011101111110110;
    rom[3839] = 16'b0011101111110110;
    rom[3840] = 16'b0011101111110110;
    rom[3841] = 16'b0011101111110110;
    rom[3842] = 16'b0011101111110110;
    rom[3843] = 16'b0011101111110110;
    rom[3844] = 16'b0011101111110110;
    rom[3845] = 16'b0011101111110111;
    rom[3846] = 16'b0011101111110111;
    rom[3847] = 16'b0011101111110111;
    rom[3848] = 16'b0011101111110111;
    rom[3849] = 16'b0011101111110111;
    rom[3850] = 16'b0011101111110111;
    rom[3851] = 16'b0011101111110111;
    rom[3852] = 16'b0011101111110111;
    rom[3853] = 16'b0011101111110111;
    rom[3854] = 16'b0011101111110111;
    rom[3855] = 16'b0011101111110111;
    rom[3856] = 16'b0011101111110111;
    rom[3857] = 16'b0011101111110111;
    rom[3858] = 16'b0011101111110111;
    rom[3859] = 16'b0011101111111000;
    rom[3860] = 16'b0011101111111000;
    rom[3861] = 16'b0011101111111000;
    rom[3862] = 16'b0011101111111000;
    rom[3863] = 16'b0011101111111000;
    rom[3864] = 16'b0011101111111000;
    rom[3865] = 16'b0011101111111000;
    rom[3866] = 16'b0011101111111000;
    rom[3867] = 16'b0011101111111000;
    rom[3868] = 16'b0011101111111000;
    rom[3869] = 16'b0011101111111000;
    rom[3870] = 16'b0011101111111000;
    rom[3871] = 16'b0011101111111000;
    rom[3872] = 16'b0011101111111000;
    rom[3873] = 16'b0011101111111001;
    rom[3874] = 16'b0011101111111001;
    rom[3875] = 16'b0011101111111001;
    rom[3876] = 16'b0011101111111001;
    rom[3877] = 16'b0011101111111001;
    rom[3878] = 16'b0011101111111001;
    rom[3879] = 16'b0011101111111001;
    rom[3880] = 16'b0011101111111001;
    rom[3881] = 16'b0011101111111001;
    rom[3882] = 16'b0011101111111001;
    rom[3883] = 16'b0011101111111001;
    rom[3884] = 16'b0011101111111001;
    rom[3885] = 16'b0011101111111001;
    rom[3886] = 16'b0011101111111001;
    rom[3887] = 16'b0011101111111001;
    rom[3888] = 16'b0011101111111001;
    rom[3889] = 16'b0011101111111010;
    rom[3890] = 16'b0011101111111010;
    rom[3891] = 16'b0011101111111010;
    rom[3892] = 16'b0011101111111010;
    rom[3893] = 16'b0011101111111010;
    rom[3894] = 16'b0011101111111010;
    rom[3895] = 16'b0011101111111010;
    rom[3896] = 16'b0011101111111010;
    rom[3897] = 16'b0011101111111010;
    rom[3898] = 16'b0011101111111010;
    rom[3899] = 16'b0011101111111010;
    rom[3900] = 16'b0011101111111010;
    rom[3901] = 16'b0011101111111010;
    rom[3902] = 16'b0011101111111010;
    rom[3903] = 16'b0011101111111010;
    rom[3904] = 16'b0011101111111010;
    rom[3905] = 16'b0011101111111011;
    rom[3906] = 16'b0011101111111011;
    rom[3907] = 16'b0011101111111011;
    rom[3908] = 16'b0011101111111011;
    rom[3909] = 16'b0011101111111011;
    rom[3910] = 16'b0011101111111011;
    rom[3911] = 16'b0011101111111011;
    rom[3912] = 16'b0011101111111011;
    rom[3913] = 16'b0011101111111011;
    rom[3914] = 16'b0011101111111011;
    rom[3915] = 16'b0011101111111011;
    rom[3916] = 16'b0011101111111011;
    rom[3917] = 16'b0011101111111011;
    rom[3918] = 16'b0011101111111011;
    rom[3919] = 16'b0011101111111011;
    rom[3920] = 16'b0011101111111011;
    rom[3921] = 16'b0011101111111011;
    rom[3922] = 16'b0011101111111011;
    rom[3923] = 16'b0011101111111011;
    rom[3924] = 16'b0011101111111100;
    rom[3925] = 16'b0011101111111100;
    rom[3926] = 16'b0011101111111100;
    rom[3927] = 16'b0011101111111100;
    rom[3928] = 16'b0011101111111100;
    rom[3929] = 16'b0011101111111100;
    rom[3930] = 16'b0011101111111100;
    rom[3931] = 16'b0011101111111100;
    rom[3932] = 16'b0011101111111100;
    rom[3933] = 16'b0011101111111100;
    rom[3934] = 16'b0011101111111100;
    rom[3935] = 16'b0011101111111100;
    rom[3936] = 16'b0011101111111100;
    rom[3937] = 16'b0011101111111100;
    rom[3938] = 16'b0011101111111100;
    rom[3939] = 16'b0011101111111100;
    rom[3940] = 16'b0011101111111100;
    rom[3941] = 16'b0011101111111100;
    rom[3942] = 16'b0011101111111100;
    rom[3943] = 16'b0011101111111100;
    rom[3944] = 16'b0011101111111101;
    rom[3945] = 16'b0011101111111101;
    rom[3946] = 16'b0011101111111101;
    rom[3947] = 16'b0011101111111101;
    rom[3948] = 16'b0011101111111101;
    rom[3949] = 16'b0011101111111101;
    rom[3950] = 16'b0011101111111101;
    rom[3951] = 16'b0011101111111101;
    rom[3952] = 16'b0011101111111101;
    rom[3953] = 16'b0011101111111101;
    rom[3954] = 16'b0011101111111101;
    rom[3955] = 16'b0011101111111101;
    rom[3956] = 16'b0011101111111101;
    rom[3957] = 16'b0011101111111101;
    rom[3958] = 16'b0011101111111101;
    rom[3959] = 16'b0011101111111101;
    rom[3960] = 16'b0011101111111101;
    rom[3961] = 16'b0011101111111101;
    rom[3962] = 16'b0011101111111101;
    rom[3963] = 16'b0011101111111101;
    rom[3964] = 16'b0011101111111101;
    rom[3965] = 16'b0011101111111101;
    rom[3966] = 16'b0011101111111101;
    rom[3967] = 16'b0011101111111101;
    rom[3968] = 16'b0011101111111110;
    rom[3969] = 16'b0011101111111110;
    rom[3970] = 16'b0011101111111110;
    rom[3971] = 16'b0011101111111110;
    rom[3972] = 16'b0011101111111110;
    rom[3973] = 16'b0011101111111110;
    rom[3974] = 16'b0011101111111110;
    rom[3975] = 16'b0011101111111110;
    rom[3976] = 16'b0011101111111110;
    rom[3977] = 16'b0011101111111110;
    rom[3978] = 16'b0011101111111110;
    rom[3979] = 16'b0011101111111110;
    rom[3980] = 16'b0011101111111110;
    rom[3981] = 16'b0011101111111110;
    rom[3982] = 16'b0011101111111110;
    rom[3983] = 16'b0011101111111110;
    rom[3984] = 16'b0011101111111110;
    rom[3985] = 16'b0011101111111110;
    rom[3986] = 16'b0011101111111110;
    rom[3987] = 16'b0011101111111110;
    rom[3988] = 16'b0011101111111110;
    rom[3989] = 16'b0011101111111110;
    rom[3990] = 16'b0011101111111110;
    rom[3991] = 16'b0011101111111110;
    rom[3992] = 16'b0011101111111110;
    rom[3993] = 16'b0011101111111110;
    rom[3994] = 16'b0011101111111110;
    rom[3995] = 16'b0011101111111110;
    rom[3996] = 16'b0011101111111110;
    rom[3997] = 16'b0011101111111111;
    rom[3998] = 16'b0011101111111111;
    rom[3999] = 16'b0011101111111111;
    rom[4000] = 16'b0011101111111111;
    rom[4001] = 16'b0011101111111111;
    rom[4002] = 16'b0011101111111111;
    rom[4003] = 16'b0011101111111111;
    rom[4004] = 16'b0011101111111111;
    rom[4005] = 16'b0011101111111111;
    rom[4006] = 16'b0011101111111111;
    rom[4007] = 16'b0011101111111111;
    rom[4008] = 16'b0011101111111111;
    rom[4009] = 16'b0011101111111111;
    rom[4010] = 16'b0011101111111111;
    rom[4011] = 16'b0011101111111111;
    rom[4012] = 16'b0011101111111111;
    rom[4013] = 16'b0011101111111111;
    rom[4014] = 16'b0011101111111111;
    rom[4015] = 16'b0011101111111111;
    rom[4016] = 16'b0011101111111111;
    rom[4017] = 16'b0011101111111111;
    rom[4018] = 16'b0011101111111111;
    rom[4019] = 16'b0011101111111111;
    rom[4020] = 16'b0011101111111111;
    rom[4021] = 16'b0011101111111111;
    rom[4022] = 16'b0011101111111111;
    rom[4023] = 16'b0011101111111111;
    rom[4024] = 16'b0011101111111111;
    rom[4025] = 16'b0011101111111111;
    rom[4026] = 16'b0011101111111111;
    rom[4027] = 16'b0011101111111111;
    rom[4028] = 16'b0011101111111111;
    rom[4029] = 16'b0011101111111111;
    rom[4030] = 16'b0011101111111111;
    rom[4031] = 16'b0011101111111111;
    rom[4032] = 16'b0011101111111111;
    rom[4033] = 16'b0011101111111111;
    rom[4034] = 16'b0011101111111111;
    rom[4035] = 16'b0011101111111111;
    rom[4036] = 16'b0011101111111111;
    rom[4037] = 16'b0011101111111111;
    rom[4038] = 16'b0011101111111111;
    rom[4039] = 16'b0011110000000000;
    rom[4040] = 16'b0011110000000000;
    rom[4041] = 16'b0011110000000000;
    rom[4042] = 16'b0011110000000000;
    rom[4043] = 16'b0011110000000000;
    rom[4044] = 16'b0011110000000000;
    rom[4045] = 16'b0011110000000000;
    rom[4046] = 16'b0011110000000000;
    rom[4047] = 16'b0011110000000000;
    rom[4048] = 16'b0011110000000000;
    rom[4049] = 16'b0011110000000000;
    rom[4050] = 16'b0011110000000000;
    rom[4051] = 16'b0011110000000000;
    rom[4052] = 16'b0011110000000000;
    rom[4053] = 16'b0011110000000000;
    rom[4054] = 16'b0011110000000000;
    rom[4055] = 16'b0011110000000000;
    rom[4056] = 16'b0011110000000000;
    rom[4057] = 16'b0011110000000000;
    rom[4058] = 16'b0011110000000000;
    rom[4059] = 16'b0011110000000000;
    rom[4060] = 16'b0011110000000000;
    rom[4061] = 16'b0011110000000000;
    rom[4062] = 16'b0011110000000000;
    rom[4063] = 16'b0011110000000000;
    rom[4064] = 16'b0011110000000000;
    rom[4065] = 16'b0011110000000000;
    rom[4066] = 16'b0011110000000000;
    rom[4067] = 16'b0011110000000000;
    rom[4068] = 16'b0011110000000000;
    rom[4069] = 16'b0011110000000000;
    rom[4070] = 16'b0011110000000000;
    rom[4071] = 16'b0011110000000000;
    rom[4072] = 16'b0011110000000000;
    rom[4073] = 16'b0011110000000000;
    rom[4074] = 16'b0011110000000000;
    rom[4075] = 16'b0011110000000000;
    rom[4076] = 16'b0011110000000000;
    rom[4077] = 16'b0011110000000000;
    rom[4078] = 16'b0011110000000000;
    rom[4079] = 16'b0011110000000000;
    rom[4080] = 16'b0011110000000000;
    rom[4081] = 16'b0011110000000000;
    rom[4082] = 16'b0011110000000000;
    rom[4083] = 16'b0011110000000000;
    rom[4084] = 16'b0011110000000000;
    rom[4085] = 16'b0011110000000000;
    rom[4086] = 16'b0011110000000000;
    rom[4087] = 16'b0011110000000000;
    rom[4088] = 16'b0011110000000000;
    rom[4089] = 16'b0011110000000000;
    rom[4090] = 16'b0011110000000000;
    rom[4091] = 16'b0011110000000000;
    rom[4092] = 16'b0011110000000000;
    rom[4093] = 16'b0011110000000000;
    rom[4094] = 16'b0011110000000000;
    rom[4095] = 16'b0011110000000000;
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
  assign sinAddr = (sinFlip ? t_sinAddr : lowQuarter);
  assign sinRdOut = rom_spinal_port0;
  assign negSinRdOut = {1'b1,sinRdOut[14 : 0]};
  assign sinVal = (sinNegDly ? negSinRdOut : sinRdOut);
  assign cosFlip = (((! (|highHalf)) && (! (|highQuarter))) || ((|highHalf) && (! (|highQuarter))));
  assign cosNeg = (((! (|highHalf)) && (|highQuarter)) || ((|highHalf) && (! (|highQuarter))));
  assign cosAddr = (cosFlip ? t_cosAddr : lowQuarter);
  assign popPre_fire = (popPre_valid && popPre_ready);
  assign cosRdOut = rom_spinal_port1;
  assign negCosRdOut = {1'b1,cosRdOut[14 : 0]};
  assign cosVal = (cosNegDly ? negCosRdOut : cosRdOut);
  assign sinCos_tdata = {sinVal,cosVal};
  always @(*) begin
    popPre_ready = popPre_m2sPipe_ready;
    if((! popPre_m2sPipe_valid)) begin
      popPre_ready = 1'b1;
    end
  end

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
  wire       [15:0]   t_index_tdata;
  reg                 flag;
  reg        [6:0]    posCnt;
  wire                posIn_valid;
  wire       [15:0]   posIn_payload;
  wire                invFreqFlow_valid;
  wire       [31:0]   invFreqFlow_payload;
  wire                pipeOut_valid;
  wire                pipeOut_ready;
  wire       [13:0]   pipeOut_payload;
  reg                 pipe_io_pop_rValid;
  reg        [13:0]   pipe_io_pop_rData;

  assign t_index_tdata = {2'd0, pipeOut_payload};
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
  assign posIn_valid = flag;
  assign posIn_payload = pos_payload;
  assign invFreqFlow_valid = posIn_from_ip_m_axis_result_tvalid;
  assign invFreqFlow_payload = rom_io_invFreq_payload;
  assign pipe_io_push_payload = posIn_from_ip_m_axis_result_mul_ip_m_axis_result_to_ip_m_axis_result_tdata[13 : 0];
  always @(*) begin
    pipe_io_pop_ready = pipeOut_ready;
    if((! pipeOut_valid)) begin
      pipe_io_pop_ready = 1'b1;
    end
  end

  assign pipeOut_valid = pipe_io_pop_rValid;
  assign pipeOut_payload = pipe_io_pop_rData;
  assign index_tvalid = pipeOut_valid;
  assign pipeOut_ready = index_tready;
  assign index_tdata = t_index_tdata;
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
        if((posCnt == 7'h7f)) begin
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
  wire                bypassFifoPop_valid;
  wire                bypassFifoPop_ready;
  wire       [15:0]   bypassFifoPop_payload;
  reg                 bypassFifo_io_pop_rValid;
  reg        [15:0]   bypassFifo_io_pop_rData;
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
    if((! rotateFifoPop_valid)) begin
      rotateFifo_io_pop_ready = 1'b1;
    end
  end

  assign rotateFifoPop_valid = rotateFifo_io_pop_rValid;
  assign rotateFifoPop_payload = rotateFifo_io_pop_rData;
  assign rotateFifo_io_push_valid = (io_input_valid && (! inputSecondHalf));
  always @(*) begin
    bypassFifo_io_pop_ready = bypassFifoPop_ready;
    if((! bypassFifoPop_valid)) begin
      bypassFifo_io_pop_ready = 1'b1;
    end
  end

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
  wire       [15:0]   t_rsqrtCntOvf;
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

  assign t_rsqrtCntOvf = {9'd0, cntBound};
  fp16mul6 squareSumInFlow_mul_ip (
    .aclk                 (clk                                             ), //i
    .s_axis_a_tvalid      (squareSumInFlow_valid                           ), //i
    .s_axis_a_tdata       (squareSumInFlow_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (sqrSumScale_valid                               ), //i
    .s_axis_b_tdata       (sqrSumScale_payload[15:0]                       ), //i
    .m_axis_result_tvalid (squareSumInFlow_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (squareSumInFlow_mul_ip_m_axis_result_tdata[15:0])  //o
  );
  StreamFifo_9 fifo (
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
  StreamFifo_9 scaleFifo (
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
    if((! userStreamPipe_valid)) begin
      userStream_ready = 1'b1;
    end
  end

  assign userStreamPipe_valid = userStream_rValid;
  assign userStreamPipe_payload = userStream_rData;
  assign userStream_valid = (inCntZero && input_valid);
  assign userStream_payload = input_tuser;
  assign userStreamPipe_ready = (outCntOvf && io_output_valid);
  assign io_output_payload_tuser = userStreamPipe_payload;
  assign rsqrtCntOvf = (rsqrtCnt == t_rsqrtCntOvf);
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
  wire       [5:0]    t_t_inFlow_payload;
  wire       [4:0]    t_inFlow_payload_1;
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
  wire       [4:0]    t_inFlow_payload;
  wire                inFlow_valid;
  wire       [15:0]   inFlow_payload;
  reg        [15:0]   sqrCnt;
  wire                sqrCntOvf;
  wire                accIn_valid;
  wire                accIn_payload_last;
  wire       [15:0]   accIn_payload_fragment;

  assign t_t_inFlow_payload = input_tdata[15 : 10];
  assign t_inFlow_payload_1 = (t_inFlow_payload - 5'h0);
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
    if((! usrStreamPipe_valid)) begin
      usrStream_ready = 1'b1;
    end
  end

  assign usrStreamPipe_valid = usrStream_rValid;
  assign usrStreamPipe_payload = usrStream_rData;
  assign usrStream_valid = (inCntZero && input_valid);
  assign usrStream_payload = input_tuser;
  assign t_inFlow_payload = t_t_inFlow_payload[4 : 0];
  assign inFlow_valid = input_valid;
  assign inFlow_payload = {{input_tdata[15],((5'h0 < t_inFlow_payload) ? t_inFlow_payload_1 : 5'h0)},input_tdata[9 : 0]};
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
  wire       [15:0]   t_rsqrtCntOvf;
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

  assign t_rsqrtCntOvf = {9'd0, cntBound};
  fp16mul6 squareSumInFlow_mul_ip (
    .aclk                 (clk                                             ), //i
    .s_axis_a_tvalid      (squareSumInFlow_valid                           ), //i
    .s_axis_a_tdata       (squareSumInFlow_payload[15:0]                   ), //i
    .s_axis_b_tvalid      (sqrSumScale_valid                               ), //i
    .s_axis_b_tdata       (sqrSumScale_payload[15:0]                       ), //i
    .m_axis_result_tvalid (squareSumInFlow_mul_ip_m_axis_result_tvalid     ), //o
    .m_axis_result_tdata  (squareSumInFlow_mul_ip_m_axis_result_tdata[15:0])  //o
  );
  StreamFifo_9 fifo (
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
  StreamFifo_9 scaleFifo (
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
    if((! userStreamPipe_valid)) begin
      userStream_ready = 1'b1;
    end
  end

  assign userStreamPipe_valid = userStream_rValid;
  assign userStreamPipe_payload = userStream_rData;
  assign userStream_valid = (inCntZero && input_valid);
  assign userStream_payload = input_tuser;
  assign userStreamPipe_ready = (outCntOvf && io_output_valid);
  assign io_output_payload_tuser = userStreamPipe_payload;
  assign rsqrtCntOvf = (rsqrtCnt == t_rsqrtCntOvf);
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
  wire       [5:0]    t_t_inFlow_payload;
  wire       [4:0]    t_inFlow_payload_1;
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
  wire       [4:0]    t_inFlow_payload;
  wire                inFlow_valid;
  wire       [15:0]   inFlow_payload;
  reg        [15:0]   sqrCnt;
  wire                sqrCntOvf;
  wire                accIn_valid;
  wire                accIn_payload_last;
  wire       [15:0]   accIn_payload_fragment;

  assign t_t_inFlow_payload = input_tdata[15 : 10];
  assign t_inFlow_payload_1 = (t_inFlow_payload - 5'h0);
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
    if((! usrStreamPipe_valid)) begin
      usrStream_ready = 1'b1;
    end
  end

  assign usrStreamPipe_valid = usrStream_rValid;
  assign usrStreamPipe_payload = usrStream_rData;
  assign usrStream_valid = (inCntZero && input_valid);
  assign usrStream_payload = input_tuser;
  assign t_inFlow_payload = t_t_inFlow_payload[4 : 0];
  assign inFlow_valid = input_valid;
  assign inFlow_payload = {{input_tdata[15],((5'h0 < t_inFlow_payload) ? t_inFlow_payload_1 : 5'h0)},input_tdata[9 : 0]};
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

module StreamFifo_3 (
  input  wire          io_push_valid,
  output wire          io_push_ready,
  input  wire [15:0]   io_push_payload,
  output wire          io_pop_valid,
  input  wire          io_pop_ready,
  output wire [15:0]   io_pop_payload,
  input  wire          io_flush,
  output wire [5:0]    io_occupancy,
  output wire [5:0]    io_availability,
  input  wire          clk,
  input  wire          resetn
);

  reg        [15:0]   logic_ram_spinal_port1;
  reg                 t_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [5:0]    logic_ptr_push;
  reg        [5:0]    logic_ptr_pop;
  wire       [5:0]    logic_ptr_occupancy;
  wire       [5:0]    logic_ptr_popOnIo;
  reg                 logic_ptr_wentUp;
  wire                io_push_fire;
  wire                logic_push_onRam_write_valid;
  wire       [4:0]    logic_push_onRam_write_payload_address;
  wire       [15:0]   logic_push_onRam_write_payload_data;
  wire                logic_pop_addressGen_valid;
  reg                 logic_pop_addressGen_ready;
  wire       [4:0]    logic_pop_addressGen_payload;
  wire                logic_pop_addressGen_fire;
  wire                logic_pop_sync_readArbitation_valid;
  wire                logic_pop_sync_readArbitation_ready;
  wire       [4:0]    logic_pop_sync_readArbitation_payload;
  reg                 logic_pop_addressGen_rValid;
  reg        [4:0]    logic_pop_addressGen_rData;
  wire                logic_pop_sync_readPort_cmd_valid;
  wire       [4:0]    logic_pop_sync_readPort_cmd_payload;
  wire       [15:0]   logic_pop_sync_readPort_rsp;
  wire                logic_pop_addressGen_toFlowFire_valid;
  wire       [4:0]    logic_pop_addressGen_toFlowFire_payload;
  wire                logic_pop_sync_readArbitation_translated_valid;
  wire                logic_pop_sync_readArbitation_translated_ready;
  wire       [15:0]   logic_pop_sync_readArbitation_translated_payload;
  wire                logic_pop_sync_readArbitation_fire;
  reg        [5:0]    logic_pop_sync_popReg;
  reg [15:0] logic_ram [0:31];

  always @(posedge clk) begin
    if(t_1) begin
      logic_ram[logic_push_onRam_write_payload_address] <= logic_push_onRam_write_payload_data;
    end
  end

  always @(posedge clk) begin
    if(logic_pop_sync_readPort_cmd_valid) begin
      logic_ram_spinal_port1 <= logic_ram[logic_pop_sync_readPort_cmd_payload];
    end
  end

  always @(*) begin
    t_1 = 1'b0;
    if(logic_push_onRam_write_valid) begin
      t_1 = 1'b1;
    end
  end

  assign logic_ptr_full = (((logic_ptr_push ^ logic_ptr_popOnIo) ^ 6'h20) == 6'h0);
  assign logic_ptr_empty = (logic_ptr_push == logic_ptr_pop);
  assign logic_ptr_occupancy = (logic_ptr_push - logic_ptr_popOnIo);
  assign io_push_ready = (! logic_ptr_full);
  assign io_push_fire = (io_push_valid && io_push_ready);
  assign logic_ptr_doPush = io_push_fire;
  assign logic_push_onRam_write_valid = io_push_fire;
  assign logic_push_onRam_write_payload_address = logic_ptr_push[4:0];
  assign logic_push_onRam_write_payload_data = io_push_payload;
  assign logic_pop_addressGen_valid = (! logic_ptr_empty);
  assign logic_pop_addressGen_payload = logic_ptr_pop[4:0];
  assign logic_pop_addressGen_fire = (logic_pop_addressGen_valid && logic_pop_addressGen_ready);
  assign logic_ptr_doPop = logic_pop_addressGen_fire;
  always @(*) begin
    logic_pop_addressGen_ready = logic_pop_sync_readArbitation_ready;
    if((! logic_pop_sync_readArbitation_valid)) begin
      logic_pop_addressGen_ready = 1'b1;
    end
  end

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
  assign io_availability = (6'h20 - logic_ptr_occupancy);
  always @(posedge clk or negedge resetn) begin
    if(!resetn) begin
      logic_ptr_push <= 6'h0;
      logic_ptr_pop <= 6'h0;
      logic_ptr_wentUp <= 1'b0;
      logic_pop_addressGen_rValid <= 1'b0;
      logic_pop_sync_popReg <= 6'h0;
    end else begin
      if((logic_ptr_doPush != logic_ptr_doPop)) begin
        logic_ptr_wentUp <= logic_ptr_doPush;
      end
      if(io_flush) begin
        logic_ptr_wentUp <= 1'b0;
      end
      if(logic_ptr_doPush) begin
        logic_ptr_push <= (logic_ptr_push + 6'h01);
      end
      if(logic_ptr_doPop) begin
        logic_ptr_pop <= (logic_ptr_pop + 6'h01);
      end
      if(io_flush) begin
        logic_ptr_push <= 6'h0;
        logic_ptr_pop <= 6'h0;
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
        logic_pop_sync_popReg <= 6'h0;
      end
    end
  end

  always @(posedge clk) begin
    if(logic_pop_addressGen_ready) begin
      logic_pop_addressGen_rData <= logic_pop_addressGen_payload;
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
  wire       [13:0]   t_logic_ram_port;
  reg                 t_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [7:0]    logic_ptr_push;
  reg        [7:0]    logic_ptr_pop;
  wire       [7:0]    logic_ptr_occupancy;
  wire       [7:0]    logic_ptr_popOnIo;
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

  assign t_logic_ram_port = logic_push_onRam_write_payload_data;
  always @(posedge clk) begin
    if(t_1) begin
      logic_ram[logic_push_onRam_write_payload_address] <= t_logic_ram_port;
    end
  end

  always @(posedge clk) begin
    if(logic_pop_sync_readPort_cmd_valid) begin
      logic_ram_spinal_port1 <= logic_ram[logic_pop_sync_readPort_cmd_payload];
    end
  end

  always @(*) begin
    t_1 = 1'b0;
    if(logic_push_onRam_write_valid) begin
      t_1 = 1'b1;
    end
  end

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
    if((! logic_pop_sync_readArbitation_valid)) begin
      logic_pop_addressGen_ready = 1'b1;
    end
  end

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
      if((logic_ptr_doPush != logic_ptr_doPop)) begin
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
  reg [31:0] rom [0:63];

  initial begin
    rom[0] = 32'b01000101001000101111100110000011;
    rom[1] = 32'b01000101000000110101010011110101;
    rom[2] = 32'b01000100110100111010101001011110;
    rom[3] = 32'b01000100101010101001000110101001;
    rom[4] = 32'b01000100100010010111001110100010;
    rom[5] = 32'b01000100010111011000011101011100;
    rom[6] = 32'b01000100001100101000010001101000;
    rom[7] = 32'b01000100000011111101101101010000;
    rom[8] = 32'b01000011111001111101101000000010;
    rom[9] = 32'b01000011101110101101010111110110;
    rom[10] = 32'b01000011100101101000111101100111;
    rom[11] = 32'b01000011011100101010011111001100;
    rom[12] = 32'b01000011010000111000101011000001;
    rom[13] = 32'b01000011000111011001001101110101;
    rom[14] = 32'b01000010111111011111011001111001;
    rom[15] = 32'b01000010110011001010011101100111;
    rom[16] = 32'b01000010101001001110101100110100;
    rom[17] = 32'b01000010100001001110011000000100;
    rom[18] = 32'b01000010010101100011000011000000;
    rom[19] = 32'b01000010001011001001101010001011;
    rom[20] = 32'b01000010000010110001011101100001;
    rom[21] = 32'b01000001111000000010101111011100;
    rom[22] = 32'b01000001101101001010010110001111;
    rom[23] = 32'b01000001100100011001001010011111;
    rom[24] = 32'b01000001011010101001111000001000;
    rom[25] = 32'b01000001001111010001000010000101;
    rom[26] = 32'b01000001000110000101101100101110;
    rom[27] = 32'b01000000111101011000110011010001;
    rom[28] = 32'b01000000110001011101111111100110;
    rom[29] = 32'b01000000100111110111010010101001;
    rom[30] = 32'b01000000100000000111111100000010;
    rom[31] = 32'b01000000010011110001100001011111;
    rom[32] = 32'b01000000001001101110001011010100;
    rom[33] = 32'b01000000000001100111101111011100;
    rom[34] = 32'b00111111110110001011111011010111;
    rom[35] = 32'b00111111101011101010100110100011;
    rom[36] = 32'b00111111100011001100000000100011;
    rom[37] = 32'b00111111011000101101100001101110;
    rom[38] = 32'b00111111001101101100110100110111;
    rom[39] = 32'b00111111000100110100111100101011;
    rom[40] = 32'b00111110111011010110101010000001;
    rom[41] = 32'b00111110101111110101000111100010;
    rom[42] = 32'b00111110100110100010110001110001;
    rom[43] = 32'b00111110011110000111101010101100;
    rom[44] = 32'b00111110010010000011110000101010;
    rom[45] = 32'b00111110001000010101101110011010;
    rom[46] = 32'b00111110000000100000011101101001;
    rom[47] = 32'b00111101110100011001000011001100;
    rom[48] = 32'b00111101101010001110000001110111;
    rom[49] = 32'b00111101100010000001011010001011;
    rom[50] = 32'b00111101010110110101010010111100;
    rom[51] = 32'b00111101001100001011111100000101;
    rom[52] = 32'b00111101000011100110110111110101;
    rom[53] = 32'b00111100111001011000110100101011;
    rom[54] = 32'b00111100101110001111101101110100;
    rom[55] = 32'b00111100100101010001000100000101;
    rom[56] = 32'b00111100011100000011111110000101;
    rom[57] = 32'b00111100010000011001101000100010;
    rom[58] = 32'b00111100000111000000001101000010;
    rom[59] = 32'b00111011111110110111000101111010;
    rom[60] = 32'b00111011110010101001111110100100;
    rom[61] = 32'b00111011101000110100100001011011;
    rom[62] = 32'b00111011100000111001010001111101;
    rom[63] = 32'b00111011010101000001000011000100;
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
    if((! popPre_m2sPipe_valid)) begin
      popPre_ready = 1'b1;
    end
  end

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
  reg                 t_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [6:0]    logic_ptr_push;
  reg        [6:0]    logic_ptr_pop;
  wire       [6:0]    logic_ptr_occupancy;
  wire       [6:0]    logic_ptr_popOnIo;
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
    if(t_1) begin
      logic_ram[logic_push_onRam_write_payload_address] <= logic_push_onRam_write_payload_data;
    end
  end

  always @(posedge clk) begin
    if(logic_pop_sync_readPort_cmd_valid) begin
      logic_ram_spinal_port1 <= logic_ram[logic_pop_sync_readPort_cmd_payload];
    end
  end

  always @(*) begin
    t_1 = 1'b0;
    if(logic_push_onRam_write_valid) begin
      t_1 = 1'b1;
    end
  end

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
    if((! logic_pop_sync_readArbitation_valid)) begin
      logic_pop_addressGen_ready = 1'b1;
    end
  end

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
      if((logic_ptr_doPush != logic_ptr_doPop)) begin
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

//StreamFifo_12 replaced by StreamFifo_9

//StreamFifo_11 replaced by StreamFifo_9

//StreamFifo_10 replaced by StreamFifo_9

module StreamFifo_9 (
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
  reg                 t_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [7:0]    logic_ptr_push;
  reg        [7:0]    logic_ptr_pop;
  wire       [7:0]    logic_ptr_occupancy;
  wire       [7:0]    logic_ptr_popOnIo;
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
    if(t_1) begin
      logic_ram[logic_push_onRam_write_payload_address] <= logic_push_onRam_write_payload_data;
    end
  end

  always @(posedge clk) begin
    if(logic_pop_sync_readPort_cmd_valid) begin
      logic_ram_spinal_port1 <= logic_ram[logic_pop_sync_readPort_cmd_payload];
    end
  end

  always @(*) begin
    t_1 = 1'b0;
    if(logic_push_onRam_write_valid) begin
      t_1 = 1'b1;
    end
  end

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
    if((! logic_pop_sync_readArbitation_valid)) begin
      logic_pop_addressGen_ready = 1'b1;
    end
  end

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
      if((logic_ptr_doPush != logic_ptr_doPop)) begin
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
