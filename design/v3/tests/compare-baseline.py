"""T-Q3：把 V3BaselineUITests 的截图与 M0 基线并排对比。

用法：python compare-baseline.py <结果.xcresult 或已导出目录> <输出目录> [基线目录]
- 从 xcresult 导出附件，按附件名匹配同名基线；iPad 横屏截图自动旋转，统一缩放到 1x。
- 每张输出一幅左右并排图（左 = 基线，右 = 实现），并打印差异像素占比供排序。
依赖：Pillow
"""
import json
import os
import subprocess
import sys
import tempfile

from PIL import Image, ImageChops

HERE = os.path.dirname(os.path.abspath(__file__))


def export(src):
    if not src.endswith('.xcresult'):
        return src
    out = tempfile.mkdtemp()
    subprocess.run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', src, '--output-path', out],
                   check=True, stdout=subprocess.DEVNULL)
    return out


def shots(folder):
    found = {}
    for test in json.load(open(os.path.join(folder, 'manifest.json'))):
        for a in test['attachments']:
            # 附件名形如「atlas-ipad-light_0_UUID.png」
            found[a['suggestedHumanReadableName'].rsplit('_', 2)[0]] = os.path.join(folder, a['exportedFileName'])
    return found


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    src, out = sys.argv[1], sys.argv[2]
    base_dir = sys.argv[3] if len(sys.argv) > 3 else os.path.join(HERE, '..', 'site', 'baseline', 'm0')
    os.makedirs(out, exist_ok=True)
    rows = []
    for name, path in sorted(shots(export(src)).items()):
        if not path.endswith('.png'):
            continue
        im = Image.open(path).convert('RGB')
        base_path = os.path.join(base_dir, name + '.webp')
        landscape = '-ipad-' in name or name.endswith('-ipad')
        if landscape and im.height > im.width:
            im = im.rotate(90, expand=True)
        if not os.path.exists(base_path):
            im.resize((im.width // 2, im.height // 2), Image.LANCZOS).save(os.path.join(out, name + '.png'))
            rows.append((-1, name))
            continue
        base = Image.open(base_path).convert('RGB')
        im = im.resize(base.size, Image.LANCZOS)
        diff = ImageChops.difference(base, im).convert('L').point(lambda v: 255 if v > 40 else 0)
        ratio = diff.histogram()[255] / (base.width * base.height) * 100
        pair = Image.new('RGB', (base.width * 2 + 16, base.height), 'white')
        pair.paste(base, (0, 0))
        pair.paste(im, (base.width + 16, 0))
        pair.save(os.path.join(out, name + '.png'))
        rows.append((ratio, name))
    for r, n in sorted(rows, reverse=True):
        print(f'{n}: ' + ('无同名基线，仅导出' if r < 0 else f'{r:.1f}%'))
    return 0


if __name__ == '__main__':
    sys.exit(main())
