"""逐像素对比两组截图（PNG 或无损 WebP），用于实现与设计基线的回归检查。

用法：python tests/imgdiff.py <基线目录> <新截图目录> [输出差异图目录] [--max 0.5]
- 同名文件逐张对比（扩展名可以不同：.png / .webp）。
- 像素通道差 > 40 记为变化；任一张变化比例超过 --max（百分比，默认 0）即以退出码 1 结束。
- 指定输出目录时，把变化区域标红后保存，便于人工复核。
依赖：Pillow（pip install pillow）
"""
import os
import sys

from PIL import Image, ImageChops


def load_dir(path):
    out = {}
    for f in os.listdir(path):
        stem, ext = os.path.splitext(f)
        if ext.lower() in ('.png', '.webp'):
            out[stem] = os.path.join(path, f)
    return out


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    limit = 0.0
    if '--max' in sys.argv:
        limit = float(sys.argv[sys.argv.index('--max') + 1])
        args = [a for a in args if a != sys.argv[sys.argv.index('--max') + 1]]
    if len(args) < 2:
        print(__doc__)
        return 2
    base, new = load_dir(args[0]), load_dir(args[1])
    out = args[2] if len(args) > 2 else None
    if out:
        os.makedirs(out, exist_ok=True)
    worst, failed = 0.0, 0
    for name in sorted(base):
        if name not in new:
            print(f'{name}: 缺少新截图')
            failed += 1
            continue
        a = Image.open(base[name]).convert('RGB')
        b = Image.open(new[name]).convert('RGB')
        if a.size != b.size:
            print(f'{name}: 尺寸不同 {a.size} vs {b.size}')
            failed += 1
            continue
        mask = ImageChops.difference(a, b).convert('L').point(lambda x: 255 if x > 40 else 0)
        ratio = mask.histogram()[255] / (a.size[0] * a.size[1]) * 100
        worst = max(worst, ratio)
        flag = '✗' if ratio > limit else '✓'
        if ratio > limit:
            failed += 1
        print(f'{flag} {name}: {ratio:.2f}% 变化，区域 {mask.getbbox()}')
        if out and ratio > 0:
            red = a.copy()
            red.paste((255, 0, 0), mask=mask)
            Image.blend(a, red, .55).save(os.path.join(out, name + '.png'))
    print(f'\n共 {len(base)} 张，超出阈值 {failed} 张，最大变化 {worst:.2f}%')
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
