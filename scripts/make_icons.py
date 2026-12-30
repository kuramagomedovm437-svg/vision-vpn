"""Renders the Vision client "Orbit V" mark in purple.

No third-party libraries: the icon is rasterised analytically and encoded as
PNG/ICO by hand so the build does not depend on ImageMagick or Pillow.

Usage: python scripts/make_icons.py
"""

import json
import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# --- palette -------------------------------------------------------------
BG_INNER = (46, 20, 80)
BG_OUTER = (16, 7, 28)
ACCENT_TOP = (233, 213, 255)
ACCENT_BOTTOM = (139, 92, 246)
ORBIT = (176, 107, 255)
DOT = (233, 213, 255)

MASTER = 512


def lerp(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(len(a)))


def smooth(d, width):
    """Coverage for a shape whose signed distance is d (negative inside)."""
    return max(0.0, min(1.0, 0.5 - d / max(width, 1e-6)))


def segment_distance(px, py, ax, ay, bx, by):
    vx, vy = bx - ax, by - ay
    wx, wy = px - ax, py - ay
    length2 = vx * vx + vy * vy
    t = 0.0 if length2 == 0 else max(0.0, min(1.0, (wx * vx + wy * vy) / length2))
    dx, dy = px - (ax + vx * t), py - (ay + vy * t)
    return math.hypot(dx, dy)


def render(size, radius_ratio):
    bg = [[None] * size for _ in range(size)]
    rg = radius_ratio * size
    cx = size / 2
    cy = size / 2

    # Orbit ellipse parameters (rotated -24 degrees).
    angle = math.radians(-24)
    ca, sa = math.cos(angle), math.sin(angle)
    orbit_rx, orbit_ry = size * 0.360, size * 0.205
    orbit_w = size * 0.028

    # V strokes.
    v_w = size * 0.115
    p1 = (size * 0.305, size * 0.315)
    p2 = (size * 0.5, size * 0.700)
    p3 = (size * 0.695, size * 0.315)
    dot = (size * 0.742, size * 0.286)
    dot_r = size * 0.036

    inv = 1.0 / (size * 0.72)
    for y in range(size):
        for x in range(size):
            px, py = x + 0.5, y + 0.5

            # Rounded-rect background.
            qx = abs(px - cx) - (cx - rg)
            qy = abs(py - cy) - (cy - rg)
            outside = math.hypot(max(qx, 0), max(qy, 0))
            inside = min(max(qx, qy), 0)
            d_rect = outside + inside - rg
            if d_rect > 0.5:
                bg[y][x] = (0, 0, 0, 0)
                continue

            # Radial gradient, centre at 30%/18%.
            gx = (px - size * 0.30) / (size * 0.95)
            gy = (py - size * 0.18) / (size * 0.95)
            t = min(1.0, math.hypot(gx, gy))
            r, g, b = lerp(BG_INNER, BG_OUTER, t)

            # Orbit.
            ox, oy = px - cx, py - cy
            rx = ox * ca + oy * sa
            ry = -ox * sa + oy * ca
            d_ellipse = (math.hypot(rx / orbit_rx, ry / orbit_ry) - 1.0) * min(
                orbit_rx, orbit_ry
            )
            a_orbit = smooth(abs(d_ellipse) - orbit_w / 2, 1.0) * 0.55
            if a_orbit > 0:
                r = r * (1 - a_orbit) + ORBIT[0] * a_orbit
                g = g * (1 - a_orbit) + ORBIT[1] * a_orbit
                b = b * (1 - a_orbit) + ORBIT[2] * a_orbit

            # V mark with vertical gradient.
            d_v = min(
                segment_distance(px, py, *p1, *p2),
                segment_distance(px, py, *p2, *p3),
            )
            a_v = smooth(d_v - v_w / 2, 1.1)
            if a_v > 0:
                vt = min(1.0, max(0.0, (px * 0.4 + py * 0.6) / size))
                col = lerp(ACCENT_TOP, ACCENT_BOTTOM, vt)
                r = r * (1 - a_v) + col[0] * a_v
                g = g * (1 - a_v) + col[1] * a_v
                b = b * (1 - a_v) + col[2] * a_v

            # Dot.
            a_dot = smooth(math.hypot(px - dot[0], py - dot[1]) - dot_r, 1.0)
            if a_dot > 0:
                r = r * (1 - a_dot) + DOT[0] * a_dot
                g = g * (1 - a_dot) + DOT[1] * a_dot
                b = b * (1 - a_dot) + DOT[2] * a_dot

            bg[y][x] = (int(r), int(g), int(b), 255)

    return bg


def render_mark(size):
    """Orbit/V/dot on a transparent canvas (used for Android adaptive icons)."""
    out = [[(0, 0, 0, 0)] * size for _ in range(size)]
    cx = cy = size / 2

    angle = math.radians(-24)
    ca, sa = math.cos(angle), math.sin(angle)
    orbit_rx, orbit_ry = size * 0.360, size * 0.205
    orbit_w = size * 0.028

    v_w = size * 0.115
    p1 = (size * 0.305, size * 0.315)
    p2 = (size * 0.5, size * 0.700)
    p3 = (size * 0.695, size * 0.315)
    dot = (size * 0.742, size * 0.286)
    dot_r = size * 0.036

    for y in range(size):
        for x in range(size):
            px, py = x + 0.5, y + 0.5

            ox, oy = px - cx, py - cy
            rx = ox * ca + oy * sa
            ry = -ox * sa + oy * ca
            d_ellipse = (math.hypot(rx / orbit_rx, ry / orbit_ry) - 1.0) * min(
                orbit_rx, orbit_ry
            )
            a_orbit = smooth(abs(d_ellipse) - orbit_w / 2, 1.0) * 0.55

            d_v = min(
                segment_distance(px, py, *p1, *p2),
                segment_distance(px, py, *p2, *p3),
            )
            a_v = smooth(d_v - v_w / 2, 1.1)

            vt = min(1.0, max(0.0, (px * 0.4 + py * 0.6) / size))
            v_col = lerp(ACCENT_TOP, ACCENT_BOTTOM, vt)

            a_dot = smooth(math.hypot(px - dot[0], py - dot[1]) - dot_r, 1.0)

            layers = [
                (a_orbit, ORBIT),
                (a_v, v_col),
                (a_dot, DOT),
            ]
            r = g = b = 0.0
            a = 0.0
            for alpha, col in layers:
                if alpha <= 0:
                    continue
                r = r * (1 - alpha) + col[0] * alpha
                g = g * (1 - alpha) + col[1] * alpha
                b = b * (1 - alpha) + col[2] * alpha
                a = a * (1 - alpha) + 255 * alpha
            if a > 0:
                out[y][x] = (int(r), int(g), int(b), int(a))
    return out


def compose_foreground(mark, size, scale=0.72):
    """Centre the mark inside a transparent canvas, leaving adaptive safe area."""
    src_size = len(mark)
    out = [[(0, 0, 0, 0)] * size for _ in range(size)]
    offset = (size - size * scale) / 2
    step = 1.0 / scale
    for y in range(size):
        sy = int((y - offset) * step)
        if sy < 0 or sy >= src_size:
            continue
        for x in range(size):
            sx = int((x - offset) * step)
            if 0 <= sx < src_size:
                out[y][x] = mark[sy][sx]
    return out


def downsample(src, src_size, dst_size):
    """Box filter, including alpha."""
    out = [[(0, 0, 0, 0)] * dst_size for _ in range(dst_size)]
    scale = src_size / dst_size
    for y in range(dst_size):
        y0 = int(y * scale)
        y1 = max(y0 + 1, int((y + 1) * scale))
        for x in range(dst_size):
            x0 = int(x * scale)
            x1 = max(x0 + 1, int((x + 1) * scale))
            r = g = b = a = 0
            n = 0
            for sy in range(y0, y1):
                row = src[sy]
                for sx in range(x0, x1):
                    pr, pg, pb, pa = row[sx]
                    r += pr * pa
                    g += pg * pa
                    b += pb * pa
                    a += pa
                    n += 1
            if a == 0:
                out[y][x] = (0, 0, 0, 0)
            else:
                out[y][x] = (r // a, g // a, b // a, a // n)
    return out


def png_bytes(image, alpha=True):
    size = len(image)
    raw = bytearray()
    for row in image:
        raw.append(0)
        for r, g, b, a in row:
            if alpha:
                raw.extend((r, g, b, a))
            else:
                raw.extend((r, g, b))

    def chunk(tag, data):
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    header = struct.pack(">IIBBBBB", size, size, 8, 6 if alpha else 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + chunk(b"IEND", b"")
    )


def ico_bytes(images):
    """32-bit BMP entries plus one PNG entry (256x256) for crisp scaling."""
    entries = []
    payloads = []
    offset = 6 + 16 * len(images)
    for size, image in images:
        if size >= 256:
            data = png_bytes(image)
            entries.append(
                struct.pack("<BBBBHHII", 0, 0, 0, 0, 1, 32, len(data), offset)
            )
        else:
            header = struct.pack(
                "<IiiHHIIiiII",
                40,
                size,
                size * 2,
                1,
                32,
                0,
                size * size * 4,
                0,
                0,
                0,
                0,
            )
            pixels = bytearray()
            for y in range(size - 1, -1, -1):
                for x in range(size):
                    r, g, b, a = image[y][x]
                    pixels.extend((b, g, r, a))
            mask_row = ((size + 31) // 32) * 4
            mask = bytearray()
            for y in range(size - 1, -1, -1):
                row = bytearray(mask_row)
                for x in range(size):
                    if image[y][x][3] == 0:
                        row[x // 8] |= 0x80 >> (x % 8)
                mask.extend(row)
            data = header + bytes(pixels) + bytes(mask)
            entries.append(
                struct.pack("<BBBBHHII", 0, 0, 0, 0, 1, 32, len(data), offset)
            )
        payloads.append(data)
        offset += len(data)
    header = struct.pack("<HHH", 0, 1, len(images))
    return header + b"".join(entries) + b"".join(payloads)


def main():
    desk = render(MASTER, 0.225)
    full = render(MASTER, 0.0)

    ico_sizes = [16, 24, 32, 48, 64, 128, 256]
    ico_images = [(s, downsample(desk, MASTER, s)) for s in ico_sizes]
    ico_path = os.path.join(ROOT, "app", "windows", "runner", "resources", "app_icon.ico")
    with open(ico_path, "wb") as fh:
        fh.write(ico_bytes(ico_images))
    print("ico", ico_path)

    mipmaps = {
        "mdpi": 48,
        "hdpi": 72,
        "xhdpi": 96,
        "xxhdpi": 144,
        "xxxhdpi": 192,
    }
    res = os.path.join(ROOT, "app", "android", "app", "src", "main", "res")
    for bucket, size in mipmaps.items():
        image = downsample(full, MASTER, size)
        path = os.path.join(res, f"mipmap-{bucket}", "ic_launcher.png")
        with open(path, "wb") as fh:
            fh.write(png_bytes(image))
        print("png", path)

    # Android 8+ adaptive icon: purple background + transparent Orbit V.
    foreground_sizes = {
        "mdpi": 108,
        "hdpi": 162,
        "xhdpi": 216,
        "xxhdpi": 324,
        "xxxhdpi": 432,
    }
    fg_master = compose_foreground(render_mark(MASTER), MASTER, 0.72)
    for bucket, size in foreground_sizes.items():
        image = downsample(fg_master, MASTER, size)
        path = os.path.join(res, f"mipmap-{bucket}", "ic_launcher_foreground.png")
        with open(path, "wb") as fh:
            fh.write(png_bytes(image))
        print("png", path)

    anydpi = os.path.join(res, "mipmap-anydpi-v26")
    os.makedirs(anydpi, exist_ok=True)
    with open(os.path.join(anydpi, "ic_launcher.xml"), "w", encoding="utf-8") as fh:
        fh.write(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <background android:drawable="@color/ic_launcher_background"/>\n'
            '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
            "</adaptive-icon>\n"
        )
    values = os.path.join(res, "values")
    os.makedirs(values, exist_ok=True)
    with open(os.path.join(values, "colors.xml"), "w", encoding="utf-8") as fh:
        fh.write(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            "<resources>\n"
            '    <color name="ic_launcher_background">#23103C</color>\n'
            "</resources>\n"
        )
    print("xml", anydpi)

    preview = os.path.join(ROOT, "app", "assets", "icon.png")
    with open(preview, "wb") as fh:
        fh.write(png_bytes(downsample(full, MASTER, 512)))
    print("png", preview)

    # iOS app icon set: opaque full-bleed square (iOS applies its own mask and
    # rejects alpha channels in App Store icons).
    ios_assets = os.path.join(ROOT, "app", "ios", "Runner", "Assets.xcassets")
    appicon_dir = os.path.join(ios_assets, "AppIcon.appiconset")
    with open(os.path.join(appicon_dir, "Contents.json"), encoding="utf-8") as fh:
        appicon_spec = json.load(fh)
    ios_master = render(1024, 0.0)
    icon_cache = {}
    for entry in appicon_spec["images"]:
        filename = entry.get("filename")
        if not filename:
            continue
        points = float(entry["size"].split("x")[0])
        scale = float(entry["scale"].rstrip("x"))
        pixels = int(round(points * scale))
        if pixels not in icon_cache:
            icon_cache[pixels] = downsample(ios_master, 1024, pixels)
        with open(os.path.join(appicon_dir, filename), "wb") as fh:
            fh.write(png_bytes(icon_cache[pixels], alpha=False))
    print("ios appicon", appicon_dir)

    # Launch screen artwork: rounded icon matching the dark launch background.
    launch_dir = os.path.join(ios_assets, "LaunchImage.imageset")
    for filename, pixels in [
        ("LaunchImage.png", 160),
        ("LaunchImage@2x.png", 320),
        ("LaunchImage@3x.png", 480),
    ]:
        with open(os.path.join(launch_dir, filename), "wb") as fh:
            fh.write(png_bytes(render(pixels, 0.225)))
    print("ios launch", launch_dir)


if __name__ == "__main__":
    main()
