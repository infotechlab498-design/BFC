from pathlib import Path

from PIL import Image, ImageDraw

SRC_LOGO = Path(
    r"C:\Users\786\.cursor\projects\e-BFC\assets\Group_1-98cc09c1-e91f-435e-b438-118882b76fa1.png"
)
SRC_ICON = Path(
    r"C:\Users\786\.cursor\projects\e-BFC\assets\BFC-Transparent__1__1-2e5cd0d8-92af-47e2-b4fb-44900a612b49.png"
)
BRAND = Path(r"E:\BFC\mobile\assets\branding")
ANDROID_RES = Path(r"E:\BFC\mobile\android\app\src\main\res")


def knock_white(im: Image.Image, threshold: int = 242) -> Image.Image:
    im = im.convert("RGBA")
    px = im.load()
    width, height = im.size
    for y in range(height):
        for x in range(width):
            r, g, b, _a = px[x, y]
            if r >= threshold and g >= threshold and b >= threshold:
                px[x, y] = (r, g, b, 0)
            elif r >= 230 and g >= 230 and b >= 230:
                fade = int(255 * (threshold - min(r, g, b)) / max(1, threshold - 230))
                px[x, y] = (r, g, b, max(0, min(255, fade)))
    return im


def recolor_letters(im: Image.Image, color=(255, 255, 255)) -> Image.Image:
    im = im.convert("RGBA")
    px = im.load()
    width, height = im.size
    cr, cg, cb = color
    for y in range(height):
        for x in range(width):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            if r < 80 and g < 80 and b < 80:
                px[x, y] = (cr, cg, cb, a)
    return im


def fit_on_canvas(
    logo: Image.Image,
    size: int,
    bg: tuple[int, int, int, int],
    pad_ratio: float = 0.16,
) -> Image.Image:
    canvas = Image.new("RGBA", (size, size), bg)
    max_w = int(size * (1 - pad_ratio * 2))
    max_h = int(size * (1 - pad_ratio * 2))
    lw, lh = logo.size
    scale = min(max_w / lw, max_h / lh)
    nw, nh = max(1, int(lw * scale)), max(1, int(lh * scale))
    resized = logo.resize((nw, nh), Image.Resampling.LANCZOS)
    canvas.paste(resized, ((size - nw) // 2, (size - nh) // 2), resized)
    return canvas


def main() -> None:
    BRAND.mkdir(parents=True, exist_ok=True)

    light = knock_white(Image.open(SRC_LOGO))
    light = light.crop(light.getbbox())
    light.save(BRAND / "bfc_logo.png")

    dark_src = Image.open(SRC_ICON).convert("RGBA")
    dark_src = dark_src.crop(dark_src.getbbox())
    logo_on_dark = recolor_letters(dark_src, (255, 255, 255))
    logo_on_dark.save(BRAND / "bfc_logo_on_dark.png")

    icon_master = fit_on_canvas(logo_on_dark, 1024, (0, 0, 0, 255), pad_ratio=0.18)
    icon_master.save(BRAND / "bfc_app_icon.png")

    fg_master = fit_on_canvas(logo_on_dark, 1024, (0, 0, 0, 0), pad_ratio=0.22)
    fg_master.save(BRAND / "bfc_app_icon_foreground.png")

    for size, name in [(32, "favicon.png"), (192, "favicon_192.png"), (512, "favicon_512.png")]:
        fit_on_canvas(logo_on_dark, size, (0, 0, 0, 255), pad_ratio=0.14).save(BRAND / name)

    legacy = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    foreground = {
        "mipmap-mdpi": 108,
        "mipmap-hdpi": 162,
        "mipmap-xhdpi": 216,
        "mipmap-xxhdpi": 324,
        "mipmap-xxxhdpi": 432,
    }
    for folder, size in legacy.items():
        out_dir = ANDROID_RES / folder
        out_dir.mkdir(parents=True, exist_ok=True)
        square = icon_master.resize((size, size), Image.Resampling.LANCZOS)
        square.save(out_dir / "ic_launcher.png")
        round_icon = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        mask = Image.new("L", (size, size), 0)
        ImageDraw.Draw(mask).ellipse((0, 0, size - 1, size - 1), fill=255)
        round_icon.paste(square, (0, 0), mask)
        round_icon.save(out_dir / "ic_launcher_round.png")

    for folder, size in foreground.items():
        out_dir = ANDROID_RES / folder
        fg_master.resize((size, size), Image.Resampling.LANCZOS).save(
            out_dir / "ic_launcher_foreground.png"
        )

    launch_dir = ANDROID_RES / "drawable-nodpi"
    launch_dir.mkdir(parents=True, exist_ok=True)
    fit_on_canvas(logo_on_dark, 512, (0, 0, 0, 0), pad_ratio=0.08).save(
        launch_dir / "launch_logo.png"
    )
    print("wrote branding assets")


if __name__ == "__main__":
    main()
