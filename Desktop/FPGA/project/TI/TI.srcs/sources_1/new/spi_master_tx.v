`timescale 1ns / 1ps
//
// SPI Master TX Only — 25MHz, Mode 0 (CPOL=0, CPHA=0)
// sys_clk = 50MHz, SCLK = sys_clk / 2
// 只发不收 (MOSI only, no MISO)
//

module spi_master_tx (
    input  wire        clk,           // 50MHz
    input  wire        rst_n,

    input  wire [7:0]  tx_byte,       // 待发字节
    input  wire        tx_send,       // 脉冲: 发一个字节
    output reg         tx_done,       // 脉冲: 发送完成
    output reg         busy,          // 正在发送
    input  wire        cs_ctrl,       // 1: CS拉低, 0: CS拉高 (由packer控制)

    output wire        sclk,          // SPI 时钟 25MHz
    output reg         mosi,          // SPI 数据
    output wire        cs_n           // SPI 片选 (低有效)
);

    //============================================================
    // SCLK = clk / 2 = 25MHz, 仅发送时翻转, 空闲保持低 (Mode 0)
    //============================================================
    reg sclk_reg;
    always @(posedge clk or negedge rst_n)
        if (!rst_n)
            sclk_reg <= 1'b0;
        else if (sending)
            sclk_reg <= ~sclk_reg;
        else
            sclk_reg <= 1'b0;      // 空闲低 (Mode 0)

    assign sclk = sclk_reg;
    assign cs_n = ~cs_ctrl;        // packer控制: cs_ctrl=1 → cs_n=0

    //============================================================
    // SCLK 边沿检测 (Mode0: 上升沿采样, 下降沿换数据)
    //============================================================
    reg sclk_d;
    wire sclk_rise;
    wire sclk_fall;
    always @(posedge clk) sclk_d <= sclk_reg;
    assign sclk_rise = sclk_reg && !sclk_d;
    assign sclk_fall = !sclk_reg && sclk_d;

    //============================================================
    // 状态机
    //============================================================
    reg [2:0] bit_cnt;      // 当前 bit (0=start?, 0~7=data, 8=done)
    reg [7:0] shift_reg;    // 移位寄存器
    reg       sending;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mosi       <= 1'b0;
            busy       <= 1'b0;
            sending    <= 1'b0;
            bit_cnt    <= 3'd0;
            shift_reg  <= 8'd0;
            tx_done    <= 1'b0;
        end else begin
            tx_done <= 1'b0;    // pulse default

            if (!sending) begin
                busy <= 1'b0;
                if (tx_send) begin
                    busy      <= 1'b1;
                    sending   <= 1'b1;
                    shift_reg <= tx_byte;    // 加载数据
                    bit_cnt   <= 3'd0;
                    mosi      <= tx_byte[7]; // MSB first
                end
            end else begin
                // Mode 0: 下降沿换数据, 上升沿被从机采样
                if (sclk_fall && bit_cnt < 3'd7) begin
                    bit_cnt <= bit_cnt + 1;
                    mosi <= shift_reg[6 - bit_cnt];  // 下一个bit
                end
                // 第8个上升沿(bit_cnt=7): 从机已采样最后1bit, 发完
                if (sclk_rise && bit_cnt == 3'd7) begin
                    sending <= 1'b0;
                    busy    <= 1'b0;
                    tx_done <= 1'b1;
                end
            end
        end
    end

endmodule
