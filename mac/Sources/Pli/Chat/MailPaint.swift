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

        const writes = [], whole = document.body.getBoundingClientRect();
        const visit = (el, was, now, picture) => {
            const style = getComputedStyle(el), own = parse(style.backgroundColor);
            const image = style.backgroundImage !== 'none';
            if (own[3] > .04) {
                was = mix(was, own.slice(0, 3), own[3]);
                // Le fond de toute la page n'est que du papier : il prend la couleur de la bulle, sans bandes sur les côtés.
                const box = el.getBoundingClientRect(), sheet = box.width >= whole.width * .95 && box.height >= whole.height * .9;
                now = image ? was : sheet && !same(surface(was), was) ? paper : surface(was);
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

    /// Images bloquées ou introuvables : leur nom en petit, plutôt qu'un cadre vide. `all` vaut vrai quand aucune image distante ne viendra.
    static let blanks = """
        for (const img of [...document.images]) {
            const source = img.getAttribute('src') || '';
            if (all ? /^(data|cid):/i.test(source) : !img.complete || img.naturalWidth || /svg/i.test(source)) continue;
            const name = (img.alt || '').trim(), width = parseInt(img.getAttribute('width') || '') || img.getBoundingClientRect().width || 99;
            // Les pictogrammes du pied de page n'apprennent rien une fois réduits à leur nom.
            if (!name || name.length > 90 || width < 48) { img.style.setProperty('display', 'none', 'important'); continue; }
            const label = document.createElement('span');
            label.textContent = name;
            label.style.cssText = 'font:600 13px/1.4 -apple-system,sans-serif;opacity:.75';
            img.replaceWith(label);
        }
        """

    /// Un texte collé au bord reçoit une marge. Une mise en page qui a déjà les siennes garde toute la largeur.
    static let margins = """
        const range = document.createRange(), walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT);
        let left = Infinity;
        for (let node; (node = walker.nextNode()) && left >= 12;) {
            // Beaucoup de newsletters cachent une phrase d'accroche en blanc sur blanc : elle ne compte pas.
            const style = getComputedStyle(node.parentElement);
            if (!node.data.trim() || style.color === getComputedStyle(body).backgroundColor || style.opacity === '0' || parseFloat(style.fontSize) < 4) continue;
            range.selectNodeContents(node);
            const box = range.getBoundingClientRect();
            if (box.width > 3 && box.height > 3) left = Math.min(left, box.left);
        }
        body.style.setProperty('padding', left < 12 ? '16px' : '0', 'important');
        body.style.setProperty('margin', '0', 'important');
        """

    /// La couleur du fond de page : le dernier fond uni qui couvre toute la largeur et presque toute la hauteur.
    static let sheet = """
        let sheet = [255, 255, 255];
        {
            const whole = body.getBoundingClientRect();
            const look = el => {
                const box = el.getBoundingClientRect();
                if (box.width < whole.width * .95 || box.height < whole.height * .9) return;
                const own = (getComputedStyle(el).backgroundColor.match(/[\\d.]+/g) || []).map(Number);
                if (own.length === 3 || own[3] === 1) sheet = own.slice(0, 3);
                for (const child of el.children) look(child);
            };
            look(body);
        }
        """

    /// Haut et bas des lignes de texte de l'aperçu : il s'arrête entre deux lignes, jamais au milieu d'un titre.
    static let lines = """
        const lines = [], seen = new Set();
        {
            const start = body.getBoundingClientRect().top, range = document.createRange(), walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT);
            for (let node, left = 1500; left-- && (node = walker.nextNode());) {
                if (!node.data.trim()) continue;
                range.selectNodeContents(node);
                for (const r of range.getClientRects()) {
                    const [top, bottom] = [Math.floor(r.top - start), Math.ceil(r.bottom - start)];
                    if (r.width < 4 || bottom - top < 6 || top < 120 || top > 760 || seen.has(top * 2000 + bottom)) continue;
                    seen.add(top * 2000 + bottom);
                    lines.push(top, bottom);
                }
            }
        }
        """

    /// Le vide laissé en haut et en bas par l'auteur, en part de la hauteur : `[haut, bas]`. Dans une bulle, il ne sert à rien.
    static let hollow = """
        const frame = body.getBoundingClientRect(), clear = 'rgba(0, 0, 0, 0)';
        let first = Infinity, last = -Infinity;
        const see = r => { if (r.width > 3 && r.height > 3) { first = Math.min(first, r.top); last = Math.max(last, r.bottom); } };
        const range = document.createRange();
        const look = (el, under) => {
            const style = getComputedStyle(el);
            if (style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') return;
            const box = el.getBoundingClientRect(), own = style.backgroundColor;
            if (own !== clear && own !== under) {
                // Un fond qui couvre toute la page n'est que du papier.
                if (el !== body && (box.width < frame.width * .95 || box.height < frame.height * .9)) see(box);
                under = own;
            }
            if (style.backgroundImage !== 'none' || el.tagName === 'IMG') see(box);
            for (const side of ['Top', 'Bottom']) if (style[`border${side}Style`] !== 'none' && parseFloat(style[`border${side}Width`]) > 0) { see(box); break; }
            for (const child of el.childNodes) {
                if (child.nodeType === 1) look(child, under);
                else if (child.nodeType === 3 && child.data.replace(/[\\s\u{200B}-\u{200D}\u{FEFF}\u{00AD}\u{034F}\u{2007}]/g, '') && style.color !== under && parseFloat(style.fontSize) > 3) { range.selectNodeContents(child); see(range.getBoundingClientRect()); }
            }
        };
        let hollow = [0, 0];
        if (document.getElementsByTagName('*').length < 5000) look(body, clear);
        if (last > first && frame.height > 0) hollow = [Math.max(0, (first - frame.top) / frame.height), Math.max(0, (frame.bottom - last) / frame.height)];
        """
}
