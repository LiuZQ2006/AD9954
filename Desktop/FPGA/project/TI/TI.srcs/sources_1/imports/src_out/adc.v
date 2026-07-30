`timescale  1ns/1ns
module  adc
(
    input   wire            sys_clk,   //时钟
    input   wire            sys_rst_n,   //复位信号，低电平有效
    input   wire    [7:0]   ad_data,  //AD输入数据
    input   wire            s_axis_data_tready,

    output  wire            ad_clk,//   //AD驱动时钟
    output  reg    [15:0]  data_out,
    output  wire             s_axis_data_tvalid,
    output  wire              s_axis_data_tlast,
    output reg              frame_done,

    //==== SPI 波形发送接口 ====
    output  wire    [7:0]   adc_sample,       // 原始 ADC 值
    output  wire            adc_sample_valid,  // 采样有效脉冲
    output  wire            adc_frame_start    // 帧开始脉冲

);
//常数
parameter   Step   = 32'd351843720;
parameter   Length = 14'd8192;
parameter   IDLE   = 2'b00;
parameter   WAIT   = 2'b01;
parameter   SEND   = 2'b10;

//wire  define

//reg define
reg [31:0] phase_acc;
reg [1:0]   state;
reg [1:0]   next_state;
reg [13:0]  Frame_cnt;
reg [7:0]   ad_data_captured;  // �? ad_clk 下降沿捕获（替代 ad_data_1/ad_data_2�?
reg ad_clk_d;
reg ad_clk_reg;

// ad_clk 寄存器输�?, 消除 LUT 毛刺
always @(posedge sys_clk or negedge sys_rst_n)
    if(sys_rst_n == 1'b0)
        ad_clk_reg <= 1'b0;
    else
        ad_clk_reg <= ~phase_acc[31];

assign  ad_clk = ad_clk_reg;
assign s_axis_data_tvalid = (state == SEND);
assign s_axis_data_tlast  = (state == SEND) && (Frame_cnt == Length-1);

//分频
always@(posedge sys_clk or negedge sys_rst_n)
    if(sys_rst_n == 1'b0)
        begin
            phase_acc <=  32'd0;
        end
        else
        begin
            phase_acc <=  phase_acc + Step;
        end


//慢一拍（用于边沿�?测）
always @ (posedge sys_clk or negedge sys_rst_n)
    if(sys_rst_n == 1'b0)
        begin
            ad_clk_d <=  1'b0;
        end
        else
        begin
            ad_clk_d <=  ad_clk;
        end


//�? ad_clk 下降沿捕�? ADC 数据（此时数据一定稳定）
//AD9280: 数据�? ad_clk 上升沿后 t_OD(13~25ns) 有效，下降沿处于有效窗口正中�?
always @ (posedge sys_clk or negedge sys_rst_n)
    if(sys_rst_n == 1'b0)
        begin
            ad_data_captured <=  8'd0;
        end
        else if (ad_clk_d && ~ad_clk)   // ad_clk 下降�?
        begin
            ad_data_captured <=  ad_data;
        end

//驱动

always @(*)begin
    next_state = state;
    case(state)
    IDLE:next_state = WAIT;
    WAIT:next_state = (ad_clk_d&&~ad_clk)?SEND:WAIT;
    SEND:begin
        if (s_axis_data_tvalid && s_axis_data_tready)begin
            next_state = Frame_cnt == Length-1?IDLE:WAIT;
        end
        else 
            next_state = SEND;
    end
    endcase
end


//状�??
always @(posedge sys_clk or negedge sys_rst_n)begin
    if(sys_rst_n == 1'b0)
        begin
            state <=  IDLE;
        end
        else
        begin
            state <=  next_state;
        end
end

//输出
always @(posedge sys_clk or negedge sys_rst_n)begin
    if(sys_rst_n==0)begin
        Frame_cnt <= 14'd0;
        frame_done <= 1'b0;
        data_out <= 16'd0;
    end
    else begin
        case(state)
        IDLE:begin
            Frame_cnt <= 14'd0;
            frame_done <= 1'b0;
        end
        WAIT:begin

            data_out <= {8'd0, (ad_data_captured-8'd128)};
            frame_done <= 1'b0;
        end
        SEND:begin
            if (s_axis_data_tvalid && s_axis_data_tready)begin
                if(Frame_cnt == Length-1)begin
                    frame_done <= 1'b1;
                    Frame_cnt <= 14'd0;
                end
                else begin 
                    Frame_cnt <= Frame_cnt + 1'b1;
                    frame_done <= 1'b0;
                end
            end
        end
        endcase
    end
end

//============================================================
// SPI 波形发送接口
//============================================================
assign adc_sample       = ad_data_captured;

// 延迟一拍，确保 ad_data_captured 已更新
reg adc_valid_d;
always @(posedge sys_clk or negedge sys_rst_n) begin
    if (!sys_rst_n)
        adc_valid_d <= 1'b0;
    else
        adc_valid_d <= (ad_clk_d && ~ad_clk);
end
assign adc_sample_valid = adc_valid_d;

// 帧开始脉冲: IDLE→WAIT 跳变
reg was_idle;
always @(posedge sys_clk or negedge sys_rst_n) begin
    if (!sys_rst_n)
        was_idle <= 1'b0;
    else
        was_idle <= (state == IDLE);
end
assign adc_frame_start = was_idle && (state == WAIT);

endmodule