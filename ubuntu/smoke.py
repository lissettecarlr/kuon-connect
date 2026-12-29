import runpy
import io
import json
import tempfile
from pathlib import Path
from unittest.mock import patch

client = runpy.run_path("/usr/bin/kuon-connect", run_name="kuon_client")
assert client["endpoint"]("example.org:443") == "https://example.org:443"
for invalid in ("http://example.org", "https://user:pw@example.org", "https://", "host:99999"):
    try:
        client["endpoint"](invalid)
    except ValueError:
        continue
    raise AssertionError(invalid)
# Exercise the installed UI with a pipe in place of the elevated process.
with tempfile.TemporaryDirectory() as folder, patch("subprocess.Popen") as start:
    profile = Path(folder) / "profile.json"
    window = client["Client"](profile)
    window.show_all()
    assert window.get_title() == "Kuon Connect"
    assert not window.fields[2].get_visibility()
    assert window.action.get_label() == "连接"
    proc = start.return_value
    proc.stdin = io.BytesIO()
    proc.stdout = io.BytesIO(b"up\n")
    for field, value in zip(window.fields, ["example.org", "demo", "sample-input"]):
        field.set_text(value)
    with patch.object(client["GLib"], "io_add_watch"), patch.object(client["GLib"], "timeout_add"):
        window.toggle()
    assert json.loads(profile.read_text()) == {"server": "https://example.org", "user": "demo"}
    assert "sample-input" not in str(start.call_args)
    assert proc.stdin.getvalue() == b"sample-input\n"
    assert window.fields[2].get_text() == ""
    window.progress(proc.stdout, None)
    assert window.status.get_text() == "已连接"
    window.toggle()
    assert proc.stdin.closed
    proc.poll.return_value = 0
    assert not window.poll()
    assert window.status.get_text() == "已断开"
