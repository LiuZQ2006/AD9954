import os, re
from PyPDF2 import PdfReader

root = r'c:\Users\18524\Desktop\FPGA\project\TI'
files = ['G题_周期信号测量分析装置.pdf', 'AD9280.pdf']
for name in files:
    path = os.path.join(root, name)
    print('===', name, '===')
    reader = PdfReader(path)
    text = '\n'.join((page.extract_text() or '') for page in reader.pages)
    text = re.sub(r'\s+', ' ', text)
    if 'G题' in name:
        for pat in ['要求', '周期', '频率', '幅值', '采样', 'FFT', '串口', '下位机', 'ADC', 'AD', '分析']:
            m = re.search(pat, text)
            if m:
                start = max(0, m.start()-600)
                end = min(len(text), m.end()+2200)
                print(text[start:end])
                print('\n---\n')
                break
    else:
        for pat in ['sample', 'clock', 'pipeline', 'latency', 'reference', 'single-ended', 'differential', 'input span', 'mode', 'data output', 'timing', 'output data']:
            m = re.search(pat, text, re.I)
            if m:
                start = max(0, m.start()-800)
                end = min(len(text), m.end()+2500)
                print(text[start:end])
                print('\n---\n')
                break
