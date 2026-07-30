# G 题模拟前端 & MCU 解算设计

## 1. 需求

| 参数 | 要求 |
|------|------|
| 信号 A 频率 | 10 ~ 200 kHz |
| 信号 B 频率 | 10 ~ 500 kHz |
| 输入范围 | 50 mVpp ~ 250 mVpp |
| 基频误差 | ≤ 1 kHz |
| Upp/Urms 误差 | ≤ 5 mV |
| 频谱分量 | 基频 + 2 次谐波的频率和幅值 |

---

## 2. 模拟前端

### 2.1 ADC：AD9280

- 位数：8-bit
- 最大输入范围：2 Vpp
- 1 LSB = 2000 / 256 = 7.8125 mV

### 2.2 运放增益选择

| 方案 | 增益 | 50mVpp → ADC | 250mVpp → ADC | 裕量 |
|------|------|-------------|---------------|------|
| A | ×8 | 400mV (51 LSB) | 2.0V (256 LSB) | 0% |
| **B（选用）** | **×6** | **300mV (38 LSB)** | **1.5V (192 LSB)** | **25%** |
| C | ×5 | 250mV (32 LSB) | 1.25V (160 LSB) | 37.5% |

**选定 ×6**。理由：

- 38 LSB 对 50mVpp 最小信号足够，二次谐波（-20dB → 1/10 → 3.8 LSB）可测
- 25% 裕量包容 1% 电阻误差（最坏 ×6.09）+ 信号源 overshoot
- 电阻方便：G = 1 + Rf/Rg = 6 → Rf/Rg = 5，用 10kΩ / 2kΩ

### 2.3 运放供电

±5V 双电源。轨到轨输出摆幅 ≥ 8Vpp，远大于 AD9280 的 2Vpp 上限，不是瓶颈。

### 2.4 电路结构

```
输入 (50~250mVpp) → 运放 ×6 → AD9280 → FPGA
                        ↑
                  同相放大，Rf=10k, Rg=2k
```

---

## 3. FPGA 数据处理链路

```
adc.v (128偏置去除)
  → Top_FFT_and_ADC (8192点 FFT, Streaming I/O)
  → Calculate.v (CORDIC 直角→极坐标, 取 Top-3 峰值)
  → Packet_Former.v (打包)
  → UART_TX (115200 bps)
  → MCU
```

### 3.1 CORDIC 配置

| 参数 | 值 |
|------|-----|
| 功能 | Translate (向量模式) |
| C_SCALE_COMP | 1 (LUT 补偿，K 已消) |
| C_PHASE_FORMAT | 0 (Radians) |
| C_DATA_FORMAT | 0 (SignedFraction) |
| C_INPUT_WIDTH | 22 |
| C_OUTPUT_WIDTH | 22 |

- **幅值**：K 已由 IP 内部 LUT 补偿，输出 = sqrt(Re² + Im²)，Q2.20 格式（需要 2 整数位，√2 ≈ 1.414）
- **相位**：输出 = atan2(Imag, Real)，Radians 格式（3Q19：1 符号 + 2 整数 + 19 小数），值域 [-π, +π)

---

## 4. UART 包格式

Packet_Former.v 定义的 33 字节包：

```
 0    1-2     3-6      7-10      11-12   13-16    17-20     21-22   23-26    27-30     31   32
AA  | bin1 | mag1  | phase1  | bin2  | mag2  | phase2  | bin3  | mag3  | phase3  | XOR | FF
```

- bin：14 位零扩展 → 16 位，小端序
- mag/phase：22 位符号扩展 → 32 位，小端序
- XOR：字节 1~30 的异或校验
- AA/FF：帧头帧尾

---

## 5. MCU 解算公式

### 5.1 收包

```c
uint8_t rx_buf[33];
// UART 收满 33 字节
// 校验：rx_buf[0]==0xAA, rx_buf[32]==0xFF
// XOR：对字节 1~30 异或，与 rx_buf[31] 比对
```

### 5.2 拼接（小端序）

```c
typedef struct {
    uint16_t bin;
    int32_t  mag_raw;    // 22位符号扩展，在 int32 里自动正确
    int32_t  phase_raw;
} Peak;

Peak peaks[3];
for (int i = 0; i < 3; i++) {
    uint8_t *p = rx_buf + 1 + i * 10;
    peaks[i].bin       = p[0] | (p[1] << 8);
    peaks[i].mag_raw   = p[2] | (p[3] << 8) | (p[4] << 16) | (p[5] << 24);
    peaks[i].phase_raw = p[6] | (p[7] << 8) | (p[8] << 16) | (p[9] << 24);
}
```

### 5.3 转换

```c
for (int i = 0; i < 3; i++) {
    if (peaks[i].bin == 0) continue;  // 空峰值，跳过

    // 频率（FFT 分辨率 = 4.096MHz / 8192 = 500Hz）
    float freq_Hz = peaks[i].bin * 500.0f;

    // 幅值：Q1.21 转浮点 → 除运放增益
    float mag_float = (float)peaks[i].mag_raw / 2097152.0f;  // / 2^21
    float Vpp_input = mag_float / 6.0f;  // 补偿运放 ×6

    // 实际电压：用标准信号源标定
    // float Vpp_real = Vpp_input * K_cal;  // K_cal 由标定得到

    // 相位：Radians 格式 → 度
    float phase_deg = (float)peaks[i].phase_raw * 180.0f / 524288.0f;
    // / 2^19 = / 524288，得到 π 为单位的值；× 180 得到度
    // 负值表示 [-180°, 0)，如需 0~360°：if (phase_deg < 0) phase_deg += 360.0f
}
```

### 5.4 关键常数速查

| 常数 | 值 | 用途 |
|------|-----|------|
| 2^21 | 2097152 | mag 定点转浮点 |
| 2^19 | 524288 | phase 定点转 π 单位 |
| FFT 分辨率 | 500 Hz | bin → 频率 |
| 运放增益 | ×6 | Vpp 还原到输入端 |

### 5.5 空峰值处理

若信号只含有 1~2 个频率分量，多余峰值的 bin/mag/phase 全为 0。MCU 判断 `bin == 0` 跳过即可。

---

*文档创建：2026-07-30*
*对应文件：Calculate.v, Packet_Former.v, adc.v, AD9280 datasheet, G 题要求*
