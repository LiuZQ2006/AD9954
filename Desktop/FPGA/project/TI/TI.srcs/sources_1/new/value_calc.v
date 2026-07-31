`timescale 1ns / 1ps
module value_calc(
    input clk, rst_n, update,
    input [13:0] bin,
    input [21:0] mag,
    output reg [7:0] freq_c [0:7],  // "100.0kHz"
    output reg [7:0] upp_c  [0:5],  // "4.91V "
    output reg [7:0] urms_c [0:5]   // "1.74V "
);
    // 锁存
    reg [12:0] f_khz;  // bin/2
    reg [21:0] u_mv;   // Upp mV
    always @(posedge clk) begin
        if (update) begin
            f_khz <= bin[13:1];
            u_mv  <= (mag*22'd20340)/22'd1000000 - 22'd35;
        end
    end

    // 小数→ASCII (组合逻辑)
    function [7:0] d2a; input [3:0] n; begin d2a = (n<=9)?(8'd48+n):8'd32; end endfunction

    // 频率转字符串 "XXX.XkHz"
    wire [3:0] f3 = f_khz/1000, f2 = (f_khz%1000)/100, f1 = (f_khz%100)/10, f0 = f_khz%10;
    always @(posedge clk) begin
        if (f_khz>=1000) begin freq_c[0]<=d2a(f3);freq_c[1]<=d2a(f2);freq_c[2]<=d2a(f1); end
        else if (f_khz>=100) begin freq_c[0]<=d2a(f2);freq_c[1]<=d2a(f1);freq_c[2]<=d2a(f0); end
        else begin freq_c[0]<=d2a(f1);freq_c[1]<=d2a(f0);freq_c[2]<=8'd32; end
        freq_c[3]<="."; freq_c[4]<=d2a(f0);
        freq_c[5]<="k"; freq_c[6]<="H"; freq_c[7]<="z";
    end

    // Upp转字符串 "X.XXV"
    wire [3:0] u3=u_mv/10000, u2=(u_mv%10000)/1000, u1=(u_mv%1000)/100, u0=(u_mv%100)/10;
    always @(posedge clk) begin
        if (u_mv>=10000) begin upp_c[0]<=d2a(u3);upp_c[1]<=d2a(u2); end
        else if (u_mv>=1000) begin upp_c[0]<=d2a(u2);upp_c[1]<=d2a(u1); end
        else begin upp_c[0]<=d2a(u1);upp_c[1]<=d2a(u0); end
        upp_c[2]<="."; upp_c[3]<=d2a(u0);
        upp_c[4]<="V"; upp_c[5]<=8'd32;
    end

    // Urms = Upp/2.828
    wire [21:0] ur  = (u_mv*22'd3536)/22'd10000;
    wire [3:0] r3=ur/10000, r2=(ur%10000)/1000, r1=(ur%1000)/100, r0=(ur%100)/10;
    always @(posedge clk) begin
        if (ur>=10000) begin urms_c[0]<=d2a(r3);urms_c[1]<=d2a(r2); end
        else if (ur>=1000) begin urms_c[0]<=d2a(r2);urms_c[1]<=d2a(r1); end
        else begin urms_c[0]<=d2a(r1);urms_c[1]<=d2a(r0); end
        urms_c[2]<="."; urms_c[3]<=d2a(r0);
        urms_c[4]<="V"; urms_c[5]<=8'd32;
    end
endmodule
