`timescale 1ns / 1ps
//
// draw_text: 显示频率/Upp/Urms (用Calculate的bin/mag实时�??)
//
module draw_text (
    input  wire [9:0]  row, col,
    input  wire [13:0] bin1, bin2, bin3,
    input  wire [21:0] mag1, mag2, mag3,
    output wire [15:0] rgb565
);
    wire [5:0] char_x = col[9:4]; wire [5:0] char_y = row[9:5];   // 32px行距, 15行
    wire [3:0] col_lsb = col[3:0]; wire [4:0] row_lsb = row[4:0];  // 16px宽, 32px高

    // 数�?�计�??
    wire [12:0] f_khz = bin1[13:1];
    function [31:0] cal_upp; input [21:0] m;
        reg [31:0] p; begin
            if (m < 22'd1720) cal_upp = 32'd0;
            else begin p = (m * 32'd508) / 32'd25000; cal_upp = (p >= 32'd35) ? (p - 32'd35) : 32'd0; end
    end endfunction
    wire [31:0] u1_mv = cal_upp(mag1);
    wire [31:0] u2_mv = cal_upp(mag2);
    wire [31:0] u3_mv = cal_upp(mag3);
    wire [31:0] ur_mv = (u1_mv * 32'd3536) / 32'd10000;

    // 频率: "XXX.XkHz"
    wire [3:0] f3=f_khz/1000, f2=(f_khz%1000)/100, f1=(f_khz%100)/10, f0=f_khz%10;

    // 电压: "X.XXV" 固定格式 (V.dddV)
    wire [3:0] v1_int=u1_mv/1000, v1_d1=(u1_mv%1000)/100, v1_d2=(u1_mv%100)/10;
    wire [3:0] v2_int=u2_mv/1000, v2_d1=(u2_mv%1000)/100, v2_d2=(u2_mv%100)/10;
    wire [3:0] v3_int=u3_mv/1000, v3_d1=(u3_mv%1000)/100, v3_d2=(u3_mv%100)/10;
    wire [3:0] vr_int=ur_mv/1000, vr_d1=(ur_mv%1000)/100, vr_d2=(ur_mv%100)/10;
    function [7:0] d2a; input [3:0] n; begin d2a = (n<=9)?(8'd48+n):8'd32; end endfunction

    // 6行文字 (大字32px, 行间距16px, P1/Urms互换)
    wire [7:0] l0[0:19], l1[0:19], l2[0:19], l3[0:19], l4[0:19], l5[0:19];
    // Line0: "Freq:XXX.XkHz"
    assign l0[0]="F";assign l0[1]="r";assign l0[2]="e";assign l0[3]="q";assign l0[4]=":";
    assign l0[5]=(f_khz>=1000)?d2a(f3):(f_khz>=100)?d2a(f2):" ";
    assign l0[6]=(f_khz>=1000)?d2a(f2):(f_khz>=100)?d2a(f1):d2a(f1);
    assign l0[7]=(f_khz>=1000)?d2a(f1):d2a(f0);
    assign l0[8]=".";assign l0[9]=d2a(f0);assign l0[10]="k";assign l0[11]="H";assign l0[12]="z";
    // Line1: "Urms:X.XXV" (原Line2, 与P1互换)
    assign l1[0]="U";assign l1[1]="r";assign l1[2]="m";assign l1[3]="s";assign l1[4]=":";
    assign l1[5]=d2a(vr_int);assign l1[6]=".";assign l1[7]=d2a(vr_d1);assign l1[8]=d2a(vr_d2);assign l1[9]="V";
    // Line2: "P1: X.XXV" (原Line1)
    assign l2[0]="P";assign l2[1]="1";assign l2[2]=":";assign l2[3]=" ";
    assign l2[4]=d2a(v1_int);assign l2[5]=".";assign l2[6]=d2a(v1_d1);assign l2[7]=d2a(v1_d2);assign l2[8]="V";
    // Line3: "P2: X.XXV"
    assign l3[0]="P";assign l3[1]="2";assign l3[2]=":";assign l3[3]=" ";
    assign l3[4]=d2a(v2_int);assign l3[5]=".";assign l3[6]=d2a(v2_d1);assign l3[7]=d2a(v2_d2);assign l3[8]="V";
    // Line4: "P3: X.XXV"
    assign l4[0]="P";assign l4[1]="3";assign l4[2]=":";assign l4[3]=" ";
    assign l4[4]=d2a(v3_int);assign l4[5]=".";assign l4[6]=d2a(v3_d1);assign l4[7]=d2a(v3_d2);assign l4[8]="V";
    // Line5: "Mode:3T"
    assign l5[0]="M";assign l5[1]="o";assign l5[2]="d";assign l5[3]="e";assign l5[4]=":";
    assign l5[5]="3";assign l5[6]="T";

    // 大字: 16×32点阵 (宽不变, 高2倍), 行距32px
    wire [5:0] line = (char_y==6'd0) ? 6'd0 :    // Freq   row 0-31
                      (char_y==6'd2) ? 6'd1 :    // Urms   row 64-95
                      (char_y==6'd4) ? 6'd2 :    // P1     row 128-159
                      (char_y==6'd6) ? 6'd3 :    // P2     row 192-223
                      (char_y==6'd8) ? 6'd4 :    // P3     row 256-287
                      (char_y==6'd10)? 6'd5 : 6'd63;  // Mode row 320-351
    wire [7:0] ascii = (line==0)?l0[char_x]:(line==1)?l1[char_x]:(line==2)?l2[char_x]:
                       (line==3)?l3[char_x]:(line==4)?l4[char_x]:(line==5)?l5[char_x]:" ";
    wire [7:0] rom_out;
    char_rom u_rom(.ascii(ascii),.row_in({1'b0,row_lsb[4:2]}),.pixels(rom_out));
    wire pixel_on = (row_lsb<6'd32) && rom_out[col_lsb[3:1]^3'd7];
    assign rgb565 = pixel_on ? 16'hFFFF : 16'h0000;
endmodule
