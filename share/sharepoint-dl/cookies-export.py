#!/usr/bin/env python3
"""Экспорт cookies браузеров в формат Netscape (curl / aria2). См. man sharepoint-dl."""

from __future__ import annotations

import argparse
import http.cookiejar
import os
import sys
from pathlib import Path
from typing import Callable

import browser_cookie3 as bc3

BrowserCookieError = bc3.BrowserCookieError

BROWSER_CHOICES = (
    "auto",
    "chrome",
    "chromium",
    "brave",
    "edge",
    "opera",
    "opera_gx",
    "vivaldi",
    "arc",
    "firefox",
    "librewolf",
    "safari",
)


def _home() -> Path:
    return Path(os.environ.get("HOME", "~")).expanduser()


def netscape_epoch(expires: float | None) -> int:
    if expires is None:
        return 0
    try:
        return int(expires)
    except (TypeError, ValueError):
        return 0


def jar_to_netscape(jar: http.cookiejar.CookieJar, fp) -> None:
    fp.write("# Netscape HTTP Cookie File\n")
    fp.write("# https://curl.se/docs/http-cookies.html\n\n")
    cookies = sorted(jar, key=lambda c: (c.domain, c.path, c.name))
    for c in cookies:
        secure = "TRUE" if c.secure else "FALSE"
        dom = c.domain or ""
        include = "TRUE" if dom.startswith(".") else "FALSE"
        path = c.path or "/"
        fp.write(
            f"{dom}\t{include}\t{path}\t{secure}\t{netscape_epoch(c.expires)}\t{c.name}\t{c.value}\n"
        )


def path_looks_chrome(p: str) -> bool:
    pl = p.lower()
    return (
        "google-chrome" in pl
        or "google/chrome" in pl.replace("\\", "/")
        or "com.google.chrome" in pl
        or ("/chrome/" in pl and "chromium" not in pl)
    )


def pick_chromium_like_loader(cookie_path: str) -> Callable[..., http.cookiejar.CookieJar]:
    lp = cookie_path.lower()
    if ".mozilla" in lp or "librewolf" in lp:
        raise ValueError("not a chromium cookies path")
    if "vivaldi" in lp:
        return bc3.vivaldi
    if "microsoft-edge" in lp or "msedge" in lp:
        return bc3.edge
    if "bravesoftware" in lp or "brave-browser" in lp:
        return bc3.brave
    if "opera-gx" in lp or "operagx" in lp.replace(" ", ""):
        return bc3.opera_gx
    if "opera" in lp:
        return bc3.opera
    if "arc" in lp and ("user data" in lp or "application support/arc" in lp):
        return bc3.arc
    if path_looks_chrome(cookie_path):
        return bc3.chrome
    return bc3.chromium


def _add_cookie_file(lst: list[Path], seen: set[str], p: Path) -> None:
    if not p.is_file():
        return
    r = str(p.resolve())
    if r not in seen:
        seen.add(r)
        lst.append(p.resolve())


def _profile_cookies(lst: list[Path], seen: set[str], config_root: Path) -> None:
    if not config_root.is_dir():
        return
    _add_cookie_file(lst, seen, config_root / "Default" / "Cookies")
    for p in sorted(config_root.glob("Profile */Cookies")):
        _add_cookie_file(lst, seen, p)


def collect_chromium_like_paths() -> list[Path]:
    h = _home()
    seen: set[str] = set()
    out: list[Path] = []

    xdg = os.environ.get("XDG_CONFIG_HOME", str(h / ".config"))
    cfg = Path(xdg)

    for pkg in ("chromium",):
        root = h / "snap" / pkg
        if not root.is_dir():
            continue
        _profile_cookies(out, seen, root / "common" / "chromium")
        for p in root.glob("*/.config/chromium/Default/Cookies"):
            _add_cookie_file(out, seen, p)
        for p in root.glob("*/.config/chromium/Profile */Cookies"):
            _add_cookie_file(out, seen, p)

    for snap_pkg in ("google-chrome", "chrome"):
        root = h / "snap" / snap_pkg
        if not root.is_dir():
            continue
        for sub in (
            root / "common" / "google-chrome",
            root / "common" / "chrome",
            root / "common" / ".config" / "google-chrome",
        ):
            _profile_cookies(out, seen, sub)
        for p in root.glob("*/.config/google-chrome/Default/Cookies"):
            _add_cookie_file(out, seen, p)
        for p in root.glob("*/.config/google-chrome/Profile */Cookies"):
            _add_cookie_file(out, seen, p)

    snap_profiles = (
        ("brave", ("BraveSoftware", "Brave-Browser")),
        ("microsoft-edge", (".config", "microsoft-edge")),
        ("opera", (".config", "opera")),
        ("opera-gx", (".config", "opera-gx")),
        ("vivaldi", (".config", "vivaldi")),
    )
    for pkg, tail in snap_profiles:
        root = h / "snap" / pkg
        if not root.is_dir():
            continue
        _profile_cookies(out, seen, root / "common" / Path(*tail))

    for name in ("chromium", "google-chrome", "brave-browser", "microsoft-edge", "opera", "opera-gx", "vivaldi", "vivaldi-snapshot"):
        _profile_cookies(out, seen, cfg / name)

    for fr in (
        h / ".var/app/org.chromium.Chromium/config/chromium",
        h / ".var/app/com.google.Chrome/config/google-chrome",
        h / ".var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser",
        h / ".var/app/com.microsoft.Edge/config/microsoft-edge",
        h / ".var/app/com.vivaldi.Vivaldi/config/vivaldi",
    ):
        _profile_cookies(out, seen, fr)

    return out


def path_matches_browser_mode(p: Path, mode: str) -> bool:
    s = str(p).lower()
    if mode == "chrome":
        return path_looks_chrome(s)
    if mode == "chromium":
        return "chromium" in s and not path_looks_chrome(s)
    if mode == "brave":
        return "brave" in s
    if mode == "edge":
        return "edge" in s or "microsoft-edge" in s
    if mode == "opera":
        return (
            "opera" in s
            and "operagx" not in s.replace(" ", "")
            and "opera-gx" not in s
        )
    if mode == "opera_gx":
        return "operagx" in s.replace(" ", "") or "opera-gx" in s or "opera gx" in s
    if mode == "vivaldi":
        return "vivaldi" in s
    if mode == "arc":
        return "arc" in s
    return True


def loaders_for_gecko_mode(mode: str) -> list[tuple[str, Callable[..., http.cookiejar.CookieJar]]]:
    if mode == "firefox":
        return [("firefox", bc3.firefox)]
    if mode == "librewolf":
        return [("librewolf", bc3.librewolf)]
    return []


def loaders_for_builtin_chromium(mode: str) -> list[tuple[str, Callable[..., http.cookiejar.CookieJar]]]:
    m: dict[str, Callable[..., http.cookiejar.CookieJar]] = {
        "chrome": bc3.chrome,
        "chromium": bc3.chromium,
        "brave": bc3.brave,
        "edge": bc3.edge,
        "opera": bc3.opera,
        "opera_gx": bc3.opera_gx,
        "vivaldi": bc3.vivaldi,
        "arc": bc3.arc,
    }
    if mode in m:
        return [(mode, m[mode])]
    return []


def builtin_fallback_chain() -> list[tuple[str, Callable[..., http.cookiejar.CookieJar]]]:
    chain = [
        ("chrome", bc3.chrome),
        ("chromium", bc3.chromium),
        ("brave", bc3.brave),
        ("edge", bc3.edge),
        ("vivaldi", bc3.vivaldi),
        ("opera", bc3.opera),
        ("opera_gx", bc3.opera_gx),
        ("arc", bc3.arc),
        ("firefox", bc3.firefox),
        ("librewolf", bc3.librewolf),
    ]
    if sys.platform == "darwin":
        chain.append(("safari", bc3.safari))
    return chain


def try_load_jar(
    label: str, fn: Callable[..., http.cookiejar.CookieJar], domain: str, **kwargs
) -> http.cookiejar.CookieJar | None:
    try:
        j = fn(domain_name=domain, **kwargs)
    except (BrowserCookieError, OSError, PermissionError, Exception):
        return None
    cookies = list(j)
    if not cookies:
        return None
    print(f"# Источник: {label} ({len(cookies)} для «{domain}»)", file=sys.stderr)
    return j


def load_from_cookie_file(path: Path, domain: str, mode: str) -> http.cookiejar.CookieJar | None:
    p = str(path)
    if mode in BROWSER_CHOICES and mode not in ("auto", "safari", "firefox", "librewolf"):
        fn = loaders_for_builtin_chromium(mode)
        if fn:
            return try_load_jar(f"{path} [{fn[0][0]}]", fn[0][1], domain, cookie_file=p)
    try:
        loader = pick_chromium_like_loader(p)
    except ValueError:
        return None
    name = getattr(loader, "__name__", str(loader))
    return try_load_jar(f"{path} [{name}]", loader, domain, cookie_file=p)


def main() -> int:
    ap = argparse.ArgumentParser(description="Экспорт cookies в формат Netscape.")
    ap.add_argument(
        "domain",
        nargs="?",
        default="sharepoint.com",
        help="Подстрока host, напр. sharepoint.com.",
    )
    ap.add_argument("--browser", choices=BROWSER_CHOICES, default="auto")
    ap.add_argument("--merge-all", action="store_true")
    ap.add_argument("-o", "--output", default="-")
    args = ap.parse_args()
    domain = args.domain.strip()
    mode = args.browser

    jar: http.cookiejar.CookieJar | None = None
    tried_files: list[str] = []

    if mode in ("firefox", "librewolf"):
        for name, fn in loaders_for_gecko_mode(mode):
            jar = try_load_jar(name, fn, domain)
            if jar is not None:
                break
        if jar is None:
            print(f"Нет cookies для «{domain}» в {mode}.", file=sys.stderr)
            return 1
    elif mode == "safari":
        if sys.platform != "darwin":
            print("Safari поддерживается только на macOS.", file=sys.stderr)
            return 1
        jar = try_load_jar("safari", bc3.safari, domain)
        if jar is None:
            return 1
    else:
        paths = collect_chromium_like_paths()
        if mode != "auto":
            paths = [p for p in paths if path_matches_browser_mode(p, mode)]

        for pf in paths:
            tried_files.append(str(pf))
            jar = load_from_cookie_file(pf, domain, mode if mode != "auto" else "auto")
            if jar is not None:
                break

        if jar is None:
            if mode == "auto":
                to_try = builtin_fallback_chain()
            else:
                to_try = loaders_for_builtin_chromium(mode)
            for name, fn in to_try:
                jar = try_load_jar(name, fn, domain)
                if jar is not None:
                    break

        if jar is None and args.merge_all:
            jar = try_load_jar("merge (browser_cookie3.load)", bc3.load, domain)

        if jar is None:
            print(
                "Не удалось прочитать cookies. Войдите на сайт в браузере. "
                "Проверенные SQLite-файлы (фрагмент):",
                file=sys.stderr,
            )
            for t in tried_files[:35]:
                print(f"  - {t}", file=sys.stderr)
            if len(tried_files) > 35:
                print(f"  ... ещё {len(tried_files) - 35}", file=sys.stderr)
            print("Подсказка: --browser firefox или --merge-all.", file=sys.stderr)
            return 1

    out = sys.stdout if args.output == "-" else open(args.output, "w", encoding="utf-8")
    try:
        jar_to_netscape(jar, out)
    finally:
        if out is not sys.stdout:
            out.close()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
