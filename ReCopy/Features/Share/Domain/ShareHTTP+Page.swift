import Foundation

extension ShareHTTP {
    /// What the page decrypts and shows; everything about the share, its title included, is in here.
    nonisolated static func meta(_ content: ShareContent, title: String) throws -> Data {
        var meta: [String: Any] = ["title": title, "chunk": Metrics.Share.chunkBytes]
        var strings: [String: String] = [:]
        switch content {
        case .inbox:
            meta["kind"] = "inbox"
            meta["max"] = ["text": Metrics.Share.maxTextBytes, "file": Metrics.Share.maxUploadBytes]
            strings = ["placeholder": L(.receiveWebPlaceholder), "sendText": L(.receiveWebSendText),
                       "sendFiles": L(.receiveWebSendFiles), "sending": L(.receiveWebSending),
                       "sent": L(.receiveWebSent), "failed": L(.receiveWebFailed), "tooLarge": L(.receiveWebTooLarge)]
        case let .text(text, isLink):
            meta["kind"] = "text"
            meta["text"] = text
            meta["isLink"] = isLink
            strings = ["copy": L(.shareWebCopy), "copied": L(.shareWebCopied), "open": L(.shareWebOpen)]
        case .files(let files):
            meta["kind"] = "files"
            meta["previewMax"] = Metrics.Share.maxPreviewBytes
            meta["files"] = files.map { file in
                ["name": file.name, "type": mimeType(of: file.name), "save": L(.shareWebSave(file.name)),
                 "size": (try? file.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0]
            }
            strings = ["failed": L(.shareWebFailed)]
        }
        meta["strings"] = strings
        return try JSONSerialization.data(withJSONObject: meta)
    }

    /// The page the phone opens: the same for every share, as it's sent unencrypted. Its script gets `meta`, decrypts it
    /// with the key in the URL and builds the rest with text nodes, so an entry's text is never read as HTML.
    nonisolated static func page(icon: Data? = nil) -> String {
        let logo = icon.map { #"<img src="data:image/png;base64,\#($0.base64EncodedString())" alt="">"# } ?? ""
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light dark">
        <title>ReCopy</title>
        \(themeHead)</head>
        <body><header>\(logo)ReCopy</header><h1 id="h"></h1><div id="m"></div>
        <p id="s" role="status" data-failed="\(escape(L(.shareWebUnavailable)))"></p>
        <script>
        \(cryptoScript)
        \(pageScript)
        </script></body></html>
        """
    }

    // The page's URL is /<token>/, so relative paths stay under the token.
    nonisolated private static let pageScript = #"""
    const $ = id => document.getElementById(id);
    const add = (parent, tag, props = {}) => parent.appendChild(Object.assign(document.createElement(tag), props));
    const card = () => add($('m'), 'div', {className: 'card'});
    const random = n => crypto.getRandomValues(new Uint8Array(n));
    let key, meta;
    async function get(path) {
      const r = await fetch(path, {cache: 'no-store'});
      if (!r.ok) throw r.status;
      return open(key, new Uint8Array(await r.arrayBuffer()), path);
    }
    async function post(path, data) {
      const r = await fetch(path, {method: 'POST', body: seal(key, random(12), data, path)});
      if (!r.ok) throw r.status;
    }
    async function upload(kind, name, body, progress) {
      const id = [...random(16)].map(b => b.toString(16).padStart(2, '0')).join('');
      await post(`up/${id}/0`, utf8(JSON.stringify({kind, name, size: body.size})));
      for (let at = 0, n = 1; at < body.size; at += meta.chunk, n++) {
        progress(at / body.size);
        await post(`up/${id}/${n}`, new Uint8Array(await body.slice(at, at + meta.chunk).arrayBuffer()));
      }
    }
    async function download(file, index, progress) {
      const parts = [];
      for (let at = 0, n = 0; at < file.size; at += meta.chunk, n++) {
        progress(at / file.size);
        const part = await get(`f/${index}/${n}`);
        if (part.length !== Math.min(meta.chunk, file.size - at)) throw new Error('changed');
        parts.push(part);
      }
      // Only pictures keep their type: a page opened from here could read this share.
      const picture = file.type.startsWith('image/') && !file.type.includes('svg');
      return URL.createObjectURL(new Blob(parts, {type: picture ? file.type : 'application/octet-stream'}));
    }
    const percent = part => ` ${Math.floor(part * 100)}%`;
    function showText() {
      const c = card(), t = add(c, 'textarea', {readOnly: true, value: meta.text});
      const b = add(c, 'button', {className: 'btn', textContent: meta.strings.copy});
      b.onclick = () => {
        t.select();
        t.setSelectionRange(0, t.value.length);
        document.execCommand('copy');
        b.textContent = meta.strings.copied;
      };
      if (meta.isLink && /^https?:/i.test(meta.text)) {
        add(c, 'a', {className: 'btn ghost', href: meta.text, textContent: meta.strings.open, rel: 'noreferrer'});
      }
    }
    async function showFiles() {
      const previews = [];
      meta.files.forEach((file, index) => {
        const c = card(), a = add(c, 'a', {className: 'btn', textContent: file.save, href: '#', download: file.name});
        let url, busy;
        const load = async () => {
          if (!url && !busy) {
            busy = true;
            try { url = await download(file, index, part => { a.textContent = file.save + percent(part); }); a.href = url; }
            catch (e) { $('s').textContent = meta.strings.failed; }
            busy = false;
            a.textContent = file.save;
          }
          return url;
        };
        a.onclick = async e => {
          if (url) return;
          e.preventDefault();
          if (!busy && await load()) a.click();
        };
        if (file.type.startsWith('image/') && !file.type.includes('svg') && file.size <= meta.previewMax) {
          previews.push(async () => { if (await load()) c.prepend(Object.assign(new Image(), {src: url, alt: file.name})); });
        }
      });
      for (const preview of previews) await preview();
    }
    function showInbox() {
      const words = meta.strings, one = card(), two = card();
      const t = add(one, 'textarea', {className: 'short', placeholder: words.placeholder, id: 't'});
      const st = add(one, 'button', {className: 'btn', textContent: words.sendText, id: 'st'});
      const f = add(two, 'input', {type: 'file', multiple: true, id: 'f'});
      const sf = add(two, 'button', {className: 'btn', textContent: words.sendFiles, id: 'sf'});
      let sending = false;
      const update = () => {
        st.disabled = sending || !t.value.trim();
        sf.disabled = sending || !f.files.length;
      };
      const run = async work => {
        sending = true;
        update();
        $('s').textContent = words.sending;
        try { await work(); $('s').textContent = words.sent; }
        catch (e) { $('s').textContent = e === 'large' ? words.tooLarge : words.failed; }
        sending = false;
        update();
      };
      const progress = part => { $('s').textContent = words.sending + percent(part); };
      const send = async (kind, name, body) => {
        if (body.size > meta.max[kind]) throw 'large';
        await upload(kind, name, body, progress);
      };
      t.oninput = f.onchange = window.onpageshow = update;
      st.onclick = () => run(async () => {
        const text = t.value;
        await send('text', '', new Blob([text]));
        if (t.value === text) t.value = '';
      });
      sf.onclick = () => run(async () => {
        for (const file of [...f.files]) await send('file', file.name, file);
        f.value = '';
      });
      update();
    }
    (async () => {
      try {
        const text = atob(location.hash.slice(1).replace(/-/g, '+').replace(/_/g, '/'));
        key = Uint8Array.from(text, c => c.charCodeAt(0));
        if (key.length !== 32) throw new Error('key');
        meta = JSON.parse(new TextDecoder().decode(await get('meta')));
        document.title = $('h').textContent = meta.title;
        ({text: showText, files: showFiles, inbox: showInbox})[meta.kind]();
      } catch (e) { $('s').textContent = $('s').dataset.failed; }
    })();
    """#
}
