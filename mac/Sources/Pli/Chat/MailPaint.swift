import AppKit

/// Repeint un e-mail clair pour la discussion en sombre.
///
/// Le blanc prend la couleur de la bulle, les gris clairs s'enfoncent un peu, les couleurs vives restent, et chaque texte est éclairci juste assez pour rester lisible.
/// Un e-mail déjà sombre ne change pas : tout y est déjà lisible.
struct MailPaint: Equatable {
    var paper, ink: [Double]

    /// Fond et encre du thème, lus tels qu'ils sont en sombre.
    @MainActor init(paper: NSColor, ink: NSColor) {
        func parts(_ color: NSColor) -> [Double] {
            var found: [Double] = [0, 0, 0]
            NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
                if let c = color.usingColorSpace(.sRGB) { found = [c.redComponent, c.greenComponent, c.blueComponent].map { ($0 * 255).rounded() } }
            }
            return found
        }
        (self.paper, self.ink) = (parts(paper), parts(ink))
    }

    /// Attend `paper`, `ink`, et `document` déjà lu. Lit d'abord toutes les couleurs, puis écrit : chaque calcul part des couleurs d'origine.
    static let script = """
        const parse = text => {
            const n = (text.match(/[\\d.]+(e-?\\d+)?/g) || []).map(Number);
            if (n.length < 3) return [0, 0, 0, 0];
            const by = text.startsWith('color(') ? 255 : 1;
            return [n[0] * by, n[1] * by, n[2] * by, n.length > 3 ? n[3] : 1];
        };
        const light = c => { const [r, g, b] = c.map(v => { v /= 255; return v <= .04045 ? v / 12.92 : ((v + .055) / 1.055) ** 2.4; }); return .2126 * r + .7152 * g + .0722 * b; };
        const contrast = (a, b) => { const [x, y] = [light(a), light(b)]; return (Math.max(x, y) + .05) / (Math.min(x, y) + .05); };
        const mix = (a, b, t) => a.map((v, i) => v + (b[i] - v) * t);
        const css = c => `rgb(${c.map(v => Math.round(Math.min(255, Math.max(0, v)))).join(',')})`;
        const vivid = c => (Math.max(...c) - Math.min(...c)) / 255;
        const middle = c => (Math.max(...c) + Math.min(...c)) / 510;
        const same = (a, b) => a.every((v, i) => Math.abs(v - b[i]) < 1);

        const surface = c => {
            if (light(c) < .18 || vivid(c) > .4) return c;
            const grey = middle(c) * 255, depth = 1 - Math.min(.45, (1 - Math.max(...c) / 255) * 5);
            return paper.map((v, i) => v * depth + (c[i] - grey) * .6);
        };
        const text = (c, was, now) => {
            if (same(was, now)) return c;
            if (contrast(c, was) < 1.25) return now;
            let out = vivid(c) < .2 ? ink.map(v => v * (1 - middle(c) * .55)) : c;
            for (let i = 0; i < 12 && contrast(out, now) < 4.6; i++) out = mix(out, [255, 255, 255], .14);
            return out;
        };

        const writes = [];
        const visit = (el, was, now, picture) => {
            const style = getComputedStyle(el), own = parse(style.backgroundColor);
            const image = style.backgroundImage !== 'none';
            if (own[3] > .04) {
                was = mix(was, own.slice(0, 3), own[3]);
                now = image ? was : surface(was);
                picture = false;
                writes.push([el, 'background-color', css(now)]);
            }
            if (image) picture = true;
            if (!picture) {
                const color = parse(style.color), solid = mix(was, color.slice(0, 3), color[3]);
                writes.push([el, 'color', css(text(solid, was, now))]);
                if (!same(was, now)) for (const side of ['top', 'right', 'bottom', 'left']) {
                    if (style[`border-${side}-style`] === 'none' || parseFloat(style[`border-${side}-width`]) === 0) continue;
                    const line = parse(style[`border-${side}-color`]);
                    if (line[3] < .04) continue;
                    if (vivid(line.slice(0, 3)) > .3) { writes.push([el, `border-${side}-color`, css(mix(line.slice(0, 3), now, .45))]); continue; }
                    writes.push([el, `border-${side}-color`, light(line.slice(0, 3)) > .12 ? 'rgba(255,255,255,.13)' : 'rgba(255,255,255,.32)']);
                }
            }
            for (const child of el.children) visit(child, was, now, picture);
        };
        visit(document.body, [255, 255, 255], paper, false);
        for (const [el, name, value] of writes) el.style.setProperty(name, value, 'important');
        """

    /// Un logo foncé sur fond transparent disparaîtrait : un liseré clair le détache. Les photos n'en ont pas besoin.
    static let halo = """
        for (const img of document.images) {
            if (img.dataset.pli || !img.complete || !img.naturalWidth) continue;
            img.dataset.pli = 1;
            if (img.height <= 90 && !/\\.jpe?g($|\\?)|^data:image\\/jpe?g/i.test(img.src)) img.style.setProperty('filter', 'drop-shadow(0 0 .7px rgba(255,255,255,.8))');
        }
        """

    /// Images bloquées : leur nom en petit, plutôt qu'un cadre vide.
    static let blanks = """
        for (const img of [...document.images]) {
            if (/^(data|cid):/i.test(img.getAttribute('src') || '')) continue;
            const name = (img.alt || '').trim(), width = parseInt(img.getAttribute('width') || '99');
            if (!name || name.length > 90 || width < 4) { img.style.setProperty('display', 'none', 'important'); continue; }
            const label = document.createElement('span');
            label.textContent = name;
            label.style.cssText = 'font:600 13px/1.4 -apple-system,sans-serif;opacity:.75';
            img.replaceWith(label);
        }
        """
}
