import functools
import http.client
import json
import threading
from unittest.mock import patch

from serve_data import CORSRequestHandler, update_lock
from http.server import ThreadingHTTPServer


def test_health_and_trigger(tmp_path):
    (tmp_path / "cars.json").write_text('{"generated_at":"stamp"}')
    server = ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(
        CORSRequestHandler, directory=str(tmp_path)))
    thread = threading.Thread(target=server.serve_forever)
    thread.start()

    def request(method, path):
        conn = http.client.HTTPConnection(*server.server_address)
        conn.request(method, path)
        res = conn.getresponse()
        body = json.load(res)
        conn.close()
        return res.status, body

    try:
        with patch("serve_data.lan_ip", return_value="127.0.0.1"), patch("serve_data.subprocess.Popen") as start:
            code, health = request("GET", "/health")
            assert code == 200 and health["generated_at"] == "stamp" and not health["update_running"]
            with update_lock(tmp_path):
                assert request("GET", "/health")[1]["update_running"]
                assert request("POST", "/update/trigger")[0] == 409
                start.assert_not_called()
            assert request("POST", "/update/trigger")[0] == 202
            assert start.call_args.args[0][1:] == ["--force"]
    finally:
        server.shutdown()
        thread.join()
        server.server_close()
