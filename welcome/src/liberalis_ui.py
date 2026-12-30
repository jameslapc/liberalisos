"""liberalis_ui: shared look for the Liberalis Qt apps (Liberalis Welcome,
Liberalis Power and, later, Liberalis Center). Colours, the stylesheet, the
logo and the small label helpers live here so every app looks the same.
"""

from __future__ import annotations

import os
from pathlib import Path

from PySide6.QtCore import Qt
from PySide6.QtGui import QColor, QPalette, QPixmap
from PySide6.QtWidgets import QLabel

_HERE = Path(__file__).resolve().parent

MAGENTA = "#E0218A"
BG = "#151515"
FG = "#F2F2F2"
MUTED = "#A3A3A3"
CARD = "#1C1C1C"
BORDER = "#2A2A2A"
PURPLE = "#7B2FF7"
CYAN = "#00C2E0"
DANGER = "#E04040"
WARN = "#E0A020"


def data_file(name: str) -> Path | None:
    """Return the first existing copy of a data/ asset (checkmark, keys, etc.)."""
    env = os.environ.get("LIBERALIS_WELCOME_DATA_DIR")
    candidates = []
    if env:
        candidates.append(Path(env) / name)
    candidates.extend(
        [
            Path("/usr/share/liberalis-welcome") / name,
            _HERE.parent / "data" / name,
            Path(__file__).resolve().parents[1] / "data" / name,
        ]
    )
    for cand in candidates:
        if cand.is_file():
            return cand
    return None


def qss_image(path: Path | None) -> str:
    if path is None:
        return ""
    uri = path.resolve().as_posix()
    return f'image: url("{uri}");'


def build_stylesheet() -> str:
    # the checkbox spec: unchecked is a near-black box with a subtle
    # border; checked is solid magenta #E0218A with a BLACK checkmark.
    check_img = qss_image(data_file("checkmark.svg"))
    radio_img = qss_image(data_file("radio-dot.svg"))
    return f"""
QMainWindow, QDialog, QWidget#central, QScrollArea, QScrollArea > QWidget > QWidget {{
    background-color: {BG};
    color: {FG};
    font-size: 14px;
}}
QLabel {{ color: {FG}; }}
QLabel#title {{
    color: #FFFFFF;
    font-size: 24px;
    font-weight: 600;
}}
QLabel#subtitle {{
    color: {MAGENTA};
    font-size: 14px;
    font-weight: 500;
}}
QLabel#muted, QLabel#footer {{
    color: {MUTED};
    font-size: 12px;
}}
QLabel#warn {{ color: {WARN}; }}
QLabel#error {{ color: {DANGER}; }}
QLabel#badge {{
    color: {BG};
    background: {WARN};
    padding: 1px 6px;
    border-radius: 3px;
    font-size: 11px;
    font-weight: 600;
}}
QFrame#card {{
    background: {CARD};
    border: 1px solid {BORDER};
    border-radius: 8px;
}}
QPushButton {{
    background: #2A2A2A;
    color: {FG};
    border: 1px solid #3A3A3A;
    border-radius: 6px;
    padding: 8px 16px;
    min-height: 22px;
}}
QPushButton:hover {{ background: #333333; }}
QPushButton:disabled {{ color: #777777; background: #222222; }}
QPushButton#primary {{
    background: {MAGENTA};
    color: #FFFFFF;
    border: none;
    font-weight: 600;
}}
QPushButton#primary:hover {{ background: #C41C78; }}
QPushButton#primary:disabled {{ background: #5A2A44; color: #AAA; }}
QCheckBox {{ color: {FG}; spacing: 8px; }}
QCheckBox::indicator {{
    width: 20px;
    height: 20px;
    border: 1px solid #4A4A4A;
    border-radius: 3px;
    background-color: #1f1f1f;
}}
QCheckBox::indicator:unchecked {{
    background-color: #1f1f1f;
    border: 1px solid #4A4A4A;
}}
QCheckBox::indicator:checked {{
    background-color: {MAGENTA};
    border: 1px solid {MAGENTA};
    {check_img}
}}
QRadioButton {{ color: {FG}; spacing: 8px; }}
QRadioButton::indicator {{
    width: 16px;
    height: 16px;
    border-radius: 8px;
    background-color: #1f1f1f;
    border: 1px solid #4A4A4A;
}}
QRadioButton::indicator:checked {{
    background-color: {MAGENTA};
    border: 1px solid {MAGENTA};
    {radio_img}
}}
QTextEdit {{
    background: #0E0E0E;
    color: #D0D0D0;
    border: 1px solid {BORDER};
    border-radius: 6px;
    font-family: monospace;
    font-size: 12px;
}}
QLineEdit {{
    background: #0E0E0E;
    color: {FG};
    border: 1px solid {BORDER};
    border-radius: 6px;
    padding: 6px 8px;
}}
QScrollArea {{ border: none; background: transparent; }}
"""


def apply_theme(app) -> None:
    """Fusion style, the dark Liberalis palette and the shared stylesheet."""
    app.setStyle("Fusion")
    pal = QPalette()
    pal.setColor(QPalette.Window, QColor(BG))
    pal.setColor(QPalette.WindowText, QColor(FG))
    pal.setColor(QPalette.Base, QColor("#0E0E0E"))
    pal.setColor(QPalette.Text, QColor(FG))
    pal.setColor(QPalette.Button, QColor("#2A2A2A"))
    pal.setColor(QPalette.ButtonText, QColor(FG))
    pal.setColor(QPalette.Highlight, QColor(MAGENTA))
    pal.setColor(QPalette.HighlightedText, QColor("#FFFFFF"))
    app.setPalette(pal)
    app.setStyleSheet(build_stylesheet())


_LOGOS = Path(__file__).resolve().parents[2] / "branding" / "rootfs" / "usr" / "share" / "liberalis" / "logos"


def logo_paths() -> list[Path]:
    env = os.environ.get("LIBERALIS_WELCOME_LOGO")
    if env:
        return [Path(env)]
    extra = os.environ.get("LIBERALIS_WELCOME_LOGO_DIR")
    candidates = []
    if extra:
        d = Path(extra)
        candidates.extend(
            [
                d / "lockup-transparent.png",
                d / "lockup.png",
                d / "mark-transparent-512.png",
                d / "mark-512.png",
            ]
        )
    candidates.extend(
        [
            Path("/usr/share/liberalis/logos/lockup-transparent.png"),
            Path("/usr/share/liberalis/logos/lockup.png"),
            Path("/usr/share/liberalis/logos/mark-transparent-512.png"),
            # Source checkout: branding/rootfs next to welcome/.
            _LOGOS / "lockup-transparent.png",
            _LOGOS / "lockup.png",
            _LOGOS / "mark-transparent-512.png",
        ]
    )
    return candidates


def load_logo(max_height: int = 72) -> QPixmap | None:
    for path in logo_paths():
        if path.is_file():
            pix = QPixmap(str(path))
            if not pix.isNull():
                if pix.height() > max_height:
                    pix = pix.scaledToHeight(max_height, Qt.SmoothTransformation)
                return pix
    return None


def muted(text: str) -> QLabel:
    lab = QLabel(text)
    lab.setObjectName("muted")
    lab.setWordWrap(True)
    lab.setTextInteractionFlags(Qt.TextSelectableByMouse)
    return lab


def title(text: str) -> QLabel:
    lab = QLabel(text)
    lab.setObjectName("title")
    lab.setWordWrap(True)
    return lab


def wrapped(text: str) -> QLabel:
    lab = QLabel(text)
    lab.setWordWrap(True)
    return lab


def subtitle(text: str) -> QLabel:
    lab = QLabel(text)
    lab.setObjectName("subtitle")
    return lab
