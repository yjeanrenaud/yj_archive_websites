
from pathlib import Path
from urllib.parse import urlsplit, unquote
from urllib.request import Request, urlopen
import re

ROOT = Path("./html").resolve()

pattern = re.compile(
    rb'https?://www\.WEBSITE\.COM/'
    rb'[^"\'<>\s]+?\.js(?:\?[^"\'<>\s]*)?',
    re.I,
)

downloaded = set()
failed = set()
modified = 0

for html in ROOT.rglob("*"):
    if html.suffix.lower() not in (".html", ".htm"):
        continue

    original = html.read_bytes()
    content = original

    for match in set(pattern.findall(original)):
        url = match.decode("ascii")
        parsed = urlsplit(url)

        # Ignore sourceURL debugging annotations
        if any(
            b"//# sourceURL=" in line
            for line in original.splitlines()
            if match in line
        ) and b"src=" not in original and b"concatemoji" not in original:
            continue

        rel_path = unquote(parsed.path).lstrip("/")
        destination = (ROOT / rel_path).resolve()

        # Prevent writing outside the archive
        if not destination.is_relative_to(ROOT):
            continue

        if not destination.is_file() and url not in failed:
            try:
                req = Request(
                    url,
                    headers={"User-Agent": "Mozilla/5.0"},
                )

                with urlopen(req, timeout=30) as response:
                    data = response.read()
                    mime = response.headers.get(
                        "Content-Type", ""
                    ).lower()

                    if "text/html" in mime:
                        raise ValueError("Received HTML instead of JS")

                destination.parent.mkdir(
                    parents=True, exist_ok=True
                )
                destination.write_bytes(data)
                downloaded.add(url)
                print(f"Downloaded: {rel_path}")

            except Exception as e:
                failed.add(url)
                print(f"FAILED: {url}: {e}")
                continue

        if destination.is_file():
            content = content.replace(
                match,
                parsed.path.encode("ascii"),
            )

    if content != original:
        html.write_bytes(content)
        modified += 1

print(f"\nHTML files modified: {modified}")
print(f"Scripts downloaded: {len(downloaded)}")
print(f"Downloads failed: {len(failed)}")

