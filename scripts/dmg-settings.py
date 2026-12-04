# dmgbuild settings: EdgePad on the left, Applications on the right, drag one onto the other.
# Run via scripts/release.sh: dmgbuild -s scripts/dmg-settings.py -D app=build/EdgePad.app "EdgePad" out.dmg
import os.path
app = defines["app"]  # noqa: F821  (provided by dmgbuild)
format = "UDZO"
files = [app]
symlinks = {"Applications": "/Applications"}
icon_locations = {os.path.basename(app): (150, 170), "Applications": (450, 170)}
window_rect = ((200, 200), (600, 360))
icon_size = 112
text_size = 13
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
default_view = "icon-view"
