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
    output wire [7:0]  lcd_rd_data_b
);

    //============================================================
    // BRAM: 双缓冲 2×512×8bit (分布式RAM)
    //   buffer_a/b: 交替写入/显示, 消除读写撕裂
    //============================================================
    (* ram_style = "distributed" *) reg [7:0] buffer_a [0:511];
    (* ram_style = "distributed" *) reg [7:0] buffer_b [0:511];
    reg [9:0] wr_ptr;           // 写指针 0~511
    reg       frame_active;
    reg       frame_sent;        // 防止重复发送同一帧
    reg       wr_buf_sel;        // 当前写入哪个buffer: 0=a, 1=b
    reg       display_sel;       // 当前显示哪个buffer: 0=a, 1=b

    // 写缓冲选择: 写到非显示buffer
    wire wr_to_b = (wr_buf_sel == 1'b1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr       <= 10'd0;
            frame_active <= 1'b0;
            frame_sent   <= 1'b0;
            display_sel  <= 1'b0;
            wr_buf_sel   <= 1'b0;
        end else begin
            if (frame_start) begin
                wr_ptr       <= 10'd0;
                frame_active <= 1'b1;
                frame_sent   <= 1'b0;
                wr_buf_sel   <= ~display_sel;   // 写到当前非显示buffer
            end else if (frame_active && adc_valid && wr_ptr < 10'd512) begin
                if (wr_to_b) buffer_b[wr_ptr] <= adc_sample;
                else         buffer_a[wr_ptr] <= adc_sample;
                wr_ptr <= wr_ptr + 1;
            end

            // 收满512点: 交换显示buffer (新填满→显示)
            if (wr_ptr == 10'd511 && adc_valid) begin
                display_sel   <= wr_buf_sel;
                frame_active  <= 1'b0;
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
                        spi_tx_byte <= display_sel ? buffer_b[0] : buffer_a[0];
                        spi_tx_send <= 1'b1;
                        rd_ptr      <= 10'd1;
                    end
                end

                SEND_DATA: begin
                    spi_cs_ctrl <= 1'b1;
                    if (!spi_busy && !spi_tx_send) begin
                        if (rd_ptr < 10'd512) begin
                            spi_tx_byte <= display_sel ? buffer_b[rd_ptr] : buffer_a[rd_ptr];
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

    // LCD 波形双口读取 (从显示buffer读, 寄存器输出消除毛刺)
    reg [7:0] lcd_rd_data_a_r, lcd_rd_data_b_r;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            lcd_rd_data_a_r <= 8'd0;
            lcd_rd_data_b_r <= 8'd0;
        end else begin
            lcd_rd_data_a_r <= display_sel ? buffer_b[lcd_rd_addr_a] : buffer_a[lcd_rd_addr_a];
            lcd_rd_data_b_r <= display_sel ? buffer_b[lcd_rd_addr_b] : buffer_a[lcd_rd_addr_b];
        end
    end
    assign lcd_rd_data_a = lcd_rd_data_a_r;
    assign lcd_rd_data_b = lcd_rd_data_b_r;

endmodule
