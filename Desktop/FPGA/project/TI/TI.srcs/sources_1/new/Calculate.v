`timescale 1ns / 1ps

module Calculate(
    input sys_clk, sys_rst_n,
    input m_axis_data_tvalid, m_axis_data_tlast,
    input [47:0] m_axis_data_tdata,
    output reg  m_axis_data_tready,
    output reg  [13:0]  Top_bin1, Top_bin2, Top_bin3,
    output reg  [21:0] max_data, max_data_second, max_data_third,
    output reg  [21:0] Top_phase, Top_phase_second, Top_phase_third,
    output frame_complete
    );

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

            // 谐波验证: 确定正确的P1/P2/P3
            if(frame_done_cond) begin
                // 情况1: P1是基�? (P2=2×P1 �? P3=3×P1)
                if (Top_bin1>0 && ((Top_bin2>=Top_bin1*2-1&&Top_bin2<=Top_bin1*2+1)||(Top_bin3>=Top_bin1*3-1&&Top_bin3<=Top_bin1*3+1))) begin
                    if (!(Top_bin2>=Top_bin1*2-1&&Top_bin2<=Top_bin1*2+1)) begin Top_bin2<=0;max_data_second<=0;Top_phase_second<=0; end
                    if (!(Top_bin3>=Top_bin1*3-1&&Top_bin3<=Top_bin1*3+1)) begin Top_bin3<=0;max_data_third<=0;Top_phase_third<=0; end
                end
                // 情况2: P2是基�? (P1=2×P2 �? P1=3×P2) �? 交换, 保留P3如果谐波
                else if (Top_bin2>0 && ((Top_bin1>=Top_bin2*2-1&&Top_bin1<=Top_bin2*2+1)||(Top_bin1>=Top_bin2*3-1&&Top_bin1<=Top_bin2*3+1))) begin
                    // 原P1→正确位�?: 2×P2→P2, 3×P2→P3
                    if (Top_bin1>=Top_bin2*2-1&&Top_bin1<=Top_bin2*2+1) begin
                        Top_bin3<=(Top_bin3>=Top_bin2*3-1&&Top_bin3<=Top_bin2*3+1)?Top_bin3:14'd0;
                        if(!(Top_bin3>=Top_bin2*3-1&&Top_bin3<=Top_bin2*3+1)) begin max_data_third<=0;Top_phase_third<=0; end
                        Top_bin2<=Top_bin1;max_data_second<=max_data;Top_phase_second<=Top_phase;
                    end else begin // P1=3×P2
                        Top_bin3<=Top_bin1;max_data_third<=max_data;Top_phase_third<=Top_phase;
                        Top_bin2<=0;max_data_second<=0;Top_phase_second<=0;
                    end
                    Top_bin1<=Top_bin2;max_data<=max_data_second;Top_phase<=Top_phase_second;
                end
                // 情况3: P3是基�? (P1=3×P3 �? P1=2×P3), 保留P2如果谐波
                else if (Top_bin3>0 && ((Top_bin1>=Top_bin3*3-1&&Top_bin1<=Top_bin3*3+1)||(Top_bin1>=Top_bin3*2-1&&Top_bin1<=Top_bin3*2+1))) begin
                    if (Top_bin2>=Top_bin3*2-1&&Top_bin2<=Top_bin3*2+1) begin
                        // P2�?2×新基�?, 保留
                    end else begin
                        Top_bin2<=0;max_data_second<=0;Top_phase_second<=0;
                    end
                    Top_bin1<=Top_bin3;max_data<=max_data_third;Top_phase<=Top_phase_third;
                    Top_bin3<=0;max_data_third<=0;Top_phase_third<=0;
                end
                // 情况4: 纯正�?/无谐�?
                else begin
                    Top_bin2<=0;max_data_second<=0;Top_phase_second<=0;
                    Top_bin3<=0;max_data_third<=0;Top_phase_third<=0;
                end
                frame_complete_r<=1'b1;
            end
        end
        endcase end
    end
endmodule
