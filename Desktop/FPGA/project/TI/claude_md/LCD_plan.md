# LCD 显示子系统实施计划

## 一、需求来源

G 题要求：
- 键控选择 1 个或 3 个完整周期波形
- 显示 Upp、Urms（±5mV）、基频（±1kHz）
- 定性显示频谱图
- 显示各频谱分量幅值（±5mV）
- 干扰抑制模式（≥1MHz 自动滤除）

## 二、总体架构

```
                  ┌─────────────────────────────────────┐
adc → FFT → CORDIC │          Top_ALL_LCD               │
  │    │    │      │                                    │
  │    │    └──────│→ Calculate → Packet_Former → UART  │（保持）
  │    │           │                                    │
  │    └───────────│→ adc_spi_packer → spi_master → SPI │（保持）
  │                │                                    │
  └────────────────│→ frame_buf(512×8)                  │（新增）
                   │        │                           │
key_ctrl ←─────────│────────┤                           │（新增）
                   │        ▼                           │
                   │   ┌──────────┐                     │
                   │   │draw_ctrl │ ← 行号分发           │
                   │   └─┬──┬──┬──┘                     │
                   │     │  │  │                        │
                   │    ▼  ▼  ▼                        │
                   │ text wave spec                     │
                   │  │    │    │                       │
                   │  └────┼────┘                       │
                   │       ▼                            │
                   │  frame_bram(800×480×16)            │
                   │       │                            │
                   │  lcd_timing                        │
                   │       │                            │
                   │  ────→ LCD 面板 (RGB565, 40pin)    │
                   └─────────────────────────────────────┘
```

## 三、新增模块清单

| 序号 | 模块 | 文件名 | 功能 | 预估行数 | 优先级 |
|------|------|------|------|------|------|
| 1 | 时序发生器 | `lcd_timing.v` | VSYNC/HSYNC/DE/PCLK, 800×480@60Hz, 50MHz PCLK | ✅ 已写 | P0 |
| 2 | 画图仲裁 | `draw_ctrl.v` | 按行号选择画图引擎，输出 RGB565 像素 | ~60 | P0 |
| 3 | 画波形 | `draw_wave.v` | 512 点 ADC 数据 → 波形曲线, 1/3 周期选项 | ~80 | P0 |
| 4 | 画频谱 | `draw_spectrum.v` | 3 个 bin+mag → 柱状图+幅值标注 | ~60 | P1 |
| 5 | 画文字 | `draw_text.v` | 频率/Upp/Urms/模式/状态 | ~80 | P1 |
| 6 | 字符 ROM | `char_rom.v` | ASCII 16×8 点阵，覆盖 32-127 | ~100 | P1 |
| 7 | 按键消抖 | `key_ctrl.v` | PL 端按键消抖，切换 1/3 周期模式 | ~30 | P2 |

> 架构说明：不用帧缓存。每个 draw 模块接收 (row, col) 坐标，实时组合输出像素颜色。draw_ctrl 按行号选一路 → 直接送 LCD。BRAM 仅用于存储 512 点波形数据（已由 adc_spi_packer 提供）。

## 四、屏幕布局

```
┌──────────────────────────────────────────────┐
│ 行 0-99:    Freq: 100.0 kHz      模式: 3周期  │  draw_text
│             Upp:  4.91  V                    │
│             Urms: 1.74  V                    │
│             干扰: 已滤除                     │  (题目3)
├──────────────────────────────────────────────┤
│ 行 100-299:                                   │  draw_wave
│         ~~~ 波形曲线 (1或3周期) ~~~            │
├──────────────────────────────────────────────┤
│ 行 300-479:                                   │  draw_spectrum
│  ██                                          │
│  ██ ██                      4.91V / 2.35V... │
│  ██ ██ ██                                     │
│  f1  f2  f3                                   │
└──────────────────────────────────────────────┘
```

## 五、实施步骤

### Step 1: 点亮屏幕（最优先，验证硬件）

1. 写 `lcd_timing.v` — 生成 VSYNC/HSYNC/DE/PCLK
2. 写 `frame_bram.v` — 双端口帧缓存
3. 写 mini 测试：帧缓存填纯色 → LCD 显示

**验收**：屏幕显示纯色。

### Step 2: 画波形

1. 写 `draw_wave.v` — 从 adc_spi_packer 的 512 点 buffer 读取数据，映射到波形区
2. 写 `draw_ctrl.v` — 精简版，只仲裁 waveform 区域
3. 连接：`adc_spi_packer.buffer` → `draw_wave` → `draw_ctrl` → `frame_bram`

**验收**：屏幕实时显示 ADC 采集的波形。

### Step 3: 画文字和频谱

1. 写 `char_rom.v` — ASCII 点阵
2. 写 `draw_text.v` — 读取 Calculate 的 bin/mag，转文字显示
3. 写 `draw_spectrum.v` — 3 根柱子 + 幅值数字
4. 完善 `draw_ctrl.v` — 三区仲裁

**验收**：屏幕显示完整的 G 题界面。

### Step 4: 按键和细节

1. 写 `key_ctrl.v` — 按键消抖，切换 1/3 周期
2. 画网格线、配色优化
3. 综合验证

## 六、接口信号

### draw_ctrl 与各 draw 模块的接口

```verilog
module draw_wave (
    input        clk,
    input [9:0]  row,          // 当前扫描行 (0-479)
    input [9:0]  col,          // 当前扫描列 (0-799)
    input        mode,         // 0=1周期, 1=3周期 (来自key_ctrl)
    input [7:0]  adc_buf[0:511], // 512 个 ADC 点
    output [15:0] pixel_rgb565  // 该像素颜色
);
```

`draw_text` 和 `draw_spectrum` 类似，输入来自 Calculate 的 `Top_bin[2:0]` + `max_data[2:0]`。

### 顶层新增端口

```verilog
module Top_ALL_LCD (
    // ... 现有端口 ...
    output [23:0] lcd_rgb,     // R[7:0], G[7:0], B[7:0]
    output        lcd_vsync,
    output        lcd_hsync,
    output        lcd_de,
    output        lcd_pclk,
    output        lcd_bl,       // 背光
    input         key_mode      // 按键
);
```

## 七、资源预算

| 资源 | 用量 | 总量 | 占比 |
|------|------|------|------|
| LUT | ~2,000 | 53,200 | 3.8% |
| BRAM36 | ~22 | 140 | 16% |
| FF | ~3,000 | 106,400 | 2.8% |
| DSP | 0 | 220 | 0% |
| IO | 31 (LCD) + 1 (按键) | 充足 | — |

## 八、时序约束

```tcl
# LCD 像素时钟 (约 33MHz, 800×480@60Hz)
create_clock -period 30.000 -name lcd_pclk [get_ports lcd_pclk]
set_output_delay -clock lcd_pclk -max 2.0 [get_ports {lcd_rgb[*]}]
```

## 九、注意事项

1. LCD RGB565 只用了 16bit，LCD 接口是 RGB888（24bit），低 2-3 位接地
2. frame_bram Port A (写) 和 Port B (读) 在 blanking 期间存在竞争——只在 blanking 期间写
3. PCLK ≈ 33MHz，sys_clk = 50MHz，写端口比读端口快，blanking 时间内足够更新
4. char_rom 可以用 Xilinx IP Catalog 的 Block Memory Generator 生成，或手写推断
