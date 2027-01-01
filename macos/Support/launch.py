"""Runs Folio's server.py for the Mac app.

server.py is the file the Linux version runs, unchanged. The one thing a Mac app
needs around it: the server must not outlive the app. On Linux systemd looks
after that; here this script does, by stopping when its parent is gone (a crash
or a force quit never gets to stop the server itself).

Usage: python3 launch.py /path/to/server.py [arguments for server.py]
"""
import os
import runpy
import sys
import threading
import time


def stop_with_parent():
    parent = os.getppid()

    def watch():
        while True:
            time.sleep(2)
            if os.getppid() != parent:  # adopted by launchd: the app is gone
                os._exit(0)

    threading.Thread(target=watch, daemon=True).start()


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    stop_with_parent()
    sys.argv = sys.argv[1:]
    runpy.run_path(sys.argv[0], run_name="__main__")
