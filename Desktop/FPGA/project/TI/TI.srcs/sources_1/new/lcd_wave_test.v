`timescale 1ns / 1ps
//
// LCD ADC 波形测试: ADC采集 �? packer缓冲 �? draw_wave显示
//

module lcd_wave_test (
    input  wire        sys_clk,      // 50MHz
    input  wire        sys_rst_n,
    input  wire [7:0]  ad_data,      // AD9280

    output wire [7:0]  lcd_r,
    output wire [7:0]  lcd_g,
    output wire [7:0]  lcd_b,
    output wire        lcd_vsync,
    output wire        lcd_hsync,
    output wire        lcd_de,
    output wire        lcd_pclk,
    output wire        lcd_bl,

    output wire        ad_clk,       // ADC 驱动时钟
    // SPI 波形通道 (可�??)
    output wire        spi_sclk,
    output wire        spi_mosi,
    output wire        spi_cs_n
);

    assign lcd_pclk = sys_clk;
    assign lcd_bl   = 1'b1;

    //============================================================
    // LCD 时序
    //============================================================
    wire [9:0] row, col;
    wire de;
    lcd_timing u_timing (
        .clk    (sys_clk),
        .rst_n  (sys_rst_n),
        .vsync  (lcd_vsync),
        .hsync  (lcd_hsync),
        .de     (de),
        .row    (row),
        .col    (col)
    );

    //============================================================
    // ADC 采样
    //============================================================
    wire [7:0]  adc_sample;
    wire        adc_sample_valid;
    wire        adc_frame_start;
    wire [15:0] fft_data_out;
    wire        fft_tvalid, fft_tlast;
    wire        fft_frame_done;

    adc u_adc (
        .sys_clk         (sys_clk),
        .sys_rst_n       (sys_rst_n),
        .ad_data         (ad_data),
        .s_axis_data_tready (1'b1),        // 不用FFT但ADC状�?�机�?tready=1才能循环
        .ad_clk          (ad_clk),
        .data_out        (fft_data_out),
        .s_axis_data_tvalid (fft_tvalid),
        .s_axis_data_tlast  (fft_tlast),
        .frame_done      (fft_frame_done),
        .adc_sample      (adc_sample),
        .adc_sample_valid(adc_sample_valid),
        .adc_frame_start (adc_frame_start)
    );

    //============================================================
    // adc_spi_packer: 缓冲512�? + SPI发�??
    //============================================================
    wire [7:0] spi_tx_byte;
    wire       spi_tx_send;
    wire       spi_busy;
    wire       spi_cs_ctrl;

    wire [8:0] bram_addr;
    wire [7:0] bram_data;

    adc_spi_packer u_packer (
        .clk          (sys_clk),
        .rst_n        (sys_rst_n),
        .adc_sample   (adc_sample),
        .adc_valid    (adc_sample_valid),
        .frame_start  (adc_frame_start),
        .spi_tx_byte  (spi_tx_byte),
        .spi_tx_send  (spi_tx_send),
        .spi_busy     (spi_busy),
        .spi_cs_ctrl  (spi_cs_ctrl),
        .lcd_rd_addr  (bram_addr),
        .lcd_rd_data  (bram_data)
    );

    //============================================================
    // SPI master
    //============================================================
    spi_master_tx u_spi (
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

    //============================================================
    // draw_wave: 读取BRAM �? 画波�?
    //============================================================
    wire [15:0] wave_pixel;
    draw_wave u_wave (
        .clk       (sys_clk),
        .rst_n     (sys_rst_n),
        .row       (row),
        .col       (col),
        .bram_addr (bram_addr),
        .bram_data (bram_data),
        .rgb565    (wave_pixel)
    );

    //============================================================
    // draw_ctrl
    //============================================================
    wire [15:0] rgb565;
    //============================================================
    // draw_text
    //============================================================
    wire [15:0] text_pixel;
    draw_text u_text (
        .row    (row),
        .col    (col),
        .rgb565 (text_pixel)
    );

    //============================================================
    // draw_spectrum (测试用, mag暂接0)
    //============================================================
    wire [15:0] spec_pixel;
    draw_spectrum u_spec (
        .row    (row),
        .col    (col),
        .mag1   (22'd100000),   // 测试值
        .mag2   (22'd50000),
        .mag3   (22'd25000),
        .rgb565 (spec_pixel)
    );

    draw_ctrl u_ctrl (
        .row        (row),
        .col        (col),
        .de         (de),
        .wave_pixel (wave_pixel),
        .text_pixel (text_pixel),
        .spec_pixel (spec_pixel),
        .rgb565     (rgb565)
    );

    //============================================================
    // RGB565 �? RGB888
    //============================================================
    wire [4:0] r5 = de ? rgb565[15:11] : 5'd0;
    wire [5:0] g6 = de ? rgb565[10:5]  : 6'd0;
    wire [4:0] b5 = de ? rgb565[4:0]   : 5'd0;

    assign lcd_r = {r5, r5[4:2]};
    assign lcd_g = {g6, g6[5:4]};
    assign lcd_b = {b5, b5[4:2]};
    assign lcd_de = de;

endmodule
