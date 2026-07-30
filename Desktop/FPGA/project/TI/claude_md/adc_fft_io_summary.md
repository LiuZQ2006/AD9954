# ADC 到 FFT 的接口端口总结

## 1. `adc` 模块输入端口

- `input wire sys_clk`
  - 系统主时钟，用于内部控制和 `ad_clk` 产生。
- `input wire sys_rst_n`
  - 系统复位，低有效。
- `input wire [7:0] ad_data`
  - AD9280 的 8-bit 原始 ADC 采样数据。

## 2. `adc` 模块输出端口

- `output wire ad_clk`
  - 用于驱动 AD9280 的采样时钟。
  - 可以直接作为 FFT IP 的 `aclk`，如果 `ad_clk` 与 FFT 在同一个时钟域内。

- `output reg [15:0] s_axis_data_tdata`
  - FFT 的输入数据总线。
  - 建议格式：`{imag[7:0], real[7:0]}`。
  - 其中：
    - `imag = 0`
    - `real = ad_data - 8'd128`

- `output reg s_axis_data_tvalid`
  - 表示当前 `s_axis_data_tdata` 有效。
  - 当 ADC 采样已准备好且数据可发送时置 1。

- `input wire s_axis_data_tready`
  - 来自 FFT IP 的回压信号。
  - 表示 FFT 目前可以接收下一拍数据。
  - 只有 `s_axis_data_tvalid == 1` 且 `s_axis_data_tready == 1` 时，数据才真正传输。

- `output reg s_axis_data_tlast`
  - 表示当前传输的 beat 是整帧数据的最后一个点。
  - 对于 8192 点 FFT，第 8192 个采样点对应的 beat 应该置 1。

- `output reg frame_done`
  - 当一帧 8192 个采样成功传给 FFT 后置 1。
  - 便于上层逻辑知道本次输入帧已完成。 

## 3. FFT 输入端信号说明

- `s_axis_data_tdata`
  - 输入时域采样点（实部 + 虚部），对于单通道 ADC，虚部填 0。
- `s_axis_data_tvalid`
  - 表示数据有效，发送端主动给出。
- `s_axis_data_tready`
  - FFT IP 给出的接收就绪信号。
- `s_axis_data_tlast`
  - 标记本帧最后一个数据点。
- `aclk`
  - FFT 时钟，建议与 `ad_clk` 对齐。
- `aresetn`
  - FFT 的复位信号，低有效。
  - 在 `aclk` 域内至少要满足该 IP 要求的复位周期。

## 4. FFT 输出端信号说明（参考）

- `m_axis_data_tdata[47:0]`
  - FFT 输出的频域复数结果。
  - 通常表示一个频率 bin 的实部和虚部。
- `m_axis_data_tvalid`
  - 表示输出数据有效。
- `m_axis_data_tlast`
  - 表示输出帧的最后一个频率 bin。

## 5. 关键设计点

- AD9280 输出是 8-bit 无符号：`0..255`。
- FFT 固定点输入期望是 two's-complement 有符号。
- 需要做中心化：
  - `signed_sample = ad_data - 8'd128`
- 这样可把无符号 ADC 采样映射到 signed 范围 `-128..+127`。
- `s_axis_data_tready` 不能自己生成，它必须接到 FFT IP 的返回信号。

## 6. 推荐 `adc` 模块端口声明

```verilog
module adc (
    input  wire        sys_clk,
    input  wire        sys_rst_n,
    input  wire [7:0]  ad_data,

    output wire        ad_clk,

    output reg  [15:0] s_axis_data_tdata,
    output reg         s_axis_data_tvalid,
    input  wire        s_axis_data_tready,
    output reg         s_axis_data_tlast,

    output reg         frame_done
);
```

---

文件已保存：`claude_md/adc_fft_io_summary.md`。
