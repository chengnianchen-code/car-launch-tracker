"""生成 data/status.json 和 data/miit/helper.html（手机/电脑都能打开的补图页）。

status.json 给 App 显示横幅用：{"generated_at", "miit_pending": {batch, missing, helper_path}}。
命令行参数 --notify-state <文件>：如果最新一批是"新出现且有缺项"的批次，打印 NOTIFY 行
（auto_update.sh 据此发 macOS 通知），并记下已通知的批次。
"""
import datetime
import html
import json
import os
import sys

from miit_capture import DATA_DIR, atomic_write, _codes

EIDC_URL = "https://service.miit-eidc.org.cn/miitxxgk/gonggao/xxgk/index?querylb=cp"
NEED = ("length_mm", "wheelbase_mm")


def missing_cars(data):
    batches = sorted({(c.get("miit") or {}).get("batch") for c in data.get("cars", [])
                      if (c.get("miit") or {}).get("batch")}, reverse=True)
    if not batches:
        return None, []
    latest = batches[0]
    out = []
    for c in data["cars"]:
        m = c.get("miit") or {}
        if m.get("batch") != latest:
            continue
        p = c.get("params") or {}
        lack_params = any(k not in p for k in NEED)
        lack_photo = not m.get("photo_url")
        if lack_params or lack_photo:
            out.append({"name": c.get("name"), "brand": m.get("brand") or c.get("brand"),
                        "codes": _codes(c), "lack_params": lack_params, "lack_photo": lack_photo})
    return latest, out


PAGE = """<!doctype html><html lang="zh"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>补工信部照片和参数（可选）</title>
<style>
body{{margin:0;font:16px/1.5 -apple-system,"PingFang SC",sans-serif;background:#111;color:#eee}}
main{{max-width:640px;margin:auto;padding:16px}} h1{{font-size:20px}}
.card{{background:#1c1c1e;border-radius:14px;padding:14px;margin:12px 0}}
a.btn,button{{display:inline-block;background:#0a84ff;color:#fff;border:0;border-radius:10px;
padding:10px 14px;font-size:15px;text-decoration:none;margin:4px 6px 4px 0}}
.code{{font-family:Menlo,monospace;background:#2c2c2e;padding:2px 6px;border-radius:6px}}
small{{color:#999}} li{{margin:8px 0}} textarea{{width:100%;height:70px;background:#2c2c2e;color:#ddd;border:0;border-radius:8px}}
</style></head><body><main>
<h1>第{batch}批工信部公示：{n} 款缺照片/参数</h1>
<p><small>这是可选的补充步骤。不补的话，App 里这些车照常显示公告信息，缺的地方是「—」。
程序不会替你过验证码：滑块要你自己拖。生成于 {gen}。</small></p>
<div class="card"><b>一次性准备：添加书签「存到新车宣发」</b>
<p><small>电脑：把下面蓝色按钮拖到书签栏。手机 Chrome：点「复制书签代码」，随便收藏一个网页，
编辑这个书签，名字改成「存到新车宣发」，网址粘贴刚复制的代码。</small></p>
<a class="btn" id="bm" href="#">存到新车宣发</a><button id="copy">复制书签代码</button>
<textarea id="code" readonly></textarea></div>
<div class="card"><b>每款车的步骤</b><ol>
<li>点下面某款车的「复制型号」，再点「打开工信部查询页」。</li>
<li>在查询页粘贴型号查询，点进车辆，<b>自己拖滑块</b>，打开参数页（能看到照片和外形尺寸）。</li>
<li>在参数页点书签「存到新车宣发」。浏览器可能提示「表单不安全」，点「仍然发送」。
看到「已保存」就好了，App 下次刷新就能看到。</li></ol>
<a class="btn" href="{eidc}" target="_blank" rel="noopener">打开工信部查询页</a>
<p><small>如果查询后页面显示「403 Forbidden」，是工信部网站拦了这个网络（2026-10-31 实测家里网络查询会被拦），
这时补不了，过一两天再试，或者先不补（存到 Mac 需要手机连着家里 Wi-Fi，所以换流量也不行）。补不了也不影响 App 其他功能。</small></p></div>
<div class="card"><b>待补车型</b><ul>{items}</ul></div>
</main><script>
var host=location.host;
var js="javascript:(function(){{var h=document.documentElement.outerHTML;var im=[].slice.call(document.images).filter(function(i){{return /getPic/.test(i.src)}})[0];var d='';if(im){{try{{var c=document.createElement('canvas');c.width=im.naturalWidth;c.height=im.naturalHeight;c.getContext('2d').drawImage(im,0,0);d=c.toDataURL('image/jpeg',0.9)}}catch(e){{}}}}var f=document.createElement('form');f.method='POST';f.action='http://"+host+"/miit/capture';f.acceptCharset='utf-8';[['html',h],['img',d],['url',location.href]].forEach(function(p){{var t=document.createElement('textarea');t.name=p[0];t.value=p[1];f.appendChild(t)}});document.body.appendChild(f);f.submit()}})()";
document.getElementById('bm').href=js;document.getElementById('code').value=js;
function cp(t){{if(navigator.clipboard){{navigator.clipboard.writeText(t).catch(function(){{}})}}var a=document.getElementById('code');var o=a.value;a.value=t;a.select();try{{document.execCommand('copy')}}catch(e){{}}a.value=o;}}
document.getElementById('copy').onclick=function(){{cp(js);this.textContent='已复制'}};
[].forEach.call(document.querySelectorAll('[data-code]'),function(b){{b.onclick=function(){{cp(b.dataset.code);b.textContent='已复制 '+b.dataset.code}}}});
</script></body></html>"""


def build(data, last_update=None):
    latest, miss = missing_cars(data)
    gen = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
    miit_cars = [c for c in data.get("cars", []) if (c.get("miit") or {}).get("batch")]
    with_photo = sum(1 for c in miit_cars if (c.get("miit") or {}).get("photo_url"))
    status = {"generated_at": gen,
              "miit_pending": {"batch": latest, "missing": len(miss), "helper_path": "miit/helper.html",
                               "photos_have": with_photo, "photos_total": len(miit_cars)}}
    public = os.getenv("XINCHE_PUBLIC_MODE") == "1"
    if public:
        status["checked_at"] = gen
        status["miit_pending"]["helper_path"] = None
    if last_update is None:
        try:
            with open(os.path.join(DATA_DIR, "status.json"), encoding="utf-8") as f:
                last_update = json.load(f).get("last_update")
        except (OSError, ValueError):
            pass
    if last_update is not None:
        status["last_update"] = last_update
    atomic_write(os.path.join(DATA_DIR, "status.json"), json.dumps(status, ensure_ascii=False, indent=1))
    if public:
        return latest, miss
    items = "".join(
        "<li><b>%s</b> %s<br>%s<small>%s</small></li>" % (
            html.escape(m["brand"] or ""), html.escape(m["name"] or ""),
            "".join('<button data-code="%s">复制型号 %s</button>' % (html.escape(c), html.escape(c)) for c in m["codes"]),
            "缺：" + "、".join(x for x, f in (("照片", m["lack_photo"]), ("尺寸参数", m["lack_params"])) if f))
        for m in miss) or "<li>这一批都齐了。</li>"
    page = PAGE.format(batch=latest, n=len(miss), gen=gen, eidc=EIDC_URL, items=items)
    atomic_write(os.path.join(DATA_DIR, "miit", "helper.html"), page)
    return latest, miss


def main(argv):
    with open(os.path.join(DATA_DIR, "cars.json"), encoding="utf-8") as f:
        data = json.load(f)
    latest, miss = build(data)
    print("最新批次 %s，缺照片/参数 %d 款" % (latest, len(miss)))
    if "--notify-state" in argv:
        state_path = argv[argv.index("--notify-state") + 1]
        try:
            with open(state_path) as f:
                last = json.load(f).get("last_notified_batch")
        except (OSError, ValueError):
            last = None
        if latest and miss and (last is None or latest > last):
            print("NOTIFY 第%s批工信部公示有%d款缺照片/参数，可选：手机或电脑打开补图页" % (latest, len(miss)))
            atomic_write(state_path, json.dumps({"last_notified_batch": latest}))


if __name__ == "__main__":
    main(sys.argv[1:])
