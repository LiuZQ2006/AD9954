# MCU (H7) 端任务详解

## 一、硬件连接

```
FPGA (Zynq-7020)                    MCU (STM32H7)
    UART_TX   ────────────────────→   UART_RX    (频率包, 256kbps)
    SPI_SCLK  ────────────────────→   SPI_SCK    (波形数据, 25MHz)
    SPI_MOSI  ────────────────────→   SPI_MOSI
    SPI_CS    ────────────────────→   SPI_NSS
    GND       ────────────────────→   GND
```

两路独立：
- **UART**：每 2ms 发一个 FFT 结果包（33 字节），含频率和幅值
- **SPI**：每 2ms 发一个 ADC 波形包（515 字节），含 512 个原始采样点

---

## 二、UART 通道 —— FFT 结果包（33 字节）

### 包格式（和现在完全一样）

```
字节 0:    0xAA                          帧头
字节 1-2:  bin1 (2字节, 小端)             峰值1的FFT bin号
字节 3-6:  mag1 (4字节, 小端)             峰值1的幅度
字节 7-10: phase1 (4字节, 小端)           峰值1的相位（可以忽略）
字节 11-20: bin2, mag2, phase2            峰值2
字节 21-30: bin3, mag3, phase3            峰值3
字节 31:   XOR                           校验
字节 32:   0xFF                          帧尾
```

### 接收方式

串口中断收，搜索 `0xAA` 帧头，收满 33 字节后校验 XOR 和 `0xFF` 帧尾。

### 换算

```
频率 (Hz)  = bin × 500
频率 (kHz) = bin × 0.5

Upp (mV)   = mag × K          （K 是校准系数，需一次性实测）
Urms (mV)  = Upp / 2.828

例子: bin=200, mag=242000, K=0.0203
  → 频率 = 200×0.5 = 100.0 kHz
  → Upp   = 242000×0.0203 = 4913 mV = 4.91 V
  → Urms  = 4913/2.828 = 1737 mV = 1.74 V
```

---

## 三、SPI 通道 —— ADC 波形包（515 字节）

### 包格式

```
字节 0:       0xFF                        帧头
字节 1-512:   512个原始ADC值 (每个1字节)    值范围 0~255
字节 513-514: 0x00 0x00                   帧尾
```

### 接收方式

SPI 从机 + DMA，收到 `0xFF` 帧头后收 515 字节，校验最后两字节是否为 `0x00 0x00`。

---

## 四、波形显示（画 256 个点）

### 4.1 MCU 自己重采样到 256 个点

FPGA 发多少点 MCU 就收多少点，然后 MCU 自己缩放成 256 个画到屏幕上：

```c
#define ADC_TOTAL   512    // FPGA 发了 512 个点
#define SCREEN_PTS  256    // 屏幕画 256 个点

uint8_t adc_raw[ADC_TOTAL];   // 收到的原始数据

// 512 → 256：每 2 个点取平均（或直接每隔一个取，都可以）
for (int i = 0; i < SCREEN_PTS; i++) {
    int idx = i * ADC_TOTAL / SCREEN_PTS;   // 映射索引
    adc_display[i] = adc_raw[idx];
}
```

### 4.2 转为相对值画到屏幕（不需要换算绝对电压）

波形形状只和 ADC 值的相对变化有关，直接把 ADC 值映射到屏幕坐标：

```c
// 去 DC（算平均值），让波形在屏幕中间
float sum = 0;
for (int i = 0; i < SCREEN_PTS; i++) sum += adc_display[i];
float dc = sum / SCREEN_PTS;                // 直流偏置 ≈128

// 画 256 个点
for (int i = 0; i < SCREEN_PTS; i++) {
    float centered = adc_display[i] - dc;   // 去DC, 范围约 -128~+127
    // 映射到屏幕: 负值在下半屏, 正值在上半屏
    int y = SCREEN_HEIGHT / 2 - (int)(centered * SCREEN_HEIGHT / 256);
    draw_pixel(i, y);
}
```

### 4.3 横轴标注周期

用 FFT 包里的基频算出周期，标在横轴上：

```c
float period_us = 1000000.0f / freq_Hz;     // 一个周期多少微秒
float total_us  = ADC_TOTAL / 4096000.0f * 1000000.0f;  // 横轴总时间

for (int n = 1; n * period_us < total_us; n++) {
    int x = (int)(n * period_us / total_us * SCREEN_PTS);
    draw_dashed_line_at(x);                 // 周期分隔线
}
```

---

## 五、校准系数 K（一次性）

```
1. 信号源输出已知峰峰值的正弦波（比如 100kHz, 5V峰值=10Vpp）
2. 串口收到该条件下的 mag 值（比如 mag=242000）
3. K = 已知Upp(mV) / mag
      = 10000 / 242000
      = 0.0413

4. 把这个 K 写死到代码里
5. 以后所有测量: Upp(mV) = mag × K
```

**注意**：如果输入改了（比如换了放大电路、换了 ADC 模块），K 得重新校准。

---

## 六、频谱图显示

就用 FFT 包里的 3 个峰值画柱状图：

```c
// 横轴: 频率
// 纵轴: mag 原始值（或换算后的Upp）

struct {
    float freq_kHz;    // 频率
    float Upp_V;       // 峰峰值
} peaks[3];

// 过滤无效峰: bin==0 && mag==0
int valid_count = 0;
if (!(bin1 == 0 && mag1 == 0)) {
    peaks[valid_count].freq_kHz = bin1 * 0.5f;
    peaks[valid_count].Upp_V    = mag1 * K / 1000.0f;
    valid_count++;
}
// bin2, bin3 同理...

// 画柱状图
for (int i = 0; i < valid_count; i++) {
    draw_bar(peaks[i].freq_kHz, peaks[i].Upp_V);
}
```

---

## 七、完整显示流程（每 2ms 一帧）

```
1. UART 中断收 33 字节 → 解析 bin1/2/3, mag1/2/3
2. SPI DMA 收 515 字节 → 解析 512 个 ADC 值

3. 每 100~200ms 刷新一次屏幕:
   a. 频率显示:  bin1 × 500 Hz
   b. Upp显示:   mag1 × K mV
   c. Urms显示:  Upp / 2.828
   d. 频谱图:    画 3 根柱子 (频率 vs 幅度)
   e. 波形图:    取 256 个点 → 去DC → 画折线
```

---

## 八、常量速查

| 常量 | 值 | 含义 |
|------|------|------|
| `fs` | 4,096,000 Hz | ADC 采样率 |
| `FREQ_PER_BIN` | 500 Hz | 频率分辨率 |
| `K` | 需实测 | 校准系数 mV/LSB |
| `ADC_TOTAL` | 512 | FPGA 每帧发的 ADC 点数 |
| `SCREEN_PTS` | 256 | 屏幕能画的点数 |
