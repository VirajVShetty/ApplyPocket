# dmgbuild settings: a standard drag-to-Applications disk image.
# Used by Tools/make_dmg.sh as:  dmgbuild -s Tools/dmg_settings.py -D app=... -D background=... "Apply Pocket" out.dmg
import os.path

application = defines.get("app", "dist/Apply Pocket.app")  # noqa: F821 (provided by dmgbuild)
appname = os.path.basename(application)

format = "UDZO"
filesystem = "HFS+"
files = [application]
symlinks = {"Applications": "/Applications"}
hide_extension = [appname]

background = defines.get("background", "Assets/dmg-background.tiff")  # noqa: F821
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
window_rect = ((200, 120), (660, 420))
default_view = "icon-view"
arrange_by = None
icon_size = 112
text_size = 13
# Keep in sync with Tools/make_dmg_background.py
icon_locations = {appname: (180, 196), "Applications": (480, 196)}
