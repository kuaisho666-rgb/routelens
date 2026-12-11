from PIL import Image, ImageDraw
import os

SS = 3                      # 超采样倍数
S = 1024
W = S * SS


def bez(p0, p1, p2, p3, n=700):
    pts = []
    for i in range(n + 1):
        t = i / n
        mt = 1 - t
        x = mt**3*p0[0] + 3*mt**2*t*p1[0] + 3*mt*t**2*p2[0] + t**3*p3[0]
        y = mt**3*p0[1] + 3*mt**2*t*p1[1] + 3*mt*t**2*p2[1] + t**3*p3[1]
        pts.append((x, y))
    return pts


def stamp(draw, pts, color, width):
    """圆头印章式描线：沿路径盖圆，不会有 joint 毛刺"""
    r = width / 2.0
    for (x, y) in pts:
        draw.ellipse([x - r, y - r, x + r, y + r], fill=color)


def s(v):
    return v * SS


# --- 底：竖向渐变 ---
img = Image.new("RGB", (W, W), (14, 32, 46))
d = ImageDraw.Draw(img)
top = (9, 24, 37)
bot = (27, 70, 95)
for y in range(W):
    t = y / (W - 1)
    c = tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3))
    d.line([(0, y), (W, y)], fill=c)

# --- 细网格（RGBA 叠加，透明度才生效）---
grid = Image.new("RGBA", (W, W), (0, 0, 0, 0))
gd = ImageDraw.Draw(grid)
step = 128 * SS
for x in range(0, W + 1, step):
    gd.line([(x, 0), (x, W)], fill=(255, 255, 255, 16), width=max(1, SS))
for y in range(0, W + 1, step):
    gd.line([(0, y), (W, y)], fill=(255, 255, 255, 16), width=max(1, SS))
img = Image.alpha_composite(img.convert("RGBA"), grid).convert("RGB")
d = ImageDraw.Draw(img)

start = (s(212), s(800))
end = (s(812), s(230))

expensive = bez(start, (s(300), s(600)), (s(700), s(660)), end)
cheap = bez(start, (s(415), s(690)), (s(495), s(330)), end)

# 灰：App 首推的那条（绕远、贵）
stamp(d, expensive, (96, 118, 136), s(44))
# 琥珀：被藏起来的省钱那条
stamp(d, cheap, (255, 184, 62), s(52))

# 起终点
for (p, c) in [(start, (66, 212, 146)), (end, (255, 94, 90))]:
    r = s(45)
    d.ellipse([p[0]-r, p[1]-r, p[0]+r, p[1]+r], fill=(255, 255, 255))
    r2 = s(33)
    d.ellipse([p[0]-r2, p[1]-r2, p[0]+r2, p[1]+r2], fill=c)

# 价签
cx, cy, R = s(778), s(790), s(120)
d.ellipse([cx-R, cy-R, cx+R, cy+R], fill=(255, 255, 255))
d.ellipse([cx-R+s(12), cy-R+s(12), cx+R-s(12), cy+R-s(12)], fill=(13, 30, 44))

w = s(11)
gold = (255, 184, 62)
d.line([(cx - s(42), cy - s(48)), (cx, cy - s(10))], fill=gold, width=int(w))
d.line([(cx + s(42), cy - s(48)), (cx, cy - s(10))], fill=gold, width=int(w))
d.line([(cx, cy - s(10)), (cx, cy + s(50))], fill=gold, width=int(w))
d.line([(cx - s(36), cy + s(8)), (cx + s(36), cy + s(8))], fill=gold, width=int(w))
d.line([(cx - s(36), cy + s(34)), (cx + s(36), cy + s(34))], fill=gold, width=int(w))

img = img.resize((S, S), Image.LANCZOS)

out_dir = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "RouteLens", "Assets.xcassets", "AppIcon.appiconset"))
os.makedirs(out_dir, exist_ok=True)
path = os.path.join(out_dir, "icon-1024.png")
img.save(path, "PNG")
print("saved", path, img.size)
