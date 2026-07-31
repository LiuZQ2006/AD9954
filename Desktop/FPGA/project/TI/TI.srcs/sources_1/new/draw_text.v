`timescale 1ns / 1ps
//
// draw_text: 显示频率/Upp/Urms (用Calculate的bin/mag实时�???)
//
module draw_text (
    input  wire [9:0]  row, col,
    input  wire [13:0] bin1, bin2, bin3,
    input  wire [21:0] mag1, mag2, mag3,
    output wire [15:0] rgb565
);
    wire [5:0] char_x = col[9:4]; wire [5:0] slot_y = row[9:4];   // 16px�?, 32px字占2�?
    wire [3:0] col_lsb = col[3:0]; wire [4:0] row_lsb = row[4:0];  // 32px字高

    // 数�?�计�???
    wire [12:0] f_khz = bin1[13:1];
    function [31:0] cal_upp; input [21:0] m;
        reg [31:0] p; begin
            if (m < 22'd1720) cal_upp = 32'd0;
            else begin p = (m * 32'd508) / 32'd25000; cal_upp = (p >= 32'd35) ? (p - 32'd35) : 32'd0; end
    end endfunction
    wire [31:0] u1_mv_raw = cal_upp(mag1);
    wire [31:0] u2_mv_raw = cal_upp(mag2);
    wire [31:0] u3_mv_raw = cal_upp(mag3);
    wire [31:0] u1_mv = u1_mv_raw / 32'd19;          // 19倍运放修�?
    wire [31:0] u2_mv = u2_mv_raw / 32'd19;
    wire [31:0] u3_mv = u3_mv_raw / 32'd19;

    // 真有效�??: �?(U1²+U2²+U3²) × 1/(2�?2)
    wire [31:0] sq1 = u1_mv * u1_mv;
    wire [31:0] sq2 = u2_mv * u2_mv;
    wire [31:0] sq3 = u3_mv * u3_mv;
    wire [31:0] sum_sq = sq1 + sq2 + sq3;
    wire [15:0] ur_mv = int_sqrt(sum_sq / 32'd8);  // Urms = �?(ΣUpp²/8)

    // 频率: "XXX.XkHz"
    wire [3:0] f3=f_khz/1000, f2=(f_khz%1000)/100, f1=(f_khz%100)/10, f0=f_khz%10;

    // 电压: "XXXXmV" 格式 (mV, �?�?4�?)
    wire [3:0] v1_k  = u1_mv/1000, v1_h =(u1_mv%1000)/100,
               v1_t  =(u1_mv%100)/10, v1_u =u1_mv%10;
    wire [3:0] v2_k  = u2_mv/1000, v2_h =(u2_mv%1000)/100,
               v2_t  =(u2_mv%100)/10, v2_u =u2_mv%10;
    wire [3:0] v3_k  = u3_mv/1000, v3_h =(u3_mv%1000)/100,
               v3_t  =(u3_mv%100)/10, v3_u =u3_mv%10;
    wire [3:0] vr_k  = ur_mv/1000, vr_h =(ur_mv%1000)/100,
               vr_t  =(ur_mv%100)/10, vr_u =ur_mv%10;
    // 整数开根号 (逐位算法, 16级展开)
    function [15:0] int_sqrt(input [31:0] x);
        reg [15:0] q; reg [31:0] r; integer i;
    begin
        q = 0; r = 0;
        for (i = 15; i >= 0; i = i - 1) begin
            r = {r[29:0], x[2*i+1], x[2*i]};     // 移入x的高2位
            if (r >= (q << 2) + 32'd1) begin       // 试商 q*4+1
                r = r - ((q << 2) + 32'd1);
                q = (q << 1) + 16'd1;              // q = q*2 + 1
            end else begin
                q = q << 1;                         // q = q*2
            end
        end
        int_sqrt = q;
    end
    endfunction

    function [7:0] d2a; input [3:0] n; begin d2a = (n<=9)?(8'd48+n):8'd32; end endfunction

    // 6行文�? (16×16点阵, 间距16px, P1/Urms互换, mV单位)
    wire [7:0] l0[0:19], l1[0:19], l2[0:19], l3[0:19], l4[0:19], l5[0:19];
    // Line0: "Freq:XXX.XkHz"
    assign l0[0]="F";assign l0[1]="r";assign l0[2]="e";assign l0[3]="q";assign l0[4]=":";
    assign l0[5]=(f_khz>=1000)?d2a(f3):(f_khz>=100)?d2a(f2):" ";
    assign l0[6]=(f_khz>=1000)?d2a(f2):(f_khz>=100)?d2a(f1):d2a(f1);
    assign l0[7]=(f_khz>=1000)?d2a(f1):d2a(f0);
    assign l0[8]=".";assign l0[9]=d2a(f0);assign l0[10]="k";assign l0[11]="H";assign l0[12]="z";
    // Line1: "Urms:XXXXmV" (右对�?)
    assign l1[0]="U";assign l1[1]="r";assign l1[2]="m";assign l1[3]="s";assign l1[4]=":";
    assign l1[5]=(vr_k>0)?d2a(vr_k):" ";
    assign l1[6]=(vr_k>0||vr_h>0)?d2a(vr_h):" ";
    assign l1[7]=(vr_k>0||vr_h>0||vr_t>0)?d2a(vr_t):" ";
    assign l1[8]=d2a(vr_u);assign l1[9]="m";assign l1[10]="V";
    // Line2: "P1: XXXXmV"
    assign l2[0]="P";assign l2[1]="1";assign l2[2]=":";assign l2[3]=" ";
    assign l2[4]=(v1_k>0)?d2a(v1_k):" ";
    assign l2[5]=(v1_k>0||v1_h>0)?d2a(v1_h):" ";
    assign l2[6]=(v1_k>0||v1_h>0||v1_t>0)?d2a(v1_t):" ";
    assign l2[7]=d2a(v1_u);assign l2[8]="m";assign l2[9]="V";
    // Line3: "P2: XXXXmV"
    assign l3[0]="P";assign l3[1]="2";assign l3[2]=":";assign l3[3]=" ";
    assign l3[4]=(v2_k>0)?d2a(v2_k):" ";
    assign l3[5]=(v2_k>0||v2_h>0)?d2a(v2_h):" ";
    assign l3[6]=(v2_k>0||v2_h>0||v2_t>0)?d2a(v2_t):" ";
    assign l3[7]=d2a(v2_u);assign l3[8]="m";assign l3[9]="V";
    // Line4: "P3: XXXXmV"
    assign l4[0]="P";assign l4[1]="3";assign l4[2]=":";assign l4[3]=" ";
    assign l4[4]=(v3_k>0)?d2a(v3_k):" ";
    assign l4[5]=(v3_k>0||v3_h>0)?d2a(v3_h):" ";
    assign l4[6]=(v3_k>0||v3_h>0||v3_t>0)?d2a(v3_t):" ";
    assign l4[7]=d2a(v3_u);assign l4[8]="m";assign l4[9]="V";
    // Line5: "Mode:3T"
    assign l5[0]="M";assign l5[1]="o";assign l5[2]="d";assign l5[3]="e";assign l5[4]=":";
    assign l5[5]="3";assign l5[6]="T";

    // 16×32点阵, 48px行距, 修复奇数起始行ROM行序反转
    wire [2:0] line = ((slot_y==6'd0)||(slot_y==6'd1)) ? 3'd0 :
                      ((slot_y==6'd3)||(slot_y==6'd4)) ? 3'd1 :
                      ((slot_y==6'd6)||(slot_y==6'd7)) ? 3'd2 :
                      ((slot_y==6'd9)||(slot_y==6'd10))? 3'd3 :
                      ((slot_y==6'd12)||(slot_y==6'd13))?3'd4 :
                      ((slot_y==6'd15)||(slot_y==6'd16))?3'd5 : 3'd7;
    // 计算当前行相对于行起始的偏移(0~31), 修复ROM行序反转
    wire [9:0] line_start = (line==0)?10'd0  :(line==1)?10'd48 :(line==2)?10'd96 :
                            (line==3)?10'd144:(line==4)?10'd192:(line==5)?10'd240:10'd0;
    wire [4:0] row_rel = row[4:0] - line_start[4:0];  // 行内偏移0~31

    wire [7:0] ascii = (line==0)?l0[char_x]:(line==1)?l1[char_x]:(line==2)?l2[char_x]:
                       (line==3)?l3[char_x]:(line==4)?l4[char_x]:(line==5)?l5[char_x]:" ";
    wire [7:0] rom_out;
    char_rom u_rom(.ascii(ascii),.row_in({1'b0,row_rel[4:2]}),.pixels(rom_out));
    wire pixel_on = (row_rel<6'd28) && rom_out[col_lsb[3:1]^3'd7];
    assign rgb565 = pixel_on ? 16'hFFFF : 16'h0000;
endmodule
