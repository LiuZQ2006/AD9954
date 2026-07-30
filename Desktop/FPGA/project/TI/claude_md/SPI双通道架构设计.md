# SPI 双通道架构设计

## 1. 架构总览

```
                              ┌─→ BRAM(PingPong) → SPI_ADC_TX → MCU(波形显示)
                              │    8192×8bit
ad_data[7:0] ──→ adc.v ──→ demux ──┤
             4.096MHz              │
                              └─→ FFT → CORDIC → Calculate → SPI_FFT_TX → MCU(频率/幅值)
```

两路完全独立，共享同一个 ADC 采集。不需要 CORDIC 算相位——波形直接从 ADC 数据画。

## 2. 时序预算（每帧 2ms）

| 环节 | 耗时 | 说明 |
|------|------|------|
| ADC 采样 8192 点 | 2.00 ms | 4.096MHz × 8192 |
| FFT 处理 | <0.5 ms | 50MHz 时钟，流水线 |
| CORDIC+峰值搜索 | <0.2 ms | |
| SPI 发 FFT 结果 (33B) | 0.01 ms | 25MHz SPI |
| SPI 发 ADC 数据 (≤1262B) | ≤0.40 ms | 3周期@10kHz(最多) |
| **总计 (FFT结果)** | **<0.01 ms** | |
| **总计 (ADC数据)** | **≤0.40 ms** | |

全部在 2ms 帧窗口内完成。

## 3. SPI 包协议（25MHz, Mode 0, MSB first）

每帧发送两个数据包：

### 包1：FFT 结果包（33 字节，格式不变）
```
0xAA | 3×(bin2B LE + mag4B LE + phase4B LE) | XOR | 0xFF
```
- phase 字段保持（可选：后续可换为 Re/Im），MCU 当前可忽略

### 包2：ADC 波形数据包（变长）
```
0xFF | N×adc_byte | 0x00 0x00
```
- 0xFF：帧头
- N 个原始 ADC 值（每个 1 字节）
- 0x00 0x00：帧尾

N 根据基频自动计算：
- 最低频 10kHz → 3 周期 × 4.096M/10k = 1229 点
- 最高频 200kHz → 3 周期 → 62 点

### 完整 SPI 帧时序
```
[ FFT包(33B) ] [ 波形包(变长) ]
     ← 0.01ms →   ← ≤0.40ms →
```

## 4. FPGA 模块清单

| 模块 | 作用 | 新增/复用 |
|------|------|------|
| adc.v | 4.096MHz 采样，AXI-Stream 输出 | 复用（已修复） |
| xfft_0 | 8192 点 FFT | 复用 |
| cordic_0 | Cartesian→Polar | 复用 |
| Calculate.v | 峰值搜索，Top-3 | 复用（已修复） |
| **bram_buffer.v** | Ping-Pong BRAM，8192×8bit | **新增** |
| **spi_fft_tx.v** | SPI 主机，发 FFT 结果 | **新增** |
| **spi_adc_tx.v** | SPI 主机，发 ADC 波形 | **新增** |
| Top_ALL_SPI.v | 顶层 | **新增** |

## 5. BRAM Ping-Pong 设计

```
Bank0 (8192B): 帧N采集 ← SPI正在发帧N-1的数据
Bank1 (8192B): 帧N+1采集 ← SPI正在发帧N的数据
```

- ADC 写 Bank0 时，SPI 从 Bank1 读
- 帧结束信号切换 Bank
- 帧结束时同时触发 FFT（FFT 用 AXI-Stream 直接算，不需要 BRAM）

## 6. MCU 端处理（H7）

```c
// SPI DMA 收数据（双缓冲）
void spi_rx_callback(uint8_t *buf, int len) {
    // 根据第一个字节区分包类型
    if (buf[0] == 0xAA) {
        // FFT 结果包
        process_fft_packet(buf);
    } else if (buf[0] == 0xFF) {
        // ADC 波形包
        display_waveform(buf + 1, len - 3);  // 去掉头和尾
    }
}
```

波形显示直接画 ADC 值（减 128 去 DC），不需要任何数学运算。

## 7. 待定事项

1. **SPI 引脚分配**：两个 SPI 各需 CLK + MOSI + CS（6 个引脚），还是复用 1 个 SPI
2. **两个 SPI 是否共用 CS 区分？** 还是分时复用一根 SPI 总线
3. **FFT 结果包中 phase 字段**：当前 CORDIC 相位可能不准，是否换成 Re/Im 让 MCU 算？
