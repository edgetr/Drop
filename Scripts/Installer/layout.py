"""Finder layout for the Drop installer, measured in logical points."""
from pathlib import Path

art = Path(".build/installer").resolve()
files = [str(Path("dist/Drop.app").resolve())]
symlinks = {"Applications": "/Applications"}
icon = str(art / "Volume.icns")
background = str(art / "Lagoon.png")
window_rect = ((210, 145), (684, 490))
icon_locations = {"Drop.app": (174, 202), "Applications": (510, 202)}
icon_size = 112
text_size = 14
default_view = "icon-view"
show_toolbar = False
show_status_bar = False
show_sidebar = False
show_pathbar = False
show_tab_view = False
show_icon_preview = False
