`timescale 1ns / 1ps
module Top_ALL_LCD(
    input sys_clk, sys_rst_n,
    input [7:0] ad_data,
    output ad_clk,
    // UART
    output tx,
    // SPI
    output spi_sclk, spi_mosi, spi_cs_n,
    // LCD
    output [7:0] lcd_r, lcd_g, lcd_b,
    output lcd_vsync, lcd_hsync, lcd_de, lcd_pclk, lcd_bl,
    // 按键
    input key_mode
);
    assign lcd_pclk = sys_clk;
    assign lcd_bl   = 1'b1;

    //==== ADC ============================================
    wire [7:0]  adc_sample;    wire adc_sample_valid, adc_frame_start;
    wire [15:0] fft_data_out;  wire fft_tvalid, fft_tlast, fft_frame_done;
    wire        s_axis_data_tready;

    adc u_adc(.sys_clk(sys_clk),.sys_rst_n(sys_rst_n),.ad_data(ad_data),
        .s_axis_data_tready(s_axis_data_tready),.ad_clk(ad_clk),
        .data_out(fft_data_out),.s_axis_data_tvalid(fft_tvalid),.s_axis_data_tlast(fft_tlast),.frame_done(fft_frame_done),
        .adc_sample(adc_sample),.adc_sample_valid(adc_sample_valid),.adc_frame_start(adc_frame_start));

    //==== FFT chain ======================================
    wire [7:0] s_axis_config_tdata = 8'b00000001;
    wire       s_axis_config_tvalid = 1'b0;
    wire       s_axis_config_tready;
    wire [47:0] m_axis_data_tdata;
    wire        m_axis_data_tvalid, m_axis_data_tlast, m_axis_data_tready;
    wire event_frame_started, event_tlast_unexpected, event_tlast_missing;
    wire event_status_channel_halt, event_data_in_channel_halt, event_data_out_channel_halt;
    wire busy;

    xfft_0 My_FFT(.aclk(sys_clk),.aresetn(sys_rst_n),
        .s_axis_config_tdata(s_axis_config_tdata),.s_axis_config_tvalid(s_axis_config_tvalid),.s_axis_config_tready(s_axis_config_tready),
        .s_axis_data_tdata(fft_data_out),.s_axis_data_tvalid(fft_tvalid),.s_axis_data_tready(s_axis_data_tready),.s_axis_data_tlast(fft_tlast),
        .m_axis_data_tdata(m_axis_data_tdata),.m_axis_data_tvalid(m_axis_data_tvalid),.m_axis_data_tready(m_axis_data_tready),.m_axis_data_tlast(m_axis_data_tlast),
        .event_frame_started(event_frame_started),.event_tlast_unexpected(event_tlast_unexpected),.event_tlast_missing(event_tlast_missing),
        .event_status_channel_halt(event_status_channel_halt),.event_data_in_channel_halt(event_data_in_channel_halt),.event_data_out_channel_halt(event_data_out_channel_halt));

    wire [13:0] Top_bin1,Top_bin2,Top_bin3;
    wire [21:0] max_data,max_data_second,max_data_third,Top_phase,Top_phase_second,Top_phase_third;
    wire frame_complete;
    // 锁存版 (保持验证后值, 供LCD使用)
    wire [13:0] Top_bin1L, Top_bin2L, Top_bin3L;
    wire [21:0] max_dataL, max_data_secondL, max_data_thirdL;
    wire [21:0] Top_phaseL, Top_phase_secondL, Top_phase_thirdL;

    Calculate MYCalculate(.sys_clk(sys_clk),.sys_rst_n(sys_rst_n),
        .m_axis_data_tvalid(m_axis_data_tvalid),.m_axis_data_tlast(m_axis_data_tlast),.m_axis_data_tdata(m_axis_data_tdata),.m_axis_data_tready(m_axis_data_tready),
        .Top_bin1(Top_bin1),.Top_bin2(Top_bin2),.Top_bin3(Top_bin3),
        .max_data(max_data),.max_data_second(max_data_second),.max_data_third(max_data_third),
        .Top_phase(Top_phase),.Top_phase_second(Top_phase_second),.Top_phase_third(Top_phase_third),
        .frame_complete(frame_complete),
        .Top_bin1_latched(Top_bin1L),.Top_bin2_latched(Top_bin2L),.Top_bin3_latched(Top_bin3L),
        .max_data_latched(max_dataL),.max_data_second_latched(max_data_secondL),.max_data_third_latched(max_data_thirdL),
        .Top_phase_latched(Top_phaseL),.Top_phase_second_latched(Top_phase_secondL),.Top_phase_third_latched(Top_phase_thirdL));

    //==== UART ===========================================
    wire [7:0] tx_byte; wire tx_send, busy;
    Packet_Former MYPacket(.clk(sys_clk),.rst_n(sys_rst_n),.frame_complete(frame_complete),
        .bin1(Top_bin1),.bin2(Top_bin2),.bin3(Top_bin3),
        .mag1(max_data),.mag2(max_data_second),.mag3(max_data_third),
        .phase1(Top_phase),.phase2(Top_phase_second),.phase3(Top_phase_third),
        .tx_byte(tx_byte),.tx_send(tx_send),.uart_busy(busy));
    UART_TX MYTX(.clk(sys_clk),.rst_n(sys_rst_n),.tx_byte(tx_byte),.tx_send(tx_send),.tx(tx),.busy(busy));

    //==== SPI ============================================
    wire [7:0] spi_tx_byte; wire spi_tx_send, spi_busy, spi_cs_ctrl;
    wire [8:0] bram_addr_a, bram_addr_b; wire [7:0] bram_data_a, bram_data_b;

    adc_spi_packer u_packer(.clk(sys_clk),.rst_n(sys_rst_n),
        .adc_sample(adc_sample),.adc_valid(adc_sample_valid),.frame_start(adc_frame_start),
        .spi_tx_byte(spi_tx_byte),.spi_tx_send(spi_tx_send),.spi_busy(spi_busy),.spi_cs_ctrl(spi_cs_ctrl),
        .lcd_rd_addr_a(bram_addr_a),.lcd_rd_addr_b(bram_addr_b),.lcd_rd_data_a(bram_data_a),.lcd_rd_data_b(bram_data_b));
    spi_master_tx u_spi(.clk(sys_clk),.rst_n(sys_rst_n),.tx_byte(spi_tx_byte),.tx_send(spi_tx_send),.tx_done(),.busy(spi_busy),.cs_ctrl(spi_cs_ctrl),
        .sclk(spi_sclk),.mosi(spi_mosi),.cs_n(spi_cs_n));

    //==== LCD ============================================
    wire [9:0] row, col; wire de;
    lcd_timing u_timing(.clk(sys_clk),.rst_n(sys_rst_n),.vsync(lcd_vsync),.hsync(lcd_hsync),.de(de),.row(row),.col(col));

    //==== 按键消抖 + 模式切换 ==============================
    reg [19:0] key_cnt;
    reg key_stable, key_stable_d;
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            key_cnt <= 20'd0; key_stable <= 1'b0; key_stable_d <= 1'b0;
        end else begin
            if (key_mode) begin
                if (key_cnt < 20'd100000) key_cnt <= key_cnt + 1;
            end else begin
                if (key_cnt > 0) key_cnt <= key_cnt - 1;
            end
            key_stable   <= (key_cnt == 20'd100000);
            key_stable_d <= key_stable;
        end
    end
    wire key_pressed = key_stable && !key_stable_d;
    reg  wave_mode;
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) wave_mode <= 1'b1;   // 默认3周期
        else if (key_pressed) wave_mode <= ~wave_mode;
    end

    //==== 低通滤波: 抑制bin1/phase帧间振荡 → 消除抽搐 ============
    reg [13:0] bin1_filt;
    reg [21:0] phase_filt;
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            bin1_filt  <= 14'd0;
            phase_filt <= 22'd0;
        end else begin
            bin1_filt  <= (Top_bin1L + {1'b0, bin1_filt[13:1]}) >> 1;
            phase_filt <= (Top_phaseL + {1'b0, phase_filt[21:1]}) >> 1;
        end
    end

    wire [15:0] wave_pixel;
    draw_wave u_wave(.clk(sys_clk),.rst_n(sys_rst_n),.row(row),.col(col),
        .bin1(bin1_filt),.mode(wave_mode),
        .phase(phase_filt),    // 锁相稳定(滤波后)
        .bram_addr_a(bram_addr_a),.bram_addr_b(bram_addr_b),
        .bram_data_a(bram_data_a),.bram_data_b(bram_data_b),.rgb565(wave_pixel));

    wire [15:0] text_pixel;
    draw_text u_text(.row(row),.col(col),
        .bin1(Top_bin1L),.bin2(Top_bin2L),.bin3(Top_bin3L),
        .mag1(max_dataL),.mag2(max_data_secondL),.mag3(max_data_thirdL),
        .rgb565(text_pixel));

    wire [15:0] spec_pixel;
    draw_spectrum u_spec(.row(row),.col(col),
        .bin1(Top_bin1L),.bin2(Top_bin2L),.bin3(Top_bin3L),
        .mag1(max_dataL),.mag2(max_data_secondL),.mag3(max_data_thirdL),
        .rgb565(spec_pixel));

    wire [15:0] rgb565;
    draw_ctrl u_ctrl(.row(row),.col(col),.de(de),.wave_pixel(wave_pixel),.text_pixel(text_pixel),.spec_pixel(spec_pixel),.rgb565(rgb565));

    wire [4:0] r5 = de ? rgb565[15:11] : 5'd0;
    wire [5:0] g6 = de ? rgb565[10:5]  : 6'd0;
    wire [4:0] b5 = de ? rgb565[4:0]   : 5'd0;
    assign lcd_r={r5,r5[4:2]}; assign lcd_g={g6,g6[5:4]}; assign lcd_b={b5,b5[4:2]}; assign lcd_de=de;
endmodule
