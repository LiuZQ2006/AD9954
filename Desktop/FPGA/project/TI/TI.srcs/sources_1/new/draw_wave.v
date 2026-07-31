`timescale 1ns / 1ps
//
// draw_wave: 基于基频显示1/N周期波形 + 线性插值 (修复版)
//

module draw_wave (
    input  wire        clk, rst_n,
    input  wire [9:0]  row, col,
    input  wire [13:0] bin1,        // 基频bin
    input  wire        mode,        // 0=1周期, 1=3周期
    input  wire [21:0] phase,       // 基频相位 (0~2^22-1 → 0~2π)

    output reg  [8:0]  bram_addr_a = 9'd0,
    output reg  [8:0]  bram_addr_b = 9'd0,
    input  wire [7:0]  bram_data_a, bram_data_b,

    output reg  [15:0] rgb565 = 16'h0000
);

    //============================================================
    // 周期计算: period = 8192 / bin1 (≤512)
    //   1T: 显示 buffer[0:period-1]
    //   3T: 显示 buffer[0:period-1] 循环3次 (地址模period)
    //============================================================
    wire [13:0] period_raw = (bin1 > 0) ? (14'd8192 / bin1) : 14'd512;
    wire [13:0] period     = (period_raw > 14'd512) ? 14'd512 : period_raw;
    wire [13:0] period_x2  = {period[12:0], 1'b0};             // period*2
    wire [13:0] period_x4  = {period[11:0], 2'b00};            // period*4
    wire [13:0] total_pts  = mode ? (period * 14'd3) : period;  // 不截断

    // 相位锁定: phase(0~2^22-1→0~2π) → buffer偏移量(0~period-1)
    wire [35:0] phase_prod   = phase * {22'd0, period};
    wire [13:0] phase_offset = phase_prod[35:22];               // / 2^22

    //============================================================
    // Stage1: col → 小数索引 (整数+分数)
    // 波形可见区 col≥240(560列), 映射到 [0, total_pts-1]
    //============================================================
    wire [9:0]  wave_col   = (col >= 10'd250) ? (col - 10'd250) : 10'd0;
    wire [23:0] col_ext    = {14'd0, wave_col};
    wire [31:0] idx_temp   = col_ext * {18'd0, total_pts};       // ≤ 549×1536 ≈ 843k
    wire [31:0] idx_scaled = (idx_temp * 10'd256) / 20'd550;     // 分数×256, 550可见列
    wire [13:0] idx_int    = idx_scaled[21:8];                    // 整数部分
    wire [7:0]  idx_frac   = idx_scaled[7:0];                    // 分数(0-255)

    // 地址模period循环 + 相位旋转锁定 (支持3T+锁相)
    wire [14:0] rotated  = {1'b0, idx_int} + {1'b0, phase_offset};
    wire [13:0] addr_a   = (rotated >= {1'b0, period_x4}) ? (rotated - {1'b0, period_x4}) :
                           (rotated >= {1'b0, period_x2}) ? (rotated - {1'b0, period_x2}) :
                           (rotated >= {1'b0, period})    ? (rotated - {1'b0, period})     : rotated[13:0];
    wire [13:0] next_a   = (addr_a >= period - 14'd1) ? 14'd0 : (addr_a + 14'd1);
    wire [13:0] idx_next = {1'b0, next_a};

    //============================================================
    // Stage2: 双级流水线 (BRAM读延迟1拍 → 数据和分数需对齐)
    //   Stage2a: 锁存地址 + idx_frac/row (与BRAM地址同步)
    //   Stage2b: 捕获BRAM数据 + 推进延迟后的 frac/row (与数据对齐)
    //============================================================
    reg [7:0]  smp_a, smp_b, frac_r;
    reg [9:0]  row_r;
    reg [7:0]  frac_p1, frac_p2;   // idx_frac: 1拍→2拍延迟 (匹配BRAM寄存器)
    reg [9:0]  row_p1, row_p2;     // row:      1拍→2拍延迟

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bram_addr_a <= 9'd0; bram_addr_b <= 9'd0;
            frac_p1     <= 8'd0;  frac_p2     <= 8'd0;
            row_p1      <= 10'd0; row_p2      <= 10'd0;
            smp_a       <= 8'd0;  smp_b       <= 8'd0;
            frac_r      <= 8'd0;  row_r       <= 10'd0;
        end else begin
            // Stage A: 设置BRAM地址 (循环映射, BRAM寄存器在adc_spi_packer捕获)
            bram_addr_a <= addr_a[8:0];
            bram_addr_b <= idx_next[8:0];
            frac_p1     <= idx_frac;
            row_p1      <= row;
            // Stage B: 捕获BRAM寄存器输出 + 推进延迟链
            smp_a       <= bram_data_a;
            smp_b       <= bram_data_b;
            frac_p2     <= frac_p1;
            row_p2      <= row_p1;
            // Stage C: 最终对齐 (数据/分数/行号均为2拍延迟)
            frac_r      <= frac_p2;
            row_r       <= row_p2;
        end
    end

    //============================================================
    // Stage3: 线性插值 + 画波
    // wave_val = (smp_a*(256-f) + smp_b*f + 128) >> 8
    //============================================================
    wire [15:0] val_a = {8'd0, smp_a} * (9'd256 - {1'b0, frac_r});
    wire [15:0] val_b = {8'd0, smp_b} * {1'b0, frac_r};
    wire [7:0]  wave_val_raw = (val_a + val_b + 16'd128) >> 8;

    // 跳变过滤器: 消除BRAM读写冲突导致的孤立毛刺
    // 9位运算防溢出, 阈值64 (方波边沿安全, 毛刺幅度远超64)
    reg [7:0] wave_val_raw_prev;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) wave_val_raw_prev <= 8'd128;
        else        wave_val_raw_prev <= wave_val_raw;
    end
    wire [8:0] raw_9  = {1'b0, wave_val_raw};
    wire [8:0] prev_9 = {1'b0, wave_val_raw_prev};
    wire [7:0] wave_val = (raw_9 > prev_9 + 9'd64)  ? wave_val_raw_prev :
                          (raw_9 + 9'd64 < prev_9)   ? wave_val_raw_prev :
                          wave_val_raw;

    wire is_neg = (wave_val < 8'd128);
    wire [8:0] abs_c = is_neg ? (9'd128 - wave_val) : (wave_val - 8'd128);
    // 缩放至波形显示区内: row 0~259 (draw_ctrl 定义)
    //   center=130, scale=120 → range [10,250]
    //   {7'd0, abs_c} 扩展为16位防截断: 128*120=15360 < 65535
    wire [15:0] prod   = {7'd0, abs_c} * 8'd120;
    wire [7:0]  scaled = prod / 8'd128;
    wire [9:0] wave_y = is_neg ? (10'd130 + scaled) : (10'd130 - scaled);

    wire on_wave = (row_r >= wave_y - 10'd1) && (row_r <= wave_y + 10'd1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            rgb565 <= 16'h0000;
        else
            rgb565 <= on_wave ? 16'h07E0 : 16'h0000;
    end
endmodule
