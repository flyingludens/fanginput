#!/usr/bin/env python3
"""版本检查的假接口：手动验证「有新版本 / 已是最新 / 限流」三态时用。

不联网、不改产品代码——把 app 的 tags 地址指过来就行：

    FANGINPUT_UPDATE_URL=http://127.0.0.1:8788/tags \
      mac/build/fanginput.app/Contents/MacOS/fanginput --check-update

参数：
    --port   监听端口（默认 8788）
    --tag    返回的 tag 名（默认 v9.9.9）；可重复给多个，用来验证乱序取最大
    --status 返回的状态码（默认 200）
    --delay  延迟多少秒再返回，用来看「检查中…」和「取消」
    --zip    同时提供 releases/latest 与一个 zip 资产（自更新用），值是 zip 路径
    --trickle  资产分 20 块、在这么多秒内发完（看下载进度、以及下载中途取消）
    --no-release  只提供 tags 接口，releases/latest 一律 404（验证兜底路径）
    --body   直接返回这段文本（优先级高于 --tag）

每条请求都打一行到 stdout，便于确认「连点两次只打一次」（缓存）与「取消真的停了」。
"""
import argparse
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8788)
    ap.add_argument("--tag", action="append")
    ap.add_argument("--status", type=int, default=200)
    ap.add_argument("--delay", type=float, default=0.0)
    ap.add_argument("--body")
    ap.add_argument("--zip")
    ap.add_argument("--trickle", type=float, default=0.0)
    ap.add_argument("--no-release", action="store_true")
    args = ap.parse_args()

    tags = args.tag or ["v9.9.9"]
    if args.body is not None:
        body = args.body.encode()
    else:
        body = json.dumps([{"name": t, "commit": {"sha": "0" * 40}} for t in tags]).encode()

    count = {"n": 0}
    zip_bytes = open(args.zip, "rb").read() if args.zip else None

    def release_json(host: str) -> bytes:
        tag = tags[0]
        version = tag[1:] if tag.startswith("v") else tag
        assets = []
        if zip_bytes is not None:
            assets.append({
                "name": f"fanginput-{version}.zip",
                "browser_download_url": f"http://{host}/asset.zip",
                "size": len(zip_bytes),
            })
        return json.dumps({
            "tag_name": tag,
            "html_url": "https://github.com/flyingludens/fanginput/releases",
            "assets": assets,
        }).encode()

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            count["n"] += 1
            print(f"#{count['n']} GET {self.path}", flush=True)
            if args.delay:
                time.sleep(args.delay)
            if self.path.startswith("/releases/latest"):
                if args.no_release:
                    self.send_response(404)
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                    return
                payload = release_json(self.headers.get("Host", f"127.0.0.1:{args.port}"))
                self.send_response(args.status)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)
                return
            if self.path.startswith("/asset.zip") and zip_bytes is not None:
                self.send_response(200)
                self.send_header("Content-Type", "application/zip")
                self.send_header("Content-Length", str(len(zip_bytes)))
                self.end_headers()
                if args.trickle <= 0:
                    self.wfile.write(zip_bytes)
                else:
                    chunks = 20
                    step = max(1, len(zip_bytes) // chunks)
                    pause = args.trickle / chunks
                    for i in range(0, len(zip_bytes), step):
                        try:
                            self.wfile.write(zip_bytes[i:i + step])
                            self.wfile.flush()
                        except BrokenPipeError:
                            print("# client went away (cancelled)", flush=True)
                            return
                        time.sleep(pause)
                return
            self.send_response(args.status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *a):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    print(f"serving on http://127.0.0.1:{args.port}  tags={body.decode()}  "
          f"releases={'404' if args.no_release else (tags[0] if zip_bytes else tags[0] + ' (no asset)')}  "
          f"zip={args.zip or '-'}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
