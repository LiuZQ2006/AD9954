import matplotlib.pyplot as plt
import numpy as np
import re

with open("claude_md/data.md", "r", encoding="utf-8") as f:
    lines = f.read().strip().split("\n")

target = "100KHZ ADC_TEST"
adc_values = []

for i, line in enumerate(lines):
    stripped = line.strip()
    if stripped == target:
        j = i - 1
        while j >= 0:
            prev = lines[j].strip()
            if re.match(r'^[0-9a-fA-F\s]+$', prev) and prev:
                # 逐行按顺序加入，模拟串口实际接收顺序
                for b in prev.split():
                    adc_values.insert(0, int(b, 16))
            else:
                break
            j -= 1
        break

raw = np.array(adc_values)
vref = 3.3
# adc.v: data_out = {8'd0, (adc - 128)}, 中心128=1.65V
v = (raw.astype(float) - 128) / 128 * 1.65 + 1.65

# 计算大概的周期（采样点/周期）。100KHz 信号, 看看数据变化率推算
# 找过零点来估算周期
zero_crossings = []
for k in range(1, len(v)):
    if (v[k-1] - 1.65) * (v[k] - 1.65) < 0:
        zero_crossings.append(k)

if len(zero_crossings) >= 4:
    periods = [zero_crossings[i+2] - zero_crossings[i] for i in range(len(zero_crossings)-2)]
    est_period = int(np.mean(periods))
else:
    est_period = 20  # 猜测

print(f"{target}: {len(raw)} samples, raw {raw.min()}~{raw.max()}")
print(f"  Voltage {v.min():.3f}~{v.max():.3f}V, Vpp {v.max()-v.min():.3f}V")
print(f"  Estimated period: ~{est_period} samples")
print(f"  First 40 values: {raw[:40].tolist()}")

# 取前 ~2.5 个周期放大
show_n = min(est_period * 5 // 2, len(v))
show_start = 0

fig, axes = plt.subplots(2, 1, figsize=(14, 8))

# 全部数据
ax = axes[0]
ax.plot(np.arange(len(v)), v, linewidth=0.5, color='#1f77b4')
ax.set_xlabel("Sample Index")
ax.set_ylabel("Voltage (V)")
ax.set_title(f"{target} - {len(raw)} samples | Vpp={v.max()-v.min():.3f}V | ~{est_period} samples/cycle")
ax.grid(True, alpha=0.3)
# 标记放大的区域
ax.axvspan(show_start, show_start + show_n, alpha=0.15, color='orange')

# 放大 ~2.5 周期
ax = axes[1]
xs = np.arange(show_start, show_start + show_n)
ys = v[show_start:show_start + show_n]
ax.plot(xs, ys, '.-', linewidth=1, markersize=4, color='#ff7f0e')
# 标注每个点的值
for xi, yi in zip(xs, ys):
    ax.annotate(f'{raw[xi]:d}', (xi, yi), textcoords="offset points",
                xytext=(0, 10), fontsize=6, ha='center', color='gray')
ax.set_xlabel("Sample Index")
ax.set_ylabel("Voltage (V)")
ax.set_title(f"Zoom ~2.5 cycles: Samples {show_start}~{show_start+show_n}")
ax.grid(True, alpha=0.3)

plt.tight_layout()
plt.savefig("adc_100khz_test.png", dpi=150)
plt.close()
print("Saved -> adc_100khz_test.png")