"""礼貌的 HTTP 请求封装：统一 UA、请求间隔、超时与重试。"""
import logging
import time

import requests

DEFAULT_UA = (
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"
)

log = logging.getLogger("http")


class PoliteSession:
    """所有请求共用一个 session；两次请求之间至少间隔 min_interval 秒。"""

    def __init__(self, min_interval=1.5, timeout=20, retries=2, ua=DEFAULT_UA):
        self.min_interval = min_interval
        self.timeout = timeout
        self.retries = retries
        self.session = requests.Session()
        self.session.headers["User-Agent"] = ua
        self._last_request = 0.0

    def _wait(self):
        now = time.monotonic()
        wait = self.min_interval - (now - self._last_request)
        if wait > 0:
            time.sleep(wait)

    def get(self, url, **kwargs):
        """GET 并重试；成功返回 Response，最终失败返回 None。"""
        for attempt in range(self.retries + 1):
            self._wait()
            try:
                resp = self.session.get(url, timeout=self.timeout, **kwargs)
                self._last_request = time.monotonic()
                if resp.status_code == 200:
                    return resp
                log.warning("HTTP %s for %s", resp.status_code, url)
                if resp.status_code in (401, 403):
                    return None
            except requests.RequestException as exc:
                self._last_request = time.monotonic()
                log.warning(
                    "request failed (%d/%d) %s: %s",
                    attempt + 1, self.retries + 1, url, exc,
                )
            if attempt < self.retries:
                time.sleep(2 * (attempt + 1))
        return None

    def post(self, url, **kwargs):
        """POST 并遵守同一请求间隔；最终失败返回 None。"""
        self._wait()
        try:
            resp = self.session.post(url, timeout=self.timeout, **kwargs)
            self._last_request = time.monotonic()
            if resp.status_code == 200:
                return resp
            log.warning("HTTP %s for %s", resp.status_code, url)
        except requests.RequestException as exc:
            self._last_request = time.monotonic()
            log.warning("POST failed %s: %s", url, exc)
        return None

    def get_text(self, url, encoding=None, **kwargs):
        resp = self.get(url, **kwargs)
        if resp is None:
            return None
        if encoding:
            resp.encoding = encoding
        return resp.text

    def get_json(self, url, **kwargs):
        resp = self.get(url, **kwargs)
        if resp is None:
            return None
        try:
            return resp.json()
        except ValueError:
            log.warning("invalid JSON from %s", url)
            return None

    def get_bytes(self, url, **kwargs):
        resp = self.get(url, **kwargs)
        if resp is None:
            return None
        return resp.content
