`timescale 1ns / 1ps
//
// ADC_Test: 直接发 ADC 原始数据到串口，绕开 FFT/CORDIC
//   连续发 ad_data_2 的 8 位原始值，256000 波特
//   MCU 端收到直接画图就是 ADC 采到的波形
//

module ADC_Test (
    input  wire        sys_clk,       // 50MHz
    input  wire        sys_rst_n,
    input  wire [7:0]  ad_data,       // AD9280 原始数据
    output wire        tx,            // UART TX
    output wire        ad_clk         // ADC 时钟
);

    //============================================================
    // ADC 时钟 (和 adc.v 一样)
    //============================================================
    parameter Step = 32'd351843720;

    reg [31:0] phase_acc;
    reg        ad_clk_reg;

    always @(posedge sys_clk or negedge sys_rst_n)
        if (!sys_rst_n) begin
            phase_acc  <= 32'd0;
            ad_clk_reg <= 1'b0;
        end else begin
            phase_acc  <= phase_acc + Step;
            ad_clk_reg <= ~phase_acc[31];
        end

    assign ad_clk = ad_clk_reg;

    //============================================================
    // ad_data 在 ad_clk 下降沿捕获（与修复后的 adc.v 一致）
    // AD9280: 数据在 ad_clk 上升沿后 t_OD 有效，下降沿在有效窗口中间
    //============================================================
    reg [7:0] ad_data_captured;
    reg       ad_clk_d;

    always @(posedge sys_clk or negedge sys_rst_n)
        if (!sys_rst_n) begin
            ad_data_captured <= 8'd0;
            ad_clk_d         <= 1'b0;
        end else begin
            ad_clk_d <= ad_clk_reg;
            if (ad_clk_d && !ad_clk_reg)   // ad_clk 下降沿
                ad_data_captured <= ad_data;
        end

    //============================================================
    // UART TX: 256000 波特, 8N1
    //   50MHz / 256000 ≈ 195.3 → 195 拍/bit
    //============================================================
    localparam BAUD_CNT  = 16'd195;
    localparam SAMPLE_CNT = 16'd500;   // 发 500 个采样点

    reg [15:0] baud_cnt;
    reg [3:0]  bit_cnt;
    reg [15:0] sample_cnt;
    reg [9:0]  shift_reg;      // {stop(1), data[7:0], start(0)}
    reg        sending;
    reg        tx_reg;

    assign tx = tx_reg;

    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            tx_reg      <= 1'b1;
            baud_cnt    <= 16'd0;
            bit_cnt     <= 4'd0;
            sample_cnt  <= 16'd0;
            shift_reg   <= 10'd0;
            sending     <= 1'b0;
        end else begin
            if (!sending) begin
                // 等 ADC 采样稳定: 先跳过前 100 个采样
                // 然后开始连续发
                if (ad_clk_d && !ad_clk_reg)
                    sample_cnt <= sample_cnt + 1;

                if (sample_cnt > 16'd100) begin
                    sending     <= 1'b1;
                    shift_reg   <= {1'b1, ad_data_captured, 1'b0};  // stop=1, data, start=0
                    bit_cnt     <= 4'd0;
                    baud_cnt    <= 16'd0;
                    tx_reg      <= 1'b0;    // start bit
                    sample_cnt  <= 16'd0;
                end
            end else begin
                // 发一个字节
                if (baud_cnt < BAUD_CNT - 1) begin
                    baud_cnt <= baud_cnt + 1;
                end else begin
                    baud_cnt <= 16'd0;
                    if (bit_cnt < 4'd9) begin
                        bit_cnt <= bit_cnt + 1;
                        tx_reg <= shift_reg[bit_cnt + 1];
                    end else begin
                        // 字节发完，等下一个 ADC 采样
                        sending <= 1'b0;
                        tx_reg  <= 1'b1;
                    end
                end
            end
        end
    end

endmodule