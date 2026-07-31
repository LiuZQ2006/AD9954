`timescale 1ns / 1ps

module Calculate(
    input sys_clk, sys_rst_n,
    input m_axis_data_tvalid, m_axis_data_tlast,
    input [47:0] m_axis_data_tdata,
    output reg  m_axis_data_tready,
    output reg  [13:0]  Top_bin1, Top_bin2, Top_bin3,
    output reg  [21:0] max_data, max_data_second, max_data_third,
    output reg  [21:0] Top_phase, Top_phase_second, Top_phase_third,
    output frame_complete,
    // 锁存输出 (frame_complete时更新, 保持到下一帧, 供LCD使用)
    output reg  [13:0]  Top_bin1_latched, Top_bin2_latched, Top_bin3_latched,
    output reg  [21:0] max_data_latched, max_data_second_latched, max_data_third_latched,
    output reg  [21:0] Top_phase_latched, Top_phase_second_latched, Top_phase_third_latched
    );

    // ---- 谐波验证辅助信号 (组合逻辑评分) ----
    wire candA_valid, candB_valid, candC_valid;
    wire A_h2B, A_h2C, A_h3B, A_h3C;
    wire B_h2A, B_h2C, B_h3A, B_h3C;
    wire C_h2A, C_h2B, C_h3A, C_h3B;
    wire [1:0] scoreA, scoreB, scoreC;

    reg state, next_state;
    reg [13:0] bin_temp=14'd0;
    wire [21:0] data_temp, phase_temp;
    reg [21:0] Real, Imag;
    reg [13:0] fft_in_cnt;
    reg fft_tlast_seen;
    parameter IDLE = 1'b0, SEND = 1'b1;

    reg [47:0] s_axis_cartesian_tdata;
    reg cordic_tvalid_r;
    wire [47:0] m_axis_dout_tdata;
    wire m_axis_dout_tvalid;

    wire frame_done_cond = fft_tlast_seen && (fft_in_cnt == bin_temp);
    reg frame_complete_r;
    assign frame_complete = frame_complete_r;

    always @(posedge sys_clk or negedge sys_rst_n)begin
        if(!sys_rst_n)begin
            m_axis_data_tready<=1'b0; s_axis_cartesian_tdata<=48'd0; cordic_tvalid_r<=1'b0;
        end else begin
            m_axis_data_tready<=(state==SEND);
            s_axis_cartesian_tdata<={{2{Imag[21]}},Imag,{2{Real[21]}},Real};
            cordic_tvalid_r<=m_axis_data_tvalid&&(state==SEND);
        end
    end

    cordic_0 MYcordic_0(.aclk(sys_clk),.s_axis_cartesian_tvalid(cordic_tvalid_r),
        .s_axis_cartesian_tdata(s_axis_cartesian_tdata),
        .m_axis_dout_tvalid(m_axis_dout_tvalid),.m_axis_dout_tdata(m_axis_dout_tdata));

    assign data_temp=m_axis_dout_tdata[21:0];
    assign phase_temp=m_axis_dout_tdata[45:24];

    // ============================================================
    // 谐波匹配计算（纯组合逻辑，三候选评分）
    // 对 P1/P2/P3 分别作为基频候选，统计谐波匹配数(0/1/2)
    // 容忍度 ±1 bin
    // ============================================================
    assign candA_valid = (Top_bin1 > 14'd0);
    assign candB_valid = (Top_bin2 > 14'd0);
    assign candC_valid = (Top_bin3 > 14'd0);

    // 候选A: P1是基频, 检查P2/P3是否为谐波
    assign A_h2B = candA_valid && (Top_bin2 > 14'd0)
                && (Top_bin2 >= Top_bin1*14'd2 - 14'd1)
                && (Top_bin2 <= Top_bin1*14'd2 + 14'd1);
    assign A_h3B = candA_valid && (Top_bin2 > 14'd0)
                && (Top_bin2 >= Top_bin1*14'd3 - 14'd1)
                && (Top_bin2 <= Top_bin1*14'd3 + 14'd1);
    assign A_h2C = candA_valid && (Top_bin3 > 14'd0)
                && (Top_bin3 >= Top_bin1*14'd2 - 14'd1)
                && (Top_bin3 <= Top_bin1*14'd2 + 14'd1);
    assign A_h3C = candA_valid && (Top_bin3 > 14'd0)
                && (Top_bin3 >= Top_bin1*14'd3 - 14'd1)
                && (Top_bin3 <= Top_bin1*14'd3 + 14'd1);
    assign scoreA = (A_h2B || A_h2C ? 2'd1 : 2'd0)
                  + (A_h3B || A_h3C ? 2'd1 : 2'd0);

    // 候选B: P2是基频, 检查P1/P3是否为谐波
    assign B_h2A = candB_valid && (Top_bin1 > 14'd0)
                && (Top_bin1 >= Top_bin2*14'd2 - 14'd1)
                && (Top_bin1 <= Top_bin2*14'd2 + 14'd1);
    assign B_h3A = candB_valid && (Top_bin1 > 14'd0)
                && (Top_bin1 >= Top_bin2*14'd3 - 14'd1)
                && (Top_bin1 <= Top_bin2*14'd3 + 14'd1);
    assign B_h2C = candB_valid && (Top_bin3 > 14'd0)
                && (Top_bin3 >= Top_bin2*14'd2 - 14'd1)
                && (Top_bin3 <= Top_bin2*14'd2 + 14'd1);
    assign B_h3C = candB_valid && (Top_bin3 > 14'd0)
                && (Top_bin3 >= Top_bin2*14'd3 - 14'd1)
                && (Top_bin3 <= Top_bin2*14'd3 + 14'd1);
    assign scoreB = (B_h2A || B_h2C ? 2'd1 : 2'd0)
                  + (B_h3A || B_h3C ? 2'd1 : 2'd0);

    // 候选C: P3是基频, 检查P1/P2是否为谐波
    assign C_h2A = candC_valid && (Top_bin1 > 14'd0)
                && (Top_bin1 >= Top_bin3*14'd2 - 14'd1)
                && (Top_bin1 <= Top_bin3*14'd2 + 14'd1);
    assign C_h3A = candC_valid && (Top_bin1 > 14'd0)
                && (Top_bin1 >= Top_bin3*14'd3 - 14'd1)
                && (Top_bin1 <= Top_bin3*14'd3 + 14'd1);
    assign C_h2B = candC_valid && (Top_bin2 > 14'd0)
                && (Top_bin2 >= Top_bin3*14'd2 - 14'd1)
                && (Top_bin2 <= Top_bin3*14'd2 + 14'd1);
    assign C_h3B = candC_valid && (Top_bin2 > 14'd0)
                && (Top_bin2 >= Top_bin3*14'd3 - 14'd1)
                && (Top_bin2 <= Top_bin3*14'd3 + 14'd1);
    assign scoreC = (C_h2A || C_h2B ? 2'd1 : 2'd0)
                  + (C_h3A || C_h3B ? 2'd1 : 2'd0);

    always @(*) begin next_state=state;
        case(state) IDLE:next_state=m_axis_data_tvalid?SEND:IDLE;
        SEND:next_state=frame_done_cond?IDLE:SEND; endcase end
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if(sys_rst_n==1'b0) state<=IDLE; else state<=next_state; end

    always @(posedge sys_clk or negedge sys_rst_n) begin
        if(sys_rst_n==1'b0)begin
            Top_bin1<=14'd0;Top_bin2<=14'd0;Top_bin3<=14'd0;
            max_data<=22'd0;max_data_second<=22'd0;max_data_third<=22'd0;
            Top_phase<=22'd0;Top_phase_second<=22'd0;Top_phase_third<=22'd0;
            Real<=22'd0;Imag<=22'd0;bin_temp<=14'd0;fft_in_cnt<=14'd0;
            fft_tlast_seen<=1'b0;frame_complete_r<=1'b0;
        end else begin case(state)
        IDLE:begin
            Real<=22'd0;Imag<=22'd0;bin_temp<=14'd0;fft_in_cnt<=14'd0;
            fft_tlast_seen<=1'b0;frame_complete_r<=1'b0;
            Top_bin1<=14'd0;Top_bin2<=14'd0;Top_bin3<=14'd0;
            max_data<=22'd0;max_data_second<=22'd0;max_data_third<=22'd0;
            Top_phase<=22'd0;Top_phase_second<=22'd0;Top_phase_third<=22'd0;
        end
        SEND:begin
            if(m_axis_data_tvalid)begin
                fft_in_cnt<=fft_in_cnt+1;
                Real<=m_axis_data_tdata[21:0];Imag<=m_axis_data_tdata[45:24];
            end
            if(m_axis_data_tvalid && m_axis_data_tlast) fft_tlast_seen<=1'b1;

            if(m_axis_dout_tvalid)begin
                if(bin_temp>=3 && bin_temp<2002)begin
                    if(data_temp>max_data)begin
                        Top_bin3<=Top_bin2;Top_bin2<=Top_bin1;Top_bin1<=bin_temp-2'd2;
                        max_data_third<=max_data_second;max_data_second<=max_data;max_data<=data_temp;
                        Top_phase_third<=Top_phase_second;Top_phase_second<=Top_phase;Top_phase<=phase_temp;
                    end
                    else if(data_temp>max_data_second)begin
                        Top_bin3<=Top_bin2;Top_bin2<=bin_temp-2'd2;
                        max_data_third<=max_data_second;max_data_second<=data_temp;
                        Top_phase_third<=Top_phase_second;Top_phase_second<=phase_temp;
                    end
                    else if(data_temp>max_data_third)begin
                        Top_bin3<=bin_temp-2'd2;max_data_third<=data_temp;Top_phase_third<=phase_temp;
                    end
                end
                bin_temp<=bin_temp+1'b1;
            end

            // ====================================================
            // 谐波验证: 三候选综合评分 → 选最高分作为基频
            // 依次评估 P1/P2/P3 作为基频候选，选谐波匹配最多的
            // 同分则选 bin 最小者 (基频频率最低)
            // ====================================================
            if(frame_done_cond) begin

                // 无谐波: 纯正弦/噪声
                if (scoreA == 2'd0 && scoreB == 2'd0 && scoreC == 2'd0) begin
                    Top_bin2 <= 14'd0; max_data_second <= 22'd0; Top_phase_second <= 22'd0;
                    Top_bin3 <= 14'd0; max_data_third  <= 22'd0; Top_phase_third  <= 22'd0;
                end

                // 候选A胜出: P1 是基频 (得分最高, 或同分且bin最小)
                else if ((scoreA > scoreB && scoreA > scoreC) ||
                         (scoreA == scoreB && scoreA > scoreC && Top_bin1 <= Top_bin2) ||
                         (scoreA > scoreB && scoreA == scoreC && Top_bin1 <= Top_bin3) ||
                         (scoreA == scoreB && scoreA == scoreC && Top_bin1 <= Top_bin2 && Top_bin1 <= Top_bin3)) begin
                    // P1已是基频, 分配P2(2次谐波)和P3(3次谐波)
                    if (!A_h2B && !A_h2C) begin Top_bin2<=14'd0; max_data_second<=0; Top_phase_second<=0; end
                    else if (!A_h2B && A_h2C) begin
                        Top_bin2<=Top_bin3; max_data_second<=max_data_third; Top_phase_second<=Top_phase_third;
                    end
                    if (!A_h3B && !A_h3C) begin Top_bin3<=14'd0; max_data_third<=0; Top_phase_third<=0; end
                    else if (!A_h3B && A_h3C) begin end  // P3保持
                    else if (A_h3B && !A_h3C) begin       // P2是3次谐波, 移到P3位
                        Top_bin3<=Top_bin2; max_data_third<=max_data_second; Top_phase_third<=Top_phase_second;
                    end
                end

                // 候选B胜出: P2 是基频
                else if ((scoreB > scoreC) ||
                         (scoreB == scoreC && Top_bin2 <= Top_bin3)) begin
                    Top_bin1 <= Top_bin2; max_data <= max_data_second; Top_phase <= Top_phase_second;
                    // P2 <- 2次谐波
                    if (B_h2A) begin
                        Top_bin2<=Top_bin1; max_data_second<=max_data; Top_phase_second<=Top_phase;
                    end else if (B_h2C) begin
                        Top_bin2<=Top_bin3; max_data_second<=max_data_third; Top_phase_second<=Top_phase_third;
                    end else begin
                        Top_bin2<=14'd0; max_data_second<=0; Top_phase_second<=0;
                    end
                    // P3 <- 3次谐波
                    if (B_h3A) begin
                        Top_bin3<=Top_bin1; max_data_third<=max_data; Top_phase_third<=Top_phase;
                    end else if (!B_h3C) begin
                        Top_bin3<=14'd0; max_data_third<=0; Top_phase_third<=0;
                    end
                end

                // 候选C胜出: P3 是基频
                else begin
                    Top_bin1 <= Top_bin3; max_data <= max_data_third; Top_phase <= Top_phase_third;
                    // P2 <- 2次谐波
                    if (C_h2A) begin
                        Top_bin2<=Top_bin1; max_data_second<=max_data; Top_phase_second<=Top_phase;
                    end else if (!C_h2B) begin
                        Top_bin2<=14'd0; max_data_second<=0; Top_phase_second<=0;
                    end
                    // P3 <- 3次谐波
                    if (C_h3A) begin
                        Top_bin3<=Top_bin1; max_data_third<=max_data; Top_phase_third<=Top_phase;
                    end else if (C_h3B) begin
                        Top_bin3<=Top_bin2; max_data_third<=max_data_second; Top_phase_third<=Top_phase_second;
                    end else begin
                        Top_bin3<=14'd0; max_data_third<=0; Top_phase_third<=0;
                    end
                end

                frame_complete_r<=1'b1;
            end
        end
        endcase end
    end

    // ============================================================
    // 输出锁存: frame_complete_r=1时捕获验证后的值, 保持到下一帧
    // 解决IDLE清零导致LCD读到0或未验证值的问题
    // ============================================================
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            Top_bin1_latched        <= 14'd0;
            Top_bin2_latched        <= 14'd0;
            Top_bin3_latched        <= 14'd0;
            max_data_latched        <= 22'd0;
            max_data_second_latched <= 22'd0;
            max_data_third_latched  <= 22'd0;
            Top_phase_latched       <= 22'd0;
            Top_phase_second_latched<= 22'd0;
            Top_phase_third_latched <= 22'd0;
        end else if (frame_complete_r) begin
            Top_bin1_latched        <= Top_bin1;
            Top_bin2_latched        <= Top_bin2;
            Top_bin3_latched        <= Top_bin3;
            max_data_latched        <= max_data;
            max_data_second_latched <= max_data_second;
            max_data_third_latched  <= max_data_third;
            Top_phase_latched       <= Top_phase;
            Top_phase_second_latched<= Top_phase_second;
            Top_phase_third_latched <= Top_phase_third;
        end
    end
endmodule
