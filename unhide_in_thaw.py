import os
import plistlib
import shutil
import sys

PLIST_PATH = os.path.expanduser("~/Library/Preferences/com.stonerl.Thaw.plist")
BACKUP_PATH = "/tmp/com.stonerl.Thaw.plist.bak"
UPDATED_PATH = "/tmp/com.stonerl.Thaw.updated.plist"
TARGET_ID = "com.local.GeminiBar:Item-0"
ANCHOR_ID = "com.stonerl.Thaw:Thaw.ControlItem.Visible"


def main() -> None:
    if os.path.exists(UPDATED_PATH):
        os.remove(UPDATED_PATH)

    if not os.path.exists(PLIST_PATH):
        sys.exit(0)

    with open(PLIST_PATH, "rb") as f:
        data = plistlib.load(f)

    section_order = data.get("MenuBarItemManager.savedSectionOrder")
    if not isinstance(section_order, dict):
        sys.exit(0)

    hidden = list(section_order.get("hidden", []))
    visible = list(section_order.get("visible", []))
    known = data.get("MenuBarItemManager.knownItemIdentifiers")

    already_visible = TARGET_ID in visible and TARGET_ID not in hidden
    if already_visible:
        print("GeminiBar already in Thaw visible section; skipping Thaw restart.")
        sys.exit(2)

    shutil.copy2(PLIST_PATH, BACKUP_PATH)

    hidden = [item for item in hidden if item != TARGET_ID]
    if TARGET_ID not in visible:
        idx = visible.index(ANCHOR_ID) + 1 if ANCHOR_ID in visible else 0
        visible.insert(idx, TARGET_ID)

    section_order["hidden"] = hidden
    section_order["visible"] = visible
    data["MenuBarItemManager.savedSectionOrder"] = section_order

    if isinstance(known, list) and TARGET_ID not in known:
        known.append(TARGET_ID)
        data["MenuBarItemManager.knownItemIdentifiers"] = known

    with open(UPDATED_PATH, "wb") as f:
        plistlib.dump(data, f, fmt=plistlib.FMT_BINARY)

    print(f"Prepared updated Thaw plist at {UPDATED_PATH}")


if __name__ == "__main__":
    main()
