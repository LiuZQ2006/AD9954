# ADC 到 FFT 的接口说明与实现建议

## 1. `s_axis_data_tvalid` 是什么时候发？
- `s_axis_data_tvalid` 表示发送端当前驱动的数据有效（数据已准备好且稳定）。
- 推荐做法：在 ADC 采样并准备好要送给 FFT 时将 `tvalid` 置 1，并保持 `tvalid==1` 直到收到 `s_axis_data_tready==1` 并完成一次传输（`tvalid && tready`）。
- 切记：只有在 `tvalid && tready` 时才算一次有效的数据传输（beat）。如果 `tready` 为 0，发送端应保持当前数据与 `tvalid`，等待下一次握手。

## 2. `s_axis_data_tready` 连接到哪里？
- `s_axis_data_tready` 通常连接到 FFT IP 的同名输出（`xfft_0` 的 `s_axis_data_tready`），表示 FFT 是否能接收下一个 beat。
- 在没有跨时钟 FIFO 的简化设计里，若把 `ad_clk` 直接作为 FFT 的 `aclk`，`tready` 直接来自 FFT；若存在速率差或不同域，则在发送端到 FIFO 的接入端使用 FIFO 的 `wr_ready`/`full` 信号作为 backpressure（即把 `s_axis_data_tready` 映射为 FIFO 可写）。

## 3. `s_axis_data_tlast` 是什么时候拉高？
- `tlast` 用来标记帧（packet）的最后一个 beat。对于连续 N 点的 FFT，一般在第 N 个传输发生时（即计数到 N-1 并且该 beat 被实际传输）把 `tlast` 置 1。
- 例：采满 8192 点并在该次 `tvalid&&tready` 发生时输出 `tlast=1`，同时可以驱动 `frame_done` 作为帧完成中断/外部信号。

## 4. `m_axis_data_tdata[47:0]` 每位含义（常见映射，务必以 IP 配置为准）
- Xilinx FFT 的输出宽度受输入宽度、配置（internal bit growth、output bitwidth）和数据格式影响。常见情形：48 位 = 24 位实部 + 24 位虚部（全部为二进制补码，two's‑complement）。
- 所以通常的位域为：
  - `m_axis_data_tdata[47:24]` = Real (two's‑complement)
  - `m_axis_data_tdata[23:0]`  = Imag (two's‑complement)
- 注意事项：
  - 确认 IP 配置里的 `output bitwidth` 与 `bit growth`（每级累加/乘法造成的位扩展）策略；这会影响数值的 Q 格式（小数位位置）和最大幅值。
  - 某些配置还会输出溢出/状态位或把实/虚位置交换，请以你生成的 core 的 Interface 文档或 IP 样例为准。

## 5. 如何从 `m_axis_data_tdata` 得到幅度与相位
- 将实数和虚数按符号（two's‑complement）解析为有符号整数 `Re`、`Im`。
- 幅度（magnitude）：

  magnitude = sqrt(Re*Re + Im*Im)

- 相位（phase）：

  phase = atan2(Im, Re)

- 因为输出是定点表示（fixed-point），在计算前需要把整数按正确的 Q 格式转换为浮点（或在定点域内使用 CORDIC / 近似算法）。并且注意 FFT 的缩放（scaling）会影响幅值绝对数值，需参考 IP 的 shift/scale 配置来还原实际幅值。

## 6. 为什么要做 `signed_sample = ad_data - 8'd128`？
- AD9280 输出为 8-bit 无符号（0..255）。Xilinx FFT 在固定点模式下期望输入为二进制补码（two's‑complement，即有符号，范围以 ± 对称居中）。
- 减去 128 的作用是把 0..255 的无符号序列中心搬到 -128..+127，从而得到以 0 为中心的有符号样值，符合 FFT 的输入格式要求：

  signed_sample = ad_data - 128

- 关于 Vivado2018：FFT IP 在固定点输入模式仍然使用 two's‑complement 表示（这一点在 Xilinx FFT 文档中有明确描述）。因此对 AD9280 的居中变换（减 128）是需要的，否则频谱会有直流偏移（DC 分量非常大），并导致频谱分析结果不正确。

## 7. 是否必须加入 FIFO？什么时候需要
- 加 FIFO（通常是异步 FIFO）在两种情况下强烈建议或必须：
  - `ad_clk` 与 FFT 的 `aclk` 不是同一个时钟域（频率、相位不同或来自不同时钟源）——此时必须用异步 FIFO 进行时钟域跨越。
  - 需要吸收上游采样抖动或下游 FFT backpressure（当发送端采样率恒定但 FFT 需要暂停接收时，FIFO 可做缓冲）。
- 如果你能把 `ad_clk` 直接作为 FFT 的 `aclk`（两者在同一时钟域），且系统能保证 backpressure 可被处理（或 `s_axis_data_tready` 始终为 1），理论上可以不加 FIFO。但生产设计里通常保留 FIFO，增强鲁棒性。

## 8. 简单握手机制/计数示例（伪代码）
```
// 在 aclk 域
if (!aresetn) begin
  tvalid <= 0; tlast <= 0; cnt<=0;
end else begin
  if (sample_ready) begin
    data_reg <= packed_sample; // {imag, real}
    tvalid <= 1;
  end

  if (tvalid && s_axis_data_tready) begin
    // 一个 beat 实际传输完成
    if (cnt == N-1) begin
      tlast <= 1; frame_done <= 1; cnt <= 0;
    end else begin
      cnt <= cnt + 1; tlast <= 0;
    end
    tvalid <= 0; // 下一次待下一个样本准备时再置1
  end
end
```
- 关键点：只在 `tvalid && tready` 时计数并判定 `tlast`；保持 `tvalid` 直到被接受。

## 9. 实施注意事项小结
- 一定要把 ADC 的 unsigned 数据居中（减 128）再送入 FFT。否则会产生严重 DC 偏移。
- 在不同频域间必须加异步 FIFO；若直接把 `ad_clk` 当作 FFT 的 `aclk`，可以省去 FIFO（但需谨慎）。
- 核查 FFT IP 的输入/输出位宽与 scaling（shift）策略，按 IP 文档确定 `m_axis_data_tdata` 的位域和 Q 格式。
- 幅度/相位要用 Re/Im 恢复为实际数值后计算；常在上位机或 DSP 中做 sqrt/atan2，或在 FPGA 中用 CORDIC 实现。

---
文件已保存：claude_md/adc_to_fft_explanation.md
