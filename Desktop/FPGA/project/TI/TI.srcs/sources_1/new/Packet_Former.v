`timescale 1ns / 1ps
//
// Packet_Former: 峰值数据打包模块
//   格式: 0xAA | 3*(bin(2B,LE) + mag(4B,LE) + phase(4B,LE)) | XOR | 0xFF
//   包长: 33 字节
//   不足 3 个峰值的填 0
//

module Packet_Former (
    input  wire        clk,
    input  wire        rst_n,

    // 来自 Calculate 的峰值数据
    input  wire        frame_complete,
    input  wire [13:0] bin1, bin2, bin3,
    input  wire [21:0] mag1, mag2, mag3,
    input  wire [21:0] phase1, phase2, phase3,

    // 发往 UART_TX
    output reg  [7:0]  tx_byte,
    output reg         tx_send,
    input  wire        uart_busy
);

    //============================================================
    // 边沿检测
    //============================================================
    reg frame_complete_d;
    wire frame_posedge;
    assign frame_posedge = frame_complete && !frame_complete_d;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            frame_complete_d <= 1'b0;
        else
            frame_complete_d <= frame_complete;
    end

    //============================================================
    // 数据锁存 (frame_complete 上升沿时抓取)
    //============================================================
    reg [31:0] mag1_l,  mag2_l,  mag3_l;   // 22→32 符号扩展
    reg [31:0] ph1_l,   ph2_l,   ph3_l;    // 22→32 符号扩展
    reg [15:0] bin1_l,  bin2_l,  bin3_l;   // 14→16 零扩展

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mag1_l  <= 32'd0; mag2_l  <= 32'd0; mag3_l  <= 32'd0;
            ph1_l   <= 32'd0; ph2_l   <= 32'd0; ph3_l   <= 32'd0;
            bin1_l  <= 16'd0; bin2_l  <= 16'd0; bin3_l  <= 16'd0;
        end
        else if (frame_posedge) begin
            // 22-bit 有符号 → 32-bit 符号扩展
            mag1_l  <= {{10{mag1[21]}}, mag1};
            mag2_l  <= {{10{mag2[21]}}, mag2};
            mag3_l  <= {{10{mag3[21]}}, mag3};
            ph1_l   <= {{10{phase1[21]}}, phase1};
            ph2_l   <= {{10{phase2[21]}}, phase2};
            ph3_l   <= {{10{phase3[21]}}, phase3};
            // 14-bit bin → 16-bit 零扩展
            bin1_l  <= {2'd0, bin1};
            bin2_l  <= {2'd0, bin2};
            bin3_l  <= {2'd0, bin3};
        end
    end

    //============================================================
    // 状态机
    //============================================================
    localparam IDLE   = 2'b00;
    localparam SEND   = 2'b01;
    localparam DONE   = 2'b10;

    reg [1:0] state, next_state;
    reg [5:0] byte_idx;       // 0~32
    reg [7:0] xor_acc;        // XOR 累加器

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            state <= IDLE;
        else
            state <= next_state;
    end

    always @(*) begin
        next_state = state;
        case (state)
            IDLE: if (frame_posedge) next_state = SEND;
            SEND: if (byte_idx == 6'd33) next_state = DONE;
            DONE: next_state = IDLE;
            default: next_state = IDLE;
        endcase
    end

    //============================================================
    // 组合逻辑: 根据 byte_idx 选字节 (tx_byte 和 XOR 共用,避免错位)
    //============================================================
    reg [7:0] next_byte;

    always @(*) begin
        case (byte_idx)
            //==== 帧头 ====
            6'd0:  next_byte = 8'hAA;

            //==== 峰值1: bin(2B LE) + mag(4B LE) + phase(4B LE) ====
            6'd1:  next_byte = bin1_l[7:0];
            6'd2:  next_byte = bin1_l[15:8];
            6'd3:  next_byte = mag1_l[7:0];
            6'd4:  next_byte = mag1_l[15:8];
            6'd5:  next_byte = mag1_l[23:16];
            6'd6:  next_byte = mag1_l[31:24];
            6'd7:  next_byte = ph1_l[7:0];
            6'd8:  next_byte = ph1_l[15:8];
            6'd9:  next_byte = ph1_l[23:16];
            6'd10: next_byte = ph1_l[31:24];

            //==== 峰值2 ====
            6'd11: next_byte = bin2_l[7:0];
            6'd12: next_byte = bin2_l[15:8];
            6'd13: next_byte = mag2_l[7:0];
            6'd14: next_byte = mag2_l[15:8];
            6'd15: next_byte = mag2_l[23:16];
            6'd16: next_byte = mag2_l[31:24];
            6'd17: next_byte = ph2_l[7:0];
            6'd18: next_byte = ph2_l[15:8];
            6'd19: next_byte = ph2_l[23:16];
            6'd20: next_byte = ph2_l[31:24];

            //==== 峰值3 ====
            6'd21: next_byte = bin3_l[7:0];
            6'd22: next_byte = bin3_l[15:8];
            6'd23: next_byte = mag3_l[7:0];
            6'd24: next_byte = mag3_l[15:8];
            6'd25: next_byte = mag3_l[23:16];
            6'd26: next_byte = mag3_l[31:24];
            6'd27: next_byte = ph3_l[7:0];
            6'd28: next_byte = ph3_l[15:8];
            6'd29: next_byte = ph3_l[23:16];
            6'd30: next_byte = ph3_l[31:24];

            //==== XOR 校验: 用累加器当前值 ====
            6'd31: next_byte = xor_acc;

            //==== 帧尾 ====
            6'd32: next_byte = 8'hFF;

            default: next_byte = 8'h00;
        endcase
    end

    //============================================================
    // 时序逻辑: 发送控制
    //============================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            byte_idx <= 6'd0;
            tx_byte  <= 8'd0;
            tx_send  <= 1'b0;
            xor_acc  <= 8'd0;
        end
        else begin
            case (state)
                IDLE: begin
                    byte_idx <= 6'd0;
                    tx_send  <= 1'b0;
                    xor_acc  <= 8'd0;
                end

                SEND: begin
                    if (!uart_busy && !tx_send) begin
                        // 用组合逻辑选好的字节，tx_byte 和 XOR 取同一值
                        tx_byte <= next_byte;

                        // XOR 累加 (数据字节 1~30)
                        if (byte_idx >= 6'd1 && byte_idx <= 6'd30)
                            xor_acc <= xor_acc ^ next_byte;

                        tx_send  <= 1'b1;
                        byte_idx <= byte_idx + 6'd1;
                    end
                    else begin
                        tx_send <= 1'b0;
                    end
                end

                DONE: begin
                    tx_send <= 1'b0;
                end
            endcase
        end
    end

endmodule
