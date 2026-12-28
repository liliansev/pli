import UIKit

/// Repeint un e-mail clair pour la discussion en sombre.
///
/// Le blanc prend la couleur de la bulle, les gris clairs s'enfoncent un peu, les couleurs vives restent, et chaque texte est éclairci juste assez pour rester lisible.
/// Un e-mail déjà sombre ne change pas : tout y est déjà lisible.
struct MailPaint: Equatable {
    var paper, ink, link: [Double]

    /// Fond, encre et liens du thème, lus tels qu'ils sont en sombre.
    @MainActor init(paper: UIColor, ink: UIColor, link: UIColor) {
        func parts(_ color: UIColor) -> [Double] {
            var (r, g, b): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
            color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getRed(&r, green: &g, blue: &b, alpha: nil)
            return [r, g, b].map { (Double($0) * 255).rounded() }
        }
        (self.paper, self.ink, self.link) = (parts(paper), parts(ink), parts(link))
    }

    /// Attend `paper`, `ink`, `tint`, et `document` déjà lu. Lit d'abord toutes les couleurs, puis écrit : chaque calcul part des couleurs d'origine.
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
        const visit = (el, was, now, picture, linked) => {
            const style = getComputedStyle(el), own = parse(style.backgroundColor);
            const image = style.backgroundImage !== 'none';
            // Un lien de texte prend la couleur des liens de Pli. Un bouton garde la sienne.
            linked = (linked || el.tagName === 'A') && own[3] <= .04 && !image;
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
                writes.push([el, 'color', css(linked && vivid(solid) > .35 && contrast(tint, now) > 4.5 ? tint : text(solid, was, now))]);
                if (!same(was, now)) for (const side of ['top', 'right', 'bottom', 'left']) {
                    if (style[`border-${side}-style`] === 'none' || parseFloat(style[`border-${side}-width`]) === 0) continue;
                    const line = parse(style[`border-${side}-color`]);
                    if (line[3] < .04) continue;
                    if (vivid(line.slice(0, 3)) > .3) { writes.push([el, `border-${side}-color`, css(mix(line.slice(0, 3), now, .45))]); continue; }
                    writes.push([el, `border-${side}-color`, light(line.slice(0, 3)) > .12 ? 'rgba(255,255,255,.13)' : 'rgba(255,255,255,.32)']);
                }
            }
            for (const child of el.children) visit(child, was, now, picture, linked);
        };
        visit(document.body, [255, 255, 255], paper, false, false);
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

    /// Trop de vide de chaque côté : la page s'élargit d'autant, pour que son texte commence à `inset` du bord de la carte. Une grande image ou un aplat peut aller jusqu'au bord.
    /// Rien ne sort de la carte : ce qui touche déjà un bord l'interdit.
    static let sides = """
        {
            const frame = body.getBoundingClientRect(), all = root.clientWidth, clear = 'rgba(0, 0, 0, 0)', range = document.createRange();
            let room = all * .2;
            const see = (from, to, edge) => {
                if (to - from < 3) return;
                const by = all / frame.width;
                room = Math.min(room, (from - frame.left) * by - edge, (frame.right - to) * by - edge);
            };
            const look = (el, under, block) => {
                const style = getComputedStyle(el);
                if (style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') return;
                const box = el.getBoundingClientRect(), own = style.backgroundColor, large = box.width >= frame.width * .8;
                if (own !== clear && own !== under) {
                    // Un aplat d'un bord à l'autre s'élargit avec la page.
                    if (box.width < frame.width * .97 && box.height > 3) see(box.left, box.right, large ? 0 : inset);
                    under = own;
                }
                if ((el.tagName === 'IMG' && box.height > 3) || (style.backgroundImage !== 'none' && box.width < frame.width * .97)) see(box.left, box.right, large ? 0 : inset);
                if (el.tagName !== 'BODY') for (const side of ['Left', 'Top', 'Bottom']) if (style[`border${side}Style`] !== 'none' && parseFloat(style[`border${side}Width`]) > 0 && box.height > 0) { see(box.left, box.right, side === 'Left' ? 8 : inset); break; }
                if (!style.display.startsWith('inline')) block = [box.left + parseFloat(style.paddingLeft) * zoom, box.right - parseFloat(style.paddingRight) * zoom];
                for (const child of el.childNodes) {
                    if (child.nodeType === 1) look(child, under, block);
                    else if (child.nodeType === 3 && child.data.trim() && style.color !== under && parseFloat(style.fontSize) > 3) {
                        range.selectNodeContents(child);
                        const found = range.getClientRects(), line = range.getBoundingClientRect();
                        if (line.height < 3) continue;
                        // Une ligne seule ne prend que sa place ; un paragraphe ira jusqu'au bout de son bloc.
                        if (found.length === 1) see(line.left, line.right, inset); else see(Math.min(line.left, block[0]), Math.max(line.right, block[1]), inset);
                    }
                }
            };
            if (document.getElementsByTagName('*').length < 5000) look(body, clear, [frame.left, frame.right]); else room = 0;
            if (room >= 4) {
                zoom = Math.min(1, zoom * (all + 2 * room) / all);
                body.style.zoom = zoom;
                body.style.setProperty('box-sizing', 'border-box', 'important');
                body.style.setProperty('max-width', 'none', 'important');
                body.style.setProperty('width', `${(all + 2 * room) / zoom}px`, 'important');
                body.style.setProperty('margin-left', `${-room / zoom}px`, 'important');
            }
        }
        """

    /// La couleur du fond de page : le dernier fond uni qui couvre toute la largeur et presque toute la hauteur gardée.
    static let sheet = """
        let sheet = [255, 255, 255];
        {
            const whole = body.getBoundingClientRect(), kept = whole.height * (1 - hollow[0] - hollow[1]);
            const look = el => {
                const box = el.getBoundingClientRect();
                if (box.width < root.clientWidth * .95 || box.height < kept * .9) return;
                const own = (getComputedStyle(el).backgroundColor.match(/[\\d.]+/g) || []).map(Number);
                if (own.length === 3 || own[3] === 1) sheet = own.slice(0, 3);
                for (const child of el.children) look(child);
            };
            look(body);
        }
        """

    /// Haut et bas des lignes de texte de l'aperçu : il s'arrête entre deux lignes, jamais au milieu d'un titre.
    static let lines = """
        const lines = [], pictures = [], seen = new Set();
        {
            const start = body.getBoundingClientRect().top;
            for (const img of document.images) { const box = img.getBoundingClientRect(), bottom = Math.ceil(box.bottom - start); if (box.height > 40 && bottom > 120 && bottom < 760 && pictures.length < 20) pictures.push(bottom); }
            const range = document.createRange(), walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT);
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
        // Ce qui va d'un bord à l'autre de la carte n'a pas besoin de marge au-dessus ni au-dessous.
        let flush = [false, false];
        const see = (r, fills) => {
            if (r.width <= 3 || r.height <= 3) return;
            const full = fills && r.left <= .5 && r.right >= root.clientWidth - .5;
            if (r.top < first - .5) { first = r.top; flush[0] = full; } else if (r.top < first + 1 && full) flush[0] = true;
            if (r.bottom > last + .5) { last = r.bottom; flush[1] = full; } else if (r.bottom > last - 1 && full) flush[1] = true;
        };
        const range = document.createRange();
        const look = (el, under) => {
            const style = getComputedStyle(el);
            if (style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') return;
            const box = el.getBoundingClientRect(), own = style.backgroundColor;
            if (own !== clear && own !== under) {
                // Un fond qui couvre toute la page n'est que du papier.
                if (el !== body && (box.width < frame.width * .95 || box.height < frame.height * .9)) see(box, true);
                under = own;
            }
            if (style.backgroundImage !== 'none' || el.tagName === 'IMG') see(box, true);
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
