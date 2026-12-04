"""Inline web/wingy.css + web/wingy.js into design/board.html -> design/wingy-board.html (single shareable file)."""
from pathlib import Path
root = Path(__file__).resolve().parent.parent
html = (root / "design/board.html").read_text()
css = (root / "web/wingy.css").read_text()
js = (root / "web/wingy.js").read_text()
html = html.replace('<link rel="stylesheet" href="../web/wingy.css">', f"<style>\n{css}\n</style>")
html = html.replace('<script src="../web/wingy.js"></script>', f"<script>\n{js}\n</script>")
(root / "design/wingy-board.html").write_text(html)
print("wrote design/wingy-board.html", len(html))
