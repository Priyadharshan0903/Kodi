"""Regenerate the checked-in Finder layout with ds-store 1.3.1 and mac-alias 2.2.2."""
from datetime import datetime, timezone
from pathlib import Path

from ds_store import DSStore
from mac_alias import ALIAS_EJECTABLE_DISK, ALIAS_KIND_FILE, ALIAS_NO_CNID, Alias, TargetInfo, VolumeInfo

# Use the volume name and a root-relative path. Host inode numbers and a developer's
# staging directory would describe the wrong filesystem after makehybrid creates the DMG.
volume = "Install Kodi"
background = ".welcome.tiff"
unknown_date = datetime(1904, 1, 1, tzinfo=timezone.utc)
alias = Alias(
    volume=VolumeInfo(volume, unknown_date, b"H+", ALIAS_EJECTABLE_DISK, 0, b"\x00\x00",
                      posix_path=f"/Volumes/{volume}"),
    target=TargetInfo(
        ALIAS_KIND_FILE, background, 2, ALIAS_NO_CNID, unknown_date,
        b"\x00" * 4, b"\x00" * 4, levels_from=1, levels_to=1,
        folder_name=volume, carbon_path=f"{volume}:{background}", posix_path=f"/{background}",
    ),
)
output = Path(__file__).resolve().parents[1] / "Assets/Installer/FinderLayout"
with DSStore.open(str(output), "w+") as store:
    root = store["."]
    root["vSrn"] = ("long", 1)
    root["icvl"] = ("type", b"icnv")
    root["bwsp"] = {
        # The window includes the title bar above the 720 by 452 point artwork.
        "WindowBounds": "{{140, 100}, {720, 480}}",
        "ShowToolbar": False, "ShowStatusBar": False, "ShowPathbar": False,
        "ShowSidebar": False, "ContainerShowSidebar": False, "ShowTabView": False,
        "PreviewPaneVisibility": False, "SidebarWidth": 0,
    }
    root["icvp"] = {
        "viewOptionsVersion": 1, "backgroundType": 2, "backgroundImageAlias": alias.to_bytes(),
        "arrangeBy": "none", "gridSpacing": 100.0, "gridOffsetX": 0.0, "gridOffsetY": 0.0,
        "iconSize": 80.0, "textSize": 13.0, "labelOnBottom": True,
        "showItemInfo": False, "showIconPreview": True, "scrollPositionX": 0.0, "scrollPositionY": 0.0,
    }
    store["Kodi.app"]["Iloc"] = (176, 238)
    store["Applications"]["Iloc"] = (535, 253)
