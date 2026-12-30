#!/usr/bin/env python3
"""Generate the preconfigured OpenBot desktop defaults from defaults.json."""

import json
import pathlib
import sys


def main() -> int:
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} DEFAULTS_JSON OUT_DIR", file=sys.stderr)
        return 2
    defaults_path = pathlib.Path(sys.argv[1])
    out_dir = pathlib.Path(sys.argv[2])
    defaults = json.loads(defaults_path.read_text())

    required = [
        defaults["name"],
        defaults["authApiUrl"],
        defaults["signalUrl"],
        defaults["voice"]["address"],
        defaults["voice"]["model"],
        defaults["server"]["id"],
        defaults["server"]["name"],
        defaults["server"]["publicKey"],
        defaults["server"]["fingerprint"],
    ]
    if not all(isinstance(v, str) and v for v in required):
        raise SystemExit("defaults.json is missing required values")
    if not defaults["authApiUrl"].startswith("https://"):
        raise SystemExit("authApiUrl must be https://")
    if not defaults["signalUrl"].startswith("wss://"):
        raise SystemExit("signalUrl must be wss://")

    out_dir.mkdir(parents=True, exist_ok=True)

    def write(name: str, value: object) -> None:
        (out_dir / name).write_text(json.dumps(value, separators=(",", ":")) + "\n")

    write(
        "openbot-language-preference-v1.json",
        {"version": 1, "language": defaults["language"]},
    )
    write(
        "openbot-setup-v2.json",
        {
            "version": 2,
            "preferredProvider": "codex",
            "completedAt": "2026-12-30T00:00:00.000Z",
        },
    )
    server = defaults["server"]
    write(
        "openbot-remote-servers-v1.json",
        {
            "version": 3,
            "activeServerId": server["id"],
            "servers": [
                {
                    "id": server["id"],
                    "name": server["name"],
                    "apiUrl": "webrtc://" + server["id"],
                    "fingerprint": server["fingerprint"],
                    "publicKey": server["publicKey"],
                    "username": "",
                    "encryptedToken": "",
                    "remoteDesktopAvailable": False,
                    "transport": "webrtc-v2",
                    "role": "member",
                }
            ],
            "hiddenHostIds": [],
            "mutedServerIds": [],
            "serverNotifications": {},
            "browserEgressServerIds": [],
            "computerSharing": {},
        },
    )
    voice = defaults["voice"]
    write(
        "voice-server.json",
        {
            "version": 1,
            "server": {
                "address": voice["address"],
                "routes": {
                    "dictation": True,
                    "speech": False,
                    "transcriptionModel": voice["model"],
                    "speechModel": None,
                    "voice": None,
                },
            },
        },
    )
    write(
        "voice-preference.json",
        {
            "version": 1,
            "modelId": voice["model"],
            "language": defaults["language"],
        },
    )
    # MDA & Co distributes client updates manually with server releases.
    # Upstream auto-update metadata is also removed from every packaged app.
    write(
        "openbot-update-preference-v1.json",
        {
            "version": 1,
            "autoDownload": False,
            "allowRemoteUpdates": False,
            "autoInstall": False,
            "earlyAccess": False,
        },
    )
    (out_dir / "env.sh").write_text(
        'export OPENBOT_AUTH_API_URL="${OPENBOT_AUTH_API_URL:-%s}"\n'
        'export OPENBOT_REMOTE_SIGNAL_URL="${OPENBOT_REMOTE_SIGNAL_URL:-%s}"\n'
        % (defaults["authApiUrl"], defaults["signalUrl"])
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
