#!/usr/bin/env python3
"""Regenerate the README wordmarks and download buttons from the Gauge Liquid Glass icon."""
from base64 import b64encode
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
asset = root / 'docs/assets'
light_icon_path = root / 'codexBar/Assets.xcassets/AppIcon.appiconset/icon_256.png'
light_icon_data = b64encode(light_icon_path.read_bytes()).decode('ascii')


def render_dark_icon_base64() -> str:
  icon_doc = root / 'codexBar/AppIcon.icon'
  try:
    dev_dir = subprocess.check_output(['xcode-select', '-p'], text=True).strip()
    ictool = Path(dev_dir).parent / 'Applications/Icon Composer.app/Contents/Executables/ictool'
  except Exception:
    ictool = Path('/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool')

  if not ictool.exists() or not icon_doc.exists():
    return light_icon_data

  with tempfile.TemporaryDirectory(prefix='gauge-brand-dark-') as tmp:
    out_1024 = Path(tmp) / 'dark_1024.png'
    out_256 = Path(tmp) / 'dark_256.png'
    subprocess.run(
        [
            str(ictool),
            str(icon_doc),
            '--export-image',
            '--output-file',
            str(out_1024),
            '--platform',
            'macOS',
            '--rendition',
            'Dark',
            '--width',
            '1024',
            '--height',
            '1024',
            '--scale',
            '1',
        ],
        check=True,
        stdout=subprocess.DEVNULL,
    )
    if shutil.which('sips'):
      subprocess.run(
          ['sips', '-z', '256', '256', str(out_1024), '--out', str(out_256)],
          check=True,
          stdout=subprocess.DEVNULL,
      )
      return b64encode(out_256.read_bytes()).decode('ascii')
    return b64encode(out_1024.read_bytes()).decode('ascii')


dark_icon_data = render_dark_icon_base64()

for lang in ['zh', 'en']:
  for theme in ['light', 'dark']:
    dark = theme == 'dark'
    if dark:
      bg_top, bg_bot = '#0d1729', '#08101e'
      fg, muted, border, top_sheen = '#eff6ff', '#9db3cc', '#223654', 'rgba(130, 194, 255, 0.22)'
      shadow_opacity = '0.35'
      icon_data = dark_icon_data
    else:
      bg_top, bg_bot = '#edf2f8', '#e2eaf4'
      fg, muted, border, top_sheen = '#0e2544', '#466180', '#cad8ea', 'rgba(255, 255, 255, 0.90)'
      shadow_opacity = '0.14'
      icon_data = light_icon_data

    subtitle = '任务、额度、用量。抬眼就知道。' if lang == 'zh' else 'Activity, quotas, and usage at a glance.'
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1120" height="272" viewBox="0 0 1120 272" role="img" aria-labelledby="title desc">
<title id="title">Gauge</title><desc id="desc">{subtitle}</desc>
<defs>
  <linearGradient id="cardBg" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0%" stop-color="{bg_top}"/>
    <stop offset="100%" stop-color="{bg_bot}"/>
  </linearGradient>
  <filter id="iconShadow" x="-15%" y="-15%" width="130%" height="140%">
    <feDropShadow dx="0" dy="6" stdDeviation="10" flood-color="#071326" flood-opacity="{shadow_opacity}"/>
  </filter>
</defs>
<rect x="1" y="1" width="1118" height="270" rx="24" fill="url(#cardBg)" stroke="{border}"/>
<line x1="25" y1="2" x2="1095" y2="2" stroke="{top_sheen}" stroke-width="1.5"/>
<image x="370" y="42" width="122" height="122" filter="url(#iconShadow)" href="data:image/png;base64,{icon_data}"/>
<text x="512" y="137" fill="{fg}" font-family="SF Pro Display, -apple-system, BlinkMacSystemFont, Helvetica Neue, sans-serif" font-size="88" font-weight="650" letter-spacing="-4">Gauge</text>
<text x="560" y="217" text-anchor="middle" fill="{muted}" font-family="SF Pro Display, -apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="28" font-weight="400" letter-spacing="0.4">{subtitle}</text>
</svg>'''
    (asset / f'brand-{lang}-{theme}.svg').write_text(svg + '\n')

for lang, label in [('zh', '下载 macOS 版'), ('en', 'Download for macOS')]:
  width = 224 if lang == 'zh' else 252
  svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="48" viewBox="0 0 {width} 48" role="img" aria-label="{label}">
<defs>
  <linearGradient id="btnBg" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0%" stop-color="#1D6FD8"/>
    <stop offset="100%" stop-color="#1565C0"/>
  </linearGradient>
</defs>
<rect width="{width}" height="48" rx="12" fill="url(#btnBg)"/>
<rect x="0.75" y="0.75" width="{width - 1.5}" height="46.5" rx="11.25" fill="none" stroke="rgba(255,255,255,0.28)" stroke-width="1"/>
<g transform="translate(20 14)" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M10 0v12m-4-4 4 4 4-4M2 14v5h16v-5"/></g>
<text x="55" y="30" fill="#fff" font-family="SF Pro Text, -apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="17" font-weight="600">{label}</text>
</svg>'''
  (asset / f'download-{lang}.svg').write_text(svg + '\n')
