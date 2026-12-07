from PIL import Image, ImageDraw
import os

base_dir = os.getcwd()

def draw_icon(size):
    img = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    for y in range(size):
        t = y / (size - 1)
        r = int(54 + (136 - 54) * t)
        g = int(108 + (84 - 108) * t)
        b = int(216 + (42 - 216) * t)
        draw.line([(0, y), (size, y)], fill=(r, g, b, 255))
    overlay = Image.new('RGBA', (size, size), (255, 255, 255, 0))
    overlay_draw = ImageDraw.Draw(overlay)
    radius = int(size * 0.75)
    cx, cy = size * 0.45, size * 0.3
    for i in range(radius, 0, -1):
        alpha = int(80 * (1 - i / radius))
        overlay_draw.ellipse([cx - i, cy - i, cx + i, cy + i], fill=(255, 255, 255, alpha))
    img = Image.alpha_composite(img, overlay)
    square_size = int(size * 0.6)
    square_left = int(size * 0.2)
    square_top = int(size * 0.2)
    square_rect = [square_left, square_top, square_left + square_size, square_top + square_size]
    draw.rounded_rectangle(square_rect, radius=int(size * 0.16), fill=(255, 255, 255, 220))
    inner_radius = int(size * 0.26)
    draw.ellipse([
        size/2 - inner_radius,
        size/2 - inner_radius * 1.1,
        size/2 + inner_radius,
        size/2 + inner_radius * 0.9,
    ], fill=(107, 114, 248, 255))
    stroke = max(size // 22, 12)
    w = size * 0.15
    h = size * 0.38
    x = size * 0.35
    y = size * 0.28
    draw.line([(x, y), (x, y + h)], fill=(255, 255, 255, 255), width=stroke)
    draw.line([(x + 2*w, y), (x + 2*w, y + h)], fill=(255, 255, 255, 255), width=stroke)
    draw.line([(x, y + h * 0.5), (x + 2*w, y + h * 0.5)], fill=(255, 255, 255, 255), width=stroke)
    leaf = [
        (x + 1.4*w, y + 0.12*h),
        (x + 1.8*w, y),
        (x + 2.5*w, y + 0.15*h),
        (x + 1.8*w, y + 0.22*h),
    ]
    draw.polygon(leaf, fill=(16, 185, 129, 255))
    draw.line([leaf[0], leaf[2]], fill=(255, 255, 255, 255), width=max(1, stroke // 3))
    return img

os.makedirs(os.path.join(base_dir, 'assets'), exist_ok=True)
logo_path = os.path.join(base_dir, 'assets', 'app_logo.png')
draw_icon(512).save(logo_path)
print('Created', logo_path)
android_sizes = {
    'mipmap-mdpi': 48,
    'mipmap-hdpi': 72,
    'mipmap-xhdpi': 96,
    'mipmap-xxhdpi': 144,
    'mipmap-xxxhdpi': 192,
}
for folder, size in android_sizes.items():
    path = os.path.join(base_dir, 'android', 'app', 'src', 'main', 'res', folder)
    os.makedirs(path, exist_ok=True)
    file_path = os.path.join(path, 'ic_launcher.png')
    draw_icon(size).save(file_path)
    print('Created', file_path)
macos_dir = os.path.join(base_dir, 'macos', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset')
ios_dir = os.path.join(base_dir, 'ios', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset')
for path_dir, sizes in [
    (macos_dir, [(16, 'app_icon_16.png'), (32, 'app_icon_32.png'), (64, 'app_icon_64.png'), (128, 'app_icon_128.png'), (256, 'app_icon_256.png'), (512, 'app_icon_512.png'), (1024, 'app_icon_1024.png')]),
    (ios_dir, [(20, 'Icon-App-20x20@1x.png'), (40, 'Icon-App-20x20@2x.png'), (60, 'Icon-App-20x20@3x.png'), (29, 'Icon-App-29x29@1x.png'), (58, 'Icon-App-29x29@2x.png'), (87, 'Icon-App-29x29@3x.png'), (40, 'Icon-App-40x40@1x.png'), (80, 'Icon-App-40x40@2x.png'), (120, 'Icon-App-40x40@3x.png'), (120, 'Icon-App-60x60@2x.png'), (180, 'Icon-App-60x60@3x.png'), (76, 'Icon-App-76x76@1x.png'), (152, 'Icon-App-76x76@2x.png'), (167, 'Icon-App-83.5x83.5@2x.png'), (1024, 'Icon-App-1024x1024@1x.png')])
]:
    for size, filename in sizes:
        file_path = os.path.join(path_dir, filename)
        draw_icon(size).save(file_path)
        print('Created', file_path)
print('Done')
