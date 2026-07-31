`timescale 1ns / 1ps
//
// LCD 时序发生器: 800×480@60Hz, 50MHz PCLK
// 生成 VSYNC/HSYNC/DE + 当前行列坐标
//

module lcd_timing (
    input  wire        clk,        // 50MHz
    input  wire        rst_n,

    output reg         vsync,      // 帧同步
    output reg         hsync,      // 行同步
    output reg         de,         // 数据有效
    output reg  [9:0]  row,        // 当前行 (0-479)
    output reg  [9:0]  col         // 当前列 (0-799)
);

    //============================================================
    // 时序参数 (50MHz PCLK, ~60Hz 刷新)
    //============================================================
    localparam H_ACTIVE  = 800;
    localparam H_FRONT   = 40;
    localparam H_SYNC    = 128;
    localparam H_BACK    = 72;
    localparam H_TOTAL   = H_ACTIVE + H_FRONT + H_SYNC + H_BACK;  // 1040

    localparam V_ACTIVE  = 480;
    localparam V_FRONT   = 23;
    localparam V_SYNC    = 2;
    localparam V_BACK    = 25;
    localparam V_TOTAL   = V_ACTIVE + V_FRONT + V_SYNC + V_BACK;  // 530

    // 50MHz / (1040*800) ≈ 60.1 Hz

    //============================================================
    // 行列计数器
    //============================================================
    reg [10:0] h_cnt;   // 0 ~ H_TOTAL-1
    reg [9:0]  v_cnt;   // 0 ~ V_TOTAL-1

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            h_cnt <= 11'd0;
            v_cnt <= 10'd0;
        end else begin
            if (h_cnt == H_TOTAL - 1) begin
                h_cnt <= 11'd0;
                if (v_cnt == V_TOTAL - 1)
                    v_cnt <= 10'd0;
                else
                    v_cnt <= v_cnt + 10'd1;
            end else begin
                h_cnt <= h_cnt + 11'd1;
            end
        end
    end

    //============================================================
    // 同步信号
    //============================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            vsync <= 1'b0;
            hsync <= 1'b0;
            de    <= 1'b0;
            row   <= 10'd0;
            col   <= 10'd0;
        end else begin
            // HSYNC: 在 hsync 区间拉低
            hsync <= !(h_cnt >= H_ACTIVE + H_FRONT &&
                       h_cnt < H_ACTIVE + H_FRONT + H_SYNC);

            // VSYNC: 在 vsync 区间拉低
            vsync <= !(v_cnt >= V_ACTIVE + V_FRONT &&
                       v_cnt < V_ACTIVE + V_FRONT + V_SYNC);

            // DE: 只在有效显示区拉高
            de <= (h_cnt < H_ACTIVE) && (v_cnt < V_ACTIVE);

            // 行列坐标 (提前供 draw 模块使用)
            if (h_cnt < H_ACTIVE && v_cnt < V_ACTIVE) begin
                col <= h_cnt[9:0];
                row <= v_cnt[9:0];
            end else begin
                col <= 10'd0;
                row <= 10'd0;
            end
        end
    end

endmodule
