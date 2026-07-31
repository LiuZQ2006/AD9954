`timescale 1ns / 1ps
// draw_spectrum: 频谱柱状图 + 频率/幅值标注
module draw_spectrum (
    input  wire [9:0]  row, col,
    input  wire [13:0] bin1, bin2, bin3,
    input  wire [21:0] mag1, mag2, mag3,
    output wire [15:0] rgb565
);
    //============================================================
    // 柱状图 (不变)
    //============================================================
    wire [9:0] bottom = 10'd479;
    wire [9:0] max_h  = 10'd220;
    localparam MAX_MAG = 22'd200000;

    function [9:0] get_h(input [21:0] m);
        reg [31:0] prod;
    begin
        if (m > MAX_MAG) get_h = max_h;
        else if (m == 0) get_h = 10'd0;
        else begin
            prod = m * 32'd220;
            get_h = prod / MAX_MAG;
            if (get_h < 2) get_h = 10'd2;
        end
    end
    endfunction

    wire [9:0] h1=get_h(mag1), h2=get_h(mag2), h3=get_h(mag3);
    wire [9:0] top1=(h1>bottom)?10'd0:(bottom-h1+1);
    wire [9:0] top2=(h2>bottom)?10'd0:(bottom-h2+1);
    wire [9:0] top3=(h3>bottom)?10'd0:(bottom-h3+1);

    wire in_bar1=(col>=280&&col<320)&&(row>=top1&&row<=bottom);
    wire in_bar2=(col>=420&&col<460)&&(row>=top2&&row<=bottom);
    wire in_bar3=(col>=560&&col<600)&&(row>=top3&&row<=bottom);
    wire baseline=(row==bottom);
    wire bar_pixel = in_bar1||in_bar2||in_bar3||baseline;
    wire [15:0] bar_rgb = in_bar1?16'h001F:in_bar2?16'h07E0:in_bar3?16'hF800:baseline?16'hFFFF:16'h0000;

    //============================================================
    // 频率转换: bin * 0.5kHz * 10 = 十分之一kHz
    //============================================================
    wire [16:0] f1_10 = {3'd0, bin1} * 5'd5;
    wire [16:0] f2_10 = {3'd0, bin2} * 5'd5;
    wire [16:0] f3_10 = {3'd0, bin3} * 5'd5;
    wire [3:0] f1_100=(f1_10/1000),     f1_10k=((f1_10%1000)/100),
               f1_1k =((f1_10%100)/10), f1_01k=(f1_10%10);
    wire [3:0] f2_100=(f2_10/1000),     f2_10k=((f2_10%1000)/100),
               f2_1k =((f2_10%100)/10), f2_01k=(f2_10%10);
    wire [3:0] f3_100=(f3_10/1000),     f3_10k=((f3_10%1000)/100),
               f3_1k =((f3_10%100)/10), f3_01k=(f3_10%10);

    //============================================================
    // 幅值转换: mag→mVpp÷38=振幅mV (19倍运放, 峰峰值→幅度/2)
    //============================================================
    function [15:0] to_mv_pp(input [21:0] m);
        reg [31:0] p;
    begin
        if (m < 22'd1720) to_mv_pp = 16'd0;
        else begin
            p = (m * 32'd508) / 32'd25000;
            to_mv_pp = (p >= 32'd35) ? (p[15:0] - 16'd35) : 16'd0;
        end
    end
    endfunction
    wire [15:0] v1_mv_pp=to_mv_pp(mag1), v2_mv_pp=to_mv_pp(mag2), v3_mv_pp=to_mv_pp(mag3);
    wire [15:0] v1_mv=v1_mv_pp/16'd38, v2_mv=v2_mv_pp/16'd38, v3_mv=v3_mv_pp/16'd38;
    wire [3:0] v1_k=v1_mv/1000, v1_h=(v1_mv%1000)/100, v1_t=(v1_mv%100)/10, v1_u=v1_mv%10;
    wire [3:0] v2_k=v2_mv/1000, v2_h=(v2_mv%1000)/100, v2_t=(v2_mv%100)/10, v2_u=v2_mv%10;
    wire [3:0] v3_k=v3_mv/1000, v3_h=(v3_mv%1000)/100, v3_t=(v3_mv%100)/10, v3_u=v3_mv%10;

    function [7:0] d2a; input [3:0] n; begin d2a=(n<=9)?(8'd48+n):8'd32; end endfunction

    //============================================================
    // 文字渲染 (char_rom, 16×16点阵)
    //============================================================
    wire [4:0] r_lsb=row[4:0];
    wire [3:0] c_lsb=col[3:0];
    wire [5:0] c_x=col[9:4];      // 字符列 0-49
    wire [5:0] c_y=row[9:5];      // 字符行 0-14

    // 频率文字 (row 448~479, c_y=14): "XXX.XK" 6字符含K
    wire f_row    = (c_y == 6'd14);
    wire f1_col   = (c_x >= 6'd16 && c_x <= 6'd21);  // 6 chars
    wire f2_col   = (c_x >= 6'd26 && c_x <= 6'd31);
    wire f3_col   = (c_x >= 6'd33 && c_x <= 6'd38);
    wire [2:0] f1_idx = c_x[2:0] - 3'd0;  // rel 0-5
    wire [2:0] f2_idx = c_x[2:0] - 3'd2;
    wire [2:0] f3_idx = c_x[2:0] - 3'd1;

    wire [7:0] f1_ascii = (f1_idx==0)?((f1_100>0)?d2a(f1_100):" "):
                          (f1_idx==1)?((f1_100>0||f1_10k>0)?d2a(f1_10k):" "):
                          (f1_idx==2)?d2a(f1_1k):
                          (f1_idx==3)?".":d2a(f1_01k);
    wire [7:0] f2_ascii = (f2_idx==0)?((f2_100>0)?d2a(f2_100):" "):
                          (f2_idx==1)?((f2_100>0||f2_10k>0)?d2a(f2_10k):" "):
                          (f2_idx==2)?d2a(f2_1k):
                          (f2_idx==3)?".":d2a(f2_01k);
    wire [7:0] f3_ascii = (f3_idx==0)?((f3_100>0)?d2a(f3_100):" "):
                          (f3_idx==1)?((f3_100>0||f3_10k>0)?d2a(f3_10k):" "):
                          (f3_idx==2)?d2a(f3_1k):
                          (f3_idx==3)?".":d2a(f3_01k);
    // K后缀(第5个字符)
    wire [7:0] f1_ascii_k = (f1_idx==5)?"K":f1_ascii;
    wire [7:0] f2_ascii_k = (f2_idx==5)?"K":f2_ascii;
    wire [7:0] f3_ascii_k = (f3_idx==5)?"K":f3_ascii;

    // 幅值文字 (row 288~319, c_y=9): "XXXXmV" 6字符 (振幅mV=÷38)
    wire a_row    = (c_y == 6'd9);
    wire a1_col   = (c_x >= 6'd15 && c_x <= 6'd20);  // 6 chars
    wire a2_col   = (c_x >= 6'd25 && c_x <= 6'd30);
    wire a3_col   = (c_x >= 6'd33 && c_x <= 6'd38);
    wire [2:0] a1_idx = c_x[2:0] - 3'd7;
    wire [2:0] a2_idx = c_x[2:0] - 3'd1;
    wire [2:0] a3_idx = c_x[2:0] - 3'd1;

    wire [7:0] a1_ascii = (a1_idx==0)?((v1_k>0)?d2a(v1_k):" "):
                          (a1_idx==1)?((v1_k>0||v1_h>0)?d2a(v1_h):" "):
                          (a1_idx==2)?((v1_k>0||v1_h>0||v1_t>0)?d2a(v1_t):" "):
                          (a1_idx==3)?d2a(v1_u):
                          (a1_idx==4)?"m":"V";
    wire [7:0] a2_ascii = (a2_idx==0)?((v2_k>0)?d2a(v2_k):" "):
                          (a2_idx==1)?((v2_k>0||v2_h>0)?d2a(v2_h):" "):
                          (a2_idx==2)?((v2_k>0||v2_h>0||v2_t>0)?d2a(v2_t):" "):
                          (a2_idx==3)?d2a(v2_u):
                          (a2_idx==4)?"m":"V";
    wire [7:0] a3_ascii = (a3_idx==0)?((v3_k>0)?d2a(v3_k):" "):
                          (a3_idx==1)?((v3_k>0||v3_h>0)?d2a(v3_h):" "):
                          (a3_idx==2)?((v3_k>0||v3_h>0||v3_t>0)?d2a(v3_t):" "):
                          (a3_idx==3)?d2a(v3_u):
                          (a3_idx==4)?"m":"V";

    // 选择当前像素的ASCII字符
    wire [7:0] ascii = (f_row && f1_col) ? f1_ascii_k :
                       (f_row && f2_col) ? f2_ascii_k :
                       (f_row && f3_col) ? f3_ascii_k :
                       (a_row && a1_col) ? a1_ascii :
                       (a_row && a2_col) ? a2_ascii :
                       (a_row && a3_col) ? a3_ascii : 8'd32;

    wire [7:0] rom_out;
    char_rom u_rom(.ascii(ascii),.row_in({1'b0,r_lsb[3:1]}),.pixels(rom_out));
    wire text_on = (r_lsb<5'd16) && rom_out[c_lsb[3:1]^3'd7] && ((f_row)||(a_row));

    assign rgb565 = text_on ? 16'hFFFF : bar_pixel ? bar_rgb : 16'h0000;
endmodule
