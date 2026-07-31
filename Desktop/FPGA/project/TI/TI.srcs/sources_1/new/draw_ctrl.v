`timescale 1ns / 1ps
//
// draw_ctrl: 左侧文字(col<200) + 右侧波形/频谱(col>=200)
//
module draw_ctrl (
    input  wire [9:0]  row, col,
    input  wire        de,
    input  wire [15:0] wave_pixel, text_pixel, spec_pixel,
    output wire [15:0] rgb565
);
    wire left_col  = (col < 10'd180);                     // 左180列=文字
    wire right_col = (col >= 10'd240);                    // 右560列=波形/频谱
    wire gap_col   = (col >= 10'd180 && col < 10'd240);   // 60列空白间隙
    wire top_half  = (row < 10'd280);                     // 上半=波形, 下半=频谱

    wire [15:0] pixel = gap_col   ? 16'h0000 :
                        left_col  ? text_pixel :
                        (top_half ? wave_pixel : spec_pixel);

    assign rgb565 = de ? pixel : 16'h0000;
endmodule
