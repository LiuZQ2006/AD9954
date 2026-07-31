`timescale 1ns / 1ps
// draw_spectrum: 频谱柱状�? (全高200�?, 紧凑对称间距)
module draw_spectrum (
    input  wire [9:0]  row, col,
    input  wire [21:0] mag1, mag2, mag3,
    output wire [15:0] rgb565
);
    wire [9:0] bottom = 10'd479;
    wire [9:0] max_h  = 10'd220;    // 更高
    localparam MAX_MAG = 22'd200000;

    function [9:0] get_h(input [21:0] m);
        reg [31:0] prod;
    begin
        if (m > MAX_MAG) get_h = max_h;
        else if (m == 0) get_h = 10'd0;
        else begin
            prod = m * 32'd220;          // 32位乘防溢�?
            get_h = prod / MAX_MAG;
            if (get_h < 2) get_h = 10'd2;
        end
    end
    endfunction

    wire [9:0] h1=get_h(mag1), h2=get_h(mag2), h3=get_h(mag3);
    wire [9:0] top1=(h1>bottom)?10'd0:(bottom-h1+1);
    wire [9:0] top2=(h2>bottom)?10'd0:(bottom-h2+1);
    wire [9:0] top3=(h3>bottom)?10'd0:(bottom-h3+1);

    // 更窄40px�?, 均匀分布
    wire in_bar1=(col>=280&&col<320)&&(row>=top1&&row<=bottom);
    wire in_bar2=(col>=420&&col<460)&&(row>=top2&&row<=bottom);
    wire in_bar3=(col>=560&&col<600)&&(row>=top3&&row<=bottom);
    wire baseline=(row==bottom);

    assign rgb565=in_bar1?16'h001F:in_bar2?16'h07E0:in_bar3?16'hF800:baseline?16'hFFFF:16'h0000;
endmodule
