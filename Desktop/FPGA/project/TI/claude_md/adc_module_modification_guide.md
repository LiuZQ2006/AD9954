# ADC 模块修改指南：面向 G 题周期信号分析链路

## 1. 先给结论

你现在这个 ADC 模块更像“电压换算/阈值判断”的示例代码，而不是“面向 FFT、FIFO、串口”的采样数据流模块。

如果你的目标是把它接到下面这条链路上：

AD -> ADDRIVER -> FFT -> FIFO -> 串口 -> 下位机

那么这个模块必须从“算电压值”改成“输出连续采样数据流”。

---

## 2. G 题的具体要求

从题面可以看出，这道题不是简单测一个电压，而是要完成“时域 + 频域”分析。

### 2.1 输入信号范围

- 信号 a：峰峰值 $100\sim250\text{mV}$，频率成分在 $10\text{kHz}\sim200\text{kHz}$
- 信号 b：峰峰值 $50\sim250\text{mV}$，频率成分在 $10\text{kHz}\sim500\text{kHz}$
- 题目 3 还要求在存在单频干扰时完成测量，干扰频率 $\ge 1\text{MHz}$

### 2.2 需要完成的测量

- 显示 1 个或 3 个完整周期波形
- 显示峰峰值 $U_{pp}$、有效值 $U_{rms}$、基频值 $f_1$
- 误差要求：
  - $U_{pp}$ 和 $U_{rms}$ 误差绝对值 $\\le 5\text{mV}$
  - 基频误差绝对值 $\\le 1\text{kHz}$
- 需要定性显示频谱图
- 需要显示频谱各分量幅值，误差绝对值也要 $\\le 5\text{mV}$

### 2.3 频率分辨率要求

- 频率分辨率要求为 $500\text{Hz}$
- 这意味着如果你要做 FFT，采样时长至少要满足：

$$
\Delta f \approx \frac{f_s}{N}
$$

其中 $f_s$ 是采样率，$N$ 是采样点数。

为了满足 $500\text{Hz}$ 分辨率，至少要满足：

$$
N \ge \frac{f_s}{500}
$$

例如：
- 如果 $f_s = 4\text{MHz}$，那么 $N \ge 8000$
- 如果 $f_s = 8\text{MHz}$，那么 $N \ge 16000$

### 2.4 结论

这道题对 ADC 的要求不是“只要能测一下电压”，而是要能持续、稳定、连续地输出采样点，供后续谱分析使用。

---

## 3. AD9280 的具体要求

你现在的工程里用的是 AD9280。它是一个 8 位流水线 ADC，规格上对 FPGA 侧有几个很关键的要求。

### 3.1 基本参数

- 分辨率：8 位
- 输出格式：直二进制
- 最大采样率：约 32 MSPS
- 管线延迟：3 个时钟周期
- 数据输出延迟：约 25 ns
- 时钟脉冲宽度要求：高/低电平都要足够宽，数据手册给的是约 14.7 ns 级别

### 3.2 对 FPGA 的含义

这说明你的 FPGA 端需要做到两点：

1. 生成一个稳定的 ADC 采样时钟并送给 AD9280
2. 在合适的时刻把 AD9280 的输出数据采进 FPGA

### 3.3 重要时序点

- AD9280 的输出数据是“每个采样时钟沿输出一次”
- 由于存在管线延迟和输出延迟，不能简单地“认为数据立刻可用”
- 最稳妥的做法是：
  - 用采样时钟驱动 ADC
  - 在采样时钟的下一个有效边沿或固定延时后采样数据

---

## 4. 你现在的 adc.v 需要怎么改

你当前的模块主要做了这些事情：

- 产生一个采样时钟
- 对 ADC 输入做中值滤波
- 根据中值生成一个“电压值”输出

这对于“单纯测电压”是可以的，但对于“FFT + FIFO + 串口”链路来说不够。

### 4.1 需要改掉的点

#### 1）不要只输出一个电压值

当前输出的是 `volt`，这是一个“处理后的结果”，而不是连续采样流。

后续 FFT 需要的是：
- 连续采样点
- 每个采样点都有有效标志
- 采样点是连续的、可缓存的

#### 2）新增数据有效信号

应该增加：

- `adc_valid`
- `adc_data_out`

#### 3）增加帧同步信号

FFT 和 FIFO 一般需要知道一帧数据什么时候开始和结束，所以建议增加：

- `frame_start`
- `frame_done`
- `sample_cnt`

#### 4）把输出改为“原始采样数据流”

如果后面要做 FFT，建议模块输出的不是“换算后的电压值”，而是原始 ADC 采样值。

后续如果需要做幅值分析，可以在 FFT 或后处理模块中再做。

#### 5）把中值滤波当作“可选预处理”

你现在的中值滤波逻辑可以保留，但建议不要把它放在 ADC 模块的主输出路径里。

更合理的做法是：
- ADC 输出原始采样数据
- 后续模块做滤波、均值、FFT、显示

---

## 5. 推荐的模块接口

建议把 ADC 模块改成下面这样：

```verilog
module adc (
    input  wire        sys_clk,
    input  wire        sys_rst_n,
    input  wire [7:0]  ad_data,

    output reg         adc_clk,
    output reg         adc_valid,
    output reg [15:0]  adc_data_out,
    output reg [15:0]  sample_cnt,
    output reg         frame_start,
    output reg         frame_done
);
```

### 作用说明

- `adc_clk`：送给 ADC 的采样时钟
- `ad_data`：来自 AD9280 的 8 位采样输出
- `adc_valid`：当前采样点有效
- `adc_data_out`：当前采样值
- `sample_cnt`：当前采样点编号
- `frame_start/frame_done`：一帧数据的起止标志

---

## 6. 示例代码

下面给你一个“最小可行版本”的示例代码，逻辑上足够接到 FFT/FIFO/串口链路。

```verilog
module adc (
    input  wire        sys_clk,
    input  wire        sys_rst_n,
    input  wire [7:0]  ad_data,

    output reg         adc_clk,
    output reg         adc_valid,
    output reg [15:0]  adc_data_out,
    output reg [15:0]  sample_cnt,
    output reg         frame_start,
    output reg         frame_done
);

    parameter SYS_CLK_HZ = 100_000_000;
    parameter ADC_CLK_HZ = 12_500_000;
    parameter FRAME_LEN  = 8192;

    localparam ADC_DIV = SYS_CLK_HZ / (2 * ADC_CLK_HZ);

    reg [15:0] div_cnt;
    reg        clk_toggle;

    initial begin
        adc_clk      = 1'b0;
        adc_valid    = 1'b0;
        adc_data_out = 16'd0;
        sample_cnt   = 16'd0;
        frame_start  = 1'b0;
        frame_done   = 1'b0;
        div_cnt      = 16'd0;
        clk_toggle   = 1'b0;
    end

    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            adc_clk      <= 1'b0;
            adc_valid    <= 1'b0;
            adc_data_out <= 16'd0;
            sample_cnt   <= 16'd0;
            frame_start  <= 1'b0;
            frame_done   <= 1'b0;
            div_cnt      <= 16'd0;
            clk_toggle   <= 1'b0;
        end else begin
            adc_valid   <= 1'b0;
            frame_start <= 1'b0;
            frame_done  <= 1'b0;

            if (div_cnt == ADC_DIV - 1) begin
                div_cnt <= 16'd0;
                adc_clk <= ~adc_clk;
            end else begin
                div_cnt <= div_cnt + 1'b1;
            end
        end
    end

    // 采样时钟下降沿捕获 AD 数据
    always @(negedge adc_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            adc_data_out <= 16'd0;
            adc_valid    <= 1'b0;
            sample_cnt   <= 16'd0;
            frame_start  <= 1'b0;
            frame_done   <= 1'b0;
        end else begin
            // 先将 8 位 ADC 数据扩展为 16 位有符号样本
            adc_data_out <= {8'h00, ad_data};
            adc_valid    <= 1'b1;

            if (sample_cnt == 0) begin
                frame_start <= 1'b1;
            end

            if (sample_cnt == FRAME_LEN - 1) begin
                frame_done <= 1'b1;
                sample_cnt <= 16'd0;
            end else begin
                sample_cnt <= sample_cnt + 1'b1;
            end
        end
    end

endmodule
```

---

## 7. 这段代码为什么适合你现在的题目

这段代码的重点是把 ADC 模块改成“流式采样输出”，而不是“只算出一个电压值”。

它满足了下面几个关键点：

- 可以连续输出采样点
- 采样点带 `adc_valid`，后续 FIFO/FFT 能直接用
- 有 `sample_cnt`，后续可以构成一帧数据
- 适合接入 FFT 模块
- 适合后面通过串口给下位机发送分析结果

---

## 8. 你实际工程里建议怎么做

### 8.1 最小改造路线

1. 保留当前 `adc.v` 的文件名，替换成上面的“采样流版本”
2. 让它输出原始采样数据而不是 `volt`
3. 在后面加 FIFO，把采样点缓存起来
4. 再接 FFT 模块做频域分析
5. 最后把结果送串口

### 8.2 进一步建议

如果你想做得更稳，后面再加两层处理：

- 预处理模块：做均值/中值滤波、去直流偏置
- FFT 模块：做频谱分析

这样你就能同时满足：
- 波形显示
- 峰峰值/有效值测量
- 频谱显示
- 频率/幅值分析

---

## 9. 最后一句话总结

如果你要做的是“周期信号测量分析装置”，那么 ADC 模块必须改成“连续采样数据流输出模块”，而不是“单次电压换算模块”。

你现在最应该做的修改就是：

- 输出原始采样值
- 增加 `valid` 信号
- 增加帧同步信号
- 让它能够直接给 FFT/FIFO/串口链路使用
