`timescale 1ns / 1ps



module Calculate(
    input sys_clk,
    input sys_rst_n,
    input m_axis_data_tvalid,
    input m_axis_data_tlast,
    input [47:0] m_axis_data_tdata,
    output reg  m_axis_data_tready,
    output reg  [13:0]  Top_bin1,
    output reg  [13:0]  Top_bin2,//16�???
    output reg  [13:0] Top_bin3,
    output reg  [21:0] max_data,//32�???
    output reg  [21:0] max_data_second,
    output reg  [21:0] max_data_third,
    output reg  [21:0] Top_phase,
    output reg  [21:0] Top_phase_second,//
    output reg  [21:0] Top_phase_third,
    output      frame_complete
    );

// 内部条件 vs 寄存输出 (避免谐波验证时序问题)
wire frame_done_cond;
reg  frame_complete_r;
assign frame_complete = frame_complete_r;

//reg
    reg state;
    reg next_state;
    reg [13:0] bin_temp=14'd0;//16�???
    wire [21:0] data_temp;
    wire [21:0] phase_temp;
    reg [21:0] Real;
    reg [21:0] Imag;
    reg [13:0] fft_in_cnt;
    reg fft_tlast_seen;
//常数
    parameter IDLE = 1'b0;
    parameter SEND = 1'b1;


//wire
    reg [47:0] s_axis_cartesian_tdata;
    reg        cordic_tvalid_r;
    wire [47:0] m_axis_dout_tdata;
    wire m_axis_dout_tvalid;


//分配
assign frame_done_cond = fft_tlast_seen && (fft_in_cnt == bin_temp);

always @(posedge sys_clk or negedge sys_rst_n)begin
    if(!sys_rst_n)begin
        m_axis_data_tready      <= 1'b0;
        s_axis_cartesian_tdata  <= 48'd0;
        cordic_tvalid_r         <= 1'b0;
    end
    else begin
        m_axis_data_tready      <= (state == SEND);
        // CORDIC 48-bit: [47:46]=sign_ext(Imag), [45:24]=Imag, [23:22]=sign_ext(Real), [21:0]=Real
        s_axis_cartesian_tdata  <= { {2{Imag[21]}}, Imag, {2{Real[21]}}, Real };
        cordic_tvalid_r         <= m_axis_data_tvalid && (state == SEND);
    end
end



//cordic_0实例
cordic_0 MYcordic_0 (
  .aclk(sys_clk),                                        // input wire aclk
  .s_axis_cartesian_tvalid(cordic_tvalid_r),  // input wire s_axis_cartesian_tvalid (registered, aligned with tdata)
  .s_axis_cartesian_tdata(s_axis_cartesian_tdata),    // input wire [47 : 0] s_axis_cartesian_tdata
  .m_axis_dout_tvalid(m_axis_dout_tvalid),            // output wire m_axis_dout_tvalid
  .m_axis_dout_tdata(m_axis_dout_tdata)              // output wire [47 : 0] m_axis_dout_tdata
);



//算�??
assign    data_temp  = m_axis_dout_tdata[21:0];     // X_OUT (幅度)
assign    phase_temp = m_axis_dout_tdata[45:24];    // PHASE_OUT




//驱动
always @(*) begin
    next_state = state;
    case(state)
        IDLE:next_state = m_axis_data_tvalid?SEND:IDLE;
        SEND:next_state = frame_done_cond?IDLE:SEND;
    endcase
end

//状�??
always @(posedge sys_clk or negedge sys_rst_n) begin
    if(sys_rst_n == 1'b0)
        state <= IDLE;
    else
        state <= next_state;
end

//输出

always @(posedge sys_clk or negedge sys_rst_n) begin
    if(sys_rst_n == 1'b0)begin
        Top_bin1 <= 14'd0;
        Top_bin2 <= 14'd0;
        Top_bin3 <= 14'd0;
        max_data <= 22'd0;
        max_data_second <= 22'd0;
        max_data_third <= 22'd0;
        Top_phase <= 22'd0;
        Top_phase_second <= 22'd0;
        Top_phase_third <= 22'd0;
        Real <= 22'd0;
        Imag <= 22'd0;
        bin_temp <= 14'd0;
        fft_in_cnt <= 14'd0;
        fft_tlast_seen <= 1'b0;
        frame_complete_r <= 1'b0;
    end
    else begin
        case(state)
        IDLE:begin
            Real <= 22'd0;
            Imag <= 22'd0;
            bin_temp <= 14'd0;
            fft_in_cnt <= 14'd0;
            fft_tlast_seen <= 1'b0;
            frame_complete_r <= 1'b0;
            Top_bin1 <= 14'd0;
            Top_bin2 <= 14'd0;
            Top_bin3 <= 14'd0;
            max_data <= 22'd0;
            max_data_second <= 22'd0;
            max_data_third <= 22'd0;
            Top_phase <= 22'd0;
            Top_phase_second <= 22'd0;
            Top_phase_third <= 22'd0;
        end
        SEND:begin
            //�??
        if (m_axis_data_tvalid) begin
        fft_in_cnt <= fft_in_cnt + 1;
        Real <= m_axis_data_tdata[21:0];     // XN_RE [21:0]
        Imag <= m_axis_data_tdata[45:24];    // XN_IM [45:24]
        end
            //判断
        if (m_axis_data_tvalid && m_axis_data_tlast)
        fft_tlast_seen <= 1'b1;


        if(m_axis_dout_tvalid)begin
            if(bin_temp >= 3 && bin_temp < 2002)begin
            if(data_temp > max_data)begin
                Top_bin3 <= Top_bin2;
                Top_bin2 <= Top_bin1;
                Top_bin1 <= bin_temp - 2'd2;  // 补偿CORDIC启动时序导致�??+2偏移
                max_data_third <= max_data_second;
                max_data_second <= max_data;
                max_data <= data_temp;
                Top_phase_third <= Top_phase_second;
                Top_phase_second <= Top_phase;
                Top_phase <= phase_temp;
                    end
            else if(data_temp > max_data_second)begin
                Top_bin3 <= Top_bin2;
                Top_bin2 <= bin_temp - 2'd2;
                max_data_third <= max_data_second;
                max_data_second <= data_temp;
                Top_phase_third <= Top_phase_second;
                Top_phase_second <= phase_temp;
                end
            else if(data_temp > max_data_third)begin
                Top_bin3 <= bin_temp - 2'd2;
                max_data_third <= data_temp;
                Top_phase_third <= phase_temp;
                    end
                end
            bin_temp <= bin_temp + 1'b1;
            end

            // 谐波验证: 根据基频查找谐波，非谐波则清�?
            // frame_done_cond触发清零, frame_complete_r下一拍�?�知下游
            if (frame_done_cond) begin
                // P2 �?查是否为 2×基频 (±1 bin容差)
                if (!(Top_bin1 > 0 && Top_bin2 >= Top_bin1*2 - 14'd1 && Top_bin2 <= Top_bin1*2 + 14'd1)) begin
                    Top_bin2 <= 14'd0;
                    max_data_second <= 22'd0;
                    Top_phase_second <= 22'd0;
                end
                // P3 �?查是否为 3×基频 (±1 bin容差)
                if (!(Top_bin1 > 0 && Top_bin3 >= Top_bin1*3 - 14'd1 && Top_bin3 <= Top_bin1*3 + 14'd1)) begin
                    Top_bin3 <= 14'd0;
                    max_data_third <= 22'd0;
                    Top_phase_third <= 22'd0;
                end
                frame_complete_r <= 1'b1;   // 下一拍�?�知Packet_Former抓取
            end
        end
        endcase
    end
end


endmodule