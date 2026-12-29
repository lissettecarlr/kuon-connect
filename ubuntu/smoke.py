import runpy

client = runpy.run_path("/usr/bin/kuon-connect", run_name="kuon_client")
assert client["endpoint"]("example.org:443") == "https://example.org:443"
for invalid in ("http://example.org", "https://user:pw@example.org", "https://", "host:99999"):
    try:
        client["endpoint"](invalid)
    except ValueError:
        continue
    raise AssertionError(invalid)
window = client["Client"]()
window.show_all()
assert window.get_title() == "Kuon Connect"
assert not window.fields[2].get_visibility()
assert window.action.get_label() == "连接"
