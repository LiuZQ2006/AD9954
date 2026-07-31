`timescale 1ns / 1ps
module draw_wave (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [9:0]  row,
    input  wire [9:0]  col,
    output reg  [8:0]  bram_addr = 9'd0,
    input  wire [7:0]  bram_data,
    output wire [15:0] rgb565
);
    wire [15:0] col41 = col * 16'd41;
    wire [9:0]  idx   = col41[15:6];
    reg [7:0] sample_r;
    always @(posedge clk) begin
        bram_addr <= idx[8:0];
        sample_r  <= bram_data;
    end
    wire signed [8:0]  centered_s = $signed({1'b0, sample_r}) - 9'sd128;
    wire signed [15:0] scaled_s   = (centered_s * 16'sd3) / 16'sd4;
    wire signed [10:0] wave_y_s   = $signed(11'd120) - scaled_s;
    wire [9:0] wave_y = wave_y_s[9:0];
    wire on_wave   = (row >= wave_y - 10'd8) && (row <= wave_y + 10'd8);
    wire on_center = (row == 10'd120);
    assign rgb565 = on_wave   ? 16'h07E0 :
                    on_center ? 16'hF800 : 16'h0000;
endmodule
