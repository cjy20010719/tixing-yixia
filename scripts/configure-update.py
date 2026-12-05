"""Write a staged Info.plist with the chosen HTTPS appcast and Ed25519 public key."""

import base64
import binascii
import os
from pathlib import Path
import plistlib
import sys
from urllib.parse import urlsplit


def configure(source, destination):
    with source.open("rb") as file:
        info = plistlib.load(file)
    public_key = os.environ.get("REMINDME_UPDATE_PUBLIC_KEY", info.get("SUPublicEDKey", "")).strip()
    try:
        key_length = len(base64.b64decode(public_key, validate=True))
    except (ValueError, binascii.Error):
        key_length = 0
    if key_length != 32:
        raise ValueError("REMINDME_UPDATE_PUBLIC_KEY must contain a Base64-encoded 32-byte Ed25519 public key")
    info["SUPublicEDKey"] = public_key

    feed = os.environ.get("REMINDME_UPDATE_FEED", info.get("SUFeedURL", "")).strip()
    if feed:
        url = urlsplit(feed)
        # Reading .port validates the optional port, including its numeric range.
        _ = url.port
        if (url.scheme != "https" or not url.hostname or url.username is not None
                or url.password is not None or url.fragment or "\\" in feed
                or any(char.isspace() or ord(char) < 32 or ord(char) == 127 for char in feed)):
            raise ValueError("REMINDME_UPDATE_FEED must be an HTTPS appcast URL without credentials or a fragment")
        info["SUFeedURL"] = feed
    else:
        info.pop("SUFeedURL", None)

    with destination.open("wb") as file:
        plistlib.dump(info, file, sort_keys=False)


if __name__ == "__main__":
    try:
        configure(Path(sys.argv[1]), Path(sys.argv[2]))
    except (KeyError, ValueError, OSError) as error:
        sys.exit(str(error))
