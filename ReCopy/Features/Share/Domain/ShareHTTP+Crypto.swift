extension ShareHTTP {
    /// `ShareCipher` for the phone's browser: ChaCha20-Poly1305 (RFC 8439). Written out because browsers only offer
    /// WebCrypto over HTTPS. Checked against CryptoKit in ShareTests.
    nonisolated static let cryptoScript = #"""
    const utf8 = text => new TextEncoder().encode(text);
    function chacha(key, nonce, counter, out, from, to) {
      const word = (b, i) => (b[i] | b[i + 1] << 8 | b[i + 2] << 16 | b[i + 3] << 24) | 0;
      const init = new Int32Array(16), x = new Int32Array(16), stream = new Uint8Array(64);
      init.set([0x61707865, 0x3320646e, 0x79622d32, 0x6b206574]);
      for (let i = 0; i < 8; i++) init[4 + i] = word(key, 4 * i);
      for (let i = 0; i < 3; i++) init[13 + i] = word(nonce, 4 * i);
      const q = (a, b, c, d) => {
        let v;
        x[a] += x[b]; v = x[d] ^ x[a]; x[d] = v << 16 | v >>> 16;
        x[c] += x[d]; v = x[b] ^ x[c]; x[b] = v << 12 | v >>> 20;
        x[a] += x[b]; v = x[d] ^ x[a]; x[d] = v << 8 | v >>> 24;
        x[c] += x[d]; v = x[b] ^ x[c]; x[b] = v << 7 | v >>> 25;
      };
      for (let at = from; at < to; at += 64) {
        init[12] = counter++;
        x.set(init);
        for (let i = 0; i < 10; i++) {
          q(0, 4, 8, 12); q(1, 5, 9, 13); q(2, 6, 10, 14); q(3, 7, 11, 15);
          q(0, 5, 10, 15); q(1, 6, 11, 12); q(2, 7, 8, 13); q(3, 4, 9, 14);
        }
        for (let i = 0; i < 16; i++) {
          const v = (x[i] + init[i]) | 0;
          stream[4 * i] = v; stream[4 * i + 1] = v >>> 8; stream[4 * i + 2] = v >>> 16; stream[4 * i + 3] = v >>> 24;
        }
        for (let i = 0; i < 64 && at + i < to; i++) out[at + i] ^= stream[i];
      }
    }
    function poly1305(key, parts) {
      const block = new Uint8Array(20), r = new Float64Array(10), h = new Float64Array(10), d = new Float64Array(10);
      const limb = i => {
        const bit = 13 * i, k = bit >> 3;
        return ((block[k] | block[k + 1] << 8 | block[k + 2] << 16) >>> (bit & 7)) & 8191;
      };
      block.set(key.subarray(0, 16));
      for (const i of [3, 7, 11, 15]) block[i] &= 15;
      for (const i of [4, 8, 12]) block[i] &= 252;
      for (let i = 0; i < 10; i++) r[i] = limb(i);
      for (const part of parts) for (let at = 0; at < part.length; at += 16) {
        block.fill(0);
        const end = Math.min(16, part.length - at);
        for (let i = 0; i < end; i++) block[i] = part[at + i];
        block[16] = 1;
        for (let i = 0; i < 10; i++) h[i] += limb(i);
        let carry = 0;
        for (let i = 0; i < 10; i++) {
          let sum = carry;
          for (let j = 0; j < 10; j++) sum += h[j] * (j <= i ? r[i - j] : 5 * r[i + 10 - j]);
          carry = Math.floor(sum / 8192);
          d[i] = sum - carry * 8192;
        }
        d[0] += 5 * carry;
        const over = Math.floor(d[0] / 8192);
        d[0] -= over * 8192;
        d[1] += over;
        h.set(d);
      }
      let sum = 0n, s = 0n;
      for (let i = 9; i >= 0; i--) sum = (sum << 13n) + BigInt(h[i]);
      for (let i = 15; i >= 0; i--) s = s << 8n | BigInt(key[16 + i]);
      sum = sum % ((1n << 130n) - 5n) + s;
      return Uint8Array.from({length: 16}, (_, i) => Number(sum >> BigInt(8 * i) & 255n));
    }
    function mac(key, nonce, sealed, context) {
      const once = new Uint8Array(64), lengths = new Uint8Array(16), view = new DataView(lengths.buffer);
      chacha(key, nonce, 0, once, 0, 64);
      view.setUint32(0, context.length, true);
      view.setUint32(8, sealed.length, true);
      return poly1305(once, [context, sealed, lengths]);
    }
    function seal(key, nonce, data, context) {
      const out = new Uint8Array(12 + data.length + 16), end = 12 + data.length;
      out.set(nonce);
      out.set(data, 12);
      chacha(key, nonce, 1, out, 12, end);
      out.set(mac(key, nonce, out.subarray(12, end), utf8(context)), end);
      return out;
    }
    function open(key, box, context) {
      if (box.length < 28) throw new Error('short');
      const nonce = box.slice(0, 12), end = box.length - 16;
      const tag = mac(key, nonce, box.subarray(12, end), utf8(context));
      let differs = 0;
      for (let i = 0; i < 16; i++) differs |= tag[i] ^ box[end + i];
      if (differs) throw new Error('tag');
      const out = box.slice(12, end);
      chacha(key, nonce, 1, out, 0, out.length);
      return out;
    }
    """#
}
