`timescale 1ns / 1ps
//
// ADC SPI Packer: 从 adc.v 收 512 个采样点 → 通过 SPI 发出
// 包格式: 0xFF | 512×adc_byte | 0x00 0x00
// 共 515 字节
//

module adc_spi_packer (
    input  wire        clk,           // 50MHz
    input  wire        rst_n,

    // 来自 adc.v 的采样数据
    input  wire [7:0]  adc_sample,    // 原始 ADC 值
    input  wire        adc_valid,     // 采样有效

    // 帧边沿 (来自 adc.v)
    input  wire        frame_start,   // 一帧开始

    // SPI 发送接口
    output reg  [7:0]  spi_tx_byte,
    output reg         spi_tx_send,
    input  wire        spi_busy,
    output reg         spi_cs_ctrl,    // 整个包期间拉高, CS保持低

    // LCD 波形读取接口 (双口: A/B用于插值)
    input  wire [8:0]  lcd_rd_addr_a,
    input  wire [8:0]  lcd_rd_addr_b,
    output wire [7:0]  lcd_rd_data_a,
    output wire [7:0]  lcd_rd_data_b,

    // 过零触发位置 (buf填充时检测, 填满后锁存)
    output reg  [8:0]  trig_ptr = 9'd0
);

    //============================================================
    // BRAM: 512 × 8bit (块RAM, 真双口消除读写冲突/幽灵波)
    //============================================================
    (* ram_style = "block" *) reg [7:0] buffer [0:511];
    reg [9:0] wr_ptr;       // 写指针 0~511
    reg       frame_active;
    reg       frame_sent;    // 防止重复发送同一帧

    // 过零检测: 上升沿穿过128 (ADC中间值)
    reg [7:0]  adc_prev;
    reg        zero_found;
    reg [8:0]  trig_capture;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr       <= 10'd0;
            frame_active <= 1'b0;
            frame_sent   <= 1'b0;
            adc_prev     <= 8'd128;
            zero_found   <= 1'b0;
            trig_capture <= 9'd0;
            trig_ptr     <= 9'd0;
        end else begin
            if (frame_start) begin
                wr_ptr       <= 10'd0;
                frame_active <= 1'b1;
                frame_sent   <= 1'b0;
                adc_prev     <= 8'd128;
                zero_found   <= 1'b0;
            end else if (frame_active && adc_valid && wr_ptr < 10'd512) begin
                buffer[wr_ptr] <= adc_sample;
                // 上升过零检测: 前一拍<128, 当前拍>=128
                if (!zero_found && adc_prev < 8'd128 && adc_sample >= 8'd128) begin
                    trig_capture <= wr_ptr[8:0];
                    zero_found   <= 1'b1;
                end
                adc_prev <= adc_sample;
                wr_ptr    <= wr_ptr + 1;
            end

            // 收满一帧: 锁存触发位置到输出端口
            if (wr_ptr == 10'd511 && adc_valid) begin
                frame_active <= 1'b0;
                trig_ptr     <= trig_capture;
            end
        end
    end

    //============================================================
    // SPI 发送状态机
    //============================================================
    localparam IDLE      = 2'd0;
    localparam SEND_HEAD = 2'd1;    // 发帧头 0xFF
    localparam SEND_DATA = 2'd2;    // 发 512 字节
    localparam SEND_TAIL = 2'd3;    // 发帧尾 0x00 0x00

    reg [1:0] state;
    reg [9:0] rd_ptr;       // 读指针 0~511
    reg [1:0] tail_cnt;     // 帧尾字节计数

    wire frame_ready = (wr_ptr == 10'd512);   // 512 点收完

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= IDLE;
            rd_ptr      <= 10'd0;
            tail_cnt    <= 2'd0;
            spi_tx_byte <= 8'd0;
            spi_tx_send <= 1'b0;
            spi_cs_ctrl <= 1'b0;
        end else begin
            spi_tx_send <= 1'b0;       // 默认脉冲低

            case (state)
                IDLE: begin
                    rd_ptr      <= 10'd0;
                    tail_cnt    <= 2'd0;
                    spi_cs_ctrl <= 1'b0;
                    if (frame_ready && !frame_sent) begin
                        state       <= SEND_HEAD;
                        frame_sent  <= 1'b1;      // 标记已发送,防止重发
                        spi_tx_byte <= 8'hFF;
                        spi_tx_send <= 1'b1;
                        spi_cs_ctrl <= 1'b1;      // CS开始拉低
                    end
                end

                SEND_HEAD: begin
                    spi_cs_ctrl <= 1'b1;
                    if (!spi_busy && !spi_tx_send) begin
                        state       <= SEND_DATA;
                        spi_tx_byte <= buffer[0];
                        spi_tx_send <= 1'b1;
                        rd_ptr      <= 10'd1;
                    end
                end

                SEND_DATA: begin
                    spi_cs_ctrl <= 1'b1;
                    if (!spi_busy && !spi_tx_send) begin
                        if (rd_ptr < 10'd512) begin
                            spi_tx_byte <= buffer[rd_ptr];
                            spi_tx_send <= 1'b1;
                            rd_ptr      <= rd_ptr + 1;
                        end else begin
                            // 发完 512 个，发帧尾
                            state       <= SEND_TAIL;
                            spi_tx_byte <= 8'h00;
                            spi_tx_send <= 1'b1;
                            tail_cnt    <= 2'd1;
                        end
                    end
                end

                SEND_TAIL: begin
                    spi_cs_ctrl <= 1'b1;
                    if (!spi_busy && !spi_tx_send) begin
                        if (tail_cnt < 2'd2) begin
                            spi_tx_byte <= 8'h00;
                            spi_tx_send <= 1'b1;
                            tail_cnt    <= tail_cnt + 1;
                        end else begin
                            state <= IDLE;
                        end
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

    // LCD 波形双口读取 (寄存器输出, 消除读写冲突毛刺)
    reg [7:0] lcd_rd_data_a_r, lcd_rd_data_b_r;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            lcd_rd_data_a_r <= 8'd0;
            lcd_rd_data_b_r <= 8'd0;
        end else begin
            lcd_rd_data_a_r <= buffer[lcd_rd_addr_a];
            lcd_rd_data_b_r <= buffer[lcd_rd_addr_b];
        end
    end
    assign lcd_rd_data_a = lcd_rd_data_a_r;
    assign lcd_rd_data_b = lcd_rd_data_b_r;

endmodule
