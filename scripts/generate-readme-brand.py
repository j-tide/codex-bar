#!/usr/bin/env python3
"""Regenerate the README wordmarks and download buttons from the existing app brand."""
from base64 import b64encode
from pathlib import Path
root=Path(__file__).resolve().parents[1]
asset=root/'docs/assets'
icon_path = root / 'codexBar/Assets.xcassets/AppIcon.appiconset/icon_64.png'
icon_data = b64encode(icon_path.read_bytes()).decode('ascii')
for lang in ['zh','en']:
  for theme in ['light','dark']:
    dark=theme=='dark'
    bg,fg,muted,border=('#101b2d','#edf5ff','#a5b8cc','#2a3b54') if dark else ('#eff5fb','#162c46','#476079','#dce8f5')
    subtitle='任务、额度、用量。抬眼就知道。' if lang=='zh' else 'Activity, quotas, and usage at a glance.'
    svg=f'''<svg xmlns="http://www.w3.org/2000/svg" width="1120" height="272" viewBox="0 0 1120 272" role="img" aria-labelledby="title desc">
<title id="title">Gauge</title><desc id="desc">{subtitle}</desc>
<rect x="1" y="1" width="1118" height="270" rx="24" fill="{bg}" stroke="{border}"/>
<image x="370" y="42" width="122" height="122" href="data:image/png;base64,{icon_data}"/>
<text x="512" y="137" fill="{fg}" font-family="SF Pro Display, -apple-system, BlinkMacSystemFont, Helvetica Neue, sans-serif" font-size="88" font-weight="650" letter-spacing="-4">Gauge</text>
<text x="560" y="217" text-anchor="middle" fill="{muted}" font-family="SF Pro Display, -apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="28" font-weight="400" letter-spacing="0.4">{subtitle}</text>
</svg>'''
    (asset/f'brand-{lang}-{theme}.svg').write_text(svg+'\n')
for lang,label in [('zh','下载 macOS 版'),('en','Download for macOS')]:
  width=224 if lang=='zh' else 252
  svg=f'''<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="48" viewBox="0 0 {width} 48" role="img" aria-label="{label}"><rect width="{width}" height="48" rx="10" fill="#28558a"/><g transform="translate(20 14)" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M10 0v12m-4-4 4 4 4-4M2 14v5h16v-5"/></g><text x="55" y="30" fill="#fff" font-family="SF Pro Text, -apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="17" font-weight="600">{label}</text></svg>'''
  (asset/f'download-{lang}.svg').write_text(svg+'\n')
