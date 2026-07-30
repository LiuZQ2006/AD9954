# MCU 端数据解算与校准方案

## 1. 数据包格式（FPGA → MCU，小端字节序）

```
┌──────┬──────────────────────────────────┬──────┬──────┐
│ 0xAA │  3×(bin(2B) + mag(4B) + phase(4B))  │ XOR  │ 0xFF │
│  1B  │              30B                   │  1B  │  1B  │
└──────┴──────────────────────────────────┴──────┴──────┘
                              共 33 字节

XOR = buf[1] ^ buf[2] ^ ... ^ buf[30]
```

### 1.1 各字段含义

| 字段 | 字节 | 类型 | 说明 |
|------|------|------|------|
| bin | 2B LE | uint16 | FFT bin 号 (0~8191) |
| mag | 4B LE | int32 | 幅度，Q2.20 定点格式，符号扩展 |
| phase | 4B LE | int32 | 相位，Scaled Radians，符号扩展 |

### 1.2 无效峰值处理

`bin == 0 && mag == 0` 表示该峰值位为空（如只有 1 个基频没有谐波，则 peak2/3 全零）。

---

## 2. MCU 收包与校验

```c
// 状态机搜索帧头 0xAA
uint8_t buf[33];
uint8_t idx = 0;
uint8_t sync = 0;

void uart_rx_isr(uint8_t byte) {
    if (!sync) {
        if (byte == 0xAA) { sync = 1; idx = 0; buf[idx++] = byte; }
    } else {
        buf[idx++] = byte;
        if (idx == 33) {
            sync = 0;

            // 校验帧尾
            if (buf[32] != 0xFF) return;

            // 校验 XOR
            uint8_t xor = 0;
            for (int i = 1; i <= 30; i++) xor ^= buf[i];
            if (xor != buf[31]) return;

            // 校验通过，处理数据
            process_packet(buf);
        }
    }
}
```

---

## 3. 数据提取（STM32，小端 ARM）

```c
typedef struct {
    int16_t  bin;       // FFT bin 号
    int32_t  mag;       // Q2.20 幅度
    int32_t  phase;     // Scaled Radians 相位
} peak_t;

void process_packet(uint8_t *buf) {
    peak_t peaks[3];

    // 峰值1: offset 1
    peaks[0].bin   = *(int16_t*)(buf + 1);
    peaks[0].mag   = *(int32_t*)(buf + 3);
    peaks[0].phase = *(int32_t*)(buf + 7);

    // 峰值2: offset 11
    peaks[1].bin   = *(int16_t*)(buf + 11);
    peaks[1].mag   = *(int32_t*)(buf + 13);
    peaks[1].phase = *(int32_t*)(buf + 17);

    // 峰值3: offset 21
    peaks[2].bin   = *(int16_t*)(buf + 21);
    peaks[2].mag   = *(int32_t*)(buf + 23);
    peaks[2].phase = *(int32_t*)(buf + 27);

    // 过滤无效峰值
    int valid_count = 0;
    peak_t valid[3];
    for (int i = 0; i < 3; i++) {
        if (!(peaks[i].bin == 0 && peaks[i].mag == 0)) {
            valid[valid_count++] = peaks[i];
        }
    }

    // 解算物理值
    compute(valid, valid_count);
}
```

---

## 4. 物理值换算

### 4.1 频率

```c
float freq_Hz = (float)peak.bin * 500.0f;
// 分辨率 500Hz = 4.096MHz / 8192
```

### 4.2 幅度 → 峰峰值（校准法）

```c
// 校准系数（一次性写入 Flash）
float cal_K;   // 单位: mV / LSB

// 测量
float Upp_mV = (float)peak.mag * cal_K;
```

**校准系数 K 的确定**：

1. 信号源输出已知峰峰值的正弦波（如 100mVpp，50kHz）
2. MCU 记录收到的 raw_mag
3. `cal_K = 100.0f / (float)raw_mag`
4. 存入 Flash，后续直接使用

**K 覆盖了全链路参数**：

```
raw = Upp_in × G × (256/Vref) × 4096 × 2^20

其中:
  G     = 前端运放增益
  Vref  = ADC 参考电压
  4096  = FFT 振幅→幅值增益 (N/2)
  2^20  = Q2.20 定点缩放

cal_K = Upp_cal / raw_cal
      = 1 / (G × 256/Vref × 4096 × 2^20)

之后: Upp = raw × cal_K  ← 一步完成所有换算
```

### 4.3 有效值（纯正弦波）

```c
float Urms_mV = Upp_mV / 2.828f;   // Upp / (2√2)
```

### 4.4 相位

```c
// 弧度
float phase_rad = (float)peak.phase * 3.14159265f / 2097152.0f;
// 角度
float phase_deg = (float)peak.phase * 180.0f / 2097152.0f;

// 2097152 = 2^21
```

---

## 5. 波形重建（用于 LCD 显示）

```c
// 用基频+谐波重建一个周期的波形
void reconstruct_waveform(peak_t *peaks, int count,
                          float *buf, int samples) {
    float dt = 1.0f / (peaks[0].freq * samples);

    for (int t = 0; t < samples; t++) {
        float y = 0;
        for (int i = 0; i < count; i++) {
            float mag_norm = (float)peaks[i].mag * cal_K;  // 转 mV
            float phase_rad = (float)peaks[i].phase * 3.14159265f / 2097152.0f;
            float omega = 2 * 3.14159265f * (peaks[0].bin * 500.0f) * (i + 1);
            y += mag_norm * sin(omega * t * dt + phase_rad);
        }
        buf[t] = y;
    }

    // Upp = max(buf) - min(buf)
    // Urms = sqrt(mean(buf²))
}
```

---

## 6. 完整解算流程

```
UART 中断收字节
  │
  ├─ 搜索 0xAA 帧头
  ├─ 收满 33 字节
  ├─ 校验 XOR + 0xFF 帧尾
  │
  ├─ 提取 3 组 {bin, mag, phase}（小端直接 memcpy）
  ├─ 过滤 bin==0 && mag==0 的无效位
  │
  ├─ 频率 = bin × 500Hz
  ├─ 峰峰值 = mag × cal_K
  ├─ 有效值 = Upp / 2.828
  ├─ 相位 = phase × 180° / 2^21
  │
  └─ 重建波形 → LCD 显示
```

---

## 7. 数据精度

| 指标 | 精度 | 说明 |
|------|------|------|
| 频率 | 500Hz（不插值）<50Hz（三点插值） | 插值在 MCU 或 FPGA 端实现均可 |
| 幅度 | 取决于校准精度 | 8-bit ADC + FFT 处理增益，5mV 有望达标 |
| 相位 | ~0.00015° / LSB | 远超需求 |

---

*文档创建：2026-07-30*
*关联文件：Packet_Former.v, UART_TX.v, Calculate.v*