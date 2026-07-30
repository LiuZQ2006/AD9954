`timescale 1ns / 1ps
//
// UART_TX: 纯串口发送模�?
//   波特�? 460800, 8N1, 50MHz clk
//   输入: tx_byte + tx_send脉冲 �? 输出: tx 引脚
//

module UART_TX (
    input  wire        clk,           // 50MHz
    input  wire        rst_n,

    input  wire [7:0]  tx_byte,       // 待发字节
    input  wire        tx_send,       // 脉冲: 发一个字�?

    output reg         tx,            // TX 引脚
    output reg         busy           // �?: 正在发�??
);

    //============================================================
    // 波特�?: 50MHz / 460800 �? 108.5 �? 109 �?/bit
    //   实际 50M/109 = 458716, 误差 -0.45%
    //============================================================
    //localparam BAUD_CNT = 16'd109;
    localparam BAUD_CNT = 16'd195;  // 

    //============================================================
    // 寄存�?
    //============================================================
    reg  [3:0]  bit_cnt;      // 当前 bit (0=start, 1~8=data, 9=stop)
    reg  [15:0] baud_cnt;     // 波特率分�?
    reg  [9:0]  shift_reg;    // 移位寄存�?: {stop(1), data[7:0], start(0)}
    reg         sending;      // 正在发�??

    //============================================================
    // 发�?�状态机
    //============================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx       <= 1'b1;       // 空闲高电�?
            busy     <= 1'b0;
            sending  <= 1'b0;
            bit_cnt  <= 4'd0;
            baud_cnt <= 16'd0;
            shift_reg <= 10'd0;
        end
        else begin
            // 空闲�?: �? tx_send
            if (!sending) begin
                busy <= 1'b0;
                if (tx_send) begin
                    busy      <= 1'b1;
                    sending   <= 1'b1;
                    // 加载移位寄存�?: stop(1) | data | start(0)
                    shift_reg <= {1'b1, tx_byte, 1'b0};
                    bit_cnt   <= 4'd0;
                    baud_cnt  <= 16'd0;
                    tx        <= 1'b0;     // Start bit
                end
            end

            // 发�?�中: 每个 bit 持续 BAUD_CNT �?
            else begin
                if (baud_cnt < BAUD_CNT - 1) begin
                    baud_cnt <= baud_cnt + 16'd1;
                end
                else begin
                    baud_cnt <= 16'd0;
                    if (bit_cnt < 4'd9) begin
                        bit_cnt <= bit_cnt + 4'd1;
                        tx <= shift_reg[bit_cnt + 1];
                    end
                    else begin
                        // 发完, 回到空闲
                        sending <= 1'b0;
                        tx      <= 1'b1;
                    end
                end
            end
        end
    end

endmodule
