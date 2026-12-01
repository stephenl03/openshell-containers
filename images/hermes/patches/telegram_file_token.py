"""Build-time patch: Telegram file downloads use TELEGRAM_FILE_TOKEN when it is set.

OpenShell 0.1.8+ binds a path credential to one path_template. The `telegram` provider
binds TELEGRAM_BOT_TOKEN to /bot{credential} (Bot API methods) and TELEGRAM_FILE_TOKEN
(same bot token, separate placeholder) to /file/bot{credential} (getFile downloads).
python-telegram-bot builds both URLs from one token, so give the file URL its own.
Fails the build if the adapter changes, so a Hermes upgrade can't drop it silently.
"""
import sys

path = sys.argv[1]
src = open(path).read()
anchor = '            builder.application_class(TelegramApplication, {"adapter": self})\n'
patch = (
    anchor
    + '            if _file_token := os.getenv("TELEGRAM_FILE_TOKEN", "").strip():  # openshell-containers patch\n'
    + '                builder = builder.base_file_url(lambda _t, _ft=_file_token: "https://api.telegram.org/file/bot" + _ft)\n'
)
if src.count(anchor) != 1:
    sys.exit(f"telegram_file_token: anchor not found exactly once in {path}")
open(path, "w").write(src.replace(anchor, patch))
print(f"telegram_file_token: patched {path}")
