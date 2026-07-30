`timescale 1ns / 1ps



module Top_ALL(
    input sys_clk,
    input sys_rst_n,
    input [7:0] ad_data,
    output   ad_clk,
    // UART
    output   tx,
    output   busy,
    // SPI 波形通道
    output   spi_sclk,
    output   spi_mosi,
    output   spi_cs_n
    );


  wire s_axis_data_tready;
  wire [15:0] data_out;
  wire s_axis_data_tvalid;
  wire s_axis_data_tlast;
  wire frame_done;
  wire [7:0] s_axis_config_tdata = 8'b00000001;
  wire       s_axis_config_tvalid= 1'b0;
  wire       s_axis_config_tready;   

  //event基本上没有用
  wire event_frame_started;
  wire event_tlast_unexpected;
  wire event_tlast_missing;
  wire event_status_channel_halt;
  wire event_data_in_channel_halt;
  wire event_data_out_channel_halt;


//Calculate
    wire [13:0] Top_bin1;
    wire [13:0] Top_bin2;
    wire [13:0] Top_bin3;
    wire [21:0] max_data;
    wire [21:0] max_data_second;
    wire [21:0] max_data_third;
    wire [21:0] Top_phase;
    wire [21:0] Top_phase_second;
    wire [21:0] Top_phase_third;
    wire frame_complete;
    wire [47:0] m_axis_data_tdata;
    wire        m_axis_data_tvalid;
    wire        m_axis_data_tlast;
    wire        m_axis_data_tready;


//UART_TX
    wire [7:0]  tx_byte;
    wire        tx_send;

//SPI 波形通道
    wire [7:0]  adc_sample;
    wire        adc_sample_valid;
    wire        adc_frame_start;
    wire [7:0]  spi_tx_byte;
    wire        spi_tx_send;
    wire        spi_busy;
    wire        spi_cs_ctrl;


    adc adc_inst
(
    .sys_clk(sys_clk),   //时钟
    .sys_rst_n(sys_rst_n),   //复位信号，低电平有效
    .ad_data(ad_data),  //AD输入数据
    .s_axis_data_tready(s_axis_data_tready),

    .ad_clk(ad_clk),   //AD驱动时钟
    .data_out(data_out),
    .s_axis_data_tvalid(s_axis_data_tvalid),
    .s_axis_data_tlast(s_axis_data_tlast),
    .frame_done(frame_done),

    // SPI 波形接口
    .adc_sample(adc_sample),
    .adc_sample_valid(adc_sample_valid),
    .adc_frame_start(adc_frame_start)
);

    xfft_0 My_FFT (
  .aclk(sys_clk),                                                // input wire aclk
  .aresetn(sys_rst_n),                                          // input wire aresetn
  .s_axis_config_tdata(s_axis_config_tdata),                  // input wire [7 : 0] s_axis_config_tdata
  .s_axis_config_tvalid(s_axis_config_tvalid),                // input wire s_axis_config_tvalid
  .s_axis_config_tready(s_axis_config_tready),                // output wire s_axis_config_tready
  .s_axis_data_tdata(data_out),                      // input wire [15 : 0] s_axis_data_tdata
  .s_axis_data_tvalid(s_axis_data_tvalid),                    // input wire s_axis_data_tvalid
  .s_axis_data_tready(s_axis_data_tready),                    // output wire s_axis_data_tready
  .s_axis_data_tlast(s_axis_data_tlast),                      // input wire s_axis_data_tlast
  .m_axis_data_tdata(m_axis_data_tdata),                      // output wire [47 : 0] m_axis_data_tdata
  .m_axis_data_tvalid(m_axis_data_tvalid),                    // output wire m_axis_data_tvalid
  .m_axis_data_tready(m_axis_data_tready),                    // input wire m_axis_data_tready
  .m_axis_data_tlast(m_axis_data_tlast),                      // output wire m_axis_data_tlast
  .event_frame_started(event_frame_started),                  // output wire event_frame_started
  .event_tlast_unexpected(event_tlast_unexpected),            // output wire event_tlast_unexpected
  .event_tlast_missing(event_tlast_missing),                  // output wire event_tlast_missing
  .event_status_channel_halt(event_status_channel_halt),      // output wire event_status_channel_halt
  .event_data_in_channel_halt(event_data_in_channel_halt),    // output wire event_data_in_channel_halt
  .event_data_out_channel_halt(event_data_out_channel_halt)  // output wire event_data_out_channel_halt
);

Calculate MYCalculate(
    .sys_clk(sys_clk),
    .sys_rst_n(sys_rst_n),
    .m_axis_data_tvalid(m_axis_data_tvalid),
    .m_axis_data_tlast(m_axis_data_tlast),
    .m_axis_data_tdata(m_axis_data_tdata),
    .m_axis_data_tready(m_axis_data_tready),
    .Top_bin1(Top_bin1),
    .Top_bin2(Top_bin2),
    .Top_bin3(Top_bin3),
    .max_data(max_data),
    .max_data_second(max_data_second),
    .max_data_third(max_data_third),
    .Top_phase(Top_phase),
    .Top_phase_second(Top_phase_second),
    .Top_phase_third(Top_phase_third),
    .frame_complete(frame_complete)
    );

    Packet_Former MYPacket(
    .clk(sys_clk),
    .rst_n(sys_rst_n),

    // 来自 Calculate 的峰值数�??
    .frame_complete(frame_complete),
    .bin1(Top_bin1),
    .bin2(Top_bin2),
    .bin3(Top_bin3),
    .mag1(max_data),
    .mag2(max_data_second),
    .mag3(max_data_third),
    .phase1(Top_phase),
    .phase2(Top_phase_second),
    .phase3(Top_phase_third),

    // 发往 UART_TX
    .tx_byte(tx_byte),
    .tx_send(tx_send),
    .uart_busy(busy)
);

    UART_TX MYTX(
    .clk(sys_clk),           // 50MHz
    .rst_n(sys_rst_n),
    .tx_byte(tx_byte),       // 待发字节
    .tx_send(tx_send),       // 脉冲: 发一个字�?
    .tx(tx),            // TX 引脚
    .busy(busy)           // 1: 正在发�??
);

    //==== SPI 波形通道 =============================================
    adc_spi_packer adc_spi_packer_inst (
        .clk          (sys_clk),
        .rst_n        (sys_rst_n),
        .adc_sample   (adc_sample),
        .adc_valid    (adc_sample_valid),
        .frame_start  (adc_frame_start),
        .spi_tx_byte  (spi_tx_byte),
        .spi_tx_send  (spi_tx_send),
        .spi_busy     (spi_busy),
        .spi_cs_ctrl  (spi_cs_ctrl)
    );

    spi_master_tx spi_master_tx_inst (
        .clk      (sys_clk),
        .rst_n    (sys_rst_n),
        .tx_byte  (spi_tx_byte),
        .tx_send  (spi_tx_send),
        .tx_done  (),
        .busy     (spi_busy),
        .cs_ctrl  (spi_cs_ctrl),
        .sclk     (spi_sclk),
        .mosi     (spi_mosi),
        .cs_n     (spi_cs_n)
    );


endmodule
