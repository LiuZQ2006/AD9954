`timescale 1ns / 1ps
//
// LCD 点亮测试: 彩色条纹 (�?/�?/�?/�?/�?)
//

module lcd_test (
    input  wire        sys_clk,    // 50MHz
    input  wire        sys_rst_n,

    // LCD 接口 (RGB888: R[7:0], G[7:0], B[7:0], 板子B在[23:16]G在[15:8]R在[7:0])
    output wire [7:0]  lcd_r,
    output wire [7:0]  lcd_g,
    output wire [7:0]  lcd_b,
    output wire        lcd_vsync,
    output wire        lcd_hsync,
    output wire        lcd_de,
    output wire        lcd_pclk,
    output wire        lcd_bl       // 背光常亮
);

    assign lcd_pclk = sys_clk;      // 50MHz 直接驱动
    assign lcd_bl   = 1'b1;         // 背光常亮

    // 时序发生器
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

    // 测试图案: 按列分色�?
    // col 0-159: �?, 160-319: �?, 320-479: �?,
    // 480-639: �?, 640-799: �?
    wire [15:0] rgb565;
    assign rgb565 = (col < 160) ? 16'hF800 :   // �?
                    (col < 320) ? 16'h07E0 :   // �?
                    (col < 480) ? 16'h001F :   // �?
                    (col < 640) ? 16'hFFFF :   // �?
                                  16'h0000 ;   // �?

    // RGB565 �? RGB888 扩展
    wire [4:0] r5 = de ? rgb565[15:11] : 5'd0;
    wire [5:0] g6 = de ? rgb565[10:5]  : 6'd0;
    wire [4:0] b5 = de ? rgb565[4:0]   : 5'd0;

    assign lcd_r = {r5, r5[4:2]};       // 5�?8: 高位复制低位
    assign lcd_g = {g6, g6[5:4]};       // 6�?8
    assign lcd_b = {b5, b5[4:2]};       // 5�?8
    assign lcd_de = de;

endmodule
