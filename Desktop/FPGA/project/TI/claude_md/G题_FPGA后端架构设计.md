# G 题 FPGA 后端架构设计

## 1. 系统架构总览

```
sys_clk (50MHz)
════════════════════════════════════════════════════════════

┌──────────┐   ┌──────────┐   ┌──────────────┐   ┌─────────┐
│  adc.v   │──▶│  (窗乘法) │──▶│   xfft_0_1   │──▶│ 峰值搜索 │
│ AD9280   │   │  预留接口  │   │ 8192点 FFT   │   │ 模块     │
│ 驱动+    │   │          │   │ Pipelined    │   │ (待写)   │
│ AXI-Stream│  │          │   │ Streaming I/O│   │         │
└──────────┘   └──────────┘   └──────────────┘   └────┬────┘
                                                       │
                                                  ┌────▼────┐
                                                  │ UART TX  │
                                                  │ (待写)   │──▶ MCU
                                                  └─────────┘
```

**数据流**：AD9280 采样 → 转 signed → FFT → 逐 bin 算幅度 → 找 Top-3 峰值 → UART 发 MCU

---

## 2. G 题需求验证

| 题目要求 | 设计实现 | 状态 |
|---------|---------|------|
| 频率分辨率 500Hz | 4.096MHz / 8192 = 500Hz | ✅ |
| 基频误差 ≤1kHz | 不做插值 ±250Hz；做三点插值 <50Hz | ✅ |
| 信号 A: 10~200kHz | bin 20~400 | ✅ |
| 信号 B: 10~500kHz | bin 20~1000 | ✅ |
| 干扰 ≥1MHz | 搜索范围 0~1999 bin (=0~999.5kHz)，天然滤除 | ✅ |
| Upp/Urms 误差 ≤5mV | 8192点 FFT 处理增益 ~36dB，等效提升 6-bit 精度 | ⚠️ 需实测验证 |
| 频谱分量幅值 | 输出基频+2谐波的频率和幅度 | ✅ |
| 波形显示 | MCU 根据频率+幅度用 DAC 重建 | ✅ |

### 2.1 8-bit ADC 精度风险

AD9280: 8-bit, 假设 2V 参考 → 1 LSB = 7.8mV

信号 B 最小 50mVpp → 仅 6.4 LSB。但 FFT 处理增益 ~36dB 等效提升 6-bit 有效分辨率，5mV 误差有望达标。**建议在 ADC 前端加运放做 4× 增益以增加余量。**

### 2.2 时间预算

| 环节 | 时间 |
|------|------|
| 一帧采样 | 8192 / 4.096MHz = 2ms |
| UART 发 15 字节 @115200 | 15 × 10 / 115200 ≈ 1.3ms |
| 余量 | 0.7ms |
| 结论 | **不积压，不需要 FIFO** |

---

## 3. Top_FFT_and_ADC.v 接口说明

### 3.1 顶层端口

| 端口 | 方向 | 位宽 | 说明 |
|------|------|------|------|
| `sys_clk` | input | 1 | 系统时钟 50MHz |
| `sys_rst_n` | input | 1 | 系统复位，低有效 |
| `ad_data` | input | 8 | AD9280 采样数据输入 |
| `ad_clk` | output | 1 | ADC 驱动时钟 4.096MHz |
| `m_axis_data_tdata` | output | 48 | FFT 输出频谱数据，接峰值搜索模块 |
| `m_axis_data_tvalid` | output | 1 | FFT 输出有效标志 |
| `m_axis_data_tlast` | output | 1 | FFT 输出帧结束标志（8192 个 bin 中最后一拍） |
| `m_axis_data_tready` | input | 1 | 下游就绪信号，**当前接 `1'b1`，后续接峰值模块** |

### 3.2 ADC ↔ FFT 连接（内部）

| 信号 | 源 | 目的 | 说明 |
|------|-----|------|------|
| `data_out[15:0]` | adc | FFT `s_axis_data_tdata` | `{8'd0(imag), real[7:0]}` |
| `s_axis_data_tvalid` | adc (wire) | FFT | `state == SEND` 时有效 |
| `s_axis_data_tlast` | adc (wire) | FFT | 第 8192 个采样时拉高 |
| `s_axis_data_tready` | FFT | adc | 反压信号 |

### 3.3 FFT Config 通道（内部）

| 信号 | 值 | 说明 |
|------|-----|------|
| `s_axis_config_tdata` | `8'h01` | bit[0]=1 = Forward FFT（不用改） |
| `s_axis_config_tvalid` | `1'b0` | 不发配置，FFT 用 GUI 默认值 |
| `s_axis_config_tready` | 悬空 | 声明 wire 即可，无需使用 |

> **注意**：当前 `s_axis_config_tvalid = 8'b0` 写法有误，应为 `1'b0`。`8'b0` 是 8 位宽给 1 位信号，虽会被截断但不规范。

### 3.4 FFT 输出 → 下游（待接）

| 信号 | 方向 | 位宽 | 当前状态 | 应该接 |
|------|------|------|---------|--------|
| `m_axis_data_tdata` | FFT→外 | 48 | 引出到顶层 | **峰值搜索模块输入** |
| `m_axis_data_tvalid` | FFT→外 | 1 | 引出到顶层 | 峰值搜索模块使能 |
| `m_axis_data_tlast` | FFT→外 | 1 | 引出到顶层 | 峰值搜索帧结束触发 |
| `m_axis_data_tready` | 外→FFT | 1 | 从顶层输入，**暂时接 `1'b1`** | 峰值搜索模块反压 |

> **当前 `m_axis_data_tready` 从顶层输入**。测试时在顶层或约束里拉高。峰值搜索模块写好后，改为模块内部连接。

### 3.5 Event 信号

| 信号 | 用途 |
|------|------|
| `event_frame_started` | FFT 开始处理新帧 |
| `event_tlast_missing` | ⚠️ 帧结束标志丢失，**调试时必须关注** |
| `event_tlast_unexpected` | 非预期的 tlast |
| `event_*_channel_halt` | 通道暂停 |

> 当前全部声明但未使用。建议上板后挂 **ILA** 观察 `event_tlast_missing`——如果它拉高说明 adc.v 的 tlast 时序有问题。

### 3.6 frame_done

| 信号 | 源 | 当前状态 |
|------|-----|---------|
| `frame_done` | adc.v | 已声明 wire，**未引出到顶层，未使用** |

> `frame_done` 是 adc.v 发出的单周期脉冲（ADC 侧帧完成）。FFT 输出侧用 `m_axis_data_tlast` 即可，`frame_done` 目前没有消费者，保留不删，后续可能需要。

---

## 4. 待开发模块

### 4.1 峰值搜索模块（peak_search.v）

**输入**：
- `m_axis_data_tdata[47:0]` — FFT 频谱数据
- `m_axis_data_tvalid` — 数据有效
- `m_axis_data_tlast` — 帧结束

**输出**：
- 3 组 {频率(2B) + 幅度(2B)}，不够的填 0
- 打包后逐字节输出给 UART TX

**核心逻辑**：
```
逐 bin (0~1999)：
  1. Re = tdata[21:0], Im = tdata[45:24]
  2. magnitude ≈ Re² + Im²（或近似：|Re|+|Im|）
  3. 跳过 bin 0（DC）
  4. 邻域抑制：当前 bin 不在屏蔽区 → 候选
  5. 与 Top-3 比较 → 排序插入
  6. 新峰值入榜 → 屏蔽该 bin ±5

帧结束 (tlast=1)：
  1. 锁存 Top-3
  2. 插值计算精确频率（可选，提升精度 <50Hz）
  3. 打包 → 输出
```

### 4.2 UART TX 模块（uart_tx.v）

- 波特率：115200
- 数据位：8
- 停止位：1
- 无校验（或用校验和放在包尾）
- 包格式：`0xAA | freq1[15:8] | freq1[7:0] | mag1[15:8] | mag1[7:0] | ... | checksum`

---

## 5. 当前 Top 文件待修复项

| 行号 | 问题 | 修法 |
|------|------|------|
| 24 | `wire s_axis_config_tvalid = 8'b0;` | 改为 `= 1'b0;`（1 位信号不该用 8 位常量） |
| 通用 | `m_axis_data_tready` 是顶层 input | 等 peak_search 写好后，改为内部连接，不再从外部输入 |
| 通用 | event 信号全部未用 | ILA 调试时挂上，发布版本可删 |
| 通用 | `frame_done` 未引出未使用 | 暂时保留，后续可能需要 |

---

## 6. 时序约束提醒

当前 `.xci` 中 FFT 的 `aclk` 接了 `ad_clk`（4.096MHz），但约束文件可能尚未配置。建议在 XDC 中添加：

```tcl
# ad_clk 是由 sys_clk 派生的生成时钟
create_generated_clock -name ad_clk_gen \
    -source [get_ports sys_clk] \
    -master_clock [get_clocks sys_clk] \
    -divide_by 25 [get_ports ad_clk]

# ad_data 输入延迟（根据 AD9280 数据手册调整）
set_input_delay -clock ad_clk_gen -max 15.0 [get_ports ad_data]
set_input_delay -clock ad_clk_gen -min 2.0  [get_ports ad_data]
```

---

*文档创建：2026-07-29*
*对应文件：Top_FFT_and_ADC.v, adc.v*